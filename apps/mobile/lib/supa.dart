// Supabase por REST (auth + rpc), sin supabase_flutter: la sesión la maneja un
// único dueño (el servicio de seguimiento) y nadie más rota el refresh token.
import 'dart:convert';

import 'package:http/http.dart' as http;

class Session {
  const Session(this.access, this.refresh, this.expiresAt);

  final String access, refresh;
  final DateTime expiresAt;

  bool get stale => DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 2)));

  /// Email del JWT (solo para mostrar; no se valida acá).
  String? get email {
    try {
      final p = access.split('.')[1];
      return (jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(p)))) as Map)['email'] as String?;
    } on Object {
      return null;
    }
  }

  factory Session.fromJson(Map<String, dynamic> j) => Session(
        j['access_token'] as String,
        j['refresh_token'] as String,
        j['expires_at'] is int
            ? DateTime.fromMillisecondsSinceEpoch((j['expires_at'] as int) * 1000)
            : DateTime.now().add(Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 3600)),
      );

  Map<String, dynamic> toJson() => {
        'access_token': access,
        'refresh_token': refresh,
        'expires_at': expiresAt.millisecondsSinceEpoch ~/ 1000,
      };
}

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
}

class Supa {
  Supa(this.url, this.key, {http.Client? client}) : _client = client ?? http.Client();

  final String url, key;
  final http.Client _client;

  Map<String, String> get _h => {'apikey': key, 'Content-Type': 'application/json'};

  /// Login. Lanza [AuthException] con el mensaje del servidor, o la excepción de red.
  Future<Session> password(String email, String password) async {
    final r = await _client
        .post(Uri.parse('$url/auth/v1/token?grant_type=password'),
            headers: _h, body: jsonEncode({'email': email, 'password': password}))
        .timeout(const Duration(seconds: 15));
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    if (r.statusCode != 200) {
      throw AuthException((j['msg'] ?? j['error_description'] ?? j['message'] ?? 'Error ${r.statusCode}').toString());
    }
    return Session.fromJson(j);
  }

  /// null = refresh token inválido/revocado (hay que volver a ingresar). Red caída: lanza.
  Future<Session?> refresh(String refreshToken) async {
    final r = await _client
        .post(Uri.parse('$url/auth/v1/token?grant_type=refresh_token'),
            headers: _h, body: jsonEncode({'refresh_token': refreshToken}))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode == 400 || r.statusCode == 401 || r.statusCode == 403) return null;
    if (r.statusCode != 200) throw http.ClientException('refresh ${r.statusCode}');
    return Session.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
  }

  Future<void> logout(String access) async {
    try {
      await _client
          .post(Uri.parse('$url/auth/v1/logout'), headers: {..._h, 'Authorization': 'Bearer $access'})
          .timeout(const Duration(seconds: 10));
    } on Exception {
      // sin red: el token igual se descarta local
    }
  }

  /// RPC de PostgREST. null = no se pudo (red, 4xx/5xx).
  Future<Object?> rpc(String fn, String access, [Map<String, Object?> args = const {}]) async {
    try {
      final r = await _client
          .post(Uri.parse('$url/rest/v1/rpc/$fn'),
              headers: {..._h, 'Authorization': 'Bearer $access'}, body: jsonEncode(args))
          .timeout(const Duration(seconds: 15));
      return r.statusCode == 200 ? jsonDecode(r.body) : null;
    } on Exception {
      return null;
    }
  }
}
