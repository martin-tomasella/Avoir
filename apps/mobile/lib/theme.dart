// Sistema visual "comando de campo": azul noche, acento cian y colores de estado
// (crítico/alto/normal/bajo), títulos en Rajdhani mayúscula y cuerpo en IBM Plex Sans.
import 'package:material_ui/material_ui.dart';

class C {
  static const bg = Color(0xFF070D18);
  static const surface = Color(0xFF0E1626);
  static const surface2 = Color(0xFF132036);
  static const surface3 = Color(0xFF1A2A45);
  static const line = Color(0xFF1D2B44);
  static const lineStrong = Color(0xFF2A3B58);
  static const text = Color(0xFFE6F0FF);
  static const muted = Color(0xFF8DA2C0);
  static const faint = Color(0xFF5E7393);
  static const _accent = Color(0xFF22D3EE); // cian
  static const _ink = Color(0xFF031018);
  static Color accent = _accent;
  static Color accentInk = _ink;

  /// Color de la marca del cliente. El fondo es oscuro: un color muy oscuro se aclara para que se lea.
  static void setAccent(String? hex) {
    final c = hexColor(hex, _accent), h = HSLColor.fromColor(c);
    accent = h.lightness < .5 ? h.withLightness(.5).toColor() : c;
    accentInk = ThemeData.estimateBrightnessForColor(accent) == Brightness.light ? _ink : Colors.white;
  }
  static const online = Color(0xFF3DDC84); // verde
  static const recent = Color(0xFFF5C451); // ámbar
  static const orange = Color(0xFFFF8A3D);
  static const offline = Color(0xFF5E7393);
  static const alarm = Color(0xFFFF4D4F);
}

const hud = 'Rajdhani';

/// Prioridad de tarea → etiqueta y color.
const priorityLabel = {'critical': 'Crítica', 'high': 'Alta', 'normal': 'Normal', 'low': 'Baja'};
Color priorityColor(String? p) => switch (p) {
      'critical' => C.alarm,
      'high' => C.orange,
      'low' => C.muted,
      _ => C.accent,
    };

/// Ícono de la tipología (mismo set que la web: task_type.icon).
IconData typeIcon(String? i) => switch (i) {
      'zap' => Icons.bolt_rounded,
      'alert' => Icons.warning_amber_rounded,
      'search' => Icons.manage_search_rounded,
      'truck' => Icons.local_shipping_outlined,
      'box' => Icons.inventory_2_outlined,
      'shield' => Icons.verified_user_outlined,
      'home' => Icons.home_work_outlined,
      'clipboard' => Icons.assignment_outlined,
      'camera' => Icons.photo_camera_outlined,
      _ => Icons.build_outlined,
    };

Color hexColor(String? h, [Color? fallback]) {
  final v = int.tryParse((h ?? '').replaceFirst('#', ''), radix: 16);
  return v == null ? fallback ?? C.accent : Color(0xFF000000 | v);
}

