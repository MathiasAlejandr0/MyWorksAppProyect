import 'clp_rounding.dart';
import 'generated_domain.dart';

/// Reglas de comisión por rubro v1 (paridad exacta con SQL reglas_comision y shared/src/payments/commissions.ts).
/// - Cliente: 3% (300 bps), mín $500 CLP, con tope CLP por rubro.
/// - Profesional: 4% a 7% por rubro, mín $1.000/$1.500 CLP, con tope CLP por rubro.
/// - Traslado: 0% de comisión profesional (100% íntegro para el profesional).
/// - Orden de cambio: 3.5% (350 bps, mín $500) cliente + % rubro profesional respetando tope combinado.
/// - Escrow: 120 h (5 días corridos) con recordatorios 24/72/96 h (Ley 19.496 art. 3° letra a).
class RubroCommissionRule {
  const RubroCommissionRule({
    required this.slug,
    required this.clientBps,
    required this.clientMinClp,
    required this.clientCapClp,
    required this.workerBps,
    required this.workerMinClp,
    required this.workerCapClp,
  });

  final String slug;
  final int clientBps;
  final int clientMinClp;
  final int clientCapClp;
  final int workerBps;
  final int workerMinClp;
  final int workerCapClp;
}

class CommercialPolicyV1 {
  CommercialPolicyV1._();

  static const String version = '1.0.0';
  static const int changeOrderClientBps = 350; // 3.5%
  static const int changeOrderClientMinClp = 500;
  static const int travelWorkerCommissionBps = 0;
  static const int escrowAutoReleaseHours = 120; // 5 días corridos (Legal)
  static const List<int> escrowReminderHours = [24, 72, 96];
  static const int legalGuaranteeBusinessDays = 30;
  static const int idDocumentPurgeDays = 30; // Ley 21.719

  static const RubroCommissionRule fallbackRule = RubroCommissionRule(
    slug: 'default',
    clientBps: 300,
    clientMinClp: 500,
    clientCapClp: 10000,
    workerBps: 500,
    workerMinClp: 1000,
    workerCapClp: 15000,
  );

  static const Map<String, RubroCommissionRule> rulesByCategory = {
    GeneratedServiceCategories.limpieza: RubroCommissionRule(
      slug: GeneratedServiceCategories.limpieza,
      clientBps: 300, clientMinClp: 500, clientCapClp: 4500,
      workerBps: 400, workerMinClp: 1000, workerCapClp: 6000,
    ),
    GeneratedServiceCategories.jardineria: RubroCommissionRule(
      slug: GeneratedServiceCategories.jardineria,
      clientBps: 300, clientMinClp: 500, clientCapClp: 5000,
      workerBps: 400, workerMinClp: 1000, workerCapClp: 7000,
    ),
    GeneratedServiceCategories.ensamblaje: RubroCommissionRule(
      slug: GeneratedServiceCategories.ensamblaje,
      clientBps: 300, clientMinClp: 500, clientCapClp: 5000,
      workerBps: 450, workerMinClp: 1000, workerCapClp: 7000,
    ),
    GeneratedServiceCategories.soporteTecnico: RubroCommissionRule(
      slug: GeneratedServiceCategories.soporteTecnico,
      clientBps: 300, clientMinClp: 500, clientCapClp: 6000,
      workerBps: 500, workerMinClp: 1000, workerCapClp: 9000,
    ),
    GeneratedServiceCategories.pintura: RubroCommissionRule(
      slug: GeneratedServiceCategories.pintura,
      clientBps: 300, clientMinClp: 500, clientCapClp: 10000,
      workerBps: 500, workerMinClp: 1000, workerCapClp: 15000,
    ),
    GeneratedServiceCategories.plomeria: RubroCommissionRule(
      slug: GeneratedServiceCategories.plomeria,
      clientBps: 300, clientMinClp: 500, clientCapClp: 8000,
      workerBps: 550, workerMinClp: 1000, workerCapClp: 12000,
    ),
    GeneratedServiceCategories.electricidad: RubroCommissionRule(
      slug: GeneratedServiceCategories.electricidad,
      clientBps: 300, clientMinClp: 500, clientCapClp: 10000,
      workerBps: 550, workerMinClp: 1000, workerCapClp: 15000,
    ),
    GeneratedServiceCategories.cerrajeria: RubroCommissionRule(
      slug: GeneratedServiceCategories.cerrajeria,
      clientBps: 300, clientMinClp: 500, clientCapClp: 6000,
      workerBps: 600, workerMinClp: 1500, workerCapClp: 10000,
    ),
    GeneratedServiceCategories.gasfiteria: RubroCommissionRule(
      slug: GeneratedServiceCategories.gasfiteria,
      clientBps: 300, clientMinClp: 500, clientCapClp: 10000,
      workerBps: 600, workerMinClp: 1500, workerCapClp: 15000,
    ),
    GeneratedServiceCategories.mudanza: RubroCommissionRule(
      slug: GeneratedServiceCategories.mudanza,
      clientBps: 300, clientMinClp: 500, clientCapClp: 12000,
      workerBps: 650, workerMinClp: 1500, workerCapClp: 22000,
    ),
    GeneratedServiceCategories.climatizacion: RubroCommissionRule(
      slug: GeneratedServiceCategories.climatizacion,
      clientBps: 300, clientMinClp: 500, clientCapClp: 15000,
      workerBps: 650, workerMinClp: 1500, workerCapClp: 25000,
    ),
    GeneratedServiceCategories.construccion: RubroCommissionRule(
      slug: GeneratedServiceCategories.construccion,
      clientBps: 300, clientMinClp: 500, clientCapClp: 18000,
      workerBps: 700, workerMinClp: 1500, workerCapClp: 35000,
    ),
  };

