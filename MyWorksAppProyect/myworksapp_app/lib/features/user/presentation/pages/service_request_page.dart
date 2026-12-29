import 'package:myworksapp/core/utils/santiago_time.dart';
import 'package:myworksapp/core/utils/error_handler.dart';
import 'package:flutter/material.dart';
import 'package:myworksapp/core/widgets/design_system/app_gradient_app_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/database/repositories/worker_schedule_repository.dart';
import '../../../../core/domain/booking_schedule.dart';
import '../../../../core/domain/weekly_schedule.dart';
import '../../../../core/domain/worker_hours.dart';
import '../../../../core/utils/mock_reserved_slots.dart';
import '../../../../utils/content_filter.dart';
import '../../../../core/database/repositories/service_repository.dart';
import '../../../../core/database/repositories/service_config_repository.dart';
import '../../../../core/database/models/job_model.dart';
import '../../../../core/database/models/service_model.dart';
import '../../../../core/domain/price_quote.dart';
import '../../../../core/domain/pricing_constants.dart';
import '../../../../core/domain/clp_rounding.dart';
import '../../../../core/domain/transport_surcharge.dart';
import '../../../../core/providers/repository_providers.dart';
import '../../../../core/providers/service_providers.dart';
import '../../../../core/services/open_quote_notification_service.dart';
import '../../../../core/services/user_location_service.dart';
import '../../../../core/services/analytics_service.dart';
import '../../../../core/services/pricing_service.dart';
import '../../../../core/utils/comuna_utils.dart';
import '../../../../core/utils/sku_utils.dart';
import '../../../../core/domain/pricing_mode_recommendation.dart';
import '../../../../core/domain/worker_service_options_catalog.dart';
import '../widgets/traslado_radar_banner.dart';
import '../widgets/pricing_mode_questionnaire.dart';
import '../widgets/time_slot_selector.dart';
import '../widgets/worker_service_option_picker.dart';
import '../widgets/worker_square_meters_field.dart';
import '../widgets/open_quote_submitted_dialog.dart';
import '../widgets/service_request_submitted_dialog.dart';
import '../../../../core/widgets/escrow_checkout_sheet.dart';
import '../../../../core/widgets/design_system/myworks_guarantee_badge.dart';
import '../../../../core/widgets/loading_widget.dart';
import '../../../../core/widgets/location_picker_widget.dart';
import '../../../../core/widgets/app_guided_tour.dart' show AppGuidedTour, GuidedTourStep, TourTarget, TourTooltipAlign;
import '../../../../core/services/demo_tour_service.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/services/job_service.dart';
import '../../../../core/database/models/user_model.dart';
import '../../../../core/database/models/worker_model.dart';
import '../../../../core/database/repositories/user_repository.dart';
import '../../../../core/database/repositories/worker_repository.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../../core/widgets/service_disclaimer_dialog.dart';
import '../../../../core/design_system/layout_utils.dart';
import '../../../../core/theme/app_colors.dart';
import 'package:intl/intl.dart';

class ServiceRequestPage extends ConsumerStatefulWidget {
  final String? serviceId;
  final String? workerId;

  const ServiceRequestPage({super.key, this.serviceId, this.workerId});

  @override
  ConsumerState<ServiceRequestPage> createState() => _ServiceRequestPageState();
}

