import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:dio/dio.dart';
import '../../models/maintenance.dart';
import '../../models/maintenance_item.dart';
import '../../models/workshop.dart';
import '../../models/warranty_template.dart';
import '../../models/workshop_review_status.dart';
import '../../services/api_error.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../widgets/store_under_review_notice.dart';
import '../../widgets/workshop_under_review_notice.dart';
import 'maintenance_item_form_dialog.dart';
import '../workshops/workshop_search_page.dart';
import '../workshop_vehicles/workshop_chassis_page.dart'
    show kNoPersonalDataHelper;

class MaintenanceFormPage extends StatefulWidget {
  final int vehicleId;
  final Maintenance? maintenance;

  /// OS em carro sem dono (criado pela oficina pelo chassi): mostra o aviso de
  /// anexos pendentes e o lembrete de não incluir dados do cliente.
  final bool isOwnerlessVehicle;

  /// Chamado com o id da OS recém-criada, antes de fechar a tela. A oficina sem lista de
  /// veículos usa o id para abrir a OS e avisar o cliente.
  final ValueChanged<int>? onCreated;

  const MaintenanceFormPage({
    super.key,
    required this.vehicleId,
    this.maintenance,
    this.isOwnerlessVehicle = false,
    this.onCreated,
  });

  @override
  State<MaintenanceFormPage> createState() => _MaintenanceFormPageState();
}

