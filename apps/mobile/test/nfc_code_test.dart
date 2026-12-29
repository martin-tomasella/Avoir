import 'dart:convert';

import 'package:avoir_campo/screens/patrols.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('registro de texto NDEF devuelve el código del punto', () {
    final payload = [0x02, ...utf8.encode('es'), ...utf8.encode('avoir:cp:abc')];
    expect(textRecord(true, [0x54], payload), 'avoir:cp:abc');
  });
  test('ignora registros que no son de texto', () {
    expect(textRecord(true, [0x55], [0x00, 0x41]), isNull);
    expect(textRecord(false, [0x54], [0x00, 0x41]), isNull);
  });
  test('UID en hexa mayúscula', () => expect(hexId([0x04, 0xa1, 0x0f]), '04A10F'));
}
