import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../models/vehicle.dart';
import '../../repositories/vehicle_repository.dart';
import '../../services/api_error.dart';
import '../../services/api_service.dart';
import '../../utils/pdf_download_file_name.dart';
import '../../widgets/vehicle_cover_avatar.dart';
import '../../widgets/vehicle_identity.dart';
import '../../widgets/vehicle_maintenance_timeline.dart';
import '../../models/vehicle_plate.dart';
import '../maintenances/maintenance_form_page.dart';
import '../maintenances/maintenance_list_page.dart';
import '../pdf_viewer_page.dart';
import 'vehicle_form_page.dart';

class VehicleDetailPage extends StatefulWidget {
  final int vehicleId;
  final Vehicle? initialVehicle;

  const VehicleDetailPage({
    super.key,
    required this.vehicleId,
    this.initialVehicle,
  });

  @override
  State<VehicleDetailPage> createState() => _VehicleDetailPageState();
}

class _VehicleDetailPageState extends State<VehicleDetailPage> {
  Vehicle? _vehicle;
  bool _isLoading = true;
  int _maintenanceCount = 0;
  Map<String, dynamic>? _timeline;
  bool? _verifiedFilter;

  /// Incrementado ao iniciar e ao cancelar uma exportação de PDF. A geração em
  /// curso compara com o valor que capturou: se mudou, ela para de consultar o
  /// status e não abre o visualizador.
  int _exportGeneration = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialVehicle != null) {
      _vehicle = widget.initialVehicle;
      _isLoading = false;
    }
    _loadVehicle();
  }

  Future<void> _loadVehicle() async {
    try {
      final apiService = Provider.of<ApiService>(context, listen: false);
      final response = await apiService.getVehicle(widget.vehicleId.toString());
      final timelineResponse =
          await apiService.getVehicleTimeline(widget.vehicleId.toString());

      if (response.data['success'] == true && mounted) {
        setState(() {
          _vehicle = Vehicle.fromJson(response.data['data']);
          _maintenanceCount = _vehicle?.maintenancesCount ??
              _vehicle?.maintenances?.length ??
              0;
          if (timelineResponse.data['success'] == true) {
            _timeline =
                Map<String, dynamic>.from(timelineResponse.data['data']);
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao carregar veículo: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _handleDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar exclusão'),
        content: const Text('Tem certeza que deseja excluir este veículo?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final apiService = Provider.of<ApiService>(context, listen: false);
      await apiService.deleteVehicle(widget.vehicleId.toString());

      if (mounted) {
        await context.read<VehicleRepository>().invalidate();
        if (!mounted) return;
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Veículo excluído com sucesso!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              apiErrorMessage(e,
                  fallback: 'Não foi possível excluir o veículo.'),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Rápido no começo, porque PDFs pequenos ficam prontos em segundos, e mais
  /// espaçado depois, quando insistir de 2 em 2 segundos só gasta requisição.
  static Duration _pdfPollDelay(int attempt) {
    if (attempt < 5) {
      return const Duration(seconds: 2);
    }
    if (attempt < 15) {
      return const Duration(seconds: 4);
    }

    return const Duration(seconds: 6);
  }

  Future<void> _handleExportPdf() async {
    ScaffoldMessengerState? messenger;
    final generation = ++_exportGeneration;

    try {
      final apiService = Provider.of<ApiService>(context, listen: false);

      if (mounted) {
        messenger = ScaffoldMessenger.of(context);
        messenger.showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 16),
                Text('Gerando PDF...'),
              ],
            ),
            duration: const Duration(minutes: 5),
            // Sem ação, um snackbar de 5 minutos não pode ser dispensado no
            // iOS: ficava preso na tela durante toda a geração.
            action: SnackBarAction(
              label: 'Cancelar',
              onPressed: () {
                if (mounted) {
                  setState(() => _exportGeneration++);
                }
              },
            ),
          ),
        );
      }

      final queueResponse =
          await apiService.requestVehiclePdfExport(widget.vehicleId.toString());
      final exportId = queueResponse.data['data']['export_id'] as String?;

      if (exportId == null || exportId.isEmpty) {
        throw Exception('Não foi possível iniciar a exportação do PDF.');
      }

      // Janela igual à de antes, com menos requisições: o polling fixo de 2s
      // chegava a 30 req/min contra o limite de 60 de throttle:api, e bastava
      // navegar durante a geração para arriscar um 429.
      final deadline = DateTime.now().add(const Duration(minutes: 3));
      Map<String, dynamic>? exportData;

      for (var attempt = 0; DateTime.now().isBefore(deadline); attempt++) {
        if (!mounted || _exportGeneration != generation) {
          return;
        }

        if (attempt > 0) {
          await Future<void>.delayed(_pdfPollDelay(attempt));
        }

        if (!mounted || _exportGeneration != generation) {
          return;
        }

        final statusResponse =
            await apiService.getVehiclePdfExportStatus(exportId);
        exportData =
            Map<String, dynamic>.from(statusResponse.data['data'] as Map);
        final status = exportData['status'] as String?;

        if (status == 'completed') {
          break;
        }

        if (status == 'failed') {
          final message = exportData['error_message'] as String? ??
              'Não foi possível gerar o PDF. Tente novamente.';
          throw Exception(message);
        }
      }

      if (!mounted) {
        return;
      }

      if (exportData == null || exportData['status'] != 'completed') {
        throw Exception(
            'A geração do PDF demorou mais que o esperado. Tente novamente.');
      }

      final filenameFromApi = exportData['filename'] as String?;
      final response = await apiService.downloadVehiclePdfExport(exportId);

      // Cancelar durante o download também não deve abrir o visualizador.
      if (!mounted || _exportGeneration != generation) {
        return;
      }

      final bytes =
          Uint8List.fromList(List<int>.from(response.data as List<int>));
      final directory = await getApplicationDocumentsDirectory();
      final fileName = pdfDownloadFileName(
        fromApi: filenameFromApi,
        fallback:
            'historico_manutencoes_${_vehicle?.licensePlate ?? widget.vehicleId}.pdf',
      );
      await File('${directory.path}/$fileName')
          .writeAsBytes(bytes, flush: true);

      if (mounted && messenger != null) {
        messenger.hideCurrentSnackBar();
      }

      if (!mounted || _exportGeneration != generation) {
        return;
      }

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PdfViewerPage(
            title: 'Histórico de manutenções',
            fileName: fileName,
            bytes: bytes,
          ),
        ),
      );
    } catch (e) {
      if (mounted && messenger != null) {
        messenger.hideCurrentSnackBar();
      }

      // Quem cancelou não precisa ver o erro da requisição interrompida.
      if (mounted && _exportGeneration == generation) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(apiErrorMessage(e, fallback: 'Erro ao gerar PDF')),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detalhes do Veículo')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_vehicle == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detalhes do Veículo')),
        body: const Center(child: Text('Veículo não encontrado')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalhes do Veículo'),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () async {
              final result = await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => VehicleFormPage(vehicle: _vehicle),
                ),
              );
              if (result == true) {
                _loadVehicle();
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: _handleDelete,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadVehicle,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          VehicleCoverAvatar(
                            coverPhotoUrl: _vehicle!.coverPhotoUrl,
                            coverPhotoPortraitUrl:
                                _vehicle!.coverPhotoPortraitUrl,
                            coverPhotoThumbUrl: _vehicle!.coverPhotoThumbUrl,
                            size: 72,
                            borderRadius: 12,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _vehicle!.displayName,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      VehicleIdentity(
                        vehicle: _vehicle!,
                        size: VehicleIdentitySize.hero,
                        showCopy: true,
                      ),
                      if ((_vehicle!.plateHistory ?? []).isNotEmpty)
                        ExpansionTile(
                          key: const Key('plate_history_tile'),
                          title: const Text('Histórico de placas'),
                          children: _vehicle!.plateHistory!
                              .map(
                                (VehiclePlate plate) => ListTile(
                                  dense: true,
                                  title: Text(plate.plate),
                                  subtitle: Text(
                                    '${plate.startedAt != null ? DateFormat('dd/MM/yyyy').format(plate.startedAt!) : '—'} · '
                                    '${plate.endedAt != null ? DateFormat('dd/MM/yyyy').format(plate.endedAt!) : 'Vigente'} · '
                                    '${plate.source ?? ''}',
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      const Divider(height: 32),
                      _buildInfoRow('Ano', _vehicle!.year.toString()),
                      if (_vehicle!.color != null)
                        _buildInfoRow('Cor', _vehicle!.color!),
                      if (_vehicle!.renavam != null)
                        _buildInfoRow('RENAVAM', _vehicle!.renavam!),
                      if (_vehicle!.engine != null)
                        _buildInfoRow('Motor', _vehicle!.engine!),
                      if (_vehicle!.currentKilometers != null)
                        _buildInfoRow(
                          'Quilometragem atual',
                          '${NumberFormat.decimalPattern('pt_BR').format(_vehicle!.currentKilometers)} km',
                        ),
                      if (_timeline?['summary']
                              ?['approximate_annual_kilometers'] !=
                          null)
                        _buildInfoRow(
                          'Média aprox. por ano',
                          '~${NumberFormat.decimalPattern('pt_BR').format(_timeline!['summary']['approximate_annual_kilometers'])} km/ano',
                          subtitle:
                              'Estimativa com base no cadastro e nas manutenções.',
                        ),
                    ],
                  ),
                ),
              ),
              if (_timeline != null) ...[
                const SizedBox(height: 16),
                VehicleMaintenanceTimeline(
                  timeline: _timeline!,
                  verifiedFilter: _verifiedFilter,
                  onVerifiedFilterChanged: (filter) {
                    setState(() => _verifiedFilter = filter);
                  },
                  provenanceStrip: _vehicle!.provenanceStrip,
                  maintenancesCount: _vehicle!.maintenancesCount,
                  verifiedMaintenancesCount:
                      _vehicle!.verifiedMaintenancesCount,
                ),
              ],
              const SizedBox(height: 16),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.build),
                      title: const Text('Manutenções'),
                      subtitle: Text('$_maintenanceCount registro(s)'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => MaintenanceListPage(
                              vehicleId: widget.vehicleId,
                              verifiedFilter: _verifiedFilter,
                            ),
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.add_circle),
                      title: const Text('Nova Manutenção'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final result = await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => MaintenanceFormPage(
                                vehicleId: widget.vehicleId),
                          ),
                        );
                        if (result == true) {
                          _loadVehicle();
                        }
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.picture_as_pdf),
                      title: const Text('Exportar PDF'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _handleExportPdf,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final result = await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => MaintenanceFormPage(vehicleId: widget.vehicleId),
            ),
          );
          if (result == true) {
            _loadVehicle();
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, {String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(fontSize: 16),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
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
