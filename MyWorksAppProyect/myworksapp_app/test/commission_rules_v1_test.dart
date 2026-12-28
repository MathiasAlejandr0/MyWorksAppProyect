import 'package:flutter_test/flutter_test.dart';
import 'package:myworksapp/core/database/models/service_model.dart';
import 'package:myworksapp/core/domain/commission_rules.dart';
import 'package:myworksapp/core/services/pricing_service.dart';

void main() {
  group('Motor de comisiones por rubro v1 (Flutter)', () {
    test('cubre exactamente los 12 rubros canónicos', () {
      expect(ServiceCategories.all.length, 12);
      expect(CommercialPolicyV1.rulesByCategory.length, 12);
      for (final slug in ServiceCategories.all) {
        expect(CommercialPolicyV1.rulesByCategory.containsKey(slug), isTrue);
      }
    });

    test('redondeo entero half-up exacto en casos .5', () {
      expect(CommercialPolicyV1.calculateCommissionClp(amountClp: 10, rateBps: 500), 1);
      expect(CommercialPolicyV1.calculateCommissionClp(amountClp: 30, rateBps: 500), 2);
      expect(CommercialPolicyV1.calculateCommissionClp(amountClp: 50, rateBps: 500), 3);
      expect(CommercialPolicyV1.calculateCommissionClp(amountClp: 0, rateBps: 500, minClp: 1000), 0);
      expect(CommercialPolicyV1.calculateCommissionClp(amountClp: -500, rateBps: 500, minClp: 1000), 0);
    });

    test('traslado tiene 0% de comisión profesional en calculateWorkerTierPrice y calculateVisitBooking', () {
      final tierQuote = PricingService.instance.calculateWorkerTierPrice(
        optionId: 'clean_std',
        optionLabel: 'Limpieza estándar',
        amountClp: 45000,
        transportExtraClp: 6000,
        category: ServiceCategories.cleaning,
      );
      // Limpieza: 4% solo sobre 45.000 = 1.800 (NO sobre 51.000 que sería 2.040)
      expect(tierQuote.platformFeeClp, 1800);
      expect(tierQuote.totalClp, 51000);
      expect(tierQuote.workerPayoutClp, 51000 - 1800);

      final visitQuote = PricingService.instance.calculateVisitBooking(
        visitFeeClp: 30000,
        transportExtraClp: 5000,
        category: ServiceCategories.gardening,
      );
      // Jardinería: 4% solo sobre 30.000 = 1.200
      expect(visitQuote.platformFeeClp, 1200);
      expect(visitQuote.workerPayoutClp, 35000 - 1200);
    });

    test('respeta mínimos y topes por rubro (limpieza, cerrajería, construcción)', () {
      expect(CommercialPolicyV1.workerCommissionFor(serviceClp: 10000, category: ServiceCategories.cleaning), 1000);
      expect(CommercialPolicyV1.workerCommissionFor(serviceClp: 300000, category: ServiceCategories.cleaning), 6000);
      expect(CommercialPolicyV1.clientFeeFor(serviceClp: 300000, category: ServiceCategories.cleaning), 4500);

      expect(CommercialPolicyV1.workerCommissionFor(serviceClp: 15000, category: ServiceCategories.locksmith), 1500);
      expect(CommercialPolicyV1.workerCommissionFor(serviceClp: 500000, category: ServiceCategories.locksmith), 10000);

      expect(CommercialPolicyV1.workerCommissionFor(serviceClp: 1000000, category: ServiceCategories.construction), 35000);
      expect(CommercialPolicyV1.clientFeeFor(serviceClp: 1000000, category: ServiceCategories.construction), 18000);

      expect(CommercialPolicyV1.workerCommissionFor(serviceClp: 500, category: ServiceCategories.cleaning), 500);
    });

    test('orden de cambio aplica 3.5% cliente (mín \$500) + % rubro profesional respetando tope combinado', () {
      final oc = CommercialPolicyV1.changeOrderFees(
        amountClp: 20000,
        category: ServiceCategories.cleaning,
        previousClientFeesClp: 1350,
        previousWorkerCommissionsClp: 1800,
      );
      expect(oc.clientFeeClp, 700);
      expect(oc.workerCommissionClp, 800);

      final capped = CommercialPolicyV1.changeOrderFees(
        amountClp: 50000,
        category: ServiceCategories.cleaning,
        previousClientFeesClp: 4500,
        previousWorkerCommissionsClp: 6000,
      );
      expect(capped.clientFeeClp, 0);
      expect(capped.workerCommissionClp, 0);
    });

    test('política comercial respeta plazo legal de 120 h, recordatorios 24/72/96 h y purga 30 d', () {
      expect(CommercialPolicyV1.escrowAutoReleaseHours, 120);
      expect(CommercialPolicyV1.escrowReminderHours, [24, 72, 96]);
      expect(CommercialPolicyV1.legalGuaranteeBusinessDays, 30);
      expect(CommercialPolicyV1.idDocumentPurgeDays, 30);
    });
  });
}
