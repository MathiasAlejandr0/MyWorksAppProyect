import 'package:uuid/uuid.dart';

import '../database/models/job_model.dart';
import '../database/repositories/job_repository.dart';
import '../domain/escrow_confirmation.dart';
import '../domain/price_quote.dart';
import '../domain/pricing_constants.dart';
import '../domain/worker_service_options_catalog.dart';
import '../utils/app_error.dart';
import '../utils/app_logger.dart';
import '../utils/constants.dart';
import 'job_state_machine.dart';
import 'pricing_service.dart';

/// Creación de trabajos con modalidades de cobro + escrow mock (sin pasarela real).
class JobBookingService {
  JobBookingService({
    JobRepository? jobs,
    JobStateMachine? stateMachine,
  })  : _jobs = jobs ?? JobRepository(),
        _stateMachine = stateMachine ?? JobStateMachine.instance;

  static final JobBookingService instance = JobBookingService();

  final JobRepository _jobs;
  final JobStateMachine _stateMachine;

  /// Reserva visita (precio fijo por tarifa de visita).
  Future<({JobModel job, PriceQuote quote})> createVisitBooking({
    required String userId,
    required String workerId,
    required String serviceId,
    required String address,
    required int visitFeeClp,
    required DateTime scheduledDate,
    String? description,
    String? comunaKey,
    double? latitude,
    double? longitude,
    int transportExtraClp = 0,
    Map<String, dynamic>? serviceMetadata,
  }) async {
    final quote = PricingService.instance.calculateVisitBooking(
      visitFeeClp: visitFeeClp,
      comunaKey: comunaKey,
      transportExtraClp: transportExtraClp,
    );
    return _createEscrowJob(
      userId: userId,
      workerId: workerId,
      serviceId: serviceId,
      address: address,
      description: description,
      scheduledDate: scheduledDate,
      comunaKey: comunaKey,
      latitude: latitude,
      longitude: longitude,
      pricingMode: PricingConstants.modeFixedPrice,
      quote: quote,
      serviceMetadata: {
        ...?serviceMetadata,
        'visit_fee_clp': visitFeeClp,
        'traslado_extra_clp': transportExtraClp,
      },
    );
  }

  /// Precio fijo por SKU (solicitud de servicio con ítem catalogado).
  Future<({JobModel job, PriceQuote quote})> createFixedSkuBooking({
    required String userId,
    required String workerId,
    required String serviceId,
    required String address,
    required String skuCode,
    int? visitFeeClp,
    int transportExtraClp = 0,
    String? description,
    DateTime? scheduledDate,
    String? comunaKey,
    double? latitude,
    double? longitude,
    Map<String, dynamic>? serviceMetadata,
  }) async {
    final quote = visitFeeClp != null && visitFeeClp > 0
        ? PricingService.instance.calculateVisitBooking(
            visitFeeClp: visitFeeClp,
            comunaKey: comunaKey,
            transportExtraClp: transportExtraClp,
          )
        : await PricingService.instance.calculateFixedPrice(
            skuCode: skuCode,
            comunaKey: comunaKey,
          );
    final result = await _createEscrowJob(
      userId: userId,
      workerId: workerId,
      serviceId: serviceId,
      address: address,
      description: description,
      scheduledDate: scheduledDate,
      comunaKey: comunaKey,
      latitude: latitude,
      longitude: longitude,
      pricingMode: PricingConstants.modeFixedPrice,
      quote: quote,
      serviceSkuId: skuCode,
      serviceMetadata: serviceMetadata,
    );
    return result;
  }

  /// Precio fijo según tarifa publicada por el trabajador.
  Future<({JobModel job, PriceQuote quote})> createWorkerTierBooking({
    required String userId,
    required String workerId,
    required String serviceId,
    required String address,
    required String tierOptionId,
    required String tierLabel,
    required int amountClp,
    String? description,
    DateTime? scheduledDate,
    String? comunaKey,
    double? latitude,
    double? longitude,
    Map<String, dynamic>? serviceMetadata,
    String priceUnit = 'fixed',
    int? squareMeters,
    int? unitRateClp,
    int transportExtraClp = 0,
  }) async {
    final unit = priceUnit == 'perSqm'
        ? WorkerPriceUnit.perSqm
        : WorkerPriceUnit.fixed;
    final quote = PricingService.instance.calculateWorkerTierPrice(
      optionId: tierOptionId,
      optionLabel: tierLabel,
      amountClp: amountClp,
      comunaKey: comunaKey,
      unit: unit,
      squareMeters: squareMeters,
      unitRateClp: unitRateClp,
      transportExtraClp: transportExtraClp,
    );
    final metadata = {
      ...?serviceMetadata,
      'worker_tier_id': tierOptionId,
      'worker_tier_label': tierLabel,
      'worker_tier_price_clp': quote.subtotalClp,
      if (unitRateClp != null) 'worker_tier_unit_rate_clp': unitRateClp,
      if (squareMeters != null && squareMeters > 0)
        'worker_tier_square_meters': squareMeters,
      'worker_tier_unit': priceUnit,
    };
    return _createEscrowJob(
      userId: userId,
      workerId: workerId,
      serviceId: serviceId,
      address: address,
      description: description,
      scheduledDate: scheduledDate,
      comunaKey: comunaKey,
      latitude: latitude,
      longitude: longitude,
      pricingMode: PricingConstants.modeFixedPrice,
      quote: quote,
      serviceSkuId: 'tier_$tierOptionId',
      serviceMetadata: metadata,
    );
  }

