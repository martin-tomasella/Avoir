// AV-09 — Marca del cliente en la app: nombre, logo y color de su empresa (o de su revendedor).
// Se pide al ingresar y queda guardada, así la app abre con la marca aun sin señal.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bridge.dart';
import 'theme.dart';

/// {name, logo_url, accent}; vacío = Avoir.
final brand = ValueNotifier<Map<String, dynamic>>(const {});

String brandName() => brand.value['name'] as String? ?? 'Avoir';

void _apply(Map<String, dynamic> b) {
  if (mapEquals(b, brand.value)) return;
  C.setAccent(b['accent'] as String?);
  brand.value = b;
}

Future<void> loadBrand() async {
  final s = (await SharedPreferences.getInstance()).getString('brand');
  if (s != null) _apply(jsonDecode(s) as Map<String, dynamic>);
}

Future<void> refreshBrand() async {
  final b = await rpc('my_branding');
  if (b is! Map<String, dynamic>) return; // sin red: sigue la guardada
  await (await SharedPreferences.getInstance()).setString('brand', jsonEncode(b));
  _apply(b);
}

/// Logo (si hay) y nombre: "AVOIR // CAMPO".
class BrandTitle extends StatelessWidget {
  const BrandTitle(this.size, {super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    final logo = brand.value['logo_url'] as String?;
    return Row(children: [
      if (logo != null)
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(logo,
                width: size * 1.3, height: size * 1.3, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
          ),
        ),
      Expanded(
        child: Text('${brandName().toUpperCase()} // CAMPO',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: hud, fontSize: size, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
      ),
    ]);
  }
}