class _ServiceRequestPageState extends ConsumerState<ServiceRequestPage> {
  final _formKey = GlobalKey<FormState>();
  final _descriptionController = TextEditingController();
  final _squareMetersController = TextEditingController();
  final ServiceRepository _serviceRepository = ServiceRepository();
  final ServiceConfigRepository _configRepository = ServiceConfigRepository();
  final JobService _jobService = JobService.instance;
  final WorkerRepository _workerRepository = WorkerRepository();
  final UserRepository _userRepository = UserRepository();
  bool _isLoading = false;
  String? _selectedServiceId;
  String? _selectedWorkerId;
  WorkerModel? _selectedWorker;
  UserModel? _selectedWorkerUser;
  Map<String, dynamic> _serviceMetadata = {};
  String? _selectedVariant; // Variante seleccionada (para servicios con variantes)
  List<Map<String, dynamic>> _serviceVariants = []; // Variantes disponibles
  String _selectedAddress = '';
  double? _selectedLatitude;
  double? _selectedLongitude;
  DateTime? _selectedDate;
  TimeOfDay? _selectedTime;
  List<DateTime> _freeSlots = [];
  WeeklySchedule? _workerSchedule;
  String _pricingMode = '';
  int _blockHours = 4;
  PricingModeRecommendation? _pricingRecommendation;
  bool _questionnaireComplete = false;
  String? _selectedWorkerTierId;
  WorkerServiceOptionDef? _selectedWorkerOption;
  late final Future<List<ServiceModel>> _servicesFuture;
  List<ServiceModel> _services = [];
  bool _servicesReady = false;
  final _locationKey = GlobalKey();
  final _submitKey = GlobalKey();

  List<GuidedTourStep> get _requestTourSteps => [
        GuidedTourStep(
          targetKey: _locationKey,
          title: 'Tu ubicación en el mapa',
          description:
              'Detectamos automáticamente dónde estás y lo mostramos en un mapa cuadrado. Así el profesional sabe exactamente a dónde ir.',
          align: TourTooltipAlign.below,
        ),
        GuidedTourStep(
          targetKey: _submitKey,
          title: 'Enviar tu solicitud',
          description:
              'Cuando completes la descripción y la fecha, pulsa este botón. El profesional recibirá tu pedido y te responderá con una cotización.',
          align: TourTooltipAlign.above,
        ),
      ];

  @override
  void initState() {
    super.initState();
    _servicesFuture = _serviceRepository.getAllServices();
    _servicesFuture.then((list) {
      if (mounted) {
        setState(() {
          _services = list;
          _servicesReady = true;
        });
      }
    });
    _selectedServiceId = widget.serviceId;
    _selectedWorkerId = widget.workerId;
    if (_selectedServiceId != null) {
      _loadServiceConfig(_selectedServiceId!);
    }
    if (_selectedWorkerId != null) {
      _loadSelectedWorker(_selectedWorkerId!);
    }
  }

  Future<void> _loadSelectedWorker(String workerId) async {
    WorkerModel? worker;
    try {
      worker = await _workerRepository.getWorkerByUserId(workerId);
    } catch (_) {
      // Sin ficha: el envío la vuelve a pedir antes de cotizar.
      worker = null;
    }
    final user = await _userRepository.getPublicProfile(workerId);
    List<DateTime> slots = const [];
    WeeklySchedule? schedule;
    try {
      schedule = await WorkerScheduleRepository().load(workerId);
    } catch (_) {
      schedule = null;
    }
    try {
      slots = await _workerRepository.fetchFreeSlots(workerId);
    } catch (_) {
      slots = const [];
    }
    slots = slotsInsideSchedule(slots, schedule);
    if (mounted) {
      setState(() {
        _selectedWorker = worker;
        _selectedWorkerUser = user;
        _freeSlots = slots;
        _workerSchedule = schedule;
        _selectedTime = null;
      });
    }
  }

  List<String> get _hoursForSelectedDate {
    final date = _selectedDate;
    if (date == null) return const [];
    return openSlotsOnDate(_freeSlots, date)
        .map((slot) => MockReservedSlots.format(TimeOfDay.fromDateTime(SantiagoTime.wall(slot))))
        .toList();
  }

  String? _categoryForSelectedService() {
    if (_selectedServiceId == null) return null;
    for (final s in _services) {
      if (s.id == _selectedServiceId) return s.category;
    }
    return null;
  }

  bool get _usesWorkerTierPricing => _selectedWorker != null;

  bool get _needsSquareMeters =>
      _selectedWorkerOption != null &&
      WorkerServiceOptionsCatalog.requiresSquareMeters(_selectedWorkerOption!);