  /// Bloque de horas prepagado (2, 4 u 8 h).
  Future<({JobModel job, PriceQuote quote})> createHourlyBlockBooking({
    required String userId,
    required String workerId,
    required String serviceId,
    required String address,
    required int hourlyRateClp,
    required int blockHours,
    String? description,
    DateTime? scheduledDate,
    String? comunaKey,
    double? latitude,
    double? longitude,
    Map<String, dynamic>? serviceMetadata,
  }) async {
    final quote = await PricingService.instance.calculateHourlyBlock(
      hourlyRateClp: hourlyRateClp,
      blockHours: blockHours,
      comunaKey: comunaKey,
    );
    final result = await _createEscrowJob(
      userId: userId,
      workerId: workerId,
      serviceId: serviceId,
      address: address,
      description: description,
      scheduledDate: scheduledDate,
      comunaKey: comunaKey,
      latitude: latitude,
      longitude: longitude,
      pricingMode: PricingConstants.modeHourlyBlock,
      quote: quote,
      hourlyBlockHours: blockHours,
      serviceMetadata: serviceMetadata,
    );
    return result;
  }

  /// Pedido con tarifa publicada. Nace esperando el pago, con el profesional ya elegido.
  Future<({JobModel job, PriceQuote quote})> createWorkerTierInvitation({
    required String userId,
    required String workerId,
    required String serviceId,
    required String address,
    required String tierOptionId,
    required String tierLabel,
    required int amountClp,
    String? description,
    DateTime? scheduledDate,
    String? comunaKey,
    double? latitude,
    double? longitude,
    Map<String, dynamic>? serviceMetadata,
    String priceUnit = 'fixed',
    int? squareMeters,
    int? unitRateClp,
    int transportExtraClp = 0,
  }) async {
    final unit = priceUnit == 'perSqm'
        ? WorkerPriceUnit.perSqm
        : WorkerPriceUnit.fixed;
    final quote = PricingService.instance.calculateWorkerTierPrice(
      optionId: tierOptionId,
      optionLabel: tierLabel,
      amountClp: amountClp,
      comunaKey: comunaKey,
      unit: unit,
      squareMeters: squareMeters,
      unitRateClp: unitRateClp,
      transportExtraClp: transportExtraClp,
    );
    final meta = <String, dynamic>{
      if (serviceMetadata != null) ...serviceMetadata,
      ...quote.toJobMetadata(),
      'invited_worker_id': workerId,
      'worker_tier_id': tierOptionId,
      'worker_tier_label': tierLabel,
      'worker_tier_price_clp': quote.subtotalClp,
      if (unitRateClp != null) 'worker_tier_unit_rate_clp': unitRateClp,
      if (squareMeters != null && squareMeters > 0)
        'worker_tier_square_meters': squareMeters,
      'worker_tier_unit': priceUnit,
      'request_type': 'worker_tier_invitation',
      'traslado_extra_clp': quote.breakdown['transport_extra_clp'] ?? 0,
    };
    final now = DateTime.now();
    final job = JobModel(
      id: const Uuid().v4(),
      userId: userId,
      workerId: workerId,
      serviceId: serviceId,
      status: PricingConstants.jobAwaitingPayment,
      address: address,
      description: (description != null && description.trim().isNotEmpty)
          ? description.trim()
          : tierLabel,
      latitude: latitude,
      longitude: longitude,
      scheduledDate: scheduledDate,
      serviceMetadata: meta,
      pricingMode: PricingConstants.modeFixedPrice,
      paymentStatus: PricingConstants.paymentPending,
      pricingSnapshot: quote.toJson(),
      serviceSkuId: 'tier_$tierOptionId',
      comunaId: comunaKey,
      createdAt: now,
      updatedAt: now,
    );
    await _jobs.createJob(job);
    AppLogger.i('Invitación worker_tier: ${job.id}');
    return (job: job, quote: quote);
  }