class _MaintenanceFormPageState extends State<MaintenanceFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _descriptionController = TextEditingController();
  final _workshopNameController = TextEditingController();
  final _kilometersController = TextEditingController();

  String _maintenanceType = 'preventive';
  String? _serviceCategory;
  DateTime _maintenanceDate = DateTime.now();
  bool _isManufacturerRequired = false;
  bool _isLoading = false;
  int? _minKilometers;
  List<MaintenanceItem> _items = [];
  List<String> _invoiceFiles = [];
  Workshop? _selectedWorkshop;
  List<WarrantyTemplate> _orderWarrantyTemplates = [];
  List<WarrantyTemplate> _itemWarrantyTemplates = [];
  int? _generalWarrantyTemplateId;
  bool _loadingWarrantyTemplates = false;

  final List<String> _maintenanceTypes = [
    'preventive',
    'corrective',
    'inspection',
    'other',
  ];

  final List<String> _serviceCategories = [
    'mechanical',
    'electrical',
    'suspension',
    'painting',
    'finishing',
    'interior',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.maintenance != null) {
      _descriptionController.text = widget.maintenance!.description ?? '';
      _workshopNameController.text = widget.maintenance!.workshopName ?? '';
      _kilometersController.text =
          widget.maintenance!.kilometers?.toString() ?? '';
      _maintenanceType = widget.maintenance!.maintenanceType;
      _serviceCategory = widget.maintenance!.serviceCategory;
      _maintenanceDate = widget.maintenance!.maintenanceDate;
      _isManufacturerRequired =
          widget.maintenance!.isManufacturerRequired ?? false;
      _items = widget.maintenance!.items ?? [];
      if (widget.maintenance!.workshopId != null) {
        _loadWorkshop(widget.maintenance!.workshopId!);
      }
    }

    _loadVehicleKilometers();
    _loadWarrantyTemplatesIfWorkshop();
  }

  bool get _isWorkshopPortal {
    final auth = Provider.of<AuthService>(context, listen: false);
    return auth.isWorkshopUser;
  }

  bool get _isOwnerless =>
      _isWorkshopPortal &&
      (widget.isOwnerlessVehicle ||
          (widget.maintenance?.isOwnerlessRecord ?? false));

  String get _entityLabel => _isWorkshopPortal ? 'OS' : 'Manutenção';

  Future<void> _loadWarrantyTemplatesIfWorkshop() async {
    if (!_isWorkshopPortal) {
      return;
    }

    final auth = Provider.of<AuthService>(context, listen: false);
    final workshopId = auth.workshopId;
    if (workshopId == null) {
      return;
    }

    setState(() {
      _loadingWarrantyTemplates = true;
    });

    try {
      final apiService = Provider.of<ApiService>(context, listen: false);
      final response =
          await apiService.getWarrantyTemplates(workshopId.toString());

      if (response.data['success'] == true && mounted) {
        final templates = (response.data['data'] as List)
            .map((json) => WarrantyTemplate.fromJson(json))
            .where((template) => template.isActive)
            .toList();

        setState(() {
          _orderWarrantyTemplates =
              templates.where((t) => t.scope == 'order').toList();
          _itemWarrantyTemplates =
              templates.where((t) => t.scope == 'item').toList();
        });
      }
    } catch (_) {
      // Form remains usable without templates.
    } finally {
      if (mounted) {
        setState(() {
          _loadingWarrantyTemplates = false;
        });
      }
    }
  }

  Future<void> _loadVehicleKilometers() async {
    try {
      final apiService = Provider.of<ApiService>(context, listen: false);
      final response = await apiService.getVehicle(widget.vehicleId.toString());

      if (response.data['success'] == true && mounted) {
        final currentKm = response.data['data']['current_kilometers'];
        setState(() {
          _minKilometers =
              currentKm is int ? currentKm : int.tryParse('$currentKm');
          if (widget.maintenance == null &&
              _kilometersController.text.isEmpty &&
              _minKilometers != null) {
            _kilometersController.text = _minKilometers.toString();
          }
        });
      }
    } catch (_) {
      // Keep form usable even if vehicle fetch fails.
    }
  }

  Future<void> _loadWorkshop(int workshopId) async {
    try {
      final apiService = Provider.of<ApiService>(context, listen: false);
      final response = await apiService.getWorkshop(workshopId.toString());
      if (response.data['success'] == true) {
        setState(() {
          _selectedWorkshop = Workshop.fromJson(response.data['data']);
          _workshopNameController.text = _selectedWorkshop!.name;
        });
      }
    } catch (e) {
      // Silently fail
    }
  }

  Future<void> _selectWorkshop() async {
    final workshop = await Navigator.push<Workshop>(
      context,
      MaterialPageRoute(
        builder: (context) => const WorkshopSearchPage(
          allowCreate: true,
        ),
      ),
    );

    if (workshop != null) {
      setState(() {
        _selectedWorkshop = workshop;
        _workshopNameController.text = workshop.name;
      });
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _workshopNameController.dispose();
    _kilometersController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _maintenanceDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _maintenanceDate = picked;
      });
    }
  }

  Future<void> _addItem() async {
    final item = await showDialog<MaintenanceItem>(
      context: context,
      builder: (_) => MaintenanceItemFormDialog(
        showWarrantyTemplates: _isWorkshopPortal,
        itemWarrantyTemplates: _itemWarrantyTemplates,
        descriptionHelper: _isOwnerless ? kNoPersonalDataHelper : null,
      ),
    );

    if (item != null) {
      setState(() {
        _items.add(item);
      });
    }
  }

  void _editItem(int index) async {
    final item = await showDialog<MaintenanceItem>(
      context: context,
      builder: (_) => MaintenanceItemFormDialog(
        item: _items[index],
        descriptionHelper: _isOwnerless ? kNoPersonalDataHelper : null,
        showWarrantyTemplates: _isWorkshopPortal,
        itemWarrantyTemplates: _itemWarrantyTemplates,
      ),
    );

    if (item != null) {
      setState(() {
        _items[index] = item;
      });
    }
  }

  void _removeItem(int index) {
    setState(() {
      _items.removeAt(index);
    });
  }

  Future<void> _pickInvoiceFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        allowMultiple: true,
      );

      if (result != null && result.files.isNotEmpty) {
        setState(() {
          _invoiceFiles = result.files
              .map((f) => f.path!)
              .where((p) => p.isNotEmpty)
              .toList();
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          // Erro de plataforma, não da API: o texto cru não diz nada a quem usa.
          content: Text('Não foi possível selecionar os arquivos.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    ApiException? failure;

    try {
      final apiService = Provider.of<ApiService>(context, listen: false);

      // Ensure service_category is not null (it's required)
      if (_serviceCategory == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Por favor, selecione uma categoria de serviço'),
            backgroundColor: Colors.red,
          ),
        );
        setState(() {
          _isLoading = false;
        });
        return;
      }

      final formDataMap = <String, dynamic>{
        'vehicle_id': widget.vehicleId,
        'workshop_id': _selectedWorkshop?.id,
        'maintenance_type': _maintenanceType,
        'description': _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        'workshop_name': _workshopNameController.text.trim().isEmpty
            ? null
            : _workshopNameController.text.trim(),
        'maintenance_date': _maintenanceDate.toIso8601String().split('T')[0],
        'kilometers': int.parse(_kilometersController.text.trim()),
        'service_category': _serviceCategory!,
        'is_manufacturer_required': _isManufacturerRequired
            ? 1
            : 0, // Send as int to ensure boolean conversion
        'items': _items.map((item) => item.toJson()).toList(),
      };

      if (_isWorkshopPortal && _generalWarrantyTemplateId != null) {
        formDataMap['general_warranty_template_id'] =
            _generalWarrantyTemplateId;
      }

      final formData = FormData.fromMap(formDataMap);

      // Só o cadastro manda as notas no FormData; a edição anexa depois do PUT.
      if (widget.maintenance == null) {
        for (var filePath in _invoiceFiles) {
          formData.files.add(
            MapEntry(
              'invoices[]',
              await MultipartFile.fromFile(filePath),
            ),
          );
        }
      }

      Response response;
      if (widget.maintenance != null) {
        // For update, convert FormData to regular map
        if (_serviceCategory == null) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Por favor, selecione uma categoria de serviço'),
              backgroundColor: Colors.red,
            ),
          );
          setState(() {
            _isLoading = false;
          });
          return;
        }

        final updateData = {
          'vehicle_id': widget.vehicleId,
          'maintenance_type': _maintenanceType,
          'description': _descriptionController.text.trim().isEmpty
              ? null
              : _descriptionController.text.trim(),
          'workshop_name': _workshopNameController.text.trim().isEmpty
              ? null
              : _workshopNameController.text.trim(),
          'maintenance_date': _maintenanceDate.toIso8601String().split('T')[0],
          'kilometers': int.parse(_kilometersController.text.trim()),
          'service_category': _serviceCategory!,
          'is_manufacturer_required': _isManufacturerRequired,
          'items': _items.map((item) => item.toJson()).toList(),
          // Só quando escolhida: o dropdown abre vazio na edição, e mandar
          // `null` apagaria a garantia geral que a OS já tem.
          if (_isWorkshopPortal && _generalWarrantyTemplateId != null)
            'general_warranty_template_id': _generalWarrantyTemplateId,
        };
        response = await apiService.updateMaintenance(
          widget.maintenance!.id.toString(),
          updateData,
        );

        // O PUT vai em JSON e não leva arquivo: as notas escolhidas na edição
        // entram pelo mesmo endpoint do "anexar nota" do detalhe.
        if (response.data['success'] == true) {
          for (final filePath in _invoiceFiles) {
            await apiService.uploadInvoice(
              maintenanceId: widget.maintenance!.id!,
              filePath: filePath,
            );
          }
        }
      } else {
        response = await apiService.createMaintenance(formData);
      }

      if (response.data['success'] == true && mounted) {
        // Show success message before popping
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.maintenance != null
                ? '$_entityLabel atualizada com sucesso!'
                : '$_entityLabel registrada com sucesso!'),
            backgroundColor: Colors.green,
          ),
        );
        final createdId = response.data['data'] is Map
            ? int.tryParse('${response.data['data']['id']}')
            : null;
        if (widget.maintenance == null && createdId != null) {
          widget.onCreated?.call(createdId);
        }
        // Pop and return true to trigger list refresh
        Navigator.of(context).pop(true);
      } else {
        throw Exception(
            response.data['message'] ?? 'Erro ao salvar manutenção');
      }
    } catch (e) {
      failure = ApiException.from(e);
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }

    // O aviso vem depois de o botão parar de girar: o diálogo da oficina em
    // análise (ou recusada) espera a pessoa fechar, e um spinner atrás dele não para nunca.
    if (failure == null || !mounted) {
      return;
    }

    if (failure.isWorkshopUnderReview || failure.isWorkshopRejected) {
      await showWorkshopUnderReviewNotice(
        context,
        rejected: failure.isWorkshopRejected,
      );
      return;
    }

    if (failure.isStoreUnderReview) {
      await showStoreUnderReviewNotice(context);
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(failure.message),
        backgroundColor: Colors.red,
      ),
    );
  }

  /// A tela que a oficina em análise vê no lugar do formulário.
  Widget _buildBlockedByReview(WorkshopReviewStatus review) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text('Nova $_entityLabel')),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              key: const Key('maintenance_form_blocked_by_review'),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  review == WorkshopReviewStatus.rejected
                      ? Icons.report_outlined
                      : Icons.hourglass_top_outlined,
                  size: 56,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Text(
                  review.noticeTitle,
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  review.noticeMessage,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Voltar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // A guarda fica aqui, e não em cada botão que abre esta tela: são cinco
    // caminhos até ela (detalhe do veículo, lista de manutenções, busca por
    // chassi, edição a partir do detalhe da OS) e um novo nasceria sem o
    // aviso. Oficina em análise ou recusada não grava nada — a API recusa com
    // 403 —, então ela vê a explicação em vez do formulário.
    final auth = context.watch<AuthService>();
    if (auth.workshopWritesBlocked) {
      return _buildBlockedByReview(auth.workshopReview);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.maintenance != null
            ? 'Editar $_entityLabel'
            : 'Nova $_entityLabel'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _maintenanceType,
                  decoration: const InputDecoration(
                    labelText: 'Tipo de Manutenção *',
                    prefixIcon: Icon(Icons.build),
                    border: OutlineInputBorder(),
                  ),
                  items: _maintenanceTypes.map((type) {
                    return DropdownMenuItem(
                      value: type,
                      child: Text(_getMaintenanceTypeLabel(type)),
                    );
                  }).toList(),
                  onChanged: (value) {
                    setState(() {
                      _maintenanceType = value!;
                    });
                  },
                ),
                const SizedBox(height: 16),
                InkWell(
                  onTap: _selectDate,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Data da Manutenção *',
                      prefixIcon: Icon(Icons.calendar_today),
                      border: OutlineInputBorder(),
                    ),
                    child: Text(
                      '${_maintenanceDate.day}/${_maintenanceDate.month}/${_maintenanceDate.year}',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _kilometersController,
                  decoration: InputDecoration(
                    labelText: 'Quilometragem *',
                    prefixIcon: const Icon(Icons.speed),
                    border: const OutlineInputBorder(),
                    helperText: _minKilometers == null
                        ? 'Informe o hodômetro nesta manutenção.'
                        : 'Hodômetro atual: $_minKilometers km. Pode ser menor para histórico anterior.',
                  ),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Informe a quilometragem';
                    }
                    final km = int.tryParse(value.trim());
                    if (km == null || km < 0) {
                      return 'Quilometragem inválida';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _serviceCategory,
                  decoration: const InputDecoration(
                    labelText: 'Categoria de Serviço',
                    prefixIcon: Icon(Icons.category),
                    border: OutlineInputBorder(),
                  ),
                  items: _serviceCategories.map((category) {
                    return DropdownMenuItem(
                      value: category,
                      child: Text(_getServiceCategoryLabel(category)),
                    );
                  }).toList(),
                  onChanged: (value) {
                    setState(() {
                      _serviceCategory = value;
                    });
                  },
                ),
                const SizedBox(height: 16),
                if (_isWorkshopPortal) ...[
                  if (_loadingWarrantyTemplates)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: LinearProgressIndicator(),
                    ),
                  DropdownButtonFormField<int?>(
                    initialValue: _generalWarrantyTemplateId,
                    decoration: const InputDecoration(
                      labelText: 'Garantia geral da OS',
                      prefixIcon: Icon(Icons.verified_user),
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Sem garantia geral'),
                      ),
                      ..._orderWarrantyTemplates.map(
                        (template) => DropdownMenuItem<int?>(
                          value: template.id,
                          child: Text(template.displayLabel),
                        ),
                      ),
                    ],
                    onChanged: (value) {
                      setState(() {
                        _generalWarrantyTemplateId = value;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                ],
                if (!_isWorkshopPortal)
                  InkWell(
                    onTap: _selectWorkshop,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Oficina',
                        prefixIcon: const Icon(Icons.build_circle),
                        suffixIcon: _selectedWorkshop != null
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  setState(() {
                                    _selectedWorkshop = null;
                                    _workshopNameController.clear();
                                  });
                                },
                              )
                            : const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        helperText: _selectedWorkshop != null
                            ? 'Toque para trocar de oficina'
                            : 'Toque para buscar ou adicionar oficina',
                      ),
                      child: Text(
                        _selectedWorkshop != null
                            ? _selectedWorkshop!.name
                            : _workshopNameController.text.isEmpty
                                ? 'Buscar oficina...'
                                : _workshopNameController.text,
                        style: TextStyle(
                          color: _selectedWorkshop != null
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                      ),
                    ),
                  ),
                if (!_isWorkshopPortal && _selectedWorkshop != null) ...[
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: Text(
                      _selectedWorkshop!.shortAddress,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  controller: _descriptionController,
                  decoration: InputDecoration(
                    labelText: 'Descrição',
                    prefixIcon: const Icon(Icons.description),
                    border: const OutlineInputBorder(),
                    helperText: _isOwnerless ? kNoPersonalDataHelper : null,
                    helperMaxLines: 2,
                  ),
                  maxLines: 3,
                ),
                const SizedBox(height: 16),
                CheckboxListTile(
                  title: const Text('Manutenção exigida pelo fabricante'),
                  value: _isManufacturerRequired,
                  onChanged: (value) {
                    setState(() {
                      _isManufacturerRequired = value ?? false;
                    });
                  },
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _addItem,
                        icon: const Icon(Icons.add),
                        label: const Text('Adicionar Item'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickInvoiceFiles,
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Notas Fiscais'),
                      ),
                    ),
                  ],
                ),
                if (_isOwnerless) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Este carro ainda não tem dono no RevisaLog. Notas fiscais '
                    'ficam pendentes: só a sua oficina as vê, e elas são '
                    'apagadas em 90 dias se o cliente não aceitar.',
                    key: const Key('ownerless_attachments_notice'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
                if (_items.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    '${_isWorkshopPortal ? 'Itens da OS' : 'Itens da Manutenção'} (${_items.length})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 8),
                  ..._items.asMap().entries.map((entry) {
                    final index = entry.key;
                    final item = entry.value;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(item.name),
                        subtitle: Text(
                          '${item.quantity}x - R\$ ${item.totalPrice.toStringAsFixed(2)}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit),
                              onPressed: () => _editItem(index),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete),
                              onPressed: () => _removeItem(index),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
                if (_invoiceFiles.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Notas Fiscais (${_invoiceFiles.length})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 8),
                  ..._invoiceFiles.map((filePath) {
                    final fileName = filePath.split('/').last;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.picture_as_pdf),
                        title: Text(fileName),
                        trailing: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            setState(() {
                              _invoiceFiles.remove(filePath);
                            });
                          },
                        ),
                      ),
                    );
                  }),
                ],
                const SizedBox(height: 32),
                ElevatedButton(
                  onPressed: _isLoading ? null : _handleSubmit,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          widget.maintenance != null ? 'Atualizar' : 'Salvar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _getMaintenanceTypeLabel(String type) {
    switch (type) {
      case 'preventive':
        return 'Preventiva';
      case 'corrective':
        return 'Corretiva';
      case 'inspection':
        return 'Inspeção';
      case 'other':
        return 'Outra';
      default:
        return type;
    }
  }

  String _getServiceCategoryLabel(String category) {
    switch (category) {
      case 'mechanical':
        return 'Mecânica';
      case 'electrical':
        return 'Elétrica';
      case 'suspension':
        return 'Suspensão';
      case 'painting':
        return 'Pintura';
      case 'finishing':
        return 'Acabamento';
      case 'interior':
        return 'Interior';
      default:
        return category;
    }
  }
}
