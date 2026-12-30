import 'package:avoir_campo/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => C.setAccent(null));

  test('la marca cambia el color, siempre legible sobre fondo oscuro', () {
    final propio = C.accent;
    C.setAccent('#000080');
    expect(HSLColor.fromColor(C.accent).lightness, greaterThanOrEqualTo(.49));
    expect(C.accentInk, Colors.white);
    C.setAccent('cualquier cosa');
    expect(C.accent, propio);
  });
}