  int? get _parsedSquareMeters {
    final parsed = int.tryParse(_squareMetersController.text.trim());
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  TransportSurcharge get _traslado {
    return transportSurcharge(
      workerLat: _selectedWorker?.baseLatitude,
      workerLng: _selectedWorker?.baseLongitude,
      jobLat: _selectedLatitude,
      jobLng: _selectedLongitude,
      radiusKm: _selectedWorker?.serviceRadiusKm,
      catalogBaseIsApproximate:
          _selectedWorker?.catalogBaseIsApproximate ?? false,
    );
  }

  int? _workerTierTotalClp() {
    if (_selectedWorker == null || _selectedWorkerOption == null) return null;
    final base = WorkerServiceOptionsCatalog.totalPriceForWorker(
      worker: _selectedWorker!,
      option: _selectedWorkerOption!,
      squareMeters: _parsedSquareMeters,
    );
    return base;
  }

  int? _chargeAmountClpForDisclaimer() {
    // El traslado sale de la ubicación real. El monto cobrado se muestra
    // en la hoja de pago, no en este aviso.
    return null;
  }

  Future<void> _loadServiceConfig(String serviceId) async {
    try {
      final config = await _configRepository.getConfigByServiceId(serviceId);
      
      // Extraer variantes si existen
      List<Map<String, dynamic>> variants = [];
      String? selectedVariant;
      
      if (config != null && config.configSchema.containsKey('variants')) {
        final variantsList = config.configSchema['variants'] as List<dynamic>?;
        if (variantsList != null) {
          variants = variantsList.map((v) => v as Map<String, dynamic>).toList();
          // Seleccionar la primera variante por defecto
          if (variants.isNotEmpty) {
            selectedVariant = variants.first['id'] as String?;
          }
        }
      }
      
      setState(() {
        _serviceVariants = variants;
        _selectedVariant = selectedVariant;
        // Agregar variante seleccionada a metadata
        if (selectedVariant != null) {
          _serviceMetadata['variant'] = selectedVariant;
        }
      });
    } catch (e) {
      // Ignorar errores, simplemente no mostrar campos dinámicos
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _squareMetersController.dispose();
    super.dispose();
  }

  /// Reemplaza la pila de navegación para no volver paso a paso por el flujo de solicitud.
  void _navigateAfterJobCreated(
    String jobId, {
    ServiceRequestSubmittedAction action = ServiceRequestSubmittedAction.viewJob,
  }) {
    if (action == ServiceRequestSubmittedAction.goHome) {
      context.go(AppConstants.routeUserHome);
      return;
    }
    context.go('${AppConstants.routeJobDetail}/$jobId');
  }

  /// Si paga, confirma y va al detalle. Si cancela, anula el pedido y se queda.
  Future<void> _runEscrowCheckout({
    required ({JobModel job, PriceQuote quote}) booking,
    Future<void> Function()? afterPaid,
  }) async {
    final user = ref.read(authProvider).user;
    if (user == null) return;
    final bookingService = ref.read(jobBookingServiceProvider);
    final paid = await EscrowCheckoutSheet.show(
      context,
      jobId: booking.job.id,
      quote: booking.quote,
    );
    if (!mounted) return;
    if (paid) {
      await bookingService.confirmEscrowAndAccept(
        jobId: booking.job.id,
        userId: user.id,
      );
      AnalyticsService.instance.registrarUso(
        eventName: AnalyticsEvents.confirmoPedido,
        userId: user.id,
        metadata: {
          'id_trabajo': booking.job.id,
          if (_selectedWorkerId != null) 'id_profesional': _selectedWorkerId!,
        },
      );
      if (afterPaid != null) await afterPaid();
      if (!mounted) return;
      _navigateAfterJobCreated(booking.job.id);
      return;
    }
    await bookingService.abandonUnpaidCheckout(
      jobId: booking.job.id,
      userId: user.id,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pago cancelado. El pedido no se envió al profesional.'),
      ),
    );
  }

  Future<void> _handleSubmit() async {
    if (_usesWorkerTierPricing) {
      if (_formKey.currentState?.validate() == false) return;
    } else if (!_formKey.currentState!.validate()) {
      return;
    }

    if (_selectedServiceId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor selecciona un servicio')),
      );
      return;
    }
    if (!_questionnaireComplete || _pricingMode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Responde el cuestionario para definir la forma de cobro'),
        ),
      );
      return;
    }
    if (_pricingMode != PricingConstants.modeLegacy && _selectedWorkerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Elige un profesional desde su perfil para enviarle la solicitud',
          ),
        ),
      );
      return;
    }
    if (_selectedAddress.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor selecciona una ubicación en el mapa')),
      );
      return;
    }
    if (ContentFilter.hasSensitiveData(_descriptionController.text)) {
      await ContentFilter.showBlockedDialog(context);
      return;
    }
    if (_selectedWorkerId != null &&
        _selectedDate != null &&
        _selectedTime != null) {
      final published = matchingFreeSlot(
            freeSlots: _freeSlots,
            date: _selectedDate!,
            hour: _selectedTime!.hour,
            minute: _selectedTime!.minute,
          ) !=
          null;
      final block = bookingSlotBlock(
        schedule: _workerSchedule,
        date: _selectedDate!,
        hour: _selectedTime!.hour,
        minute: _selectedTime!.minute,
        isPublished: published,
      );
      if (block != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(block)),
        );
        return;
      }
    }

    setState(() => _isLoading = true);

    try {
      final authState = ref.read(authProvider);
      final user = authState.user;

      if (user == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Debes iniciar sesión')),
        );
        return;
      }

      // Obtener información del servicio para el diálogo
      final service = await _serviceRepository.getServiceById(_selectedServiceId!);
      if (service == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Servicio no encontrado')),
        );
        return;
      }

      if (!mounted) return;

      final accepted = await ServiceDisclaimerDialog.show(
        context,
        serviceId: _selectedServiceId!,
        serviceName: service.name,
        chargeAmountClp: _chargeAmountClpForDisclaimer(),
        category: service.category,
      );

      if (!accepted) {
        if (!mounted) return;
        setState(() => _isLoading = false);
        return;
      }

      if (_selectedWorkerId != null) {
        final accepting =
            await _workerRepository.isWorkerAcceptingJobs(_selectedWorkerId!);
        if (!accepting) {
          if (!mounted) return;
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Este profesional no está disponible. Elige otro o intenta más tarde.',
              ),
              backgroundColor: AppColors.warning,
            ),
          );
          return;
        }
      }

      DateTime? scheduledDate;
      if (_selectedDate != null && _selectedTime != null) {
        scheduledDate = matchingFreeSlot(
          freeSlots: _freeSlots,
          date: _selectedDate!,
          hour: _selectedTime!.hour,
          minute: _selectedTime!.minute,
        );
      }

      final comuna = inferComunaKey(_selectedAddress);
      final combinedMetadata = <String, dynamic>{
        ..._serviceMetadata,
        ...ServiceLegalDeclaration.acceptedMetadata(service.category),
      };
      final Map<String, dynamic>? metadata =
          combinedMetadata.isNotEmpty ? combinedMetadata : null;
      final description = _descriptionController.text.trim();

      if (_usesWorkerTierPricing &&
          _selectedWorkerTierId != null &&
          _selectedWorkerOption != null) {
        if (_needsSquareMeters && _parsedSquareMeters == null) {
          if (!mounted) return;
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Indica los metros cuadrados del proyecto grande'),
            ),
          );
          return;
        }
        final unitRate = WorkerServiceOptionsCatalog.unitPriceForWorker(
          worker: _selectedWorker!,
          option: _selectedWorkerOption!,
        );
        final total = WorkerServiceOptionsCatalog.totalPriceForWorker(
          worker: _selectedWorker!,
          option: _selectedWorkerOption!,
          squareMeters: _parsedSquareMeters,
        );
        final bookingService = ref.read(jobBookingServiceProvider);
        final booking = await bookingService.createWorkerTierInvitation(
          userId: user.id,
          workerId: _selectedWorkerId!,
          serviceId: _selectedServiceId!,
          address: _selectedAddress,
          tierOptionId: _selectedWorkerOption!.id,
          tierLabel: _selectedWorkerOption!.title,
          amountClp: total,
          description: description,
          scheduledDate: scheduledDate,
          comunaKey: comuna,
          latitude: _selectedLatitude,
          longitude: _selectedLongitude,
          serviceMetadata: metadata,
          priceUnit: _selectedWorkerOption!.unit.name,
          squareMeters: _parsedSquareMeters,
          unitRateClp: unitRate,
          transportExtraClp: _traslado.extraClp,
        );
        if (!mounted) return;
        await _runEscrowCheckout(
          booking: booking,
          afterPaid: () async {
            try {
              await OpenQuoteNotificationService.instance.notifyInvitedWorker(
                jobId: booking.job.id,
                workerId: _selectedWorkerId!,
                jobLabel: _selectedWorkerOption!.title,
                isTierInvitation: true,
              );
            } catch (_) {
              // El pago ya quedó; la notificación no debe bloquear al usuario.
            }
          },
        );
        return;
      }

      if (_pricingMode == PricingConstants.modeFixedPrice) {
        final sku = _pricingRecommendation?.skuCode ??
            variantToSkuCode(_selectedVariant) ??
            'FAUCET_REPLACE';
        final bookingService = ref.read(jobBookingServiceProvider);
        final booking = await bookingService.createFixedSkuBooking(
          userId: user.id,
          workerId: _selectedWorkerId!,
          serviceId: _selectedServiceId!,
          address: _selectedAddress,
          skuCode: sku,
          visitFeeClp: _selectedWorker == null
              ? null
              : roundClp(_selectedWorker!.visitFee),
          transportExtraClp: _traslado.extraClp,
          description: description,
          scheduledDate: scheduledDate,
          comunaKey: comuna,
          latitude: _selectedLatitude,
          longitude: _selectedLongitude,
          serviceMetadata: metadata,
        );
        if (!mounted) return;
        await _runEscrowCheckout(booking: booking);
        return;
      }

      if (_pricingMode == PricingConstants.modeHourlyBlock) {
        // La ficha pudo no cargar al abrir: se reintenta antes de cotizar.
        final worker = _selectedWorker ??
            await _workerRepository.getWorkerByUserId(_selectedWorkerId!);
        if (worker == null) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No pudimos cargar la tarifa del profesional. Intenta nuevamente.',
              ),
            ),
          );
          return;
        }
        final rate = PricingService.instance
            .estimateHourlyRateFromVisitFee(roundClp(worker.visitFee));
        final bookingService = ref.read(jobBookingServiceProvider);
        final booking = await bookingService.createHourlyBlockBooking(
          userId: user.id,
          workerId: _selectedWorkerId!,
          serviceId: _selectedServiceId!,
          address: _selectedAddress,
          hourlyRateClp: rate,
          blockHours: _blockHours,
          description: description,
          scheduledDate: scheduledDate,
          comunaKey: comuna,
          latitude: _selectedLatitude,
          longitude: _selectedLongitude,
          serviceMetadata: metadata,
        );
        if (!mounted) return;
        await _runEscrowCheckout(booking: booking);
        return;
      }

      if (_pricingMode == PricingConstants.modeOpenQuote) {
        final workerId = _selectedWorkerId!;
        final workerName = _selectedWorkerUser?.name ?? 'el profesional';

        final bookingService = ref.read(jobBookingServiceProvider);
        final job = await bookingService.createOpenQuoteJob(
          userId: user.id,
          invitedWorkerId: workerId,
          serviceId: _selectedServiceId!,
          address: _selectedAddress,
          description: description,
          scheduledDate: scheduledDate,
          comunaKey: comuna,
          latitude: _selectedLatitude,
          longitude: _selectedLongitude,
          serviceMetadata: metadata,
        );

        await OpenQuoteNotificationService.instance.notifyInvitedWorker(
          jobId: job.id,
          workerId: workerId,
        );

        if (!mounted) return;
        await OpenQuoteSubmittedDialog.show(
          context,
          workerName: workerName,
        );
        if (!mounted) return;
        context.push('${AppConstants.routeJobDetail}/${job.id}');
        return;
      }

      // Legacy: sin escrow
      final job = await _jobService.createJob(
        userId: user.id,
        serviceId: _selectedServiceId!,
        description: description,
        address: _selectedAddress,
        latitude: _selectedLatitude,
        longitude: _selectedLongitude,
        scheduledDate: scheduledDate,
        serviceMetadata: metadata,
      );

      if (job == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Error al crear la solicitud')),
        );
        return;
      }

      AnalyticsService.instance.registrarUso(
        eventName: AnalyticsEvents.confirmoPedido,
        userId: user.id,
        metadata: {
          'id_trabajo': job.id,
          if (_selectedWorkerId != null) 'id_profesional': _selectedWorkerId!,
        },
      );

      final jobRepository = ref.read(jobRepositoryProvider);
      final near = _selectedLatitude != null && _selectedLongitude != null
          ? await UserLocationService.instance.fromCoordinates(
              _selectedLatitude!,
              _selectedLongitude!,
            )
          : null;
      final workers = await _workerRepository.getWorkersByServiceCategory(
        service.category,
        near: near,
      );
      // Un solo INSERT para todos (antes: un request y un banner local por
      // profesional, en serie) y la asignación en paralelo.
      await Future.wait([
        NotificationService.instance.notifyUsers(
          userIds: workers.map((w) => w.userId),
          title: 'Nueva solicitud',
          body: 'Hay una nueva solicitud de servicio disponible',
          type: 'new_job',
          relatedId: job.id,
        ),
        if (_selectedWorkerId != null)
          jobRepository.assignWorker(job.id, _selectedWorkerId!),
      ]);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Solicitud creada exitosamente')),
      );

      if (_selectedWorkerId != null) {
        _navigateAfterJobCreated(job.id);
      } else {
        context.push(
          AppConstants.routeWorkerList,
          extra: {
            'serviceId': _selectedServiceId,
            'jobId': job.id,
          },
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ErrorHandler.userMessage(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = Scaffold(
      appBar: const AppGradientAppBar(
        title: Text('Solicitar Servicio'),
      ),
      body: !_servicesReady
          ? const LoadingWidget(message: 'Cargando servicios...')
          : SingleChildScrollView(
            padding: LayoutUtils.scrollPadding(context),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Completa los datos de tu solicitud',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (_selectedWorker != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.primaryLight.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Trabajador seleccionado',
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: AppColors.primaryLight,
                                ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _selectedWorkerUser?.name ?? _selectedWorker!.profession,
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          Text(
                            _selectedWorker!.profession,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          Text(
                            'El profesional revisará tu solicitud y te enviará una cotización. Pagas el total aprobado; la comisión del servicio (5%, mínimo \$1.000) se descuenta del profesional.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  DropdownButtonFormField<String>(
                    // Un servicio inactivo no está en la lista: sin esto el
                    // desplegable falla con "exactly one item with value".
                    initialValue: _services.any((s) => s.id == _selectedServiceId)
                        ? _selectedServiceId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Tipo de servicio',
                      prefixIcon: Icon(Icons.category),
                    ),
                    items: _services.map((service) {
                      return DropdownMenuItem(
                        value: service.id,
                        child: Text(service.name),
                      );
                    }).toList(),
                    onChanged: (value) {
                      setState(() {
                        _selectedServiceId = value;
                        _serviceMetadata = {};
                        _serviceVariants = [];
                        _selectedVariant = null;
                      });
                      if (value != null) {
                        _loadServiceConfig(value);
                      }
                    },
                    validator: (value) {
                      if (value == null) {
                        return 'Selecciona un servicio';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Ubicación',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tu ubicación se detectará automáticamente',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.grayMedium,
                        ),
                  ),
                  const SizedBox(height: 8),
                  TourTarget(
                    tourKey: _locationKey,
                    width: double.infinity,
                    child: LocationPickerWidget(
                      onLocationCleared: () {
                        if (_selectedAddress.isEmpty &&
                            _selectedLatitude == null &&
                            _selectedLongitude == null) {
                          return;
                        }
                        setState(() {
                          _selectedAddress = '';
                          _selectedLatitude = null;
                          _selectedLongitude = null;
                        });
                      },
                      onLocationSelected: (address, latitude, longitude) {
                        if (_selectedAddress == address &&
                            _selectedLatitude == latitude &&
                            _selectedLongitude == longitude) {
                          return;
                        }
                        setState(() {
                          _selectedAddress = address;
                          _selectedLatitude = latitude;
                          _selectedLongitude = longitude;
                        });
                      },
                    ),
                  ),
                  if (_selectedWorker != null) ...[
                    const SizedBox(height: 12),
                    TrasladoRadarBanner(quote: _traslado),
                  ],
                  const SizedBox(height: 20),
                  if (_usesWorkerTierPricing) ...[
                    WorkerServiceOptionPicker(
                      worker: _selectedWorker!,
                      category: _selectedWorker!.serviceCategory,
                      initialOptionId: _selectedWorkerTierId,
                      onSelected: _applyWorkerServiceOption,
                    ),
                    if (_needsSquareMeters && _questionnaireComplete) ...[
                      const SizedBox(height: 12),
                      WorkerSquareMetersField(
                        controller: _squareMetersController,
                        unitRateClp: WorkerServiceOptionsCatalog.unitPriceForWorker(
                          worker: _selectedWorker!,
                          option: _selectedWorkerOption!,
                        ),
                        serviceCategory: _selectedWorker!.serviceCategory,
                        squareMeters: _parsedSquareMeters,
                        totalClp: _workerTierTotalClp(),
                        onChanged: () => setState(() {}),
                      ),
                    ],
                  ] else
                    PricingModeQuestionnaire(
                      workerPreselected: _selectedWorkerId != null,
                      category: _categoryForSelectedService(),
                      initialRecommendation: _pricingRecommendation,
                      onRecommendation: _applyPricingRecommendation,
                    ),
                  if (_questionnaireComplete) ...[
                    if (!_usesWorkerTierPricing &&
                        _serviceVariants.isNotEmpty &&
                        _pricingRecommendation?.variantKey == null) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Tipo de servicio',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      RadioGroup<String>(
                        groupValue: _selectedVariant,
                        onChanged: (value) {
                          if (value == null) return;
                          final variant = _serviceVariants
                              .firstWhere((v) => v['id'] == value);
                          setState(() {
                            _selectedVariant = value;
                            _serviceMetadata['variant'] = value;
                            _serviceMetadata['variantName'] = variant['name'];
                            _serviceMetadata['variantDescription'] =
                                variant['description'];
                          });
                        },
                        child: Column(
                          children: _serviceVariants.map((variant) {
                            final variantId = variant['id'] as String;
                            final variantName = variant['name'] as String;
                            final variantDesc = variant['description'] as String?;
                            final isSelected = _selectedVariant == variantId;

                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              color: isSelected
                                  ? AppColors.primaryLight.withValues(alpha: 0.1)
                                  : null,
                              child: RadioListTile<String>(
                                title: Text(
                                  variantName,
                                  style: TextStyle(
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                                subtitle:
                                    variantDesc != null ? Text(variantDesc) : null,
                                value: variantId,
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _descriptionController,
                      decoration: const InputDecoration(
                        labelText: 'Descripción del trabajo',
                        prefixIcon: Icon(Icons.description),
                        hintText:
                            'Describe el problema o trabajo a realizar (mín. 10 caracteres)',
                      ),
                      maxLines: 5,
                      validator: Validators.validateDescription,
                    ),
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.calendar_today),
                      title: Text(
                        _selectedDate == null
                            ? 'Seleccionar fecha'
                            : DateFormat('dd/MM/yyyy').format(_selectedDate!),
                      ),
                      onTap: () async {
                        final date = await pickBookingDate(
                          context,
                          selected: _selectedDate,
                          horizonDays: 365,
                        );
                        if (date != null) {
                          setState(() {
                            _selectedDate = date;
                            _selectedTime = null;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TimeSlotSelector(
                      selected: _selectedTime,
                      availableLabels: _hoursForSelectedDate,
                      emptyHint: _selectedWorkerId == null
                          ? 'Elige un profesional para ver sus horarios de atención.'
                          : _freeSlots.isEmpty
                              ? 'Este profesional aún no publica horarios de atención.'
                              : 'Este profesional no tiene horas libres este día.',
                      onChanged: (time) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        setState(() => _selectedTime = time);
                        AnalyticsService.instance.registrarUso(
                          eventName: AnalyticsEvents.eligioHoraReserva,
                          userId: ref.read(authProvider).user?.id,
                          metadata: {
                            if (_selectedWorkerId != null)
                              'id_profesional': _selectedWorkerId!,
                            'hora':
                                '${time.hour}:${time.minute.toString().padLeft(2, '0')}',
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    const MyWorksGuaranteeBadge(),
                    const SizedBox(height: 20),
                    TourTarget(
                      tourKey: _submitKey,
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _handleSubmit,
                        child: _isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(
                                _usesWorkerTierPricing
                                    ? 'Solicitar el servicio'
                                    : _pricingMode ==
                                            PricingConstants.modeOpenQuote
                                        ? 'Enviar solicitud al profesional'
                                        : _pricingMode ==
                                                PricingConstants.modeLegacy
                                            ? 'Continuar'
                                            : 'Continuar al pago',
                              ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
    );

    if (!_servicesReady) return page;

    return AppGuidedTour(
      steps: _requestTourSteps,
      shouldShow: DemoTourService.shouldShowRequestTour,
      onComplete: DemoTourService.completeRequestTour,
      child: page,
    );
  }

  void _applyWorkerServiceOption(WorkerServiceOptionDef option) {
    final unitRate = WorkerServiceOptionsCatalog.unitPriceForWorker(
      worker: _selectedWorker!,
      option: option,
    );
    if (!WorkerServiceOptionsCatalog.requiresSquareMeters(option)) {
      _squareMetersController.clear();
    }
    setState(() {
      _selectedWorkerTierId = option.id;
      _selectedWorkerOption = option;
      _pricingMode = PricingConstants.modeFixedPrice;
      _questionnaireComplete = true;
      _serviceMetadata['worker_tier_id'] = option.id;
      _serviceMetadata['worker_tier_label'] = option.title;
      _serviceMetadata['worker_tier_unit_rate_clp'] = unitRate;
      _serviceMetadata['worker_tier_unit'] = option.unit.name;
      _serviceMetadata.remove('worker_tier_square_meters');
      _serviceMetadata.remove('worker_tier_price_clp');
    });
  }

  void _applyPricingRecommendation(PricingModeRecommendation rec) {
    setState(() {
      _pricingRecommendation = rec;
      _pricingMode = rec.mode;
      _questionnaireComplete = true;
      if (rec.blockHours != null) {
        _blockHours = rec.blockHours!;
      }
      if (rec.variantKey != null) {
        _selectedVariant = rec.variantKey;
        _serviceMetadata['variant'] = rec.variantKey;
      }
      _serviceMetadata['pricing_questionnaire'] = rec.questionnaireAnswers;
    });
  }

}

