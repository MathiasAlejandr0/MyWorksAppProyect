import 'package:flutter_test/flutter_test.dart';
import 'package:myworksapp/core/domain/clp_rounding.dart';
import 'package:myworksapp/core/domain/commission_rules.dart';

void main() {
  group('Orden de cambio: mínimo \$500, tope combinado y neto profesional', () {
    test('base \$1.000', () {
      final oc = CommercialPolicyV1.changeOrderFees(
        amountClp: 1000,
        category: 'limpieza',
      );
      expect(changeOrderFeeClp(1000), 500);
      expect(oc.clientFeeClp, 500);
      expect(changeOrderTotalClp(1000), 1500);
      expect(oc.workerCommissionClp, 40);
      expect(1000 - oc.workerCommissionClp, 960);
    });

    test('base \$20.000', () {
      final oc = CommercialPolicyV1.changeOrderFees(
        amountClp: 20000,
        category: 'limpieza',
      );
      expect(changeOrderFeeClp(20000), 700);
      expect(oc.clientFeeClp, 700);
      expect(changeOrderTotalClp(20000), 20700);
      expect(oc.workerCommissionClp, 800);
      expect(20000 - oc.workerCommissionClp, 19200);
    });

    test('base \$100.000', () {
      final oc = CommercialPolicyV1.changeOrderFees(
        amountClp: 100000,
        category: 'limpieza',
      );
      expect(changeOrderFeeClp(100000), 3500);
      expect(oc.clientFeeClp, 3500);
      expect(changeOrderTotalClp(100000), 103500);
      expect(oc.workerCommissionClp, 4000);
      expect(100000 - oc.workerCommissionClp, 96000);
    });

    test('tope combinado del rubro con tarifas previas', () {
      final oc = CommercialPolicyV1.changeOrderFees(
        amountClp: 100000,
        category: 'limpieza',
        previousClientFeesClp: 4000,
        previousWorkerCommissionsClp: 5000,
      );
      expect(oc.clientFeeClp, 500);
      expect(oc.workerCommissionClp, 1000);
      expect(
        changeOrderFeeClp(100000,
            clientCapClp: 4500, previousClientFeesClp: 4000),
        500,
      );
      expect(
        changeOrderFeeClp(1000,
            clientCapClp: 4500, previousClientFeesClp: 4500),
        0,
      );
    });
  });
}
