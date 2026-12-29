import 'package:flutter_test/flutter_test.dart';
import 'package:myworksapp/core/domain/payout_summary.dart';
import 'package:myworksapp/core/utils/validators.dart';

void main() {
  group('Validador RUT chileno módulo 11 unificado', () {
    test('acepta RUTs válidos con o sin formato y dígito verificador K', () {
      expect(isValidChileanRut('11.111.111-1'), isTrue);
      expect(isValidChileanRut('76.086.428-5'), isTrue);
      expect(isValidChileanRut('16.000.004-K'), isTrue);
      expect(isValidChileanRut('16000004k'), isTrue);
      expect(Validators.validateChileanRut('12.345.678-5'), isNull);
    });

    test('rechaza RUTs inválidos o vacíos', () {
      expect(isValidChileanRut('11.111.111-2'), isFalse);
      expect(isValidChileanRut('12.345.678-9'), isFalse);
      expect(isValidChileanRut(''), isFalse);
      expect(Validators.validateChileanRut(''), isNotNull);
      expect(Validators.validateChileanRut('12.345.678-9'), isNotNull);
    });
  });
}
