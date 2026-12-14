import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/auth_service.dart';
import '../../models/vehicle.dart';
import '../../repositories/vehicle_repository.dart';
import '../../widgets/revisalog_lockup.dart';
import '../../widgets/user_avatar.dart';
import '../../widgets/vehicle_cover_avatar.dart';
import '../../widgets/vehicle_identity.dart';
import 'auth/login_hub_page.dart';
import 'notifications/notifications_page.dart';
import '../services/notification_inbox.dart';
import '../services/workshop_records_inbox.dart';
import '../widgets/workshop_records/pending_workshop_records_card.dart';
import '../widgets/workshop_review_banner.dart';
import 'profile/profile_edit_page.dart';
import 'profile/settings_page.dart';
import 'vehicles/vehicle_form_page.dart';
import 'vehicles/vehicle_link_page.dart';
import 'vehicles/vehicle_detail_page.dart';
import 'workshop_vehicles/workshop_chassis_page.dart';
import '../widgets/export_photos_prompt.dart';
import '../widgets/load_more_button.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  int _selectedIndex = 0;
  bool _vehiclesListScrolled = false;

  final List<Widget> _pages = [
    const VehiclesPage(key: PageStorageKey('vehicles-tab')),
    const ProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) {
        context.read<NotificationInbox>().refreshUnreadCount();
        _refreshWorkshopRecords();
        // O recurso de fotos é por conta: relê o /me antes de perguntar.
        await context.read<AuthService>().getCurrentUser();
        if (mounted) {
          setState(() {});
          ExportPhotosPrompt.maybeAsk(context);
        }
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<AuthService>().getCurrentUser();
    }
  }

  /// Oficina e admin não decidem registros; zera o contador para não sobrar o
  /// valor de uma sessão anterior.
  void _refreshWorkshopRecords() {
    final auth = context.read<AuthService>();
    final inbox = context.read<WorkshopRecordsInbox>();

    if (auth.isWorkshopUser || auth.isAdmin) {
      inbox.clear();
    } else {
      inbox.refresh();
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (_selectedIndex != 0) {
      return false;
    }

    if (notification is ScrollUpdateNotification ||
        notification is ScrollEndNotification) {
      final scrolled = notification.metrics.pixels > 0;
      if (scrolled != _vehiclesListScrolled) {
        setState(() => _vehiclesListScrolled = scrolled);
      }
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Align(
          alignment: Alignment.centerLeft,
          child: RevisalogLockupHorizontal(height: 32),
        ),
        centerTitle: false,
        actions: const [NotificationBellButton()],
        scrolledUnderElevation: 0,
        shape: _vehiclesListScrolled
            ? const Border(
                bottom: BorderSide(color: Color(0x332EC4B6), width: 1),
              )
            : null,
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: IndexedStack(
          index: _selectedIndex,
          children: _pages,
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) {
          setState(() {
            _selectedIndex = index;
            if (index != 0) {
              _vehiclesListScrolled = false;
            }
          });
        },
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.directions_car),
            label: 'Veículos',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person),
            label: 'Perfil',
          ),
        ],
      ),
    );
  }
}

class VehiclesPage extends StatefulWidget {
  const VehiclesPage({super.key});

  static int initStateCallCount = 0;

  @override
  State<VehiclesPage> createState() => _VehiclesPageState();
}

