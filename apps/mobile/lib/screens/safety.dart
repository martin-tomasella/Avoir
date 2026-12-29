// Hombre solo (AV-01): aviso de pantalla completa "¿Estás bien?" y página con el estado
// del control y el pánico silencioso.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge.dart';
import '../theme.dart';

Map<String, dynamic> _lone() => (svc.value?['lone'] as Map?)?.cast<String, dynamic>() ?? const {};

String _hhmm(String? iso) {
  final t = DateTime.tryParse(iso ?? '')?.toLocal();
  return t == null ? '—' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// Se monta sobre toda la app: aparece cuando vence el control o se detecta una caída.
class LonePrompt extends StatefulWidget {
  const LonePrompt({super.key});

  @override
  State<LonePrompt> createState() => _LonePromptState();
}

class _LonePromptState extends State<LonePrompt> {
  Timer? _buzz;

  @override
  void dispose() {
    _buzz?.cancel();
    super.dispose();
  }

  void _sync(bool show) {
    if (show && _buzz == null) {
      _buzz = Timer.periodic(const Duration(seconds: 2), (_) => HapticFeedback.heavyImpact());
    } else if (!show) {
      _buzz?.cancel();
      _buzz = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: svc,
      builder: (context, _, _) {
        final l = _lone();
        final state = l['state'] as String?;
        final show = state == 'prompt' || state == 'pre' || state == 'fall';
        _sync(show);
        if (!show) return const SizedBox.shrink();
        final fall = state == 'fall';
        return Positioned.fill(
          child: Material(
            color: C.bg.withValues(alpha: 0.97),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(fall ? Icons.personal_injury_rounded : Icons.shield_rounded, size: 72, color: C.alarm),
                  const SizedBox(height: 16),
                  Text(fall ? '¿Te caíste?' : '¿Estás bien?',
                      style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(
                    fall
                        ? 'Detectamos un golpe y que no te movés. Si no confirmás en un minuto avisamos a tu supervisor.'
                        : state == 'pre'
                            ? 'Todavía no confirmaste. En menos de 3 minutos avisamos a tu supervisor.'
                            : 'Es el control de hombre solo. Si no confirmás en unos minutos avisamos a tu supervisor.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: C.muted),
                  ),
                  if (fall && l['fall_deadline'] != null)
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text('Aviso a las ${_hhmm(l['fall_deadline'] as String?)}')),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    height: 72,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.check_circle_rounded, size: 28),
                      label: const Text('Estoy bien', style: TextStyle(fontSize: 22)),
                      onPressed: () => send({'cmd': 'lone_ok'}),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

class SafetyPage extends StatelessWidget {
  const SafetyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('HOMBRE SOLO')),
      body: ValueListenableBuilder<Map<String, dynamic>?>(
        valueListenable: svc,
        builder: (context, _, _) {
          final l = _lone();
          final active = l['active'] == true;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: ListTile(
                leading: Icon(active ? Icons.shield_rounded : Icons.shield_outlined, color: active ? C.online : C.faint),
                title: Text(active ? 'Control activo · ${l['policy'] ?? ''}' : 'Sin control de hombre solo ahora'),
                subtitle: Text(
                  active ? 'Cada ${l['interval_min']} min · próximo a las ${_hhmm(l['next_due_at'] as String?)}' : 'Lo configura tu empresa por horario.',
                  style: const TextStyle(color: C.muted),
                ),
              ),
            ),
            if (active)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Confirmar ahora que estoy bien'),
                  onPressed: () => send({'cmd': 'lone_ok'}),
                ),
              ),
            const Section('Pánico silencioso'),
            const Text('Avisa a tu supervisor sin hacer ruido ni mostrar nada en pantalla. Mantené apretado 2 segundos.',
                style: TextStyle(color: C.muted)),
            if (active)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Con el teléfono bloqueado: apretá 3 veces seguidas el botón de encendido.', style: TextStyle(color: C.muted)),
              ),
            if ((l['pending'] as num? ?? 0) > 0)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Hay un aviso esperando señal. Se envía solo.', style: TextStyle(color: C.alarm)),
              ),
            const SizedBox(height: 12),
            const _HoldButton(),
          ]);
        },
      ),
    );
  }
}

class _HoldButton extends StatefulWidget {
  const _HoldButton();

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> {
  Timer? _t;
  bool _sent = false;

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPressStart: (_) => _t = Timer(const Duration(seconds: 2), () {
        send({'cmd': 'silent_panic'});
        HapticFeedback.lightImpact();
        setState(() => _sent = true);
      }),
      onLongPressEnd: (_) => _t?.cancel(),
      child: Container(
        height: 64,
        alignment: Alignment.center,
        decoration: BoxDecoration(border: Border.all(color: C.line), borderRadius: BorderRadius.circular(12)),
        child: Text(_sent ? 'Aviso enviado' : 'Mantener para avisar', style: const TextStyle(color: C.muted)),
      ),
    );
  }
}