  /// Cotización abierta: el cliente elige un profesional y este envía su propuesta.
  Future<JobModel> createOpenQuoteJob({
    required String userId,
    required String invitedWorkerId,
    required String serviceId,
    required String address,
    required String description,
    DateTime? scheduledDate,
    String? comunaKey,
    double? latitude,
    double? longitude,
    Map<String, dynamic>? serviceMetadata,
  }) async {
    final meta = <String, dynamic>{
      if (serviceMetadata != null) ...serviceMetadata,
      'invited_worker_id': invitedWorkerId,
    };
    final now = DateTime.now();
    final job = JobModel(
      id: const Uuid().v4(),
      userId: userId,
      workerId: invitedWorkerId,
      serviceId: serviceId,
      status: PricingConstants.jobAwaitingQuotes,
      address: address,
      description: description,
      latitude: latitude,
      longitude: longitude,
      scheduledDate: scheduledDate,
      serviceMetadata: meta.isEmpty ? null : meta,
      pricingMode: PricingConstants.modeOpenQuote,
      paymentStatus: PricingConstants.paymentNone,
      comunaId: comunaKey,
      createdAt: now,
      updatedAt: now,
    );
    await _jobs.createJob(job);
    AppLogger.i('Solicitud open_quote: ${job.id}');
    return job;
  }

  Future<({JobModel job, PriceQuote quote})> _createEscrowJob({
    required String userId,
    required String workerId,
    required String serviceId,
    required String address,
    required String pricingMode,
    required PriceQuote quote,
    String? description,
    DateTime? scheduledDate,
    String? comunaKey,
    double? latitude,
    double? longitude,
    String? serviceSkuId,
    int? hourlyBlockHours,
    Map<String, dynamic>? serviceMetadata,
  }) async {
    final now = DateTime.now();
    final job = JobModel(
      id: const Uuid().v4(),
      userId: userId,
      workerId: workerId,
      serviceId: serviceId,
      status: PricingConstants.jobAwaitingPayment,
      address: address,
      description: description,
      latitude: latitude,
      longitude: longitude,
      scheduledDate: scheduledDate,
      serviceMetadata: {
        ...?serviceMetadata,
        ...quote.toJobMetadata(),
      },
      pricingMode: pricingMode,
      paymentStatus: PricingConstants.paymentNone,
      comunaId: comunaKey,
      pricingSnapshot: quote.toJson(),
      serviceSkuId: serviceSkuId,
      hourlyBlockHours: hourlyBlockHours,
      createdAt: now,
      updatedAt: now,
    );
    await _jobs.createJob(job);
    AppLogger.i('Job escrow $pricingMode: ${job.id}');
    return (job: job, quote: quote);
  }

  /// El cliente recibe conforme: el servidor completa el trabajo y libera el pago.
  Future<JobModel> confirmCompletionAndPay({
    required String jobId,
    required String userId,
  }) async {
    final job = await _jobs.getJobById(jobId);
    if (job == null) throw AppError.notFound('Trabajo no encontrado');
    if (job.userId != userId) throw AppError.permission('Sin permiso');

    if (escrowReleaseAlreadyConfirmed(job.status)) return job;
    if (job.status != PricingConstants.jobAwaitingClientApproval) {
      throw AppError.validation('El trabajo no está pendiente de tu aprobación');
    }

    await _jobs.closeOnClientApproval(jobId);
    final updated = await _jobs.getJobById(jobId);
    if (updated == null) throw AppError.notFound('Trabajo no encontrado');
    return updated;
  }

  /// El cliente cerró el checkout sin pagar: el pedido no debe quedar
  /// visible para el profesional ni abrir el detalle como si existiera.
  Future<void> abandonUnpaidCheckout({
    required String jobId,
    required String userId,
  }) async {
    try {
      final job = await _jobs.getJobById(jobId);
      if (job == null || job.userId != userId) return;
      if (job.status != PricingConstants.jobAwaitingPayment) return;
      await _stateMachine.transitionTo(
        jobId: jobId,
        newStatus: AppConstants.jobStatusCancelled,
        userId: userId,
      );
    } catch (e) {
      AppLogger.e('No se pudo anular el pedido sin pago', e);
    }
  }

  /// Tras el cobro en garantía el trabajo queda pendiente de que el profesional acepte.
  Future<JobModel> confirmEscrowAndAccept({
    required String jobId,
    required String userId,
  }) async {
    final job = await _jobs.getJobById(jobId);
    if (job == null) throw AppError.notFound('Trabajo no encontrado');
    if (job.userId != userId) throw AppError.permission('Sin permiso');

    if (escrowHoldAlreadyConfirmed(job.status)) return job;
    if (job.status != PricingConstants.jobAwaitingPayment) {
      throw AppError.validation('El trabajo no está pendiente de pago');
    }

    return _stateMachine.transitionTo(
      jobId: jobId,
      newStatus: AppConstants.jobStatusPending,
      userId: userId,
    );
  }
}
