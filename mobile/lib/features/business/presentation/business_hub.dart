part of '../../../main.dart';

class BusinessHub extends StatefulWidget {
  const BusinessHub({
    super.key,
    this.initialTab = 0,
    this.initialOrganizationId,
  });
  final int initialTab;
  final String? initialOrganizationId;
  @override
  State<BusinessHub> createState() => _BusinessHubState();
}

class _BusinessHubState extends State<BusinessHub> {
  Map<String, dynamic>? organization;
  Map<String, dynamic> dashboard = {};
  List<dynamic> organizations = [],
      catalog = [],
      customers = [],
      documents = [],
      tasks = [];
  bool loading = true, saving = false;
  int pendingOfflineCount = 0;
  List<String> syncConflicts = [];
  final Map<String, Future<int>> _offlineSyncs = {};
  final Set<String> _deletingBusinessRecords = <String>{};
  String? error;
  AppState get app => context.read<AppState>();

  @override
  void initState() {
    super.initState();
    loadOrganizations();
  }

  Future<void> loadOrganizations() async {
    if (mounted) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final result = await app.api.call('GET', '/api/business/organizations');
      organizations = List<dynamic>.from(result['organizations'] ?? []);
      if (organizations.isNotEmpty) {
        final currentId = widget.initialOrganizationId ??
            organization?['_id']?.toString();
        organization = organizations.firstWhere(
          (item) => item is Map && item['_id']?.toString() == currentId,
          orElse: () => organizations.first,
        ) as Map<String, dynamic>;
        await loadWorkspaceData();
      } else {
        organization = null;
        dashboard = {};
        catalog = [];
        customers = [];
        documents = [];
        tasks = [];
      }
    } catch (e) {
      error = friendlyErrorMessage(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> loadWorkspaceData({bool syncPending = true}) async {
    final id = organization?['_id']?.toString();
    if (id == null) return;
    try {
      final encoded = Uri.encodeComponent(id);
      final results = await Future.wait([
        app.api.call('GET', '/api/business/organizations/$encoded/dashboard'),
        app.api.call('GET', '/api/business/organizations/$encoded/catalog'),
        app.api.call('GET', '/api/business/organizations/$encoded/customers'),
        app.api.call('GET', '/api/business/organizations/$encoded/documents'),
        app.api.call('GET', '/api/business/organizations/$encoded/tasks'),
      ]);
      dashboard = Map<String, dynamic>.from(results[0]['metrics'] ?? {});
      catalog = List<dynamic>.from(results[1]['items'] ?? []);
      customers = List<dynamic>.from(results[2]['customers'] ?? []);
      documents = List<dynamic>.from(results[3]['documents'] ?? []);
      tasks = List<dynamic>.from(results[4]['tasks'] ?? []);
      await _overlayOfflineCreates(id);
      error = null;
    } catch (e) {
      error = friendlyErrorMessage(e);
    }
    if (syncPending && error == null) {
      final applied = await _flushOfflineQueue(id);
      if (applied > 0) {
        await loadWorkspaceData(syncPending: false);
        return;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> createOrganization() async {
    final name = TextEditingController();
    final industry = ValueNotifier<String>('retail');
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create a business workspace'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Business name')),
          const SizedBox(height: 12),
          ValueListenableBuilder<String>(
            valueListenable: industry,
            builder: (_, value, __) => DropdownButtonFormField<String>(
              initialValue: value,
              decoration: const InputDecoration(labelText: 'Industry'),
              items: const [
                DropdownMenuItem(
                    value: 'retail', child: Text('Retail / wholesale')),
                DropdownMenuItem(
                    value: 'consulting', child: Text('Consultants / agencies')),
                DropdownMenuItem(
                    value: 'tourism', child: Text('Tourism / hospitality')),
                DropdownMenuItem(
                    value: 'logistics', child: Text('Transport / logistics')),
                DropdownMenuItem(
                    value: 'construction',
                    child: Text('Construction / trades')),
                DropdownMenuItem(
                    value: 'salon', child: Text('Salon / personal services')),
                DropdownMenuItem(
                    value: 'education', child: Text('Schools / training')),
                DropdownMenuItem(
                    value: 'agriculture', child: Text('Agriculture / produce')),
                DropdownMenuItem(
                    value: 'real_estate',
                    child: Text('Real estate / property')),
                DropdownMenuItem(value: 'other', child: Text('Other')),
              ],
              onChanged: (next) {
                if (next != null) industry.value = next;
              },
            ),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Create')),
        ],
      ),
    );
    if (accepted != true || name.text.trim().isEmpty) return;
    try {
      await app.api.call('POST', '/api/business/organizations',
          {'name': name.text.trim(), 'industry': industry.value});
      await loadOrganizations();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> createRecord(String kind) async {
    final name = TextEditingController();
    final detail = TextEditingController();
    final amount = TextEditingController();
    final quantity = TextEditingController(text: '1');
    final docType = ValueNotifier<String>('quote');
    final selectedImageUrls = <String>[];
    var uploadingCatalogImages = false;
    final id = organization?['_id']?.toString();
    if (id == null) return;
    final title = kind == 'catalog'
        ? 'Add product or service'
        : kind == 'customer'
            ? 'Add customer'
            : kind == 'document'
                ? 'Create quotation'
                : 'Create follow-up task';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: name,
                autofocus: true,
                decoration: InputDecoration(
                    labelText: kind == 'catalog'
                        ? 'Product / service name'
                        : kind == 'customer'
                            ? 'Customer name'
                            : kind == 'document'
                                ? 'Quotation title / item'
                                : 'Task title')),
            if (kind == 'catalog') ...[
              TextField(
                  controller: detail,
                  decoration: const InputDecoration(labelText: 'Description')),
              TextField(
                  controller: amount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Price')),
              TextField(
                  controller: quantity,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Stock quantity')),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: uploadingCatalogImages
                          ? null
                          : () async {
                              try {
                                final source =
                                    await showModalBottomSheet<ImageSource>(
                                  context: dialogContext,
                                  builder: (sheetContext) => SafeArea(
                                    child: Wrap(
                                      children: [
                                        ListTile(
                                          leading: const Icon(
                                              Icons.photo_library_outlined),
                                          title:
                                              const Text('Choose from gallery'),
                                          subtitle: const Text(
                                              'Select multiple product images'),
                                          onTap: () => Navigator.pop(
                                              sheetContext,
                                              ImageSource.gallery),
                                        ),
                                        ListTile(
                                          leading: const Icon(
                                              Icons.photo_camera_outlined),
                                          title: const Text('Take a photo'),
                                          subtitle: const Text(
                                              'Capture a product image now'),
                                          onTap: () => Navigator.pop(
                                              sheetContext, ImageSource.camera),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                                if (source == null || !dialogContext.mounted)
                                  return;
                                final List<dynamic> selected;
                                if (source == ImageSource.camera) {
                                  final captured =
                                      await ImagePicker().pickImage(
                                    source: ImageSource.camera,
                                    imageQuality: 85,
                                    maxWidth: 1800,
                                    maxHeight: 1800,
                                  );
                                  selected = captured == null
                                      ? <dynamic>[]
                                      : <dynamic>[captured];
                                } else {
                                  selected = await ImagePicker().pickMultiImage(
                                    imageQuality: 85,
                                    maxWidth: 1800,
                                    maxHeight: 1800,
                                  );
                                }
                                if (selected.isEmpty || !dialogContext.mounted)
                                  return;
                                setDialogState(
                                    () => uploadingCatalogImages = true);
                                for (final file in selected) {
                                  if (selectedImageUrls.length >= 8) break;
                                  final bytes = await file.readAsBytes();
                                  if (bytes.isEmpty ||
                                      bytes.length > 10 * 1024 * 1024) {
                                    throw const FormatException(
                                        'Each image must be smaller than 10 MB.');
                                  }
                                  final lower = file.name.toLowerCase();
                                  final mimeType = lower.endsWith('.png')
                                      ? 'image/png'
                                      : lower.endsWith('.webp')
                                          ? 'image/webp'
                                          : 'image/jpeg';
                                  final upload =
                                      await app.api.call('POST', '/api/media', {
                                    'data': base64Encode(bytes),
                                    'mimeType': mimeType,
                                  });
                                  final url =
                                      upload['mediaUrl']?.toString() ?? '';
                                  if (!url.startsWith('https://')) {
                                    throw Exception(
                                        'Image upload did not return a secure URL.');
                                  }
                                  if (!selectedImageUrls.contains(url)) {
                                    selectedImageUrls.add(url);
                                  }
                                  if (selectedImageUrls.length >= 8) break;
                                }
                                if (dialogContext.mounted)
                                  setDialogState(() {});
                              } catch (error) {
                                if (dialogContext.mounted) {
                                  ScaffoldMessenger.of(dialogContext)
                                      .showSnackBar(
                                    SnackBar(
                                        content: Text(
                                            'Could not add image: ${friendlyErrorMessage(error)}')),
                                  );
                                }
                              } finally {
                                if (dialogContext.mounted) {
                                  setDialogState(
                                      () => uploadingCatalogImages = false);
                                }
                              }
                            },
                      icon: uploadingCatalogImages
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(uploadingCatalogImages
                          ? 'Uploading…'
                          : 'Add images / take photo'),
                    ),
                    Text('${selectedImageUrls.length}/8 images',
                        style: Theme.of(dialogContext).textTheme.bodySmall),
                  ],
                ),
              ),
              if (selectedImageUrls.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 76,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: selectedImageUrls.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, imageIndex) => Stack(
                      children: [
                        GestureDetector(
                          onTap: () => _showExpandedCatalogueImage(
                            dialogContext,
                            selectedImageUrls[imageIndex],
                            title: name.text.trim().isEmpty
                                ? 'Product image'
                                : name.text.trim(),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              selectedImageUrls[imageIndex],
                              width: 76,
                              height: 76,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox(
                                width: 76,
                                height: 76,
                                child: Icon(Icons.broken_image_outlined),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          top: 0,
                          child: IconButton.filledTonal(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Remove image',
                            onPressed: () => setDialogState(
                                () => selectedImageUrls.removeAt(imageIndex)),
                            icon: const Icon(Icons.close, size: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ] else if (kind == 'customer') ...[
              TextField(
                  controller: detail,
                  decoration:
                      const InputDecoration(labelText: 'Email or phone')),
            ] else if (kind == 'document') ...[
              ValueListenableBuilder<String>(
                  valueListenable: docType,
                  builder: (_, value, __) => DropdownButtonFormField<String>(
                      initialValue: value,
                      decoration:
                          const InputDecoration(labelText: 'Document type'),
                      items: const [
                        DropdownMenuItem(
                            value: 'quote', child: Text('Quotation')),
                        DropdownMenuItem(
                            value: 'invoice', child: Text('Invoice')),
                        DropdownMenuItem(
                            value: 'order', child: Text('Sales order'))
                      ],
                      onChanged: (next) {
                        if (next != null) docType.value = next;
                      })),
              TextField(
                  controller: amount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Unit price')),
              TextField(
                  controller: quantity,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity')),
            ] else ...[
              TextField(
                  controller: detail,
                  decoration:
                      const InputDecoration(labelText: 'Notes / description')),
            ],
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (accepted != true || name.text.trim().isEmpty) return;
    setState(() => saving = true);
    try {
      final base = '/api/business/organizations/${Uri.encodeComponent(id)}';
      if (kind == 'catalog') {
        final price = double.tryParse(amount.text) ?? -1;
        if (price < 0) {
          throw const FormatException('Enter a valid non-negative price.');
        }
        await _enqueueOfflineCreate(id, 'catalog', {
          'name': name.text.trim(),
          'description': detail.text.trim(),
          'price': price,
          'stock': int.tryParse(quantity.text) ?? 0,
          'images': List<String>.from(selectedImageUrls),
        });
      } else if (kind == 'customer') {
        final contact = detail.text.trim();
        await _enqueueOfflineCreate(id, 'customer', {
          'name': name.text.trim(),
          if (contact.contains('@')) 'email': contact else 'phone': contact
        });
      } else if (kind == 'document') {
        final price = double.tryParse(amount.text) ?? -1;
        final count = int.tryParse(quantity.text) ?? 0;
        if (price < 0 || count < 1) {
          throw const FormatException('Enter a valid price and quantity.');
        }
        await app.api.call('POST', '$base/documents', {
          'type': docType.value,
          'items': [
            {'name': name.text.trim(), 'quantity': count, 'unitPrice': price}
          ]
        });
      } else {
        await _enqueueOfflineCreate(id, 'task',
            {'title': name.text.trim(), 'description': detail.text.trim()});
      }
      if (kind == 'document') {
        await loadWorkspaceData();
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Business record saved.')));
      } else {
        final applied = await _flushOfflineQueue(id);
        if (applied > 0) {
          await loadWorkspaceData(syncPending: false);
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Business record saved.')));
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Saved on this device and waiting to sync.')));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  String _offlineQueueKey(String id) =>
      'chatify_business_offline_${app.api.accountScope}_$id';
  String _offlineIssuesKey(String id) =>
      'chatify_business_sync_issues_${app.api.accountScope}_$id';

  List<dynamic>? _recordsForOfflineType(String type) => switch (type) {
        'catalog' => catalog,
        'customer' => customers,
        'task' => tasks,
        _ => null,
      };

  void _showOfflineCreate(Map<String, dynamic> mutation) {
    final records =
        _recordsForOfflineType(mutation['entityType']?.toString() ?? '');
    if (records == null) return;
    final mutationId = mutation['mutationId']?.toString();
    if (mutationId == null ||
        records.any(
            (item) => item is Map && item['_id']?.toString() == mutationId))
      return;
    final changes = mutation['changes'];
    if (changes is! Map) return;
    records.insert(0, <String, dynamic>{
      ...Map<String, dynamic>.from(changes),
      '_id': mutationId,
      'offlinePending': true,
      'createdAt': mutation['createdAt'],
    });
  }

  Future<void> _overlayOfflineCreates(String id) async {
    final prefs = await SharedPreferences.getInstance();
    for (final encoded
        in prefs.getStringList(_offlineQueueKey(id)) ?? <String>[]) {
      try {
        final decoded = jsonDecode(encoded);
        if (decoded is Map)
          _showOfflineCreate(Map<String, dynamic>.from(decoded));
      } catch (_) {
        // A corrupt item stays in the queue for diagnosis; it is never replayed.
      }
    }
  }

  // Persist only offline record creates; each mutation ID makes retry safe if the response is lost.
  Future<void> _enqueueOfflineCreate(
      String id, String entityType, Map<String, dynamic> changes) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _offlineQueueKey(id);
    final queue = prefs.getStringList(key) ?? <String>[];
    final mutation = <String, dynamic>{
      'mutationId':
          'mobile:$entityType:${DateTime.now().microsecondsSinceEpoch}',
      'operation': 'create',
      'entityType': entityType,
      'changes': changes,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'status': 'pending'
    };
    queue.add(jsonEncode(mutation));
    await prefs.setStringList(key, queue);
    _showOfflineCreate(mutation);
    if (mounted) setState(() => pendingOfflineCount = queue.length);
  }

  Future<int> _flushOfflineQueue(String id) async {
    final syncKey = '${app.api.accountScope}:$id';
    final active = _offlineSyncs[syncKey];
    if (active != null) return active;
    final work = _flushOfflineQueueOnce(id);
    _offlineSyncs[syncKey] = work;
    try {
      return await work;
    } finally {
      if (identical(_offlineSyncs[syncKey], work))
        _offlineSyncs.remove(syncKey);
    }
  }

  Future<int> _flushOfflineQueueOnce(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _offlineQueueKey(id);
    final queue = prefs.getStringList(key) ?? <String>[];
    if (queue.isEmpty) {
      if (mounted) setState(() => pendingOfflineCount = 0);
      return 0;
    }
    try {
      final mutations = queue
          .take(50)
          .map((entry) => Map<String, dynamic>.from(jsonDecode(entry) as Map))
          .toList();
      final response = await app.api.call(
          'POST',
          '/api/business/organizations/${Uri.encodeComponent(id)}/sync',
          {'mutations': mutations});
      final results = List<dynamic>.from(response['results'] ?? []);
      final byId = <String, Map<String, dynamic>>{
        for (final result in results.whereType<Map>())
          result['mutationId'].toString(): Map<String, dynamic>.from(result)
      };
      final remaining = <String>[];
      final issues = prefs.getStringList(_offlineIssuesKey(id)) ?? <String>[];
      var applied = 0;
      for (final entry in queue) {
        final mutation = Map<String, dynamic>.from(jsonDecode(entry) as Map);
        final result = byId[mutation['mutationId'].toString()];
        if (result == null) {
          remaining.add(entry);
        } else if (result['status'] == 'applied') {
          applied++;
        } else {
          issues.add(jsonEncode({'mutation': mutation, 'result': result}));
        }
      }
      await prefs.setStringList(key, remaining);
      await prefs.setStringList(
          _offlineIssuesKey(id), issues.take(100).toList());
      if (mounted) {
        setState(() {
          pendingOfflineCount = remaining.length;
          syncConflicts = issues.take(100).toList();
        });
      }
      if (issues.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Some offline changes need review in Business Tools.')));
      }
      return applied;
    } catch (_) {
      if (mounted) setState(() => pendingOfflineCount = queue.length);
      return 0;
    }
  }

  Future<void> _shareStorefrontLink() async {
    final slug = organization?['slug']?.toString().trim() ?? '';
    if (slug.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('This business does not have a storefront link yet.'),
      ));
      return;
    }
    final settings = organization?['settings'] is Map
        ? Map<String, dynamic>.from(organization!['settings'] as Map)
        : <String, dynamic>{};
    if (settings['storefrontPublished'] == false) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Publish the storefront before sharing its public link.'),
      ));
      return;
    }
    final name = organization?['name']?.toString().trim().isNotEmpty == true
        ? organization!['name'].toString().trim()
        : 'Our store';
    final website =
        _externalWebsiteUri(organization?['website']?.toString() ?? '');
    final message =
        StringBuffer('Visit $name on Chatify: ${_publicStorefrontUrl(slug)}');
    if (website != null) message.write('\nOur website: $website');
    await Share.share(message.toString(), subject: 'Visit $name');
  }

  // Publish or hide the customer-facing store without deleting the catalogue.
  // The server applies this flag to public discovery, storefront, enquiry and checkout routes.
  Future<void> _toggleStorefrontPublished() async {
    final id = organization?['_id']?.toString();
    if (id == null) return;
    final currentSettings = organization?['settings'] is Map
        ? Map<String, dynamic>.from(organization!['settings'] as Map)
        : <String, dynamic>{};
    final currentlyPublished = currentSettings['storefrontPublished'] != false;
    final next = !currentlyPublished;
    setState(() => saving = true);
    try {
      await app.api.call(
          'PATCH', '/api/business/organizations/${Uri.encodeComponent(id)}', {
        'settings': {'storefrontPublished': next},
      });
      await loadOrganizations();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(next
              ? 'Storefront published. Customers can now discover your business.'
              : 'Storefront hidden from public discovery. Your business records are unchanged.'),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  // Seller M-Pesa settings start with the registered account phone, but owners can
  // save a different Kenyan number for customer-facing storefront payments.
  Future<void> _configureMpesaNumbers() async {
    var registeredPhone = app.user?['phone']?.toString() ?? '';
    final slug = organization?['slug']?.toString() ?? '';
    // The storefront API resolves the actual owner account default, even if a manager is editing settings.
    if (slug.isNotEmpty) {
      try {
        final storefrontResponse = await app.api
            .call('GET', '/api/storefront/${Uri.encodeComponent(slug)}');
        final sellerDefault =
            storefrontResponse['storefront']?['sellerMpesaPhone']?.toString() ??
                '';
        if (sellerDefault.isNotEmpty) registeredPhone = sellerDefault;
      } catch (_) {
        // Keep the signed-in user's registered number as a useful offline/fallback default.
      }
    }
    // The storefront lookup above may yield after this screen is disposed; do not open a dialog using a stale context.
    if (!mounted) return;
    final currentSettings = organization?['settings'] is Map
        ? Map<String, dynamic>.from(organization!['settings'] as Map)
        : <String, dynamic>{};
    final phone = TextEditingController(
      text:
          currentSettings['mpesaRecipientPhone']?.toString().isNotEmpty == true
              ? currentSettings['mpesaRecipientPhone'].toString()
              : registeredPhone,
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Seller M-Pesa number'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
              'Registered account number: ${registeredPhone.isEmpty ? 'Not set' : registeredPhone}'),
          const SizedBox(height: 12),
          TextField(
            controller: phone,
            autofocus: true,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Customer payment number',
              hintText: '0712345678',
              helperText:
                  'Starts with your registered number. Change it if you want customers to pay using another Kenyan M-Pesa number. Leave blank to use your registered account number.',
              prefixIcon: Icon(Icons.phone_android),
            ),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save number')),
        ],
      ),
    );
    if (accepted != true) return;
    final id = organization?['_id']?.toString();
    if (id == null) return;
    try {
      await app.api.call(
          'PATCH', '/api/business/organizations/${Uri.encodeComponent(id)}', {
        'settings': {'mpesaRecipientPhone': phone.text.trim()},
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Seller M-Pesa number saved.')));
      }
      await loadOrganizations();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> _configureGlobalTaxRates() async {
    final country = TextEditingController(text: 'KE');
    final currency = TextEditingController(text: 'KES');
    final rate = TextEditingController(text: '16');
    final label = TextEditingController(text: 'VAT');
    String mode = 'exclusive';
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
              builder: (context, setDialogState) => AlertDialog(
                title: const Text('Platform-wide tax rate'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: country,
                      maxLength: 2,
                      decoration: const InputDecoration(
                          labelText: 'Country code (e.g. KE)')),
                  TextField(
                      controller: currency,
                      maxLength: 3,
                      decoration: const InputDecoration(
                          labelText: 'Currency (e.g. KES)')),
                  TextField(
                      controller: label,
                      decoration: const InputDecoration(
                          labelText: 'Tax label (e.g. VAT)')),
                  TextField(
                      controller: rate,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Rate (%)')),
                  DropdownButtonFormField<String>(
                      initialValue: mode,
                      decoration:
                          const InputDecoration(labelText: 'Tax treatment'),
                      items: const [
                        DropdownMenuItem(
                            value: 'exclusive', child: Text('Add tax on top')),
                        DropdownMenuItem(
                            value: 'inclusive',
                            child: Text('Tax included in price')),
                        DropdownMenuItem(value: 'none', child: Text('No tax')),
                      ],
                      onChanged: (value) {
                        if (value != null) setDialogState(() => mode = value);
                      }),
                  const Text(
                      'This rate applies to business documents for every workspace matching this country and currency. Verify the legally applicable rate before saving.',
                      style: TextStyle(fontSize: 12)),
                ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Apply globally')),
                ],
              ),
            ));
    if (accepted != true || !mounted) return;
    try {
      final countryCode = country.text.trim().toUpperCase();
      final currencyCode = currency.text.trim().toUpperCase();
      final value = double.tryParse(rate.text);
      if (countryCode.length != 2 ||
          currencyCode.length != 3 ||
          value == null ||
          value < 0 ||
          value > 100) {
        throw const FormatException(
            'Enter a valid country, currency and tax rate from 0 to 100.');
      }
      final response = await app.api.call(
          'PUT',
          '/api/admin/tax-rates/${Uri.encodeComponent(countryCode)}/${Uri.encodeComponent(currencyCode)}',
          {'mode': mode, 'rate': value, 'taxLabel': label.text.trim()});
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                response['notice']?.toString() ?? 'Global tax rate saved.')));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not save global tax rate: ${friendlyErrorMessage(error)}')));
    } finally {
      country.dispose();
      currency.dispose();
      rate.dispose();
      label.dispose();
    }
  }

  Future<void> _configureTaxProfile() async {
    final country = TextEditingController(
        text: organization?['country']?.toString() ?? 'KE');
    final currency = TextEditingController(
        text: organization?['currency']?.toString() ?? 'KES');
    final rate = TextEditingController(text: '0');
    String mode = 'exclusive';
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
                  title: const Text('Tax and currency profile'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: country,
                        maxLength: 2,
                        decoration: const InputDecoration(
                            labelText: 'Country code (e.g. KE)')),
                    TextField(
                        controller: currency,
                        maxLength: 3,
                        decoration: const InputDecoration(
                            labelText: 'Currency (e.g. KES)')),
                    TextField(
                        controller: rate,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                            const InputDecoration(labelText: 'Tax rate (%)')),
                    DropdownButtonFormField<String>(
                        initialValue: mode,
                        decoration:
                            const InputDecoration(labelText: 'Tax treatment'),
                        items: const [
                          DropdownMenuItem(
                              value: 'exclusive',
                              child: Text('Tax added on top')),
                          DropdownMenuItem(
                              value: 'inclusive', child: Text('Tax included')),
                          DropdownMenuItem(value: 'none', child: Text('No tax'))
                        ],
                        onChanged: (value) {
                          if (value != null) setDialogState(() => mode = value);
                        }),
                    const Text(
                        'Confirm local rates with your accountant or tax authority.',
                        style: TextStyle(fontSize: 12)),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Save'))
                  ],
                )));
    if (accepted != true) return;
    try {
      final id = organization!['_id'].toString();
      final response = await app.api.call(
          'PATCH',
          '/api/business/organizations/${Uri.encodeComponent(id)}/tax-profile',
          {
            'country': country.text.trim().toUpperCase(),
            'currency': currency.text.trim().toUpperCase(),
            'rate': double.tryParse(rate.text) ?? -1,
            'mode': mode
          });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(response['notice']?.toString() ?? 'Tax profile saved.')));
      }
      await loadOrganizations();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> _translateBusinessText() async {
    final source = TextEditingController();
    final target = TextEditingController(text: 'Kiswahili');
    bool consent = false;
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
                  title: const Text('Translate business text'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: source,
                        minLines: 3,
                        maxLines: 6,
                        decoration: const InputDecoration(
                            labelText: 'Text to translate')),
                    TextField(
                        controller: target,
                        decoration: const InputDecoration(
                            labelText: 'Target language')),
                    CheckboxListTile(
                        value: consent,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                            'I consent to sending this text to the configured AI provider'),
                        onChanged: (value) =>
                            setDialogState(() => consent = value ?? false)),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: consent
                            ? () => Navigator.pop(dialogContext, true)
                            : null,
                        child: const Text('Translate'))
                  ],
                )));
    if (accepted != true) return;
    try {
      final id = organization!['_id'].toString();
      final response = await app.api.call('POST',
          '/api/business/organizations/${Uri.encodeComponent(id)}/translate', {
        'text': source.text,
        'targetLanguage': target.text.trim(),
        'consent': true
      });
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                  title: const Text('Translation'),
                  content: SelectableText(response['translated']?.toString() ??
                      'No translation returned.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Close'))
                  ]));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> _translateVoice() async {
    final target = TextEditingController(text: 'Kiswahili');
    bool consent = false;
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
                  title: const Text('Voice message translation'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: target,
                        decoration: const InputDecoration(
                            labelText: 'Translate speech into')),
                    CheckboxListTile(
                        value: consent,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                            'I consent to sending this audio to the configured AI provider'),
                        onChanged: (value) =>
                            setDialogState(() => consent = value ?? false)),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: consent
                            ? () => Navigator.pop(dialogContext, true)
                            : null,
                        child: const Text('Choose audio'))
                  ],
                )));
    if (accepted != true) return;
    try {
      final selected = await FilePicker.platform.pickFiles(
          type: FileType.audio, withData: true, allowMultiple: false);
      if (selected == null || selected.files.isEmpty) return;
      final file = selected.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty || bytes.length > 11 * 1024 * 1024) {
        throw const FormatException('Choose an audio file smaller than 11 MB.');
      }
      final extension = (file.extension ?? '').toLowerCase();
      final mime = switch (extension) {
        'mp3' || 'mpeg' => 'audio/mpeg',
        'm4a' || 'mp4' => 'audio/mp4',
        'wav' => 'audio/wav',
        'ogg' => 'audio/ogg',
        'webm' => 'audio/webm',
        _ => throw const FormatException(
            'Supported audio formats: MP3, M4A, WAV, OGG and WebM.'),
      };
      final id = organization!['_id'].toString();
      final response = await app.api.call(
          'POST',
          '/api/business/organizations/${Uri.encodeComponent(id)}/voice-translate',
          {
            'audioBase64': base64Encode(bytes),
            'mimeType': mime,
            'targetLanguage': target.text.trim(),
            'consent': true
          });
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                title: const Text('Voice translation'),
                content: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      const Text('Transcription',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      SelectableText(
                          response['transcription']?.toString() ?? ''),
                      const SizedBox(height: 12),
                      const Text('Translation',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      SelectableText(response['translated']?.toString() ?? ''),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Close'))
                ],
              ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> _memorySuggestions() async {
    final source = TextEditingController();
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
                title: const Text('Business Memory suggestions'),
                content: TextField(
                    controller: source,
                    autofocus: true,
                    minLines: 3,
                    maxLines: 6,
                    decoration: const InputDecoration(
                        labelText: 'Paste a conversation or business note')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Find suggestions'))
                ]));
    if (accepted != true || source.text.trim().isEmpty) return;
    try {
      final id = organization!['_id'].toString();
      final response = await app.api.call(
          'POST',
          '/api/business/organizations/${Uri.encodeComponent(id)}/memory-candidates',
          {'text': source.text});
      final candidates = List<dynamic>.from(response['candidates'] ?? []);
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                  title: const Text('Review suggestions'),
                  content: SizedBox(
                      width: 420,
                      child: candidates.isEmpty
                          ? const Text('No clear candidates found.')
                          : ListView(
                              shrinkWrap: true,
                              children: candidates
                                  .whereType<Map>()
                                  .map((item) => ListTile(
                                      title: Text(item['title']?.toString() ??
                                          'Suggestion'),
                                      subtitle: Text(
                                          '${item['type']}: ${item['description']}')))
                                  .toList())),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Close'))
                  ]));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> _sendCustomerMessage() async {
    final eligible = customers.whereType<Map>().toList();
    if (eligible.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Add a customer before sending a message.')));
      return;
    }
    String? customerId = eligible.first['_id']?.toString();
    String channel = 'whatsapp';
    bool confirmedOptIn = false;
    final message = TextEditingController();
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
                  title: const Text('Message a customer'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    DropdownButtonFormField<String>(
                        initialValue: customerId,
                        decoration:
                            const InputDecoration(labelText: 'Customer'),
                        items: eligible
                            .map((item) => DropdownMenuItem<String>(
                                value: item['_id']?.toString(),
                                child: Text(
                                    item['name']?.toString() ?? 'Customer',
                                    overflow: TextOverflow.ellipsis)))
                            .toList(),
                        onChanged: (value) =>
                            setDialogState(() => customerId = value)),
                    DropdownButtonFormField<String>(
                        initialValue: channel,
                        decoration: const InputDecoration(labelText: 'Channel'),
                        items: const [
                          DropdownMenuItem(
                              value: 'whatsapp', child: Text('WhatsApp')),
                          DropdownMenuItem(value: 'sms', child: Text('SMS'))
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => channel = value);
                          }
                        }),
                    TextField(
                        controller: message,
                        minLines: 2,
                        maxLines: 5,
                        decoration:
                            const InputDecoration(labelText: 'Message')),
                    CheckboxListTile(
                        value: confirmedOptIn,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Customer has explicitly opted in'),
                        onChanged: (value) => setDialogState(
                            () => confirmedOptIn = value ?? false)),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed:
                            confirmedOptIn && message.text.trim().isNotEmpty
                                ? () => Navigator.pop(dialogContext, true)
                                : null,
                        child: const Text('Send'))
                  ],
                )));
    if (accepted != true || customerId == null) return;
    try {
      final base =
          '/api/business/organizations/${Uri.encodeComponent(organization!['_id'].toString())}';
      await app.api.call(
          'PATCH',
          '$base/customers/${Uri.encodeComponent(customerId!)}/messaging-consent',
          {'consent': true});
      final response = await app.api.call('POST', '$base/communications/send', {
        'customerId': customerId,
        'channel': channel,
        'message': message.text.trim()
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(response['notice']?.toString() ?? 'Message submitted.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> _createScheduledWorkflow() async {
    final name = TextEditingController(text: 'Daily follow-up reminder');
    final interval = TextEditingController(text: '60');
    final actionText =
        TextEditingController(text: 'Review open customer follow-ups');
    String action = 'create_task';
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
                  title: const Text('Scheduled workflow'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: name,
                        decoration:
                            const InputDecoration(labelText: 'Workflow name')),
                    TextField(
                        controller: interval,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Repeat every minutes (5–10080)')),
                    DropdownButtonFormField<String>(
                        initialValue: action,
                        decoration: const InputDecoration(labelText: 'Action'),
                        items: const [
                          DropdownMenuItem(
                              value: 'create_task',
                              child: Text('Create follow-up task')),
                          DropdownMenuItem(
                              value: 'notify_team',
                              child: Text('Notify team in Chatify'))
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => action = value);
                          }
                        }),
                    TextField(
                        controller: actionText,
                        decoration: InputDecoration(
                            labelText: action == 'create_task'
                                ? 'Task title'
                                : 'Notification')),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Create and enable'))
                  ],
                )));
    if (accepted != true) return;
    try {
      final base =
          '/api/business/organizations/${Uri.encodeComponent(organization!['_id'].toString())}';
      final created = await app.api.call('POST', '$base/workflows', {
        'name': name.text.trim(),
        'trigger': 'schedule',
        'scheduleEveryMinutes': int.tryParse(interval.text) ?? 60,
        'actions': [
          {
            'actionType': action,
            'config': action == 'create_task'
                ? {'title': actionText.text.trim()}
                : {'message': actionText.text.trim()}
          }
        ]
      });
      final workflowId = (created['workflow'] as Map?)?['_id']?.toString();
      if (workflowId == null) {
        throw const FormatException(
            'Workflow was created but its ID was missing.');
      }
      await app.api.call(
          'POST', '$base/workflows/${Uri.encodeComponent(workflowId)}/test', {
        'sample': {'source': 'mobile setup'}
      });
      await app.api.call(
          'PATCH',
          '$base/workflows/${Uri.encodeComponent(workflowId)}',
          {'enabled': true});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Workflow enabled. Keep the backend worker running.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> _invoiceIntegration(String documentId, String action) async {
    try {
      final base =
          '/api/business/organizations/${Uri.encodeComponent(organization!['_id'].toString())}/documents/${Uri.encodeComponent(documentId)}';
      Map<String, dynamic> response;
      if (action == 'stripe' || action == 'paypal') {
        final providerRoute =
            action == 'stripe' ? 'stripe-checkout' : 'paypal-checkout';
        response = await app.api.call('POST', '$base/$providerRoute', {});
        final checkoutUrl = response['payment'] is Map
            ? (response['payment'] as Map)['checkoutUrl']?.toString()
            : null;
        if (checkoutUrl == null ||
            !await launchUrl(Uri.parse(checkoutUrl),
                mode: LaunchMode.externalApplication)) {
          if (mounted && checkoutUrl != null) {
            await showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                        title: const Text('Hosted checkout'),
                        content: SelectableText(checkoutUrl),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Close'))
                        ]));
          }
        }
      } else if (action == 'mpesa') {
        final preview = await app.api.call('GET', '$base/mpesa-fee-preview');
        final baseAmount = (preview['baseAmount'] as num?)?.toInt() ?? 0;
        final phone = TextEditingController();
        if (!mounted) return;
        final accepted = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
                    title: const Text('Review invoice M-Pesa total'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                          'Invoice balance: KSh $baseAmount\nNo Chatify transaction commission is added.'),
                      const SizedBox(height: 8),
                      const Text(
                          'Confirm the invoice balance with the customer before sending the M-Pesa prompt. Safaricom charges, if applicable, are separate.',
                          style: TextStyle(fontSize: 12)),
                      const SizedBox(height: 8),
                      TextField(
                          controller: phone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                              labelText: 'Customer M-Pesa phone')),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const Text('Confirm and send STK'))
                    ]));
        if (accepted != true) {
          phone.dispose();
          return;
        }
        response = await app.api
            .call('POST', '$base/mpesa-stk', {'phone': phone.text.trim()});
        phone.dispose();
      } else {
        response = await app.api.call('POST', '$base/etims-submit', {});
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(response['notice']?.toString() ?? 'Request submitted.')));
      }
      await loadWorkspaceData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> _showPaymentMatching(String documentId) async {
    try {
      final orgId = Uri.encodeComponent(organization!['_id'].toString());
      final path =
          '/api/business/organizations/$orgId/documents/${Uri.encodeComponent(documentId)}/payment-matching';
      final result = await app.api.call('GET', path);
      final matches = List<dynamic>.from(result['matches'] ?? []);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Payment matching · ${result['number'] ?? 'Invoice'}'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(
                      'Confirmed paid: ${result['currency'] ?? 'KES'} ${result['confirmedPaidAmount'] ?? 0}'),
                  Text(
                      'Outstanding: ${result['currency'] ?? 'KES'} ${result['outstandingAmount'] ?? 0}'),
                  const SizedBox(height: 8),
                  const Text(
                      'Confidence is a triage hint only. Unverified manual references are not proof of payment.'),
                  const Divider(),
                  if (matches.isEmpty)
                    const Text('No payment records attached to this document.'),
                  for (final match in matches.whereType<Map>())
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(match['verified'] == true
                          ? Icons.verified_outlined
                          : Icons.warning_amber_outlined),
                      title: Text(
                          '${match['status'] ?? 'unmatched'} · ${result['currency'] ?? 'KES'} ${match['amount'] ?? 0}'),
                      subtitle: Text(
                          'Confidence: ${match['confidence'] ?? 0}% · Reference: ${match['reference'] ?? 'none'}\n${match['notice'] ?? ''}'),
                    ),
                ])),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'))
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  Future<void> _shareBusinessDocument(String documentId) async {
    try {
      final orgId = Uri.encodeComponent(organization!['_id'].toString());
      final result = await app.api.call(
          'POST', '/api/business/organizations/$orgId/enterprise/shares', {
        'entityType': 'document',
        'entityId': documentId,
        'expiresInHours': 72,
      });
      final path = result['path']?.toString() ?? '';
      if (path.isEmpty || !mounted) return;
      final link = Uri.parse(app.api.base).resolve(path).toString();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Customer document link'),
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    'The customer can view this document without seeing internal notes. The link expires in 72 hours.'),
                const SizedBox(height: 8),
                SelectableText(link),
              ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close')),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Customer document link copied.')));
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy link'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Future<void> _manageDocumentDelivery(String documentId, Map item) async {
    final statuses = [
      'pending',
      'packed',
      'dispatched',
      'in_transit',
      'delivered',
      'failed',
      'returned',
      'not_required'
    ];
    String status = statuses.contains(item['deliveryStatus'])
        ? item['deliveryStatus'].toString()
        : 'pending';
    final address =
        TextEditingController(text: item['deliveryAddress']?.toString() ?? '');
    final provider =
        TextEditingController(text: item['deliveryProvider']?.toString() ?? '');
    final tracking =
        TextEditingController(text: item['trackingNumber']?.toString() ?? '');
    final notes =
        TextEditingController(text: item['deliveryNotes']?.toString() ?? '');
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
              builder: (context, setDialogState) => AlertDialog(
                title: const Text('Product delivery'),
                content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButtonFormField<String>(
                    initialValue: status,
                    decoration:
                        const InputDecoration(labelText: 'Delivery status'),
                    items: statuses
                        .map((value) => DropdownMenuItem(
                            value: value,
                            child: Text(value.replaceAll('_', ' '))))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setDialogState(() => status = value);
                    },
                  ),
                  TextField(
                      controller: address,
                      decoration:
                          const InputDecoration(labelText: 'Delivery address')),
                  TextField(
                      controller: provider,
                      decoration: const InputDecoration(
                          labelText: 'Courier / delivery provider')),
                  TextField(
                      controller: tracking,
                      decoration:
                          const InputDecoration(labelText: 'Tracking number')),
                  TextField(
                      controller: notes,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'Customer update / notes')),
                ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Save delivery')),
                ],
              ),
            ));
    if (accepted != true || !mounted) return;
    try {
      final orgId = organization!['_id'].toString();
      final response = await app.api.call(
          'PATCH',
          '/api/business/organizations/${Uri.encodeComponent(orgId)}/documents/${Uri.encodeComponent(documentId)}/delivery',
          {
            'deliveryStatus': status,
            'deliveryAddress': address.text.trim(),
            'deliveryProvider': provider.text.trim(),
            'trackingNumber': tracking.text.trim(),
            'deliveryNotes': notes.text.trim()
          });
      await loadWorkspaceData();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                response['notice']?.toString() ?? 'Delivery details saved.')));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not save delivery details: ${friendlyErrorMessage(error)}')));
    } finally {
      address.dispose();
      provider.dispose();
      tracking.dispose();
      notes.dispose();
    }
  }

  Future<void> _showDocumentActions(Map item) async {
    final type = item['type']?.toString() ?? '';
    final status = item['status']?.toString() ?? '';
    final action = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
                child: Wrap(children: [
              ListTile(
                  title: Text(item['number']?.toString() ?? 'Sales document'),
                  subtitle: Text('Status: $status')),
              if (!['draft', 'rejected', 'cancelled'].contains(status))
                ListTile(
                    leading: const Icon(Icons.link),
                    title:
                        const Text('Share customer link (expires in 72 hours)'),
                    onTap: () => Navigator.pop(context, 'share')),
              if (type == 'invoice' && status != 'draft')
                ListTile(
                    leading: const Icon(Icons.fact_check_outlined),
                    title: const Text('Review payment matching'),
                    onTap: () => Navigator.pop(context, 'matching')),
              if (status == 'draft')
                ListTile(
                    leading: const Icon(Icons.send),
                    title: const Text('Issue / send document'),
                    onTap: () => Navigator.pop(context, 'issue')),
              if (type == 'invoice' &&
                  status != 'draft' &&
                  !['paid', 'cancelled', 'rejected', 'fulfilled']
                      .contains(status))
                ListTile(
                    leading: const Icon(Icons.credit_card),
                    title: const Text('Pay online (Stripe)'),
                    onTap: () => Navigator.pop(context, 'stripe')),
              if (type == 'invoice' &&
                  status != 'draft' &&
                  !['paid', 'cancelled', 'rejected', 'fulfilled']
                      .contains(status))
                ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: const Text('Pay with PayPal'),
                    onTap: () => Navigator.pop(context, 'paypal')),
              if (type == 'invoice' &&
                  status != 'draft' &&
                  !['paid', 'cancelled', 'rejected', 'fulfilled']
                      .contains(status))
                ListTile(
                    leading: const Icon(Icons.payments),
                    title: const Text('Request M-Pesa STK payment'),
                    onTap: () => Navigator.pop(context, 'mpesa')),
              if (type == 'invoice' &&
                  status != 'draft' &&
                  !['cancelled', 'rejected'].contains(status))
                ListTile(
                    leading: const Icon(Icons.receipt_long),
                    title:
                        const Text('Submit through configured eTIMS gateway'),
                    onTap: () => Navigator.pop(context, 'etims')),
              if (type == 'order' || type == 'invoice')
                ListTile(
                    leading: const Icon(Icons.local_shipping_outlined),
                    title: const Text('Manage product delivery'),
                    subtitle: Text(
                        'Delivery: ${item['deliveryStatus'] ?? 'not_required'}'),
                    onTap: () => Navigator.pop(context, 'delivery')),
            ])));
    if (action == null) return;
    final id = item['_id']?.toString();
    if (id == null) return;
    if (action == 'share') {
      await _shareBusinessDocument(id);
      return;
    }
    if (action == 'matching') {
      await _showPaymentMatching(id);
      return;
    }
    if (action == 'delivery') {
      await _manageDocumentDelivery(id, item);
      return;
    }
    try {
      if (action == 'issue') {
        final path =
            '/api/business/organizations/${Uri.encodeComponent(organization!['_id'].toString())}/documents/${Uri.encodeComponent(id)}/status';
        await app.api.call('PATCH', path, {'status': 'sent'});
        await loadWorkspaceData();
      } else {
        await _invoiceIntegration(id, action);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  Widget toolsPanel() => ListView(padding: const EdgeInsets.all(12), children: [
        if (app.user?['role']?.toString() == 'admin')
          Card(
              child: ListTile(
            leading: const Icon(Icons.admin_panel_settings_outlined),
            title: const Text('Platform-wide tax rates'),
            subtitle: const Text(
                'Set the centrally managed tax rate for every matching workspace'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _configureGlobalTaxRates,
          )),
        // Keep the enterprise feature suite visible from the existing Business Tools panel.
        Card(
            child: ListTile(
          leading: const Icon(Icons.dashboard_customize_outlined),
          title: const Text('Enterprise workspace'),
          subtitle: const Text(
              'Handbook, approvals, customer promises, disputes, projects, incidents and global search'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => BusinessEnterprisePage(
              organizationId: organization!['_id'].toString(),
              organizationName: organization!['name']?.toString() ?? 'Business',
            ),
          )),
        )),
        Card(
            child: ListTile(
                leading: const Icon(Icons.public),
                title: const Text('Tax and currency profile'),
                subtitle:
                    const Text('Configure jurisdiction and tax treatment'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _configureTaxProfile)),
        Card(
            child: ListTile(
                leading: const Icon(Icons.translate),
                title: const Text('Translate business text'),
                subtitle: const Text('Consent-gated AI translation'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _translateBusinessText)),
        Card(
            child: ListTile(
                leading: const Icon(Icons.mic_none),
                title: const Text('Translate voice message'),
                subtitle: const Text(
                    'Transcribe and translate an audio file with consent'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _translateVoice)),
        Card(
            child: ListTile(
                leading: const Icon(Icons.psychology_alt),
                title: const Text('Business Memory suggestions'),
                subtitle: const Text(
                    'Find possible tasks, dates and payment details'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _memorySuggestions)),
        Card(
            child: ListTile(
                leading: const Icon(Icons.mark_chat_unread_outlined),
                title: const Text('Message a customer'),
                subtitle: const Text('WhatsApp / SMS; opt-in required'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _sendCustomerMessage)),
        Card(
            child: ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('Scheduled workflow'),
                subtitle:
                    const Text('Create, test and enable an allowed action'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _createScheduledWorkflow)),
        Card(
            child: ListTile(
                leading: const Icon(Icons.sync),
                title: Text('Sync offline records ($pendingOfflineCount)'),
                subtitle: syncConflicts.isEmpty
                    ? null
                    : Text('${syncConflicts.length} changes need review'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final id = organization!['_id'].toString();
                  final applied = await _flushOfflineQueue(id);
                  if (applied > 0) await loadWorkspaceData(syncPending: false);
                  if (syncConflicts.isNotEmpty && mounted) {
                    await showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                                title: const Text('Sync conflicts'),
                                content: SizedBox(
                                    width: 420,
                                    child: ListView(
                                        shrinkWrap: true,
                                        children: syncConflicts.map((entry) {
                                          final item = jsonDecode(entry) as Map;
                                          final result =
                                              item['result'] as Map? ?? {};
                                          return ListTile(
                                              title: Text(result['status']
                                                      ?.toString() ??
                                                  'Needs review'),
                                              subtitle: Text(result['error']
                                                      ?.toString() ??
                                                  result['reason']
                                                      ?.toString() ??
                                                  'Server record changed; compare versions before retrying.'));
                                        }).toList())),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child: const Text('Close'))
                                ]));
                  }
                })),
      ]);

  Widget metric(String label, dynamic value, IconData icon) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Icon(icon, size: 24),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(value?.toString() ?? '0',
                      style: Theme.of(context).textTheme.titleLarge),
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                ])),
          ]),
        ),
      );

  Future<void> _deleteBusinessRecord(Map item, String kind,
      {bool confirmed = false, bool removeLocally = false}) async {
    final id = item['_id']?.toString();
    final orgId = organization?['_id']?.toString();
    if (id == null || id.isEmpty || orgId == null || orgId.isEmpty) return;
    final key = '$kind:$id';
    if (_deletingBusinessRecords.contains(key)) return;
    final title = item['name']?.toString() ?? item['title']?.toString() ?? kind;
    if (!confirmed) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(kind == 'customers'
              ? 'Archive customer?'
              : kind == 'products or services'
                  ? 'Remove catalogue item?'
                  : 'Delete task?'),
          content: Text(kind == 'customers'
              ? 'Archive “$title” from the active customer list? Existing sales documents and financial history will be preserved.'
              : kind == 'products or services'
                  ? 'Remove “$title” from the active catalogue? Existing sales documents retain their saved item details.'
                  : 'Delete “$title” from this workspace?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(kind == 'customers' ? 'Archive' : 'Delete')),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    setState(() => _deletingBusinessRecords.add(key));
    if (removeLocally) {
      setState(() {
        (kind == 'customers'
                ? customers
                : kind == 'products or services'
                    ? catalog
                    : tasks)
            .removeWhere((row) => row is Map && row['_id']?.toString() == id);
      });
    }
    try {
      final base = '/api/business/organizations/${Uri.encodeComponent(orgId)}';
      final endpoint = kind == 'customers'
          ? '$base/customers/${Uri.encodeComponent(id)}'
          : kind == 'products or services'
              ? '$base/catalog/${Uri.encodeComponent(id)}'
              : '$base/tasks/${Uri.encodeComponent(id)}';
      await app.api.call('DELETE', endpoint);
      await loadWorkspaceData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(kind == 'customers'
              ? 'Customer archived; linked records were retained.'
              : kind == 'products or services'
                  ? 'Product removed from catalogue.'
                  : 'Task deleted.'),
        ));
      }
    } catch (error) {
      await loadWorkspaceData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Could not ${kind == 'customers' ? 'archive' : 'delete'} $title: ${friendlyErrorMessage(error)}'),
          action: SnackBarAction(
              label: 'Retry',
              onPressed: () =>
                  _deleteBusinessRecord(item, kind, confirmed: true)),
        ));
      }
    } finally {
      if (mounted) setState(() => _deletingBusinessRecords.remove(key));
    }
  }

  Widget recordList(List<dynamic> records, String kind, IconData icon) {
    if (records.isEmpty) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('No $kind yet. Use Add to create your first record.',
                  textAlign: TextAlign.center)));
    }
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: records.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, index) {
        final item = records[index];
        if (item is! Map) return const SizedBox.shrink();
        final title = item['name']?.toString() ??
            item['title']?.toString() ??
            item['number']?.toString() ??
            kind;
        final details = item['description']?.toString() ??
            item['company']?.toString() ??
            item['status']?.toString() ??
            '';
        final subtitle = item['offlinePending'] == true
            ? [details, 'Saved on this device · waiting to sync']
                .where((value) => value.isNotEmpty)
                .join(' · ')
            : details;
        final amount = item['price'] ?? item['total'];
        final images = item['images'] is List
            ? List<dynamic>.from(item['images'] as List)
            : <dynamic>[];
        final firstImage = images.isNotEmpty ? images.first.toString() : '';
        final recordId = item['_id']?.toString();
        final deletable = recordId != null &&
            ['customers', 'products or services', 'tasks'].contains(kind);
        final deleteAction = deletable
            ? IconButton(
                tooltip: kind == 'customers'
                    ? 'Archive customer'
                    : kind == 'products or services'
                        ? 'Remove catalogue product'
                        : 'Delete saved task',
                icon: _deletingBusinessRecords.contains('$kind:$recordId')
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(kind == 'customers'
                        ? Icons.archive_outlined
                        : Icons.delete_outline),
                onPressed: _deletingBusinessRecords.contains('$kind:$recordId')
                    ? null
                    : () => _deleteBusinessRecord(item, kind),
              )
            : null;
        final tile = ListTile(
          leading: firstImage.startsWith('https://')
              ? GestureDetector(
                  onTap: () => _showExpandedCatalogueImage(context, firstImage,
                      title: title),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      firstImage,
                      width: 58,
                      height: 58,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          CircleAvatar(child: Icon(icon)),
                    ),
                  ),
                )
              : CircleAvatar(child: Icon(icon)),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle:
              Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: deleteAction ??
              (amount == null
                  ? null
                  : Text('${item['currency'] ?? 'KES'} $amount')),
          onTap: kind == 'sales documents'
              ? () => _showDocumentActions(Map<String, dynamic>.from(item))
              : null,
        );
        if (deletable && _useSwipeToDelete(context)) {
          return Dismissible(
            key: ValueKey('business-$kind-$recordId'),
            direction: DismissDirection.startToEnd,
            background: Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 20),
              color: Theme.of(context).colorScheme.errorContainer,
              child: Icon(
                  kind == 'customers'
                      ? Icons.archive_outlined
                      : Icons.delete_outline,
                  color: Theme.of(context).colorScheme.onErrorContainer),
            ),
            confirmDismiss: (_) async =>
                await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: Text(kind == 'customers'
                        ? 'Archive customer?'
                        : kind == 'products or services'
                            ? 'Remove catalogue item?'
                            : 'Delete task?'),
                    content: Text(kind == 'customers'
                        ? 'Existing sales documents and financial history will be preserved.'
                        : 'This action will remove the item from this workspace.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child:
                              Text(kind == 'customers' ? 'Archive' : 'Delete')),
                    ],
                  ),
                ) ??
                false,
            onDismissed: (_) => _deleteBusinessRecord(item, kind,
                confirmed: true, removeLocally: true),
            child: tile,
          );
        }
        return tile;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null && organizations.isEmpty) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.business_outlined, size: 48),
                const SizedBox(height: 12),
                Text(error!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: loadOrganizations, child: const Text('Retry')),
              ])));
    }
    if (organization == null) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.storefront_outlined, size: 56),
                const SizedBox(height: 12),
                const SizedBox(height: 18),
                FilledButton.icon(
                    onPressed: createOrganization,
                    icon: const Icon(Icons.add_business),
                    label: const Text('Create business workspace')),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => const StoreDirectoryPage())),
                    icon: const Icon(Icons.storefront_outlined),
                    label: const Text('Browse stores and products')),
              ])));
    }
    final metrics = dashboard;
    final compactLayout = MediaQuery.sizeOf(context).width < 600;
    return DefaultTabController(
      initialIndex: widget.initialTab.clamp(0, 4).toInt(),
      length: 5,
      child: Column(children: [
        // Keep the workspace controls compact so the catalogue and customer
        // lists receive most of the available height on mobile screens.
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 38,
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: organization!['_id']?.toString(),
                    items: organizations
                        .whereType<Map>()
                        .map((item) => DropdownMenuItem<String>(
                              value: item['_id'].toString(),
                              child: Text(
                                item['name']?.toString() ?? 'Business',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (id) async {
                      if (id == null) return;
                      setState(() {
                        organization = organizations
                            .whereType<Map>()
                            .firstWhere((item) => item['_id'].toString() == id)
                            .cast<String, dynamic>();
                        loading = true;
                      });
                      await loadWorkspaceData();
                      if (mounted) setState(() => loading = false);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 2),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const StoreDirectoryPage(),
                        ),
                      ),
                      icon: const Icon(Icons.storefront_outlined, size: 17),
                      label: const Text('Browse stores'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () {
                        final slug = organization?['slug']?.toString() ?? '';
                        if (slug.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                  'This workspace has no storefront slug yet.'),
                            ),
                          );
                          return;
                        }
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => StorefrontPage(slug: slug),
                          ),
                        );
                      },
                      icon: const Icon(Icons.storefront_outlined, size: 17),
                      label: const Text('Storefront'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: saving ? null : _shareStorefrontLink,
                      icon: const Icon(Icons.share_outlined, size: 17),
                      label: const Text('Share link'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: saving ? null : _toggleStorefrontPublished,
                      icon: Icon(
                        (organization?['settings'] is Map &&
                                (organization!['settings']
                                        as Map)['storefrontPublished'] ==
                                    false)
                            ? Icons.publish_outlined
                            : Icons.visibility_off_outlined,
                        size: 17,
                      ),
                      label: Text(
                        (organization?['settings'] is Map &&
                                (organization!['settings']
                                        as Map)['storefrontPublished'] ==
                                    false)
                            ? 'Publish'
                            : 'Hide storefront',
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: _configureMpesaNumbers,
                      icon: const Icon(Icons.phone_android, size: 17),
                      label: const Text('M-Pesa'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () {
                        final id = organization?['_id']?.toString();
                        if (id == null) return;
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => MerchantPosPage(
                              organizationId: id,
                              organizationName:
                                  organization?['name']?.toString() ??
                                      'Business',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.point_of_sale_outlined, size: 17),
                      label: const Text('POS payments'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: loadOrganizations,
                      icon: const Icon(Icons.refresh, size: 17),
                      label: const Text('Refresh'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: createOrganization,
                      icon: const Icon(Icons.add_business, size: 17),
                      label: const Text('Add workspace'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        LayoutBuilder(builder: (context, constraints) {
          final metricItems = [
            metric('Customers', metrics['customers'], Icons.people_outline),
            metric('Products / services', metrics['activeCatalogItems'],
                Icons.inventory_2_outlined),
            metric('Open tasks', metrics['openTasks'], Icons.task_alt),
            metric('Open cases', metrics['openCases'],
                Icons.support_agent_outlined),
          ];
          if (compactLayout) {
            // A two-row KPI grid consumes most of the vertical space on a
            // phone before the workspace tabs can be used. Keep every KPI
            // available in a compact horizontal strip instead.
            final compactMetrics = [
              ('Customers', metrics['customers'], Icons.people_outline),
              ('Products / services', metrics['activeCatalogItems'],
                Icons.inventory_2_outlined),
              ('Open tasks', metrics['openTasks'], Icons.task_alt),
              ('Open cases', metrics['openCases'],
                Icons.support_agent_outlined),
            ];
            return SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                itemCount: compactMetrics.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final item = compactMetrics[index];
                  return SizedBox(
                    width: 148,
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          children: [
                            Icon(item.$3, size: 20,
                              color: Theme.of(context).colorScheme.primary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.$1,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.labelSmall),
                                  Text('${item.$2 ?? 0}',
                                    style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          }
          return SizedBox(
            height: 132,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: metricItems
                  .map((item) => SizedBox(width: 142, child: item))
                  .toList(growable: false),
            ),
          );
        }),
        TabBar(
          isScrollable: true,
          labelColor: Theme.of(context).colorScheme.primary,
          unselectedLabelColor: Theme.of(context).colorScheme.onSurfaceVariant,
          indicatorColor: Theme.of(context).colorScheme.primary,
          indicatorWeight: 3,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
          tabs: const [
            Tab(text: 'Catalogue'),
            Tab(text: 'Customers'),
            Tab(text: 'Sales'),
            Tab(text: 'Tasks'),
            Tab(text: 'Tools'),
          ],
        ),
        Expanded(
            child: TabBarView(children: [
          Column(children: [
            Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                    onPressed: saving ? null : () => createRecord('catalog'),
                    icon: const Icon(Icons.add),
                    label: const Text('Add product / service'))),
            Expanded(
                child: recordList(catalog, 'products or services',
                    Icons.inventory_2_outlined))
          ]),
          Column(children: [
            Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                    onPressed: saving ? null : () => createRecord('customer'),
                    icon: const Icon(Icons.add),
                    label: const Text('Add customer'))),
            Expanded(
                child: recordList(customers, 'customers', Icons.person_outline))
          ]),
          Column(children: [
            Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                    onPressed: saving ? null : () => createRecord('document'),
                    icon: const Icon(Icons.add),
                    label: const Text('Create quotation'))),
            Expanded(
                child: recordList(
                    documents, 'sales documents', Icons.receipt_long_outlined))
          ]),
          Column(children: [
            Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                    onPressed: saving ? null : () => createRecord('task'),
                    icon: const Icon(Icons.add),
                    label: const Text('Add task / follow-up'))),
            Expanded(child: recordList(tasks, 'tasks', Icons.task_alt))
          ]),
          toolsPanel(),
        ])),
        if (saving) const LinearProgressIndicator(),
        if (error != null)
          Padding(
              padding: const EdgeInsets.all(8),
              child: Text(error!,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.error))),
      ]),
    );
  }
}

// Merchant checkout for shops, supermarkets, malls, hotels and restaurants.
