import '../../../../core/database/repositories/notification_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/database/models/job_model.dart';
import '../../../../core/database/models/service_model.dart';
import '../../../../core/database/repositories/job_repository.dart';
import '../../../../core/database/repositories/message_repository.dart';
import '../../../../core/database/repositories/service_repository.dart';
import '../../../../core/design_system/app_breakpoints.dart';
import '../../../../core/design_system/app_radius.dart';
import '../../../../core/design_system/app_spacing.dart';
import '../../../../core/widgets/design_system/service_card.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_decorations.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/widgets/app_guided_tour.dart';
import '../../../../core/widgets/demo_tour_overlay.dart';
import '../../../../core/services/app_feedback.dart';
import '../../../../core/widgets/design_system/empty_state_widget.dart';
import '../../../../core/widgets/design_system/loading_skeleton.dart';
import '../../../../core/widgets/design_system/myworks_guarantee_badge.dart';
import '../../../../core/widgets/design_system/app_brand_logo.dart';
import '../../../../core/widgets/design_system/auth_soft_background.dart';
import '../../../../core/widgets/design_system/error_state_widget.dart';
import '../../../../core/widgets/profile_avatar_picker.dart';
import '../widgets/in_progress_job_card.dart';
import '../widgets/testing_feedback_sheet.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../payments/presentation/pages/card_enrollment_page.dart';
import '../../../../core/providers/service_providers.dart';
import '../../../../core/utils/search_text.dart';

class UserHomePage extends ConsumerStatefulWidget {
  const UserHomePage({super.key});

  @override
  ConsumerState<UserHomePage> createState() => _UserHomePageState();
}