class _VehiclesPageState extends State<VehiclesPage> {
  @override
  void initState() {
    super.initState();
    VehiclesPage.initStateCallCount++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      context.read<VehicleRepository>().load();
    });
  }

  Future<void> _refresh(VehicleRepository repository) {
    return repository.load(force: true);
  }

  /// Caminho para reivindicar um veículo que outra pessoa já cadastrou — é o que
  /// a mensagem de chassi duplicado manda procurar.
  Widget _linkVehicleButton(BuildContext context) {
    return TextButton.icon(
      key: const Key('link_vehicle_entry'),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const VehicleLinkPage()),
      ),
      icon: const Icon(Icons.link),
      label: const Text('Vincular veículo já cadastrado'),
    );
  }

  /// Oficina registrando OS em carro que ainda não está no RevisaLog: entra pelo
  /// chassi, sem dados do dono.
  Widget _chassisFlowButton(BuildContext context) {
    return TextButton.icon(
      key: const Key('workshop_chassis_entry'),
      onPressed: () async {
        final result = await Navigator.of(context).push(
          MaterialPageRoute<bool>(
            builder: (_) => const WorkshopChassisPage(),
          ),
        );
        if (result == true && context.mounted) {
          await context.read<VehicleRepository>().invalidate();
        }
      },
      icon: const Icon(Icons.qr_code_2),
      label: const Text('Carro ainda não está no RevisaLog'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<VehicleRepository>(
      builder: (context, repository, _) {
        final vehicles = repository.vehicles;
        final isInitialLoad = vehicles.isEmpty &&
            repository.isRefreshing &&
            repository.error == null;

        if (isInitialLoad) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        return _buildBody(context, repository, vehicles);
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    VehicleRepository repository,
    List<Vehicle> vehicles,
  ) {
    final auth = context.watch<AuthService>();
    final isAdmin = auth.isAdmin;
    final isWorkshop = auth.isWorkshopUser;
    final showRecordsCard = !isAdmin && !isWorkshop;

    // Oficina em análise (ou recusada): a API recusa toda escrita, então os
    // botões que levam a formulário saem de cena e o banner diz por quê. Antes
    // disso a pessoa preenchia a OS inteira para só então ver o 403.
    final writesBlocked = auth.workshopWritesBlocked;
    final showWriteActions = !isAdmin && !writesBlocked;

    if (vehicles.isEmpty) {
      return Column(
        children: [
          if (showRecordsCard) const PendingWorkshopRecordsCard(),
          const WorkshopReviewBanner(),
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.directions_car_outlined,
                    size: 64,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isAdmin
                        ? 'Nenhum veículo na plataforma'
                        : 'Nenhum veículo cadastrado',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isAdmin
                        ? 'Quando houver cadastros, eles aparecerão aqui'
                        : 'Adicione um veículo para começar',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  if (showWriteActions) ...[
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: () async {
                        final result = await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const VehicleFormPage(),
                          ),
                        );
                        if (result == true && context.mounted) {
                          await context.read<VehicleRepository>().invalidate();
                        }
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('Adicionar Veículo'),
                    ),
                    const SizedBox(height: 8),
                    _linkVehicleButton(context),
                    if (isWorkshop) _chassisFlowButton(context),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      body: Column(
        children: [
          if (showRecordsCard) const PendingWorkshopRecordsCard(),
          const WorkshopReviewBanner(),
          if (isAdmin)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Todos os veículos',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ),
            ),
          if (repository.isRefreshing && vehicles.isNotEmpty)
            const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _refresh(repository),
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: vehicles.length +
                    (repository.hasMore ? 1 : 0) +
                    (showWriteActions ? 1 : 0),
                itemBuilder: (context, index) {
                  if (repository.hasMore && index == vehicles.length) {
                    return LoadMoreButton(
                      isLoading: repository.isLoadingMore,
                      onPressed: () =>
                          context.read<VehicleRepository>().loadMore(),
                    );
                  }

                  // Último item: reivindicar um veículo que já existe na base.
                  if (index >= vehicles.length) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 24),
                      child: Column(
                        children: [
                          _linkVehicleButton(context),
                          if (isWorkshop) _chassisFlowButton(context),
                        ],
                      ),
                    );
                  }

                  final vehicle = vehicles[index];
                  final maintenances = vehicle.maintenances ?? [];

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: ListTile(
                      leading: VehicleCoverAvatar(
                        coverPhotoUrl: vehicle.coverPhotoUrl,
                        coverPhotoPortraitUrl: vehicle.coverPhotoPortraitUrl,
                        coverPhotoThumbUrl: vehicle.coverPhotoThumbUrl,
                        size: 48,
                      ),
                      title: Text(
                        vehicle.displayName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          VehicleIdentity(vehicle: vehicle),
                          const SizedBox(height: 4),
                          Text('${vehicle.year} - ${vehicle.color ?? 'N/A'}'),
                          if (maintenances.isNotEmpty)
                            Text(
                              '${maintenances.length} manutenção(ões)',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final result = await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => VehicleDetailPage(
                              vehicleId: vehicle.id!,
                              initialVehicle: vehicle,
                            ),
                          ),
                        );
                        if (result == true && context.mounted) {
                          await context.read<VehicleRepository>().invalidate();
                        }
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: isAdmin
          ? null
          : FloatingActionButton.extended(
              onPressed: () async {
                final result = await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const VehicleFormPage(),
                  ),
                );
                if (result == true && context.mounted) {
                  await context.read<VehicleRepository>().invalidate();
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('Adicionar Veículo'),
            ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  Future<void> _refreshUser() async {
    final authService = Provider.of<AuthService>(context, listen: false);
    await authService.getCurrentUser();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _handleLogout(BuildContext context) async {
    final authService = Provider.of<AuthService>(context, listen: false);
    await authService.logout();

    if (context.mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginHubPage()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final user = authService.user;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),
              UserAvatar(
                name: user?['name']?.toString(),
                avatarUrl: user?['avatar_url']?.toString(),
              ),
              const SizedBox(height: 24),
              Text(
                user?['name'] ?? 'Usuário',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                user?['email'] ?? '',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.person),
                  title: const Text('Meus Dados'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final result = await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ProfileEditPage(),
                      ),
                    );
                    if (result == true) {
                      await _refreshUser();
                    }
                  },
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.settings),
                  title: const Text('Configurações'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const SettingsPage(),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 32),
              ElevatedButton.icon(
                onPressed: () => _handleLogout(context),
                icon: const Icon(Icons.logout),
                label: const Text('Sair'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
