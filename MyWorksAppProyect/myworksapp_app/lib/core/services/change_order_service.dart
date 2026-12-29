import 'package:uuid/uuid.dart';

import '../database/models/change_order_model.dart';
import '../database/repositories/change_order_repository.dart';
import '../database/repositories/job_repository.dart';
import '../database/supabase_db.dart';
import '../domain/clp_rounding.dart';
import '../domain/commission_rules.dart';
import '../domain/pricing_constants.dart';
import '../domain/price_quote.dart';
import '../utils/app_error.dart';
import '../utils/app_logger.dart';
import '../utils/constants.dart';
import 'job_state_machine.dart';

/// Órdenes de cambio (cobros adicionales durante el trabajo).
class ChangeOrderService {
  ChangeOrderService._();
  static final ChangeOrderService instance = ChangeOrderService._();

  final ChangeOrderRepository _repository = ChangeOrderRepository();
  final JobRepository _jobRepository = JobRepository();
  final JobStateMachine _stateMachine = JobStateMachine.instance;

  Future<ChangeOrderModel> submit({
    required String jobId,
    required String workerId,
    required String titulo,
    required String descripcion,
    required int montoClp,
    String tipo = 'extra_work',
  }) async {
    final job = await _jobRepository.getJobById(jobId);
    if (job == null) throw AppError.notFound('Trabajo no encontrado');
    if (job.workerId != workerId) {
      throw AppError.permission(
          'Solo el trabajador asignado puede solicitar cobros extra');
    }
    if (job.status != AppConstants.jobStatusInProgress) {
      throw AppError.validation(
          'Solo se pueden enviar órdenes de cambio con el trabajo en curso');
    }

    final order = ChangeOrderModel(
      id: const Uuid().v4(),
      jobId: jobId,
      workerId: workerId,
      tipo: tipo,
      titulo: titulo,
      descripcion: descripcion,
      montoClp: montoClp,
      estado: PricingConstants.changeOrderPending,
      createdAt: DateTime.now(),
    );

    await _repository.create(order);

    await _stateMachine.transitionTo(
      jobId: jobId,
      newStatus: PricingConstants.jobPausedChangeOrder,
      userId: workerId,
    );

    AppLogger.i('Change order creada: ${order.id}');
    return order;
  }

  /// Cotización del cobro extra (monto + tarifa cliente 3,5 %, mínimo $500).
  /// Con [category] aplica además el tope combinado del rubro, descontando
  /// [previousClientFeesClp] ya cobradas en el trabajo.
  PriceQuote buildQuote(
    ChangeOrderModel order, {
    String? category,
    int previousClientFeesClp = 0,
  }) {
    final fee = category == null
        ? changeOrderFeeClp(order.montoClp)
        : CommercialPolicyV1.changeOrderFees(
            amountClp: order.montoClp,
            category: category,
            previousClientFeesClp: previousClientFeesClp,
          ).clientFeeClp;
    return PriceQuote(
      pricingMode: PricingConstants.modeFixedPrice,
      subtotalClp: order.montoClp,
      platformFeeClp: fee,
      totalClp: order.montoClp + fee,
      breakdown: {'change_order_id': order.id},
    );
  }

  /// Valida que el cliente pueda pagar esta orden (Webpay lo cobra aparte).
  Future<PriceQuote> prepareWebpayCheckout({
    required ChangeOrderModel order,
    required String clientUserId,
  }) async {
    final job = await _jobRepository.getJobById(order.jobId);
    if (job == null) throw AppError.notFound('Trabajo no encontrado');
    if (job.userId != clientUserId) {
      throw AppError.permission('Solo el cliente puede aprobar');
    }
    if (!order.isPendingClient) {
      throw AppError.validation('La orden de cambio ya fue respondida');
    }
    final pricing = await _changeOrderPricingContext(order);
    return buildQuote(
      order,
      category: pricing.category,
      previousClientFeesClp: pricing.previousClientFeesClp,
    );
  }

  /// Rubro del trabajo y tarifas cliente ya cobradas (pagos retenidos o
  /// liberados), para aplicar el tope combinado igual que el servidor.
  Future<({String? category, int previousClientFeesClp})>
      _changeOrderPricingContext(ChangeOrderModel order) async {
    String? category;
    var previous = 0;
    try {
      final job = await _jobRepository.getJobById(order.jobId);
      if (job != null) {
        final service = await supabase
            .from('servicios')
            .select('categoria')
            .eq('id', job.serviceId)
            .maybeSingle();
        category = service?['categoria'] as String?;
      }
      final rows = await supabase
          .from('pagos')
          .select('comision_cliente_clp, id_orden_cambio, estado')
          .eq('id_trabajo', order.jobId)
          .inFilter('estado', ['retenido', 'autorizado', 'liberado']);
      for (final row in (rows as List)) {
        final map = Map<String, dynamic>.from(row as Map);
        if (map['id_orden_cambio']?.toString() == order.id) continue;
        previous += (map['comision_cliente_clp'] as num?)?.round() ?? 0;
      }
    } catch (_) {
      // Sin datos del rubro se aplica al menos el mínimo de $500.
    }
    return (category: category, previousClientFeesClp: previous);
  }

  Future<void> reject({
    required ChangeOrderModel order,
    required String clientUserId,
  }) async {
    final job = await _jobRepository.getJobById(order.jobId);
    if (job == null) throw AppError.notFound('Trabajo no encontrado');
    if (job.userId != clientUserId) throw AppError.permission('Sin permiso');

    await _repository.reject(order.id);

    if (job.status == PricingConstants.jobPausedChangeOrder) {
      await _stateMachine.transitionTo(
        jobId: job.id,
        newStatus: AppConstants.jobStatusInProgress,
        userId: clientUserId,
      );
    }
  }
}