class _UserHomePageState extends ConsumerState<UserHomePage>
    with WidgetsBindingObserver {
  final ServiceRepository _serviceRepository = ServiceRepository();
  final JobRepository _jobRepository = JobRepository();
  final MessageRepository _messageRepository = MessageRepository();
  final _searchController = TextEditingController();
  final _profileKey = GlobalKey();
  final _settingsKey = GlobalKey();
  final _searchKey = GlobalKey();
  final _servicesKey = GlobalKey();
  final _firstServiceKey = GlobalKey();
  List<ServiceModel> _allServices = [];
  String _query = '';
  String _selectedComuna = 'Tu comuna';
  String _selectedTradeId = 'all';
  late Future<List<ServiceModel>> _servicesFuture;
  bool _hasUnreadNotices = false;
  int _unreadMessages = 0;
  List<({JobModel job, String? serviceName, bool disputeOpen})> _inProgressJobs =
      const [];
  String? _inProgressRequestedFor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _servicesFuture = _serviceRepository.getMainServices();
    _refreshUnreadNotices();
    final userId = ref.read(authProvider).user?.id;
    if (userId != null) {
      _inProgressRequestedFor = userId;
      _loadInProgressJobs();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _askForCardOnce();
      _refreshUnreadMessages();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadInProgressJobs();
  }

  void _ensureInProgressLoaded(String? userId) {
    if (userId == null) {
      if (_inProgressRequestedFor == null) return;
      _inProgressRequestedFor = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _inProgressJobs.isNotEmpty) {
          setState(() => _inProgressJobs = const []);
        }
      });
      return;
    }
    if (_inProgressRequestedFor == userId) return;
    _inProgressRequestedFor = userId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadInProgressJobs();
    });
  }

  Future<void> _loadInProgressJobs() async {
    final user = ref.read(authProvider).user;
    if (user == null) return;
    try {
      final jobs = await _jobRepository.getInProgressJobsByUserId(user.id);
      if (!mounted) return;
      setState(() => _inProgressJobs = jobs);
    } catch (_) {
      // El inicio sigue usable si el resumen del trabajo no carga.
    }
  }

  Future<void> _openInProgressJob(String jobId) async {
    await context.push('${AppConstants.routeJobDetail}/$jobId');
    if (mounted) await _loadInProgressJobs();
  }

  List<Widget> _inProgressCards() {
    if (_inProgressJobs.isEmpty) return const [];
    return [
      for (var i = 0; i < _inProgressJobs.length; i++) ...[
        if (i > 0) const SizedBox(height: 12),
        InProgressJobCard(
          serviceName: _inProgressJobs[i].serviceName,
          description: _inProgressJobs[i].job.description,
          address: _inProgressJobs[i].job.address,
          status: _inProgressJobs[i].job.status,
          pausedByDispute: _inProgressJobs[i].disputeOpen,
          onOpen: () => _openInProgressJob(_inProgressJobs[i].job.id),
        ),
      ],
      const SizedBox(height: 16),
    ];
  }

  Future<void> _refreshUnreadMessages() async {
    final user = ref.read(authProvider).user;
    if (user == null) return;
    try {
      final count = await _messageRepository.getUnreadCount(user.id);
      if (mounted) setState(() => _unreadMessages = count);
    } catch (_) {
      // La bandeja sigue accesible si el conteo falla.
    }
  }

  Future<void> _refreshUnreadNotices() async {
    final user = ref.read(authProvider).user;
    if (user == null) return;
    try {
      final unread = await NotificationRepository().hasUnread(user.id);
      if (mounted) setState(() => _hasUnreadNotices = unread);
    } catch (_) {
      // Sin el punto no se pierde nada: los avisos siguen en su pantalla.
    }
  }

  Future<void> _openNotices() async {
    await context.push(AppConstants.routeNotifications);
    await _refreshUnreadNotices();
  }

  Future<void> _askForCardOnce() async {
    if (kIsWeb) return;
    final user = ref.read(authProvider).user;
    if (!mounted || user == null || user.role != AppConstants.roleUser) return;
    try {
      final enrolled = await ref
          .read(paymentServiceProvider)
          .hasSavedCard(recoverAbandoned: true);
      if (!mounted || enrolled) return;
      await CardEnrollmentPage.open(context);
    } catch (_) {
      // Sin la función desplegada el inicio sigue usable.
    }
  }

  List<GuidedTourStep> get _homeTourSteps => [
        const GuidedTourStep(
          title: 'Bienvenido a MyWorks',
          description:
              'Te mostraremos cómo pedir un servicio paso a paso. Puedes omitir la guía en cualquier momento.',
          align: TourTooltipAlign.center,
        ),
        GuidedTourStep(
          targetKey:
              _filteredServices.isNotEmpty ? _firstServiceKey : _servicesKey,
          title: 'Servicios disponibles',
          description:
              'Aquí tienes los trabajos que puedes solicitar: limpieza, electricidad, plomería y más. Toca una tarjeta para ver profesionales.',
          align: TourTooltipAlign.below,
        ),
        GuidedTourStep(
          targetKey: _searchKey,
          title: 'Búsqueda rápida',
          description:
              'Si ya sabes qué necesitas, escribe aquí (por ejemplo "llave" o "luz") para filtrar los servicios.',
          align: TourTooltipAlign.below,
        ),
        GuidedTourStep(
          targetKey: _profileKey,
          title: 'Tu perfil',
          description:
              'Desde tu avatar revisas tus datos, foto y el historial de solicitudes que has hecho.',
          align: TourTooltipAlign.below,
        ),
        GuidedTourStep(
          targetKey: _settingsKey,
          title: 'Configuración',
          description:
              'Acá tienes las configuraciones: notificaciones, cuenta y preferencias de la app.',
          align: TourTooltipAlign.below,
        ),
      ];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  List<ServiceModel> get _filteredServices {
    if (_query.trim().isEmpty) return _allServices;
    final categories = serviceCategoriesForQuery(_query);
    return _allServices.where((s) {
      return categories.contains(s.category) ||
          matchesSearchText(ServiceCard.displayName(s), _query) ||
          matchesSearchText(s.name, _query) ||
          matchesSearchText(s.description ?? '', _query);
    }).toList();
  }

  Future<void> _pickComuna() async {
    const comunas = [
      'Tu comuna',
      'Todo Chile',
      'Providencia',
      'Santiago',
      'Viña del Mar',
      'Concepción',
      'La Serena',
      'Antofagasta',
      'Temuco',
      'Valdivia',
      'Punta Arenas',
    ];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                'Elige tu comuna',
                style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.navy),
              ),
            ),
            for (final c in comunas)
              ListTile(
                title: Text(c),
                trailing: c == _selectedComuna
                    ? const Icon(Icons.check, color: AppColors.navy)
                    : null,
                onTap: () => Navigator.pop(ctx, c),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() => _selectedComuna = chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final user = authState.user;
    final userName = user?.name.split(' ').first ?? 'Usuario';
    _ensureInProgressLoaded(user?.id);
    final brightness = Theme.of(context).brightness;
    final titleColor = AppColors.onCanvas(brightness);
    final mutedColor = AppColors.onCanvasMuted(brightness);
    final isAdmin = user?.role == AppConstants.roleAdmin;

    return DemoTourOverlay(
      steps: _homeTourSteps,
      child: Scaffold(
          backgroundColor: AppDecorations.canvasOf(context),
          bottomNavigationBar: _UserBottomNav(
            onProjects: () async {
              await context.push(AppConstants.routeJobHistory);
              if (mounted) await _loadInProgressJobs();
            },
            onNotices: _openNotices,
            hasUnreadNotices: _hasUnreadNotices,
            onMessages: () async {
              await context.push(AppConstants.routeMessages);
              if (mounted) await _refreshUnreadMessages();
            },
            showMessageDot: _unreadMessages > 0,
            onProfile: () => context.push(AppConstants.routeUserProfile),
          ),
          body: AuthSoftBackground(
            showDecorations: true,
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TopBar(
                    userName: user?.name ?? 'Usuario',
                    photoPath: user?.profilePhotoPath,
                    profileKey: _profileKey,
                    settingsKey: _settingsKey,
                    onProfile: () =>
                        context.push(AppConstants.routeUserProfile),
                    onSettings: () => context.push(AppConstants.routeSettings),
                  ),
                  Expanded(
                    child: FutureBuilder<List<ServiceModel>>(
                      future: _servicesFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                                ConnectionState.waiting &&
                            _allServices.isEmpty) {
                          return ListView(
                            padding: EdgeInsets.fromLTRB(
                              AppBreakpoints.screenPadding(context) + 4,
                              24,
                              AppBreakpoints.screenPadding(context) + 4,
                              24,
                            ),
                            children: [
                              ..._inProgressCards(),
                              const ListItemSkeleton(),
                              const ListItemSkeleton(),
                              const ListItemSkeleton(),
                              const ListItemSkeleton(),
                            ],
                          );
                        }

                        if (snapshot.hasError) {
                          return Column(
                            children: [
                              if (_inProgressJobs.isNotEmpty)
                                Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    AppBreakpoints.screenPadding(context) + 4,
                                    12,
                                    AppBreakpoints.screenPadding(context) + 4,
                                    0,
                                  ),
                                  child: Column(
                                    children: _inProgressCards(),
                                  ),
                                ),
                              Expanded(
                                child: ErrorStateWidget(
                                  title: 'No se pudieron cargar los servicios',
                                  message: '${snapshot.error}',
                                  actionLabel: 'Reintentar',
                                  onRetry: () => setState(() {
                                    _servicesFuture =
                                        _serviceRepository.getMainServices();
                                  }),
                                ),
                              ),
                            ],
                          );
                        }

                        if (snapshot.hasData) {
                          _allServices = snapshot.data!;
                        }

                        final services = _filteredServices;
                        final crossCount = AppBreakpoints.gridColumns(
                          context,
                          phone: 2,
                          tablet: 3,
                          desktopCols: 4,
                        );

                        return SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                            AppBreakpoints.screenPadding(context) + 4,
                            6,
                            AppBreakpoints.screenPadding(context) + 4,
                            20,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                                decoration: BoxDecoration(
                                  gradient: AppColors.headerGradient,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Hola, $userName',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xEBFFFFFF),
                                          ),
                                        ),
                                        InkWell(
                                          borderRadius: BorderRadius.circular(8),
                                          onTap: _pickComuna,
                                          child: Container(
                                            constraints: const BoxConstraints(minHeight: 40),
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: AppColors.comunaBg,
                                              border: Border.all(color: AppColors.comunaBorder),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(Icons.location_on_outlined, size: 15, color: AppColors.white),
                                                const SizedBox(width: 5),
                                                Text(
                                                  _selectedComuna,
                                                  style: const TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: AppColors.white,
                                                  ),
                                                ),
                                                const SizedBox(width: 3),
                                                const Icon(Icons.keyboard_arrow_down, size: 16, color: AppColors.white),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Hola, ¿qué necesitas hoy?',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w700,
                                        height: 1.2,
                                        letterSpacing: -0.55,
                                        color: AppColors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              ..._inProgressCards(),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      TestingFeedbackSheet.show(context),
                                  icon: const Icon(Icons.rate_review_outlined),
                                  label: const Text('Encuesta de la prueba'),
                                ),
                              ),
                              const SizedBox(height: 16),
                              TourTarget(
                                tourKey: _searchKey,
                                width: double.infinity,
                                child: _SearchBar(
                                  controller: _searchController,
                                  onChanged: (value) =>
                                      setState(() => _query = value),
                                ),
                              ),
                              const SizedBox(height: 12),
                              _CanonicalTradesBar(
                                selectedId: _selectedTradeId,
                                onSelected: (id, query) {
                                  setState(() {
                                    _selectedTradeId = id;
                                    _query = query;
                                    _searchController.text = query;
                                  });
                                },
                              ),
                              const SizedBox(height: 14),
                              const HowItWorksCard(),
                              if (isAdmin) ...[
                                const SizedBox(height: 12),
                                _AdminConsoleTile(
                                  onTap: () => context.push(
                                    AppConstants.routeAdminDashboard,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 22),
                              TourTarget(
                                tourKey: _servicesKey,
                                width: double.infinity,
                                child: Row(
                                  children: [
                                    Container(
                                      width: 4,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(4),
                                        gradient: const LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            AppColors.brandOrangeVibrant,
                                            AppColors.brandOrange,
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      'Servicios disponibles',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.2,
                                        color: titleColor,
                                      ),
                                    ),
                                    const Spacer(),
                                    TextButton(
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _query = '');
                                        final target = _servicesKey.currentContext;
                                        if (target != null) {
                                          Scrollable.ensureVisible(
                                            target,
                                            duration: const Duration(milliseconds: 280),
                                            alignment: 0.05,
                                          );
                                        }
                                      },
                                      style: TextButton.styleFrom(
                                        foregroundColor: AppColors.brandOrange,
                                        padding: EdgeInsets.zero,
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: const Text(
                                        'Ver todos ›',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              if (services.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 32,
                                    bottom: 24,
                                  ),
                                  child: EmptyStateWidget(
                                    icon: Icons.search_off_rounded,
                                    title: _query.isEmpty
                                        ? 'Aún no hay servicios'
                                        : 'Sin resultados',
                                    message: _query.isEmpty
                                        ? 'Vuelve a intentar en un momento.'
                                        : 'Prueba con otra palabra o elige una categoría.',
                                  ),
                                )
                              else
                                GridView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: crossCount,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    childAspectRatio:
                                        AppBreakpoints.isTablet(context)
                                            ? 0.92
                                            : 0.84,
                                  ),
                                  itemCount: services.length,
                                  itemBuilder: (context, index) {
                                    final service = services[index];
                                    final card = ServiceCard.fromService(
                                      service: service,
                                      compact: true,
                                      onTap: () {
                                        AppFeedback.light();
                                        context.push(
                                          AppConstants.routeWorkerList,
                                          extra: {'serviceId': service.id},
                                        );
                                      },
                                    );
                                    if (index == 0) {
                                      return TourTarget(
                                        tourKey: _firstServiceKey,
                                        child: card,
                                      );
                                    }
                                    return card;
                                  },
                                ),
                              const SizedBox(height: 16),
                              const MyWorksGuaranteeBadge(),
                              const SizedBox(height: 24),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.userName,
    required this.photoPath,
    required this.profileKey,
    required this.settingsKey,
    required this.onProfile,
    required this.onSettings,
  });

  final String userName;
  final String? photoPath;
  final GlobalKey profileKey;
  final GlobalKey settingsKey;
  final VoidCallback onProfile;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        4,
      ),
      child: Row(
        children: [
          const Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: AppBrandLogo(
                horizontal: true,
                size: 34,
                textSize: 15,
              ),
            ),
          ),
          SizedBox(
            width: 48,
            height: 48,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                TourTarget(
                  tourKey: profileKey,
                  child: GestureDetector(
                    onTap: onProfile,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.hairlineOf(context),
                          width: 2,
                        ),
                        boxShadow: isDark
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ]
                            : null,
                      ),
                      child: ProfileAvatarView(
                        displayName: userName,
                        photoPath: photoPath,
                        radius: 20,
                        onDarkBackground: isDark,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: TourTarget(
                    tourKey: settingsKey,
                    child: GestureDetector(
                      onTap: onSettings,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [
                              AppColors.brandOrangeVibrant,
                              AppColors.brandOrange,
                            ],
                          ),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppDecorations.canvasOf(context),
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  AppColors.brandOrange.withValues(alpha: 0.35),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.settings_rounded,
                          size: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = AppColors.headlineOnScreen(context);
    final muted = AppColors.onCanvasMuted(Theme.of(context).brightness);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.fieldFillOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.hairlineOf(context, accent: AppColors.brandOrange),
        ),
        boxShadow: isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ]
            : AppDecorations.appleCardShadow(isDark: false),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
        cursorColor: AppColors.brandOrange,
        decoration: InputDecoration(
          hintText: 'Buscar servicios...',
          hintStyle: TextStyle(
            fontSize: 13,
            color: muted.withValues(alpha: 0.75),
          ),
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            color: AppColors.brandOrange.withValues(alpha: 0.95),
          ),
        ),
      ),
    );
  }
}

