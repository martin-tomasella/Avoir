// Mismo sistema visual que la web (apps/web/src/styles.css): carbón + acento fucsia.
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

class C {
  static const bg = Color(0xFF0C0B0D);
  static const surface = Color(0xFF141316);
  static const surface2 = Color(0xFF1B1A1E);
  static const surface3 = Color(0xFF242228);
  static const line = Color(0xFF29272D);
  static const lineStrong = Color(0xFF38353D);
  static const text = Color(0xFFEEECF0);
  static const muted = Color(0xFFA7A3AD);
  static const faint = Color(0xFF827E88);
  static const accent = Color(0xFFE86BD8);
  static const accentInk = Color(0xFF1C0619);
  static const online = Color(0xFF3DD68C);
  static const recent = Color(0xFFEDB43F);
  static const offline = Color(0xFF8A8590);
  static const alarm = Color(0xFFFF5468);
}

ThemeData avoirTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: C.bg,
    colorScheme: const ColorScheme.dark(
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
    textTheme: GoogleFonts.ibmPlexSansTextTheme(base.textTheme).apply(bodyColor: C.text, displayColor: C.text),
    appBarTheme: const AppBarTheme(
      backgroundColor: C.bg,
      foregroundColor: C.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: C.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.line)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: C.surface,
      indicatorColor: C.accent.withValues(alpha: .15),
      iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? C.accent : C.muted)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 12, color: s.contains(WidgetState.selected) ? C.text : C.muted, fontWeight: FontWeight.w500)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.surface2,
      labelStyle: const TextStyle(color: C.muted),
      border: OutlineInputBorder(borderRadius: r10, borderSide: const BorderSide(color: C.line)),
      enabledBorder: OutlineInputBorder(borderRadius: r10, borderSide: const BorderSide(color: C.line)),
      focusedBorder: OutlineInputBorder(borderRadius: r10, borderSide: const BorderSide(color: C.accent)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.accent,
        foregroundColor: C.accentInk,
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: r10),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.text,
        minimumSize: const Size(0, 48),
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
  );
}

/// Chip de estado como el de la web (punto + texto sobre fondo tenue).
class StatusChip extends StatelessWidget {
  const StatusChip(this.text, this.color, {super.key});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w600))),
        ]),
      );
}

/// Título chico en mayúsculas para encabezar secciones.
class Section extends StatelessWidget {
  const Section(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(text.toUpperCase(),
            style: const TextStyle(color: C.faint, fontSize: 11.5, fontWeight: FontWeight.w600, letterSpacing: .8)),
      );
}

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String ddmm(DateTime t) => '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}';