ThemeData avoirTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    fontFamily: 'IBMPlexSans',
    scaffoldBackgroundColor: C.bg,
    colorScheme: ColorScheme.dark(
      primary: C.accent,
      onPrimary: C.accentInk,
      secondary: C.accent,
      onSecondary: C.accentInk,
      surface: C.surface,
      onSurface: C.text,
      surfaceContainerHighest: C.surface3,
      outline: C.line,
      error: C.alarm,
    ),
  );
  final r10 = BorderRadius.circular(10);
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: C.text, displayColor: C.text),
    appBarTheme: const AppBarTheme(
      backgroundColor: C.bg,
      foregroundColor: C.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: hud, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: C.text),
    ),
    cardTheme: CardThemeData(
      color: C.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: C.surface,
      indicatorColor: C.accent.withValues(alpha: .14),
      iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? C.accent : C.faint)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontFamily: hud,
          fontSize: 12.5,
          letterSpacing: .6,
          color: s.contains(WidgetState.selected) ? C.accent : C.faint,
          fontWeight: FontWeight.w700)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.surface2,
      labelStyle: const TextStyle(color: C.muted),
      border: OutlineInputBorder(borderRadius: r10, borderSide: const BorderSide(color: C.line)),
      enabledBorder: OutlineInputBorder(borderRadius: r10, borderSide: const BorderSide(color: C.line)),
      focusedBorder: OutlineInputBorder(borderRadius: r10, borderSide: BorderSide(color: C.accent)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.accent,
        foregroundColor: C.accentInk,
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontFamily: hud, fontWeight: FontWeight.w700, fontSize: 17, letterSpacing: 1),
        shape: RoundedRectangleBorder(borderRadius: r10),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.text,
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontFamily: hud, fontWeight: FontWeight.w700, fontSize: 17, letterSpacing: 1),
        side: const BorderSide(color: C.lineStrong),
        shape: RoundedRectangleBorder(borderRadius: r10),
      ),
    ),
    dividerTheme: const DividerThemeData(color: C.line, space: 1, thickness: 1),
    listTileTheme: const ListTileThemeData(iconColor: C.muted, textColor: C.text),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: C.surface3,
      contentTextStyle: TextStyle(color: C.text),
      behavior: SnackBarBehavior.floating,
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: C.surface, showDragHandle: true),
    dialogTheme: const DialogThemeData(backgroundColor: C.surface),
    chipTheme: const ChipThemeData(backgroundColor: C.surface2, side: BorderSide(color: C.line)),
  );
}

/// Pastilla de estado con borde y fondo tenue ("EN SERVICIO // 4 TAREAS").
class StatusChip extends StatelessWidget {
  const StatusChip(this.text, this.color, {super.key, this.icon});

  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: .55)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 5)],
          Flexible(
            child: Text(text.toUpperCase(),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: hud, color: color, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: .8)),
          ),
        ]),
      );
}

/// Título de sección en mayúsculas con acción opcional ("VER TODAS").
class Section extends StatelessWidget {
  const Section(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
        child: Row(children: [
          Expanded(
            child: Text(text.toUpperCase(),
                style: const TextStyle(fontFamily: hud, color: C.text, fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
          ),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              child: Text(action!.toUpperCase(),
                  style: TextStyle(fontFamily: hud, color: C.accent, fontSize: 13.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
            ),
        ]),
      );
}

/// Filtros tipo "TODAS / CRÍTICAS / EN CURSO".
class FilterChips extends StatelessWidget {
  const FilterChips({super.key, required this.options, required this.value, required this.onChanged});

  final List<(String, String, Color)> options; // valor, etiqueta, color
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (v, l, c) in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => onChanged(v),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: value == v ? c.withValues(alpha: .16) : C.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: value == v ? c : C.line),
                  ),
                  child: Text(l.toUpperCase(),
                      style: TextStyle(
                          fontFamily: hud,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .8,
                          color: value == v ? c : C.muted)),
                ),
              ),
            ),
        ]),
      );
}

/// Tarjeta con borde de color a la izquierda (estado o prioridad) y brillo sutil.
class AccentCard extends StatelessWidget {
  const AccentCard({super.key, required this.color, required this.child, this.onTap});

  final Color color;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: C.line),
          boxShadow: [BoxShadow(color: color.withValues(alpha: .08), blurRadius: 18, spreadRadius: -4)],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(width: 4, color: color),
                Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 12), child: child)),
              ]),
            ),
          ),
        ),
      );
}

/// Etiqueta chica en mayúsculas + valor ("ASIGNADA A / Crew Delta-4").
class Meta extends StatelessWidget {
  const Meta(this.label, this.value, {super.key, this.icon});

  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(label.toUpperCase(),
            style: const TextStyle(fontFamily: hud, color: C.faint, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .8)),
        const SizedBox(height: 2),
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 15, color: C.muted), const SizedBox(width: 4)],
          Text(value, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
        ]),
      ]);
}

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String ddmm(DateTime t) => '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}';