class _AdminConsoleTile extends StatelessWidget {
  const _AdminConsoleTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final titleColor = AppColors.onCanvas(brightness);
    final muted = AppColors.onCanvasMuted(brightness);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: AppDecorations.surfaceCardOf(
            context,
            accent: AppColors.brandOrange,
            radius: AppRadius.lg,
            overrideColor: AppColors.surfaceElevatedOf(context),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(
                    colors: [
                      AppColors.brandOrange.withValues(alpha: 0.18),
                      AppColors.brandOrange.withValues(alpha: 0.08),
                    ],
                  ),
                ),
                child: const Icon(
                  Icons.desktop_windows_rounded,
                  color: AppColors.brandOrange,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Consola de administración',
                      style: TextStyle(
                        color: titleColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        letterSpacing: -0.1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Gestión de trabajos, usuarios y soporte',
                      style: TextStyle(
                        color: muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios_rounded,
                color: muted,
                size: 14,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserBottomNav extends StatelessWidget {
  const _UserBottomNav({
    required this.onProjects,
    required this.onNotices,
    required this.hasUnreadNotices,
    required this.onMessages,
    required this.onProfile,
    this.showMessageDot = false,
  });

  final VoidCallback onProjects;
  final VoidCallback onNotices;
  final bool hasUnreadNotices;
  final Future<void> Function() onMessages;
  final VoidCallback onProfile;
  final bool showMessageDot;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = AppColors.onCanvasMuted(Theme.of(context).brightness);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceOf(context),
        border: Border(
          top: BorderSide(
            color: AppColors.hairlineOf(context),
          ),
        ),
        boxShadow: isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, -4),
                ),
              ]
            : null,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: [
              _NavItem(
                icon: Icons.home_rounded,
                label: 'Inicio',
                active: true,
                muted: muted,
              ),
              _NavItem(
                icon: Icons.folder_outlined,
                label: 'Mis Proyectos',
                active: false,
                muted: muted,
                onTap: onProjects,
              ),
              _NavItem(
                icon: Icons.notifications_none_rounded,
                label: 'Avisos',
                active: false,
                muted: muted,
                onTap: onNotices,
                showDot: hasUnreadNotices,
              ),
              _NavItem(
                icon: Icons.chat_bubble_outline_rounded,
                label: 'Mensajes',
                active: false,
                muted: muted,
                onTap: () => onMessages(),
                showDot: showMessageDot,
              ),
              _NavItem(
                icon: Icons.person_outline_rounded,
                label: 'Perfil',
                active: false,
                muted: muted,
                onTap: onProfile,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.muted,
    this.onTap,
    this.showDot = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color muted;
  final VoidCallback? onTap;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.brandOrange : muted;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 22, color: color),
                  if (showDot)
                    Positioned(
                      right: -2,
                      top: -1,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: AppColors.brandOrange,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// Selector tipográfico horizontal de los 12 oficios canónicos (DESIGN-TOKENS-V4.md §4.3).
class _CanonicalTradesBar extends StatelessWidget {
  const _CanonicalTradesBar({
    required this.selectedId,
    required this.onSelected,
  });

  final String selectedId;
  final void Function(String id, String query) onSelected;

  static const _trades = <(String, String, String)>[
    ('gasfiteria', 'Gas y calefont', 'gasfiteria'),
    ('plomeria', 'Agua y grifería', 'plomeria'),
    ('electricidad', 'Electricidad', 'electricidad'),
    ('limpieza', 'Limpieza', 'limpieza'),
    ('jardineria', 'Jardinería', 'jardineria'),
    ('ensamblaje', 'Armado', 'armado'),
    ('pintura', 'Pintura', 'pintura'),
    ('cerrajeria', 'Cerrajería', 'cerrajeria'),
    ('construccion', 'Construcción', 'construccion'),
    ('soporte_tecnico', 'Soporte TI', 'soporte'),
    ('mudanza', 'Mudanza', 'mudanza'),
    ('climatizacion', 'Climatización', 'climatizacion'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _trades.length,
        separatorBuilder: (_, index) {
          final isPrevActive = _trades[index].$1 == selectedId;
          if (isPrevActive) return const SizedBox(width: 4);
          return const Padding(
            padding: EdgeInsets.symmetric(horizontal: 2, vertical: 16),
            child: SizedBox(
              width: 1,
              child: ColoredBox(color: AppColors.lineStrong),
            ),
          );
        },
        itemBuilder: (context, index) {
          final (id, label, query) = _trades[index];
          final active = id == selectedId;
          return Semantics(
            selected: active,
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onSelected(active ? 'all' : id, active ? '' : query),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(horizontal: active ? 14 : 11),
                decoration: BoxDecoration(
                  color: active ? AppColors.navy : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    color: active ? AppColors.white : AppColors.navy,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