  static RubroCommissionRule ruleFor(String? category) {
    if (category == null) return fallbackRule;
    return rulesByCategory[category] ?? fallbackRule;
  }

  /// Aritmética entera half-up en basis points (paridad exacta con SQL calcular_comision_clp).
  static int calculateCommissionClp({
    required int amountClp,
    required int rateBps,
    int minClp = 0,
    int? capClp,
  }) {
    if (amountClp <= 0 || rateBps < 0) return 0;
    final raw = roundHalfAway(amountClp * rateBps, 10000);
    final withMin = raw < minClp ? minClp : raw;
    final withCap = (capClp != null && capClp >= 0 && withMin > capClp)
        ? capClp
        : withMin;
    return withCap > amountClp ? amountClp : withCap;
  }

  static int workerCommissionFor({
    required int serviceClp,
    String? category,
  }) {
    final rule = ruleFor(category);
    return calculateCommissionClp(
      amountClp: serviceClp,
      rateBps: rule.workerBps,
      minClp: rule.workerMinClp,
      capClp: rule.workerCapClp,
    );
  }

  static int clientFeeFor({
    required int serviceClp,
    int travelClp = 0,
    String? category,
  }) {
    final rule = ruleFor(category);
    final safeTravel = travelClp < 0 ? 0 : travelClp;
    return calculateCommissionClp(
      amountClp: serviceClp + safeTravel,
      rateBps: rule.clientBps,
      minClp: rule.clientMinClp,
      capClp: rule.clientCapClp,
    );
  }

  static ({int clientFeeClp, int workerCommissionClp}) changeOrderFees({
    required int amountClp,
    String? category,
    int previousClientFeesClp = 0,
    int previousWorkerCommissionsClp = 0,
  }) {
    if (amountClp <= 0) {
      return (clientFeeClp: 0, workerCommissionClp: 0);
    }
    final rule = ruleFor(category);
    final rawClient = calculateCommissionClp(
      amountClp: amountClp,
      rateBps: changeOrderClientBps,
      minClp: changeOrderClientMinClp,
    );
    final clientRoom = rule.clientCapClp - (previousClientFeesClp < 0 ? 0 : previousClientFeesClp);
    final clientFee = clientRoom <= 0 ? 0 : (rawClient > clientRoom ? clientRoom : rawClient);

    final rawWorker = calculateCommissionClp(
      amountClp: amountClp,
      rateBps: rule.workerBps,
      minClp: 0,
    );
    final workerRoom = rule.workerCapClp - (previousWorkerCommissionsClp < 0 ? 0 : previousWorkerCommissionsClp);
    final workerFee = workerRoom <= 0 ? 0 : (rawWorker > workerRoom ? workerRoom : rawWorker);
    return (clientFeeClp: clientFee, workerCommissionClp: workerFee > amountClp ? amountClp : workerFee);
  }
}
