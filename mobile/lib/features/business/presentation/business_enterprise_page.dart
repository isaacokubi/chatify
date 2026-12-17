part of '../../../main.dart';

class BusinessEnterprisePage extends StatefulWidget {
  const BusinessEnterprisePage(
      {super.key,
      required this.organizationId,
      required this.organizationName});
  final String organizationId;
  final String organizationName;

  @override
  State<BusinessEnterprisePage> createState() => _BusinessEnterprisePageState();
}

class _BusinessEnterprisePageState extends State<BusinessEnterprisePage> {
  Map<String, dynamic> overview = {}, readiness = {}, usage = {}, settings = {};
  List<dynamic> records = [], searchResults = [];
  bool loading = true, saving = false, searching = false;
  String typeFilter = 'all';
  String query = '';
  String? error;
  AppState get app => context.read<AppState>();
  String get base =>
      '/api/business/organizations/${Uri.encodeComponent(widget.organizationId)}/enterprise';

  static const recordTypes = <String, String>{
    'handbook': 'Company handbook / procedure',
    'notification': 'Team notification',
    'approval': 'Approval request',
    'refund_case': 'Refund case',
    'credit_profile': 'Customer credit profile',
    'project_room': 'Customer project room',
    'supplier_quote': 'Supplier quotation',
    'service_policy': 'Service guarantee / policy',
    'delivery_proof': 'Delivery / collection proof',
    'dispute': 'Dispute resolution',
    'consent_record': 'Consent record',
    'support_case': 'Support / complaint case',
    'incident': 'Incident report',
    'integration': 'Integration record',
    'migration_job': 'Data import / migration',
    'recovery_plan': 'Recovery plan',
    'promise': 'Customer / supplier promise',
    'response_target': 'Response-time target',
    'subscription_note': 'Subscription / billing note',
    'financial_close': 'Financial period close',
    'supplier_comparison': 'Supplier comparison',
    'customer_portal': 'Customer self-service portal',
    'reputation_review': 'Transaction-linked review',
    'service_recovery': 'Service recovery plan',
  };

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (mounted) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final results = await Future.wait([
        app.api.call('GET', '$base/overview'),
        app.api.call('GET', '$base/records?limit=100'),
        app.api.call('GET', '$base/readiness'),
        app.api.call('GET', '$base/usage'),
        app.api.call('GET', '$base/settings'),
      ]);
      overview = Map<String, dynamic>.from(results[0]);
      records = List<dynamic>.from(results[1]['records'] ?? []);
      readiness = Map<String, dynamic>.from(results[2]);
      usage = Map<String, dynamic>.from(results[3]);
      settings = Map<String, dynamic>.from(results[4]);
      if (mounted) setState(() {});
    } catch (e) {
      error = friendlyErrorMessage(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  List<dynamic> get visibleRecords {
    final q = query.trim().toLowerCase();
    return records.where((item) {
      if (item is! Map) return false;
      if (typeFilter != 'all' && item['type'] != typeFilter) return false;
      if (q.isEmpty) return true;
      return '${item['title'] ?? ''} ${item['description'] ?? ''} ${item['status'] ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();
  }

  Future<void> searchAll() async {
    final q = query.trim();
    if (q.length < 2) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Enter at least two characters to search all business records.')));
      }
      return;
    }
    setState(() => searching = true);
    try {
      final response = await app.api.call('GET',
          '/api/business/organizations/${Uri.encodeComponent(widget.organizationId)}/search?q=${Uri.encodeQueryComponent(q)}');
      searchResults = List<dynamic>.from(response['results'] ?? []);
      if (mounted) setState(() {});
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Search results for "$q"'),
          content: SizedBox(
            width: 480,
            child: searchResults.isEmpty
                ? const Text(
                    'No matching customers, products, invoices, tasks or enterprise records found in this workspace.')
                : ListView(
                    shrinkWrap: true,
                    children: searchResults
                        .map((item) => ListTile(
                              leading: const Icon(Icons.search),
                              title: Text(item['title']?.toString() ??
                                  'Business record'),
                              subtitle: Text(
                                  '${item['type'] ?? 'record'} · ${item['status'] ?? item['subtitle'] ?? ''}'),
                            ))
                        .toList(),
                  ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'))
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  Future<void> configureEnterpriseSettings() async {
    final targets = settings['serviceTargets'] is Map
        ? Map<String, dynamic>.from(settings['serviceTargets'])
        : <String, dynamic>{};
    final credit = settings['creditPolicy'] is Map
        ? Map<String, dynamic>.from(settings['creditPolicy'])
        : <String, dynamic>{};
    final firstResponse = TextEditingController(
        text: (targets['firstResponseMinutes'] ?? 15).toString());
    final escalation = TextEditingController(
        text: (targets['escalationMinutes'] ?? 60).toString());
    final terms = TextEditingController(
        text: (credit['defaultTermsDays'] ?? 0).toString());
    final threshold = TextEditingController(
        text: (credit['approvalRequiredAbove'] ?? 0).toString());
    final creditEnabled = ValueNotifier<bool>(credit['enabled'] == true);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Service and credit controls'),
        content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: firstResponse,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'First response target (minutes)')),
          TextField(
              controller: escalation,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Escalation target (minutes)')),
          const Divider(height: 24),
          ValueListenableBuilder<bool>(
              valueListenable: creditEnabled,
              builder: (_, value, __) => SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable customer credit policy'),
                    value: value,
                    onChanged: (next) => creditEnabled.value = next,
                  )),
          TextField(
              controller: terms,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Default payment terms (days, 0–365)')),
          TextField(
              controller: threshold,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText:
                      'Require approval above (amount, 0 disables threshold)')),
        ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save controls')),
        ],
      ),
    );
    if (accepted != true) return;
    final first = int.tryParse(firstResponse.text) ?? 0;
    final escalate = int.tryParse(escalation.text) ?? 0;
    final termsDays = int.tryParse(terms.text) ?? -1;
    final approvalAmount = double.tryParse(threshold.text) ?? -1;
    if (first < 1 ||
        escalate < first ||
        termsDays < 0 ||
        termsDays > 365 ||
        approvalAmount < 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Check the response targets, credit terms and approval threshold.')));
      }
      return;
    }
    setState(() => saving = true);
    try {
      await app.api.call('PATCH', '$base/settings', {
        'serviceTargets': {
          'firstResponseMinutes': first,
          'escalationMinutes': escalate
        },
        'creditPolicy': {
          'enabled': creditEnabled.value,
          'defaultTermsDays': termsDays,
          'approvalRequiredAbove': approvalAmount
        },
      });
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Service and credit settings saved.')));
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

  Future<void> downloadBusinessArchive() async {
    setState(() => saving = true);
    try {
      final token = app.api.token;
      if (token == null || token.isEmpty) {
        throw Exception('Sign in again before exporting business records.');
      }
      final orgId = Uri.encodeComponent(widget.organizationId);
      final uri =
          Uri.parse('${app.api.base}/api/business/organizations/$orgId/export');
      final response = await app.api.client.get(uri, headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json'
      });
      if (response.statusCode != 200) {
        throw Exception(
            'Business archive export failed with status ${response.statusCode}. Manager permissions may be required.');
      }
      await FileSaver.instance.saveFile(
        name: 'chatify-business-archive',
        bytes: response.bodyBytes,
        fileExtension: 'json',
        mimeType: MimeType.json,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Full business archive exported. Keep it in a secure location.')));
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

  Future<void> downloadEnterpriseExport() async {
    setState(() => saving = true);
    try {
      final token = app.api.token;
      if (token == null || token.isEmpty) {
        throw Exception('Sign in again before exporting business records.');
      }
      final uri = Uri.parse('${app.api.base}$base/export');
      final response = await app.api.client.get(uri,
          headers: {'Authorization': 'Bearer $token', 'Accept': 'text/csv'});
      if (response.statusCode != 200) {
        throw Exception(
            'Export failed with status ${response.statusCode}. Check your finance or manager permissions.');
      }
      await FileSaver.instance.saveFile(
        name: 'chatify-business-records',
        bytes: response.bodyBytes,
        fileExtension: 'csv',
        mimeType: MimeType.csv,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Business records CSV exported.')));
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

  Future<void> closeFinancialPeriod() async {
    final now = DateTime.now();
    final startDate = TextEditingController(
        text: DateTime(now.year, now.month, 1)
            .toIso8601String()
            .substring(0, 10));
    final endDate = TextEditingController(
        text: now
            .add(const Duration(days: 1))
            .toIso8601String()
            .substring(0, 10));
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Close financial period'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
              'Creates an immutable snapshot of invoices created between the start date and the exclusive end date.'),
          TextField(
              controller: startDate,
              decoration:
                  const InputDecoration(labelText: 'Start date (YYYY-MM-DD)')),
          TextField(
              controller: endDate,
              decoration: const InputDecoration(
                  labelText: 'End date, exclusive (YYYY-MM-DD)')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Close period')),
        ],
      ),
    );
    if (accepted != true) return;
    final start = DateTime.tryParse(startDate.text.trim());
    final end = DateTime.tryParse(endDate.text.trim());
    if (start == null || end == null || !start.isBefore(end)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Enter valid dates; the end date must be after the start date.')));
      }
      return;
    }
    setState(() => saving = true);
    try {
      final result =
          await app.api.call('POST', '$base/financial-periods/close', {
        'periodStart': '${startDate.text.trim()}T00:00:00.000Z',
        'periodEnd': '${endDate.text.trim()}T00:00:00.000Z',
      });
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(result['notice']?.toString() ??
                'Financial period snapshot created.')));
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

  Future<void> createRecord() async {
    final title = TextEditingController();
    final description = TextEditingController();
    final type = ValueNotifier<String>('handbook');
    final priority = ValueNotifier<String>('normal');
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create enterprise record'),
        content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          ValueListenableBuilder<String>(
              valueListenable: type,
              builder: (_, value, __) => DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: value,
                    decoration: const InputDecoration(labelText: 'Record type'),
                    items: recordTypes.entries
                        .where((entry) => entry.key != 'financial_close')
                        .map((entry) => DropdownMenuItem(
                            value: entry.key, child: Text(entry.value)))
                        .toList(),
                    onChanged: (next) {
                      if (next != null) type.value = next;
                    },
                  )),
          const SizedBox(height: 8),
          TextField(
              controller: title,
              autofocus: true,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Title')),
          TextField(
              controller: description,
              maxLines: 3,
              maxLength: 6000,
              decoration: const InputDecoration(labelText: 'Details / reason')),
          ValueListenableBuilder<String>(
              valueListenable: priority,
              builder: (_, value, __) => DropdownButtonFormField<String>(
                    initialValue: value,
                    decoration: const InputDecoration(labelText: 'Priority'),
                    items: const [
                      DropdownMenuItem(value: 'low', child: Text('Low')),
                      DropdownMenuItem(value: 'normal', child: Text('Normal')),
                      DropdownMenuItem(value: 'high', child: Text('High')),
                      DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                    ],
                    onChanged: (next) {
                      if (next != null) priority.value = next;
                    },
                  )),
        ])),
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
    if (accepted != true || title.text.trim().isEmpty) return;
    setState(() => saving = true);
    try {
      await app.api.call('POST', '$base/records', {
        'type': type.value,
        'title': title.text.trim(),
        'description': description.text.trim(),
        'priority': priority.value,
      });
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Enterprise record created.')));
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

  Future<void> createCustomerShare(Map<String, dynamic> item) async {
    try {
      final result = await app.api.call('POST', '$base/shares', {
        'entityType': 'enterprise_record',
        'entityId': item['_id']?.toString() ?? '',
        'expiresInHours': 72,
      });
      final path = result['path']?.toString() ?? '';
      if (path.isEmpty || !mounted) return;
      final link = Uri.parse(app.api.base).resolve(path).toString();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Secure customer link'),
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    'This link expires in 72 hours. Share it only with the intended customer.'),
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
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Customer link copied.')));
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

  Future<void> runAction(Map<String, dynamic> item, String action) async {
    final id = Uri.encodeComponent(item['_id']?.toString() ?? '');
    if (id.isEmpty) return;
    try {
      if (action == 'acknowledge') {
        await app.api.call('POST', '$base/records/$id/acknowledge', {});
      } else if (action == 'approve' || action == 'reject') {
        final reason = TextEditingController();
        if (action == 'reject') {
          final accepted = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                    title: const Text('Reason for rejection'),
                    content: TextField(
                        controller: reason,
                        maxLines: 3,
                        decoration: const InputDecoration(
                            labelText: 'Required reason')),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const Text('Reject request')),
                    ],
                  ));
          if (accepted != true || reason.text.trim().isEmpty) return;
        }
        await app.api.call('POST', '$base/records/$id/decision', {
          'decision': action == 'approve' ? 'approved' : 'rejected',
          'reason': reason.text.trim()
        });
      } else {
        await app.api.call('POST', '$base/records/$id/resolve',
            {'resolution': 'Resolved from Chatify Business'});
      }
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final counts = overview['counts'] is Map
        ? Map<String, dynamic>.from(overview['counts'])
        : <String, dynamic>{};
    final business = overview['business'] is Map
        ? Map<String, dynamic>.from(overview['business'])
        : <String, dynamic>{};
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.organizationName,
            maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
              tooltip: 'Refresh enterprise workspace',
              onPressed: load,
              icon: const Icon(Icons.refresh)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: saving ? null : createRecord,
        icon: const Icon(Icons.add),
        label: const Text('Add record'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(
                  child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                            onPressed: load, child: const Text('Retry')),
                      ])))
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                      children: [
                        Text('Business command centre',
                            style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 4),
                        const SizedBox(height: 12),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          _enterpriseMetric('Customers',
                              business['customers'] ?? 0, Icons.people_outline),
                          _enterpriseMetric(
                              'Active products',
                              business['activeCatalogItems'] ?? 0,
                              Icons.inventory_2_outlined),
                          _enterpriseMetric('Open tasks',
                              business['openTasks'] ?? 0, Icons.task_alt),
                          _enterpriseMetric(
                              'Open cases',
                              business['openCases'] ?? 0,
                              Icons.support_agent_outlined),
                          _enterpriseMetric(
                              'Overdue records',
                              overview['overdueEnterpriseRecords'] ?? 0,
                              Icons.warning_amber_outlined),
                        ]),
                        const SizedBox(height: 16),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      'Setup readiness: ${readiness['complete'] ?? 0}/${readiness['total'] ?? 0}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  const SizedBox(height: 8),
                                  for (final check
                                      in (readiness['checks'] as List? ??
                                              const [])
                                          .whereType<Map>())
                                    ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(check['complete'] == true
                                          ? Icons.check_circle_outline
                                          : Icons.radio_button_unchecked),
                                      title: Text(check['label']?.toString() ??
                                          'Setup step'),
                                      trailing: Text(check['complete'] == true
                                          ? 'Ready'
                                          : 'Incomplete'),
                                    ),
                                ]),
                          ),
                        ),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Plan and usage',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  Text(
                                      'Plan: ${usage['plan'] ?? settings['plan'] ?? 'free'}'),
                                  Text(
                                      'Staff: ${(usage['usage'] as Map?)?['members'] ?? 1} · Customers: ${(usage['usage'] as Map?)?['customers'] ?? 0} · Catalogue items: ${(usage['usage'] as Map?)?['catalogItems'] ?? 0}'),
                                  Text(
                                      'Response target: ${(settings['serviceTargets'] as Map?)?['firstResponseMinutes'] ?? 15} minutes · Escalation: ${(settings['serviceTargets'] as Map?)?['escalationMinutes'] ?? 60} minutes'),
                                  Text(
                                      'Credit policy: ${(settings['creditPolicy'] as Map?)?['enabled'] == true ? 'Enabled' : 'Disabled'}'),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: saving
                                          ? null
                                          : configureEnterpriseSettings,
                                      icon: const Icon(Icons.tune),
                                      label: const Text(
                                          'Configure response and credit controls'),
                                    ),
                                  ),
                                ]),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text('Enterprise modules',
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final entry in recordTypes.entries)
                            Chip(
                                avatar: const Icon(Icons.checklist, size: 16),
                                label: Text(
                                    '${entry.value}: ${counts[entry.key] ?? 0}')),
                        ]),
                        const SizedBox(height: 16),
                        TextField(
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            labelText: 'Search business records',
                            helperText:
                                'Type to filter this list, or use the search icon for customers, products, invoices, tasks and cases.',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: 'Search all business data',
                              onPressed: searching ? null : searchAll,
                              icon: searching
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.manage_search),
                            ),
                          ),
                          onChanged: (value) => setState(() => query = value),
                          onSubmitted: (_) => searchAll(),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: typeFilter,
                          decoration: const InputDecoration(
                              labelText: 'Filter by module',
                              border: OutlineInputBorder()),
                          items: [
                            const DropdownMenuItem(
                                value: 'all',
                                child: Text('All enterprise records')),
                            ...recordTypes.entries.map((entry) =>
                                DropdownMenuItem(
                                    value: entry.key,
                                    child: Text(entry.value))),
                          ],
                          onChanged: (value) =>
                              setState(() => typeFilter = value ?? 'all'),
                        ),
                        const SizedBox(height: 8),
                        Row(children: [
                          Expanded(
                              child: Text('Records (${visibleRecords.length})',
                                  style:
                                      Theme.of(context).textTheme.titleMedium)),
                          TextButton.icon(
                            onPressed: saving ? null : downloadEnterpriseExport,
                            icon: const Icon(Icons.file_download_outlined),
                            label: const Text('Export CSV'),
                          ),
                        ]),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: saving ? null : closeFinancialPeriod,
                            icon: const Icon(Icons.lock_clock_outlined),
                            label: const Text('Close financial period'),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: saving ? null : downloadBusinessArchive,
                            icon: const Icon(Icons.backup_outlined),
                            label: const Text(
                                'Export full business archive (JSON)'),
                          ),
                        ),
                        if (visibleRecords.isEmpty)
                          const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                  'No matching records yet. Add a handbook, approval request, project room, promise, support case or other enterprise record.',
                                  textAlign: TextAlign.center)),
                        for (final item in visibleRecords.whereType<Map>())
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: CircleAvatar(
                                          child: Icon(item['priority'] ==
                                                  'urgent'
                                              ? Icons.priority_high
                                              : Icons
                                                  .business_center_outlined)),
                                      title: Text(item['title']?.toString() ??
                                          'Business record'),
                                      subtitle: Text(
                                          _enterpriseRecordSubtitle(
                                              Map<String, dynamic>.from(item)),
                                          maxLines: 4,
                                          overflow: TextOverflow.ellipsis),
                                    ),
                                    Wrap(spacing: 8, children: [
                                      if (item['type'] == 'handbook' ||
                                          item['type'] == 'service_policy')
                                        OutlinedButton.icon(
                                            onPressed: () => runAction(
                                                Map<String, dynamic>.from(item),
                                                'acknowledge'),
                                            icon: const Icon(
                                                Icons.fact_check_outlined),
                                            label: const Text('Acknowledge')),
                                      if ([
                                        'project_room',
                                        'customer_portal',
                                        'service_policy',
                                        'delivery_proof'
                                      ].contains(item['type']))
                                        OutlinedButton.icon(
                                          onPressed: () => createCustomerShare(
                                              Map<String, dynamic>.from(item)),
                                          icon: const Icon(Icons.link),
                                          label:
                                              const Text('Share with customer'),
                                        ),
                                      if (item['status'] == 'pending' &&
                                          [
                                            'approval',
                                            'refund_case',
                                            'credit_profile',
                                            'dispute'
                                          ].contains(item['type'])) ...[
                                        OutlinedButton.icon(
                                            onPressed: () => runAction(
                                                Map<String, dynamic>.from(item),
                                                'reject'),
                                            icon: const Icon(Icons.close),
                                            label: const Text('Reject')),
                                        FilledButton.tonalIcon(
                                            onPressed: () => runAction(
                                                Map<String, dynamic>.from(item),
                                                'approve'),
                                            icon: const Icon(Icons.check),
                                            label: const Text('Approve')),
                                      ],
                                      if (![
                                        'closed',
                                        'cancelled',
                                        'resolved',
                                        'approved',
                                        'rejected'
                                      ].contains(item['status']))
                                        TextButton.icon(
                                            onPressed: () => runAction(
                                                Map<String, dynamic>.from(item),
                                                'resolve'),
                                            icon: const Icon(Icons.done_all),
                                            label: const Text('Resolve')),
                                    ]),
                                  ]),
                            ),
                          ),
                        const SizedBox(height: 16),
                        Text('Payment and security reminder',
                            style: Theme.of(context).textTheme.titleMedium),
                        const Text(
                            'A payment screenshot, manually typed reference or accepted checkout request is not proof of receipt. Only verified provider callbacks or authorized reconciliation can confirm money received.'),
                      ]),
                ),
    );
  }

  String _enterpriseRecordSubtitle(Map<String, dynamic> item) {
    final type = item['type']?.toString() ?? '';
    final status = item['status']?.toString() ?? 'open';
    final priority = item['priority']?.toString() ?? 'normal';
    final description = item['description']?.toString() ?? '';
    if (type == 'financial_close' && item['payload'] is Map) {
      final payload = Map<String, dynamic>.from(item['payload'] as Map);
      final org = overview['organization'] is Map
          ? Map<String, dynamic>.from(overview['organization'])
          : <String, dynamic>{};
      final currency = org['currency']?.toString() ?? 'KES';
      return 'Closed snapshot · ${payload['invoiceCount'] ?? 0} invoices\n'
          'Invoiced: $currency ${payload['invoicedTotal'] ?? 0} · Verified receipts in period: $currency ${payload['confirmedPaidTotal'] ?? 0}\n'
          'Outstanding at period end: $currency ${payload['outstandingTotal'] ?? 0}';
    }
    return '${recordTypes[type] ?? type} · $status · $priority\n$description';
  }

  Widget _enterpriseMetric(String label, dynamic value, IconData icon) =>
      SizedBox(
        width: 150,
        child: Card(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Icon(icon, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(value.toString(),
                            style: Theme.of(context).textTheme.titleLarge),
                        Text(label,
                            style: Theme.of(context).textTheme.bodySmall),
                      ])),
                ]))),
      );
}
