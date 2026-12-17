import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

typedef OwnerDashboardApiCall = Future<Map<String, dynamic>>
    Function(String method, String path, [Map<String, dynamic>? body]);

int _count(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
T? _firstOrNull<T>(Iterable<T> values) {
  for (final value in values) {
    return value;
  }
  return null;
}

String _ownerFriendlyError(Object error) {
  final message = error.toString().toLowerCase();
  if (message.contains('socketexception') ||
      message.contains('clientexception') ||
      message.contains('failed host lookup') ||
      message.contains('connection refused') ||
      message.contains('network is unreachable') ||
      message.contains('no route to host') ||
      message.contains('connection aborted') ||
      message.contains('timeout') ||
      message.contains('timed out') ||
      message.contains('408') ||
      message.contains('handshakeexception') ||
      message.contains('failed to fetch') ||
      message.contains('connectionerror') ||
      message.contains('networkerror') ||
      message.contains('connection lost') ||
      message.contains('connection terminated') ||
      message.contains('no internet') ||
      message.contains('timed out')) {
    return 'Connect to the internet or Wi-Fi to continue.';
  }
  if (message.contains('401'))
    return 'Your session has expired. Please sign in again.';
  if (message.contains('403')) return 'You don’t have permission to do that.';
  return 'Could not complete your request. Please try again.';
}

String _idOf(dynamic value) {
  if (value is Map) return (value['_id'] ?? value['id'] ?? '').toString();
  return (value ?? '').toString();
}

class _OwnerMetricCard extends StatelessWidget {
  const _OwnerMetricCard(
      {required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: colors.onPrimaryContainer)),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                  Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant)),
                ])),
          ]),
        ));
  }
}

class _OwnerSectionHeading extends StatelessWidget {
  const _OwnerSectionHeading(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800)),
        ]),
      );
}

class _OwnerActionTile extends StatelessWidget {
  const _OwnerActionTile(
      {required this.icon, required this.title, required this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
          child: ListTile(
        leading: CircleAvatar(child: Icon(icon)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: const SizedBox.shrink(),
        trailing: const Icon(Icons.arrow_forward_ios, size: 15),
        onTap: onTap,
      ));
}

IconData _businessMetricIcon(String label) {
  switch (label) {
    case 'Customers':
      return Icons.people_alt_outlined;
    case 'Active products / services':
      return Icons.inventory_2_outlined;
    case 'Business documents':
      return Icons.receipt_long_outlined;
    case 'Open tasks':
      return Icons.task_alt_outlined;
    case 'Open support cases':
      return Icons.support_agent_outlined;
    case 'Branches':
      return Icons.store_mall_directory_outlined;
    case 'Low-stock items':
      return Icons.warning_amber_rounded;
    default:
      return Icons.insights_outlined;
  }
}

IconData _schoolMetricIcon(String label) {
  switch (label) {
    case 'Students':
      return Icons.groups_2_outlined;
    case 'Attendance records':
      return Icons.fact_check_outlined;
    case 'School members':
      return Icons.badge_outlined;
    case 'Fee balances':
      return Icons.account_balance_wallet_outlined;
    default:
      return Icons.insights_outlined;
  }
}

class SchoolOwnerDashboard extends StatefulWidget {
  const SchoolOwnerDashboard({
    super.key,
    required this.apiCall,
    required this.currentUserId,
    required this.onManage,
    this.onViewReceipts,
  });
  final OwnerDashboardApiCall apiCall;
  final String currentUserId;
  final VoidCallback onManage;
  final VoidCallback? onViewReceipts;

  @override
  State<SchoolOwnerDashboard> createState() => _SchoolOwnerDashboardState();
}

class _SchoolOwnerDashboardState extends State<SchoolOwnerDashboard> {
  List<Map<String, dynamic>> _ownedSchools = [];
  Map<String, dynamic>? _school;
  Map<String, int> _metrics = {};
  Map<String, dynamic> _billing = {};
  bool _billingLocked = false;
  bool _billingBusy = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({String? schoolId}) async {
    if (mounted)
      setState(() {
        _loading = true;
        _error = null;
      });
    try {
      final result = await widget.apiCall('GET', '/api/schools');
      final all = List<Map<String, dynamic>>.from(
        (result['schools'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e)),
      );
      final owned = all
          .where((s) => s['isOwner'] == true && s['role'] == 'admin')
          .toList();
      final selected =
          _firstOrNull(owned.where((s) => s['id'].toString() == schoolId)) ??
              (_school == null
                  ? null
                  : _firstOrNull(owned.where((s) =>
                      s['id'].toString() == _school!['id'].toString()))) ??
              (owned.isEmpty ? null : owned.first);
      if (selected == null) {
        if (mounted)
          setState(() {
            _ownedSchools = owned;
            _school = null;
            _metrics = {};
            _billing = {};
            _billingLocked = false;
            _loading = false;
          });
        return;
      }
      final id = Uri.encodeComponent(selected['id'].toString());
      final billingResult =
          await widget.apiCall('GET', '/api/workspace-billing/school/$id');
      final billing = Map<String, dynamic>.from(billingResult['billing'] ?? {});
      if (billing['locked'] == true) {
        if (mounted)
          setState(() {
            _ownedSchools = owned;
            _school = selected;
            _billing = billing;
            _billingLocked = true;
            _metrics = {};
            _loading = false;
          });
        return;
      }
      final results = await Future.wait([
        widget.apiCall('GET', '/api/schools/$id/students?page=1&limit=1'),
        widget.apiCall('GET', '/api/schools/$id/attendance?page=1&limit=1'),
        widget.apiCall('GET', '/api/schools/$id/members?page=1&limit=1'),
        widget.apiCall('GET', '/api/schools/$id/fee-balances?page=1&limit=1'),
      ]);
      if (!mounted) return;
      setState(() {
        _ownedSchools = owned;
        _school = selected;
        _billing = billing;
        _billingLocked = false;
        _metrics = {
          'Students': _count(results[0]['total']),
          'Attendance records': _count(results[1]['total']),
          'School members': _count(results[2]['total']),
          'Fee balances': _count(results[3]['total']),
        };
        _loading = false;
      });
    } catch (error) {
      if (mounted)
        setState(() {
          _error = _ownerFriendlyError(error);
          _loading = false;
        });
    }
  }

  Future<void> _payWorkspaceBilling(String billingType) async {
    final messenger = ScaffoldMessenger.of(context);
    final school = _school;
    if (school == null || _billingBusy || _loading) return;
    setState(() => _billingBusy = true);
    try {
      final id = Uri.encodeComponent(school['id'].toString());
      final checkout = await widget.apiCall(
        'POST',
        '/api/workspace-billing/school/$id/checkout',
        {'billingType': billingType},
      );
      if (checkout['paid'] == true) {
        await _load(schoolId: school['id'].toString());
        if (!messenger.mounted) return;
        messenger.showSnackBar(SnackBar(
          content:
              Text(checkout['notice']?.toString() ?? 'School billing updated.'),
        ));
        return;
      }
      final payment = Map<String, dynamic>.from(checkout['payment'] ?? {});
      final paymentId = payment['paymentId']?.toString();
      if (paymentId == null || paymentId.isEmpty) {
        throw Exception(
            'The school billing checkout did not return a payment reference.');
      }
      if (!mounted) return;
      if (payment['initiatedAt'] == null) {
        var enteredPhone = '';
        final phone = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('School workspace payment'),
            content: TextField(
              keyboardType: TextInputType.phone,
              onChanged: (value) => enteredPhone = value,
              decoration: const InputDecoration(
                labelText: 'M-Pesa phone number',
                hintText: '07XXXXXXXX or 2547XXXXXXXX',
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel')),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, enteredPhone.trim()),
                child: const Text('Continue to M-Pesa'),
              ),
            ],
          ),
        );
        if (phone == null || phone.isEmpty || !mounted) return;
        await widget.apiCall(
          'POST',
          '/api/payments/${Uri.encodeComponent(paymentId)}/initiate',
          {'phone': phone},
        );
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('M-Pesa prompt sent. Approve it on your phone.'),
          ));
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Checking your pending payment.'),
        ));
      }
      for (var attempt = 0; attempt < 20 && mounted; attempt++) {
        await Future.delayed(const Duration(seconds: 3));
        final statusResult = await widget.apiCall(
          'GET',
          '/api/payments/${Uri.encodeComponent(paymentId)}',
        );
        final current =
            Map<String, dynamic>.from(statusResult['payment'] ?? {});
        final status = current['status']?.toString().toUpperCase();
        if (status == 'SUCCESS') {
          await _load(schoolId: school['id'].toString());
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content:
                  Text('Payment confirmed. School workspace access refreshed.'),
            ));
          return;
        }
        if (status == 'FAILED' || status == 'CANCELLED') {
          throw Exception(
              'M-Pesa payment $status. Refresh billing before retrying.');
        }
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Payment pending. Check again shortly.'),
        ));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_ownerFriendlyError(error))),
        );
    } finally {
      if (mounted) setState(() => _billingBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = _school;
    return Scaffold(
      appBar: AppBar(
        title: const Text('School owner dashboard'),
        actions: [
          IconButton(
              tooltip: 'Refresh dashboard',
              onPressed: _loading ? null : () => _load(),
              icon: const Icon(Icons.refresh))
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
              12, 12, 12, MediaQuery.paddingOf(context).bottom + 20),
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Card(
                  child: ListTile(
                      leading: const Icon(Icons.error_outline),
                      title: const Text('Could not load school overview'),
                      subtitle: Text(_error!))),
            if (!_loading && _error == null && school == null) ...[
              const Card(
                  child: ListTile(
                      leading: Icon(Icons.school_outlined),
                      title: Text('No school linked'))),
              FilledButton.icon(
                  onPressed: widget.onManage,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Open school workspace')),
            ],
            if (school != null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(school['name']?.toString() ?? 'School',
                            style: Theme.of(context).textTheme.headlineSmall),
                        const SizedBox(height: 6),
                        if (_ownedSchools.length > 1) ...[
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            key: ValueKey(
                                'school-owner-selector-${school['id']}'),
                            initialValue: school['id'].toString(),
                            decoration: const InputDecoration(
                                labelText: 'Owned school'),
                            items: _ownedSchools
                                .map((s) => DropdownMenuItem<String>(
                                    value: s['id'].toString(),
                                    child: Text(
                                        s['name']?.toString() ?? 'School')))
                                .toList(),
                            onChanged: (value) {
                              if (value != null) _load(schoolId: value);
                            },
                          ),
                        ],
                      ]),
                ),
              ),
              if (_billing.isNotEmpty)
                Card(
                    child: ListTile(
                  leading: Icon(_billingLocked
                      ? Icons.lock_outline
                      : Icons.workspace_premium_outlined),
                  title: Text(_billingLocked
                      ? 'School workspace payment required'
                      : 'School workspace billing'),
                  subtitle: Text(
                      'Status: ${_billing['status'] ?? 'Unknown'} · Setup fee: ${_billing['setupFeePaid'] == true ? 'Paid' : 'Unpaid'}'),
                )),
              if (_billingLocked) ...[
                Card(
                    child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.lock_outline),
                          title: Text('School workspace is locked'),
                          subtitle: Text(
                              'Complete the required payment to restore access.'),
                        ),
                        if (_billingBusy || _loading)
                          const LinearProgressIndicator(),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _billingBusy
                              ? null
                              : () => _payWorkspaceBilling(
                                    _billing['setupFeePaid'] == true
                                        ? 'workspace_subscription'
                                        : 'workspace_setup',
                                  ),
                          icon: const Icon(Icons.payment),
                          label: Text(_billing['setupFeePaid'] == true
                              ? 'Pay monthly · KSh ${_count((_billing['prices'] as Map?)?['monthlyFee'] ?? 2500)}'
                              : 'Pay setup · KSh ${_count((_billing['prices'] as Map?)?['setupFee'] ?? 5000)}'),
                        ),
                        const SizedBox(height: 4),
                      ]),
                )),
              ],
              if (!_billingLocked) ...[
                Text('School overview',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                LayoutBuilder(builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 720 ? 4 : 2;
                  return GridView.count(
                    crossAxisCount: columns,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: 1.45,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    children: _metrics.entries
                        .map((entry) => _OwnerMetricCard(
                              label: entry.key,
                              value: entry.value.toString(),
                              icon: _schoolMetricIcon(entry.key),
                            ))
                        .toList(),
                  );
                }),
                const _OwnerSectionHeading('School operations'),
                _OwnerActionTile(
                    icon: Icons.groups_2_outlined,
                    title: 'Students & admissions',
                    onTap: widget.onManage),
                _OwnerActionTile(
                    icon: Icons.fact_check_outlined,
                    title: 'Attendance',
                    onTap: widget.onManage),
                _OwnerActionTile(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'Fees & balances',
                    onTap: widget.onManage),
                _OwnerActionTile(
                    icon: Icons.receipt_long_outlined,
                    title: 'Pupil fee receipts',
                    onTap: widget.onViewReceipts ?? widget.onManage),
                _OwnerActionTile(
                    icon: Icons.badge_outlined,
                    title: 'Staff & school members',
                    onTap: widget.onManage),
                FilledButton.icon(
                    onPressed: widget.onManage,
                    icon: const Icon(Icons.dashboard_customize_outlined),
                    label: const Text('Manage school workspace')),
              ],
            ],
          ],
        ),
      ),
    );
  }
}


class _BusinessOwnerBriefingCard extends StatelessWidget {
  const _BusinessOwnerBriefingCard({
    required this.briefing,
    required this.currency,
  });

  final dynamic briefing;
  final String currency;

  String _money(dynamic value) {
    final amount = value is num ? value.toDouble() : double.tryParse('${value}') ?? 0;
    final candidate = currency.trim().toUpperCase();
    final code = RegExp(r'^[A-Z]{3}
    return NumberFormat.currency(
      name: code,
      symbol: code == 'KES' ? 'KSh ' : '${code} ',
      decimalDigits: amount == amount.roundToDouble() ? 0 : 2,
    ).format(amount);
  }

  String _date(dynamic value) {
    final parsed = value is DateTime ? value : DateTime.tryParse('${value}');
    if (parsed == null) return 'Date not set';
    return DateFormat('EEE, d MMM · h:mm a').format(parsed.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (briefing is String) {
      final message = (briefing as String).trim();
      if (message.isEmpty) return const SizedBox.shrink();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.auto_awesome_outlined, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Owner briefing',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                ),
              ]),
              const SizedBox(height: 10),
              Text(message, style: theme.textTheme.bodyMedium?.copyWith(height: 1.45)),
            ],
          ),
        ),
      );
    }
    if (briefing is! Map) return const SizedBox.shrink();

    final data = Map<String, dynamic>.from(briefing as Map);
    final overdue = _count(data['overdueTasks']);
    final dueSoon = _count(data['tasksDueWithin24Hours']);
    final outstanding = _count(data['outstandingDocuments']);
    final unresolved = _count(data['unresolvedCases']);
    final amount = data['outstandingAmount'] is num
        ? (data['outstandingAmount'] as num).toDouble()
        : double.tryParse('${data['outstandingAmount']}') ?? 0;
    final actions = (data['nextActions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .take(5)
        .toList();
    final generatedAt = data['generatedAt'];
    final hasUrgentWork = overdue > 0 || dueSoon > 0;
    final summary = overdue > 0
        ? 'You have ${overdue} overdue ${overdue == 1 ? 'task' : 'tasks'} that need attention.'
        : dueSoon > 0
            ? '${dueSoon} ${dueSoon == 1 ? 'task is' : 'tasks are'} due within the next 24 hours.'
            : outstanding > 0
                ? '${outstanding} ${outstanding == 1 ? 'document is' : 'documents are'} awaiting payment or a response.'
                : unresolved > 0
                    ? '${unresolved} open support ${unresolved == 1 ? 'case needs' : 'cases need'} follow-up.'
                    : 'Your business is up to date. There are no urgent tasks to action.';

    Widget stat(String label, int value, IconData icon, Color tint) {
      return Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tint.withValues(alpha: 0.18)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: tint),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${value}',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  Text(label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: colors.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.auto_awesome_outlined,
                      color: colors.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Owner briefing',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800)),
                      Text(
                        generatedAt == null
                            ? 'Business activity at a glance'
                            : 'Updated ${_date(generatedAt)}',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (hasUrgentWork)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('Needs attention',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onErrorContainer,
                          fontWeight: FontWeight.w700,
                        )),
                  )
                else
                  Icon(Icons.check_circle_outline, color: colors.primary),
              ],
            ),
            const SizedBox(height: 14),
            Text(summary,
                style: theme.textTheme.bodyMedium?.copyWith(
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                )),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = (constraints.maxWidth - 8) / 2;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(width: width, child: stat('Overdue tasks', overdue, Icons.warning_amber_rounded, colors.error)),
                    SizedBox(width: width, child: stat('Due in 24 hours', dueSoon, Icons.schedule_outlined, colors.tertiary)),
                    SizedBox(width: width, child: stat('Outstanding documents', outstanding, Icons.description_outlined, colors.primary)),
                    SizedBox(width: width, child: stat('Open support cases', unresolved, Icons.support_agent_outlined, colors.secondary)),
                  ],
                );
              },
            ),
            if (amount > 0) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined, color: colors.primary),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Outstanding amount', style: theme.textTheme.bodyMedium)),
                    Text(_money(amount), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text('Next actions', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            if (actions.isEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle_outline, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('No scheduled tasks require immediate attention.',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant, height: 1.4)),
                  ),
                ],
              )
            else
              ...actions.map((action) {
                final title = action['title']?.toString().trim();
                final dueAt = DateTime.tryParse('${action['dueAt'] ?? ''}');
                final isOverdue = dueAt != null && dueAt.isBefore(DateTime.now());
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        isOverdue ? Icons.error_outline : Icons.event_outlined,
                        size: 19,
                        color: isOverdue ? colors.error : colors.primary,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title == null || title.isEmpty ? 'Untitled task' : title,
                                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                            Text(
                              '${isOverdue ? 'Overdue · ' : 'Due · '}${_date(action['dueAt'])}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: isOverdue ? colors.error : colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class BusinessOwnerDashboard extends StatefulWidget {
  const BusinessOwnerDashboard({
    super.key,
    required this.apiCall,
    required this.currentUserId,
    required this.onManage,
  });
  final OwnerDashboardApiCall apiCall;
  final String currentUserId;
  final VoidCallback onManage;

  @override
  State<BusinessOwnerDashboard> createState() => _BusinessOwnerDashboardState();
}

class _BusinessOwnerDashboardState extends State<BusinessOwnerDashboard> {
  List<Map<String, dynamic>> _owned = [];
  Map<String, dynamic>? _organization;
  Map<String, dynamic> _metrics = {};
  Map<String, dynamic> _billing = {};
  bool _billingLocked = false;
  bool _billingBusy = false;
  bool _loading = true;
  String? _error;
  int _loadSequence = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({String? organizationId}) async {
    final requestId = ++_loadSequence;
    if (mounted)
      setState(() {
        _loading = true;
        _error = null;
      });
    try {
      final response =
          await widget.apiCall('GET', '/api/business/organizations');
      if (!mounted || requestId != _loadSequence) return;
      final all = List<Map<String, dynamic>>.from(
        (response['organizations'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e)),
      );
      final owned = all
          .where((org) => _idOf(org['ownerId']) == widget.currentUserId)
          .toList();
      final selected = _firstOrNull(
              owned.where((org) => _idOf(org['_id']) == organizationId)) ??
          (_organization == null
              ? null
              : _firstOrNull(owned.where((org) =>
                  _idOf(org['_id']) == _idOf(_organization!['_id'])))) ??
          (owned.isEmpty ? null : owned.first);
      if (selected == null) {
        if (mounted)
          setState(() {
            _owned = owned;
            _organization = null;
            _metrics = {};
            _billing = {};
            _billingLocked = false;
            _loading = false;
          });
        return;
      }
      var profile = Map<String, dynamic>.from(selected);
      final id = Uri.encodeComponent(_idOf(selected['_id']));

      // Load the full editable profile before billing checks.
      try {
        final detail =
            await widget.apiCall('GET', '/api/business/organizations/$id');
        if (detail['organization'] is Map) {
          profile = {
            ...profile,
            ...Map<String, dynamic>.from(detail['organization']),
          };
        }
      } catch (_) {
        // Keep the organization-list data as a safe fallback.
      }

      final billingResult =
          await widget.apiCall('GET', '/api/workspace-billing/business/$id');
      if (!mounted || requestId != _loadSequence) return;
      final billing = Map<String, dynamic>.from(billingResult['billing'] ?? {});
      if (billing['locked'] == true) {
        if (mounted)
          setState(() {
            _owned = owned;
            _organization = profile;
            _billing = billing;
            _billingLocked = true;
            _metrics = {};
            _loading = false;
          });
        return;
      }
      final result = await widget.apiCall(
          'GET', '/api/business/organizations/$id/dashboard');
      if (!mounted || requestId != _loadSequence) return;
      setState(() {
        _owned = owned;
        _organization = profile;
        _billing = billing;
        _billingLocked = false;
        _metrics = Map<String, dynamic>.from(result['metrics'] ?? {});
        _loading = false;
      });
    } catch (error) {
      if (mounted && requestId == _loadSequence)
        setState(() {
          _error = _ownerFriendlyError(error);
          _loading = false;
        });
    }
  }

  Future<void> _editBusinessProfile() async {
    final organization = _organization;
    if (organization == null || _loading) return;

    final fields = <String, TextEditingController>{
      'name': TextEditingController(text: '${organization['name'] ?? ''}'),
      'description':
          TextEditingController(text: '${organization['description'] ?? ''}'),
      'email': TextEditingController(text: '${organization['email'] ?? ''}'),
      'phone': TextEditingController(text: '${organization['phone'] ?? ''}'),
      'website':
          TextEditingController(text: '${organization['website'] ?? ''}'),
      'country':
          TextEditingController(text: '${organization['country'] ?? ''}'),
      'currency':
          TextEditingController(text: '${organization['currency'] ?? 'KES'}'),
      'timezone': TextEditingController(
          text: '${organization['timezone'] ?? 'Africa/Nairobi'}'),
    };

    const industries = <String>[
      'retail',
      'wholesale',
      'consulting',
      'tourism',
      'hospitality',
      'logistics',
      'construction',
      'salon',
      'education',
      'agriculture',
      'real_estate',
      'health_admin',
      'legal',
      'automotive',
      'events',
      'other',
    ];
    var industry = '${organization['industry'] ?? 'other'}';
    if (!industries.contains(industry)) industry = 'other';
    var saving = false;

    try {
      final result = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Edit business profile'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: fields['name'],
                      decoration: const InputDecoration(
                        labelText: 'Business name *',
                      ),
                    ),
                    TextField(
                      controller: fields['description'],
                      maxLines: 3,
                      decoration:
                          const InputDecoration(labelText: 'Description'),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: industry,
                      decoration: const InputDecoration(labelText: 'Industry'),
                      items: industries
                          .map((value) => DropdownMenuItem(
                                value: value,
                                child: Text(value.replaceAll('_', ' ')),
                              ))
                          .toList(),
                      onChanged: saving
                          ? null
                          : (value) {
                              if (value != null) {
                                setDialogState(() => industry = value);
                              }
                            },
                    ),
                    TextField(
                      controller: fields['email'],
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                    TextField(
                      controller: fields['phone'],
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                    TextField(
                      controller: fields['website'],
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(labelText: 'Website'),
                    ),
                    TextField(
                      controller: fields['country'],
                      decoration: const InputDecoration(labelText: 'Country'),
                    ),
                    TextField(
                      controller: fields['currency'],
                      decoration: const InputDecoration(labelText: 'Currency'),
                    ),
                    TextField(
                      controller: fields['timezone'],
                      decoration: const InputDecoration(labelText: 'Timezone'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving
                    ? null
                    : () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        final name = fields['name']!.text.trim();
                        if (name.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Business name is required.')),
                          );
                          return;
                        }
                        setDialogState(() => saving = true);
                        try {
                          final id =
                              Uri.encodeComponent(_idOf(organization['_id']));
                          final payload = <String, dynamic>{
                            for (final key in fields.keys)
                              key: fields[key]!.text.trim(),
                            'industry': industry,
                          };
                          final response = await widget.apiCall(
                            'PATCH',
                            '/api/business/organizations/$id',
                            payload,
                          );
                          if (!mounted || !dialogContext.mounted) return;
                          final updated = response['organization'] is Map
                              ? Map<String, dynamic>.from(
                                  response['organization'])
                              : <String, dynamic>{};
                          setState(() {
                            _organization = {
                              ...organization,
                              ...payload,
                              ...updated,
                            };
                            _owned = _owned.map((org) {
                              if (_idOf(org['_id']) !=
                                  _idOf(organization['_id'])) {
                                return org;
                              }
                              return {
                                ...org,
                                ...payload,
                                ...updated,
                              };
                            }).toList();
                          });
                          Navigator.of(dialogContext).pop(true);
                        } catch (error) {
                          if (dialogContext.mounted) {
                            setDialogState(() => saving = false);
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              SnackBar(
                                content: Text('Profile update failed: ${_ownerFriendlyError(error)}'),
                              ),
                            );
                          }
                        }
                      },
                icon: saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined),
                label: Text(saving ? 'Saving…' : 'Save profile'),
              ),
            ],
          ),
        ),
      );
      if (result == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Business profile updated.')),
        );
      }
    } finally {
      for (final controller in fields.values) {
        controller.dispose();
      }
    }
  }

  Widget _profileLine(String label, dynamic value) {
    final text = value?.toString().trim() ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(label,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(child: Text(text.isEmpty ? 'Not provided' : text)),
        ],
      ),
    );
  }

  Future<void> _payWorkspaceBilling(String billingType) async {
    final messenger = ScaffoldMessenger.of(context);
    final organization = _organization;
    if (organization == null || _billingBusy || _loading) return;
    final approval =
        (organization['approvalStatus'] ?? 'APPROVED').toString().toUpperCase();
    if (approval != 'APPROVED') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Workspace payment becomes available after platform approval.'),
      ));
      return;
    }
    setState(() => _billingBusy = true);
    try {
      final id = Uri.encodeComponent(_idOf(organization['_id']));
      final checkout = await widget.apiCall(
        'POST',
        '/api/workspace-billing/business/$id/checkout',
        {'billingType': billingType},
      );
      if (checkout['paid'] == true) {
        await _load(organizationId: _idOf(organization['_id']));
        if (!messenger.mounted) return;
        messenger.showSnackBar(SnackBar(
          content: Text(
              checkout['notice']?.toString() ?? 'Business billing updated.'),
        ));
        return;
      }
      final payment = Map<String, dynamic>.from(checkout['payment'] ?? {});
      final paymentId = payment['paymentId']?.toString();
      if (paymentId == null || paymentId.isEmpty) {
        throw Exception(
            'The billing checkout did not return a payment reference.');
      }
      if (!mounted) return;
      if (payment['initiatedAt'] == null) {
        var enteredPhone = '';
        final phone = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Business workspace payment'),
            content: TextField(
              keyboardType: TextInputType.phone,
              onChanged: (value) => enteredPhone = value,
              decoration: const InputDecoration(
                labelText: 'M-Pesa phone number',
                hintText: '07XXXXXXXX or 2547XXXXXXXX',
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel')),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, enteredPhone.trim()),
                child: const Text('Continue to M-Pesa'),
              ),
            ],
          ),
        );
        if (phone == null || phone.isEmpty || !mounted) return;
        await widget.apiCall(
          'POST',
          '/api/payments/${Uri.encodeComponent(paymentId)}/initiate',
          {'phone': phone},
        );
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('M-Pesa prompt sent. Approve it on your phone.'),
          ));
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Checking your pending payment.'),
        ));
      }
      for (var attempt = 0; attempt < 20 && mounted; attempt++) {
        await Future.delayed(const Duration(seconds: 3));
        final statusResult = await widget.apiCall(
          'GET',
          '/api/payments/${Uri.encodeComponent(paymentId)}',
        );
        final current =
            Map<String, dynamic>.from(statusResult['payment'] ?? {});
        final status = current['status']?.toString().toUpperCase();
        if (status == 'SUCCESS') {
          await _load(organizationId: _idOf(organization['_id']));
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Payment confirmed. Business workspace access refreshed.'),
            ));
          return;
        }
        if (status == 'FAILED' || status == 'CANCELLED') {
          throw Exception(
              'M-Pesa payment $status. Refresh billing before retrying.');
        }
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Payment pending. Check again shortly.'),
        ));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_ownerFriendlyError(error))),
        );
    } finally {
      if (mounted) setState(() => _billingBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final organization = _organization;
    final values = <String, dynamic>{
      'Customers': _metrics['customers'] ?? 0,
      'Active products / services': _metrics['activeCatalogItems'] ?? 0,
      'Business documents': _metrics['documents'] ?? 0,
      'Open tasks': _metrics['openTasks'] ?? 0,
      'Open support cases': _metrics['openCases'] ?? 0,
      'Branches': (organization?['branches'] as List?)?.length ?? 0,
      'Low-stock items': _metrics['lowStockCount'] ??
          (_metrics['lowStockItems'] as List?)?.length ?? 0,
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('Business owner dashboard'),
        actions: [
          IconButton(
              tooltip: 'Refresh dashboard',
              onPressed: _loading ? null : () => _load(),
              icon: const Icon(Icons.refresh))
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Card(
                  child: ListTile(
                      leading: const Icon(Icons.error_outline),
                      title: const Text('Could not load business overview'),
                      subtitle: Text(_error!))),
            if (!_loading && _error == null && organization == null) ...[
              const Card(
                  child: ListTile(
                      leading: Icon(Icons.business_outlined),
                      title: Text('No business linked'))),
              FilledButton.icon(
                  onPressed: widget.onManage,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Open business workspace')),
            ],
            if (organization != null) ...[
              Card(
                  child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(organization['name']?.toString() ?? 'Business',
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 6),
                      Text(
                          'Industry: ${organization['industry'] ?? 'Not set'}'),
                      Text(
                          'Currency: ${organization['currency'] ?? 'Not set'}'),
                      if (_owned.length > 1) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: ValueKey(
                              'business-owner-selector-${_idOf(organization['_id'])}'),
                          initialValue: _idOf(organization['_id']),
                          decoration: const InputDecoration(
                              labelText: 'Owned business'),
                          items: _owned
                              .map((org) => DropdownMenuItem<String>(
                                  value: _idOf(org['_id']),
                                  child: Text(
                                      org['name']?.toString() ?? 'Business')))
                              .toList(),
                          onChanged: (value) {
                            if (value != null) _load(organizationId: value);
                          },
                        ),
                      ],
                    ]),
              )),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.business_outlined),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text('Business profile',
                                style: Theme.of(context).textTheme.titleLarge),
                          ),
                          IconButton(
                            tooltip: 'Edit business profile',
                            onPressed: _loading ? null : _editBusinessProfile,
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(organization['description']
                                  ?.toString()
                                  .trim()
                                  .isNotEmpty ==
                              true
                          ? organization['description'].toString()
                          : 'No description provided'),
                      const Divider(),
                      _profileLine('Email', organization['email']),
                      _profileLine('Phone', organization['phone']),
                      _profileLine('Website', organization['website']),
                      _profileLine('Country', organization['country']),
                      _profileLine('Currency', organization['currency']),
                      _profileLine('Timezone', organization['timezone']),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _loading ? null : _editBusinessProfile,
                        icon: const Icon(Icons.edit),
                        label: const Text('Edit business profile'),
                      ),
                    ],
                  ),
                ),
              ),
              if (_billing.isNotEmpty) ...[
                Card(
                    child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Icon(_billingLocked
                              ? Icons.lock_outline
                              : Icons.workspace_premium_outlined),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text('Business workspace billing',
                                  style:
                                      Theme.of(context).textTheme.titleMedium)),
                          if (_billingBusy || _loading)
                            const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2)),
                        ]),
                        const SizedBox(height: 6),
                        Text(
                            'Status: ${_billing['status'] ?? 'Unknown'} · Setup fee: ${_billing['setupFeePaid'] == true ? 'Paid' : 'Unpaid'}'),
                        if (organization['approvalStatus']
                                ?.toString()
                                .toUpperCase() ==
                            'PENDING')
                          const Text('Awaiting approval.'),
                        if (organization['approvalStatus']
                                ?.toString()
                                .toUpperCase() ==
                            'REJECTED')
                          const Text('Application rejected.'),
                        if (_billingLocked &&
                            organization['approvalStatus']
                                    ?.toString()
                                    .toUpperCase() ==
                                'APPROVED') ...[
                          const SizedBox(height: 8),
                          Text(_billing['setupFeePaid'] == true
                              ? 'The monthly workspace subscription must be paid before business operations unlock.'
                              : 'The one-time setup fee must be confirmed before business operations unlock.'),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: _billingBusy
                                ? null
                                : () => _payWorkspaceBilling(
                                    _billing['setupFeePaid'] == true
                                        ? 'workspace_subscription'
                                        : 'workspace_setup'),
                            icon: const Icon(Icons.payment),
                            label: Text(_billing['setupFeePaid'] == true
                                ? 'Pay monthly · KSh ${_count((_billing['prices'] as Map?)?['monthlyFee'] ?? 500)}'
                                : 'Pay setup · KSh ${_count((_billing['prices'] as Map?)?['setupFee'] ?? 1000)}'),
                          ),
                        ],
                      ]),
                )),
              ],
              if (_billingLocked) ...[
                const Card(
                    child: ListTile(
                  leading: Icon(Icons.lock_outline),
                  title: Text('Business operations are locked'),
                  subtitle:
                      Text('Complete the required payment to restore access.'),
                )),
                FilledButton.icon(
                    onPressed: widget.onManage,
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open business workspace')),
              ],
              if (!_billingLocked) ...[
                Text('Business overview',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                LayoutBuilder(builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 900
                      ? 4
                      : constraints.maxWidth >= 560
                          ? 3
                          : 2;
                  return GridView.count(
                    crossAxisCount: columns,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: constraints.maxWidth < 400 ? 1.35 : 1.55,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    children: values.entries
                        .map((entry) => _OwnerMetricCard(
                              label: entry.key,
                              value: _count(entry.value).toString(),
                              icon: _businessMetricIcon(entry.key),
                            ))
                        .toList(),
                  );
                }),
                const _OwnerSectionHeading('Operational focus'),
                if (_metrics['briefing'] is Map ||
                    (_metrics['briefing'] is String &&
                        (_metrics['briefing'] as String).trim().isNotEmpty))
                  _BusinessOwnerBriefingCard(
                    briefing: _metrics['briefing'],
                    currency: organization['currency']?.toString() ?? 'KES',
                  ),
                if ((_metrics['lowStockItems'] as List? ?? const []).isNotEmpty)
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  const Icon(Icons.inventory_2_outlined),
                                  const SizedBox(width: 8),
                                  Expanded(
                                      child: Text('Low-stock watchlist',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium
                                              ?.copyWith(
                                                  fontWeight:
                                                      FontWeight.w700))),
                                  Text(
                                      '${(_metrics['lowStockItems'] as List).length}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium)
                                ]),
                                const SizedBox(height: 8),
                                ...(_metrics['lowStockItems'] as List)
                                    .whereType<Map>()
                                    .take(5)
                                    .map((item) => ListTile(
                                          dense: true,
                                          contentPadding: EdgeInsets.zero,
                                          leading: const Icon(
                                              Icons.warning_amber_rounded),
                                          title: Text(
                                              (item['name'] ?? 'Unnamed item')
                                                  .toString()),
                                          subtitle: Text(
                                              'Stock: ${item['stock'] ?? '—'} · Reorder level: ${item['lowStockAt'] ?? '—'}'),
                                        )),
                              ]))),
                if ((_metrics['lowStockItems'] as List? ?? const []).isEmpty)
                  const Card(
                      child: ListTile(
                          leading: Icon(Icons.check_circle_outline),
                          title: Text('No low-stock alerts'))),
                const _OwnerSectionHeading('Manage your business'),
                _OwnerActionTile(
                    icon: Icons.point_of_sale_outlined,
                    title: 'Sales & documents',
                    onTap: widget.onManage),
                _OwnerActionTile(
                    icon: Icons.people_alt_outlined,
                    title: 'Customers',
                    onTap: widget.onManage),
                _OwnerActionTile(
                    icon: Icons.inventory_2_outlined,
                    title: 'Products & stock',
                    onTap: widget.onManage),
                _OwnerActionTile(
                    icon: Icons.task_alt_outlined,
                    title: 'Tasks & support cases',
                    onTap: widget.onManage),
                FilledButton.icon(
                    onPressed: widget.onManage,
                    icon: const Icon(Icons.dashboard_customize_outlined),
                    label: const Text('Manage business workspace')),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
).hasMatch(candidate) ? candidate : 'KES';
    return NumberFormat.currency(
      name: code,
      symbol: code == 'KES' ? 'KSh ' : '${code} ',
      decimalDigits: amount == amount.roundToDouble() ? 0 : 2,
    ).format(amount);
  }

  String _date(dynamic value) {
    final parsed = value is DateTime ? value : DateTime.tryParse('${value}');
    if (parsed == null) return 'Date not set';
    return DateFormat('EEE, d MMM · h:mm a').format(parsed.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (briefing is String) {
      final message = (briefing as String).trim();
      if (message.isEmpty) return const SizedBox.shrink();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.auto_awesome_outlined, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Owner briefing',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                ),
              ]),
              const SizedBox(height: 10),
              Text(message, style: theme.textTheme.bodyMedium?.copyWith(height: 1.45)),
            ],
          ),
        ),
      );
    }
    if (briefing is! Map) return const SizedBox.shrink();

    final data = Map<String, dynamic>.from(briefing as Map);
    final overdue = _count(data['overdueTasks']);
    final dueSoon = _count(data['tasksDueWithin24Hours']);
    final outstanding = _count(data['outstandingDocuments']);
    final unresolved = _count(data['unresolvedCases']);
    final amount = data['outstandingAmount'] is num
        ? (data['outstandingAmount'] as num).toDouble()
        : double.tryParse('${data['outstandingAmount']}') ?? 0;
    final actions = (data['nextActions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .take(5)
        .toList();
    final generatedAt = data['generatedAt'];
    final hasUrgentWork = overdue > 0 || dueSoon > 0;
    final summary = overdue > 0
        ? 'You have ${overdue} overdue ${overdue == 1 ? 'task' : 'tasks'} that need attention.'
        : dueSoon > 0
            ? '${dueSoon} ${dueSoon == 1 ? 'task is' : 'tasks are'} due within the next 24 hours.'
            : outstanding > 0
                ? '${outstanding} ${outstanding == 1 ? 'document is' : 'documents are'} awaiting payment or a response.'
                : unresolved > 0
                    ? '${unresolved} open support ${unresolved == 1 ? 'case needs' : 'cases need'} follow-up.'
                    : 'Your business is up to date. There are no urgent tasks to action.';

    Widget stat(String label, int value, IconData icon, Color tint) {
      return Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tint.withValues(alpha: 0.18)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: tint),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${value}',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  Text(label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: colors.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.auto_awesome_outlined,
                      color: colors.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Owner briefing',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800)),
                      Text(
                        generatedAt == null
                            ? 'Business activity at a glance'
                            : 'Updated ${_date(generatedAt)}',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (hasUrgentWork)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('Needs attention',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onErrorContainer,
                          fontWeight: FontWeight.w700,
                        )),
                  )
                else
                  Icon(Icons.check_circle_outline, color: colors.primary),
              ],
            ),
            const SizedBox(height: 14),
            Text(summary,
                style: theme.textTheme.bodyMedium?.copyWith(
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                )),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = (constraints.maxWidth - 8) / 2;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(width: width, child: stat('Overdue tasks', overdue, Icons.warning_amber_rounded, colors.error)),
                    SizedBox(width: width, child: stat('Due in 24 hours', dueSoon, Icons.schedule_outlined, colors.tertiary)),
                    SizedBox(width: width, child: stat('Outstanding documents', outstanding, Icons.description_outlined, colors.primary)),
                    SizedBox(width: width, child: stat('Open support cases', unresolved, Icons.support_agent_outlined, colors.secondary)),
                  ],
                );
              },
            ),
            if (amount > 0) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined, color: colors.primary),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Outstanding amount', style: theme.textTheme.bodyMedium)),
                    Text(_money(amount), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text('Next actions', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            if (actions.isEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle_outline, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('No scheduled tasks require immediate attention.',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant, height: 1.4)),
                  ),
                ],
              )
            else
              ...actions.map((action) {
                final title = action['title']?.toString().trim();
                final dueAt = DateTime.tryParse('${action['dueAt'] ?? ''}');
                final isOverdue = dueAt != null && dueAt.isBefore(DateTime.now());
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        isOverdue ? Icons.error_outline : Icons.event_outlined,
                        size: 19,
                        color: isOverdue ? colors.error : colors.primary,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title == null || title.isEmpty ? 'Untitled task' : title,
                                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                            Text(
                              '${isOverdue ? 'Overdue · ' : 'Due · '}${_date(action['dueAt'])}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: isOverdue ? colors.error : colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class BusinessOwnerDashboard extends StatefulWidget {
  const BusinessOwnerDashboard({
    super.key,
    required this.apiCall,
    required this.currentUserId,
    required this.onManage,
  });
  final OwnerDashboardApiCall apiCall;
  final String currentUserId;
  final VoidCallback onManage;

  @override
  State<BusinessOwnerDashboard> createState() => _BusinessOwnerDashboardState();
}

class _BusinessOwnerDashboardState extends State<BusinessOwnerDashboard> {
  List<Map<String, dynamic>> _owned = [];
  Map<String, dynamic>? _organization;
  Map<String, dynamic> _metrics = {};
  Map<String, dynamic> _billing = {};
  bool _billingLocked = false;
  bool _billingBusy = false;
  bool _loading = true;
  String? _error;
  int _loadSequence = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({String? organizationId}) async {
    final requestId = ++_loadSequence;
    if (mounted)
      setState(() {
        _loading = true;
        _error = null;
      });
    try {
      final response =
          await widget.apiCall('GET', '/api/business/organizations');
      if (!mounted || requestId != _loadSequence) return;
      final all = List<Map<String, dynamic>>.from(
        (response['organizations'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e)),
      );
      final owned = all
          .where((org) => _idOf(org['ownerId']) == widget.currentUserId)
          .toList();
      final selected = _firstOrNull(
              owned.where((org) => _idOf(org['_id']) == organizationId)) ??
          (_organization == null
              ? null
              : _firstOrNull(owned.where((org) =>
                  _idOf(org['_id']) == _idOf(_organization!['_id'])))) ??
          (owned.isEmpty ? null : owned.first);
      if (selected == null) {
        if (mounted)
          setState(() {
            _owned = owned;
            _organization = null;
            _metrics = {};
            _billing = {};
            _billingLocked = false;
            _loading = false;
          });
        return;
      }
      var profile = Map<String, dynamic>.from(selected);
      final id = Uri.encodeComponent(_idOf(selected['_id']));

      // Load the full editable profile before billing checks.
      try {
        final detail =
            await widget.apiCall('GET', '/api/business/organizations/$id');
        if (detail['organization'] is Map) {
          profile = {
            ...profile,
            ...Map<String, dynamic>.from(detail['organization']),
          };
        }
      } catch (_) {
        // Keep the organization-list data as a safe fallback.
      }

      final billingResult =
          await widget.apiCall('GET', '/api/workspace-billing/business/$id');
      if (!mounted || requestId != _loadSequence) return;
      final billing = Map<String, dynamic>.from(billingResult['billing'] ?? {});
      if (billing['locked'] == true) {
        if (mounted)
          setState(() {
            _owned = owned;
            _organization = profile;
            _billing = billing;
            _billingLocked = true;
            _metrics = {};
            _loading = false;
          });
        return;
      }
      final result = await widget.apiCall(
          'GET', '/api/business/organizations/$id/dashboard');
      if (!mounted || requestId != _loadSequence) return;
      setState(() {
        _owned = owned;
        _organization = profile;
        _billing = billing;
        _billingLocked = false;
        _metrics = Map<String, dynamic>.from(result['metrics'] ?? {});
        _loading = false;
      });
    } catch (error) {
      if (mounted && requestId == _loadSequence)
        setState(() {
          _error = _ownerFriendlyError(error);
          _loading = false;
        });
    }
  }

  Future<void> _editBusinessProfile() async {
    final organization = _organization;
    if (organization == null || _loading) return;

    final fields = <String, TextEditingController>{
      'name': TextEditingController(text: '${organization['name'] ?? ''}'),
      'description':
          TextEditingController(text: '${organization['description'] ?? ''}'),
      'email': TextEditingController(text: '${organization['email'] ?? ''}'),
      'phone': TextEditingController(text: '${organization['phone'] ?? ''}'),
      'website':
          TextEditingController(text: '${organization['website'] ?? ''}'),
      'country':
          TextEditingController(text: '${organization['country'] ?? ''}'),
      'currency':
          TextEditingController(text: '${organization['currency'] ?? 'KES'}'),
      'timezone': TextEditingController(
          text: '${organization['timezone'] ?? 'Africa/Nairobi'}'),
    };

    const industries = <String>[
      'retail',
      'wholesale',
      'consulting',
      'tourism',
      'hospitality',
      'logistics',
      'construction',
      'salon',
      'education',
      'agriculture',
      'real_estate',
      'health_admin',
      'legal',
      'automotive',
      'events',
      'other',
    ];
    var industry = '${organization['industry'] ?? 'other'}';
    if (!industries.contains(industry)) industry = 'other';
    var saving = false;

    try {
      final result = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Edit business profile'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: fields['name'],
                      decoration: const InputDecoration(
                        labelText: 'Business name *',
                      ),
                    ),
                    TextField(
                      controller: fields['description'],
                      maxLines: 3,
                      decoration:
                          const InputDecoration(labelText: 'Description'),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: industry,
                      decoration: const InputDecoration(labelText: 'Industry'),
                      items: industries
                          .map((value) => DropdownMenuItem(
                                value: value,
                                child: Text(value.replaceAll('_', ' ')),
                              ))
                          .toList(),
                      onChanged: saving
                          ? null
                          : (value) {
                              if (value != null) {
                                setDialogState(() => industry = value);
                              }
                            },
                    ),
                    TextField(
                      controller: fields['email'],
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                    TextField(
                      controller: fields['phone'],
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                    TextField(
                      controller: fields['website'],
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(labelText: 'Website'),
                    ),
                    TextField(
                      controller: fields['country'],
                      decoration: const InputDecoration(labelText: 'Country'),
                    ),
                    TextField(
                      controller: fields['currency'],
                      decoration: const InputDecoration(labelText: 'Currency'),
                    ),
                    TextField(
                      controller: fields['timezone'],
                      decoration: const InputDecoration(labelText: 'Timezone'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving
                    ? null
                    : () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        final name = fields['name']!.text.trim();
                        if (name.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Business name is required.')),
                          );
                          return;
                        }
                        setDialogState(() => saving = true);
                        try {
                          final id =
                              Uri.encodeComponent(_idOf(organization['_id']));
                          final payload = <String, dynamic>{
                            for (final key in fields.keys)
                              key: fields[key]!.text.trim(),
                            'industry': industry,
                          };
                          final response = await widget.apiCall(
                            'PATCH',
                            '/api/business/organizations/$id',
                            payload,
                          );
                          if (!mounted || !dialogContext.mounted) return;
                          final updated = response['organization'] is Map
                              ? Map<String, dynamic>.from(
                                  response['organization'])
                              : <String, dynamic>{};
                          setState(() {
                            _organization = {
                              ...organization,
                              ...payload,
                              ...updated,
                            };
                            _owned = _owned.map((org) {
                              if (_idOf(org['_id']) !=
                                  _idOf(organization['_id'])) {
                                return org;
                              }
                              return {
                                ...org,
                                ...payload,
                                ...updated,
                              };
                            }).toList();
                          });
                          Navigator.of(dialogContext).pop(true);
                        } catch (error) {
                          if (dialogContext.mounted) {
                            setDialogState(() => saving = false);
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              SnackBar(
                                content: Text('Profile update failed: ${_ownerFriendlyError(error)}'),
                              ),
                            );
                          }
                        }
                      },
                icon: saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined),
                label: Text(saving ? 'Saving…' : 'Save profile'),
              ),
            ],
          ),
        ),
      );
      if (result == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Business profile updated.')),
        );
      }
    } finally {
      for (final controller in fields.values) {
        controller.dispose();
      }
    }
  }

  Widget _profileLine(String label, dynamic value) {
    final text = value?.toString().trim() ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(label,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(child: Text(text.isEmpty ? 'Not provided' : text)),
        ],
      ),
    );
  }

  Future<void> _payWorkspaceBilling(String billingType) async {
    final messenger = ScaffoldMessenger.of(context);
    final organization = _organization;
    if (organization == null || _billingBusy || _loading) return;
    final approval =
        (organization['approvalStatus'] ?? 'APPROVED').toString().toUpperCase();
    if (approval != 'APPROVED') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Workspace payment becomes available after platform approval.'),
      ));
      return;
    }
    setState(() => _billingBusy = true);
    try {
      final id = Uri.encodeComponent(_idOf(organization['_id']));
      final checkout = await widget.apiCall(
        'POST',
        '/api/workspace-billing/business/$id/checkout',
        {'billingType': billingType},
      );
      if (checkout['paid'] == true) {
        await _load(organizationId: _idOf(organization['_id']));
        if (!messenger.mounted) return;
        messenger.showSnackBar(SnackBar(
          content: Text(
              checkout['notice']?.toString() ?? 'Business billing updated.'),
        ));
        return;
      }
      final payment = Map<String, dynamic>.from(checkout['payment'] ?? {});
      final paymentId = payment['paymentId']?.toString();
      if (paymentId == null || paymentId.isEmpty) {
        throw Exception(
            'The billing checkout did not return a payment reference.');
      }
      if (!mounted) return;
      if (payment['initiatedAt'] == null) {
        var enteredPhone = '';
        final phone = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Business workspace payment'),
            content: TextField(
              keyboardType: TextInputType.phone,
              onChanged: (value) => enteredPhone = value,
              decoration: const InputDecoration(
                labelText: 'M-Pesa phone number',
                hintText: '07XXXXXXXX or 2547XXXXXXXX',
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel')),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, enteredPhone.trim()),
                child: const Text('Continue to M-Pesa'),
              ),
            ],
          ),
        );
        if (phone == null || phone.isEmpty || !mounted) return;
        await widget.apiCall(
          'POST',
          '/api/payments/${Uri.encodeComponent(paymentId)}/initiate',
          {'phone': phone},
        );
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('M-Pesa prompt sent. Approve it on your phone.'),
          ));
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Checking your pending payment.'),
        ));
      }
      for (var attempt = 0; attempt < 20 && mounted; attempt++) {
        await Future.delayed(const Duration(seconds: 3));
        final statusResult = await widget.apiCall(
          'GET',
          '/api/payments/${Uri.encodeComponent(paymentId)}',
        );
        final current =
            Map<String, dynamic>.from(statusResult['payment'] ?? {});
        final status = current['status']?.toString().toUpperCase();
        if (status == 'SUCCESS') {
          await _load(organizationId: _idOf(organization['_id']));
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Payment confirmed. Business workspace access refreshed.'),
            ));
          return;
        }
        if (status == 'FAILED' || status == 'CANCELLED') {
          throw Exception(
              'M-Pesa payment $status. Refresh billing before retrying.');
        }
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Payment pending. Check again shortly.'),
        ));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_ownerFriendlyError(error))),
        );
    } finally {
      if (mounted) setState(() => _billingBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final organization = _organization;
    final values = <String, dynamic>{
      'Customers': _metrics['customers'] ?? 0,
      'Active products / services': _metrics['activeCatalogItems'] ?? 0,
      'Business documents': _metrics['documents'] ?? 0,
      'Open tasks': _metrics['openTasks'] ?? 0,
      'Open support cases': _metrics['openCases'] ?? 0,
      'Branches': (organization?['branches'] as List?)?.length ?? 0,
      'Low-stock items': _metrics['lowStockCount'] ??
          (_metrics['lowStockItems'] as List?)?.length ?? 0,
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('Business owner dashboard'),
        actions: [
          IconButton(
              tooltip: 'Refresh dashboard',
              onPressed: _loading ? null : () => _load(),
              icon: const Icon(Icons.refresh))
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Card(
                  child: ListTile(
                      leading: const Icon(Icons.error_outline),
                      title: const Text('Could not load business overview'),
                      subtitle: Text(_error!))),
            if (!_loading && _error == null && organization == null) ...[
              const Card(
                  child: ListTile(
                      leading: Icon(Icons.business_outlined),
                      title: Text('No business linked'))),
              FilledButton.icon(
                  onPressed: widget.onManage,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Open business workspace')),
            ],
            if (organization != null) ...[
              Card(
                  child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(organization['name']?.toString() ?? 'Business',
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 6),
                      Text(
                          'Industry: ${organization['industry'] ?? 'Not set'}'),
                      Text(
                          'Currency: ${organization['currency'] ?? 'Not set'}'),
                      if (_owned.length > 1) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: ValueKey(
                              'business-owner-selector-${_idOf(organization['_id'])}'),
                          initialValue: _idOf(organization['_id']),
                          decoration: const InputDecoration(
                              labelText: 'Owned business'),
                          items: _owned
                              .map((org) => DropdownMenuItem<String>(
                                  value: _idOf(org['_id']),
                                  child: Text(
                                      org['name']?.toString() ?? 'Business')))
                              .toList(),
                          onChanged: (value) {
                            if (value != null) _load(organizationId: value);
                          },
                        ),
                      ],
                    ]),
              )),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.business_outlined),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text('Business profile',
                                style: Theme.of(context).textTheme.titleLarge),
                          ),
                          IconButton(
                            tooltip: 'Edit business profile',
                            onPressed: _loading ? null : _editBusinessProfile,
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(organization['description']
                                  ?.toString()
                                  .trim()
                                  .isNotEmpty ==
                              true
                          ? organization['description'].toString()
                          : 'No description provided'),
                      const Divider(),
                      _profileLine('Email', organization['email']),
                      _profileLine('Phone', organization['phone']),
                      _profileLine('Website', organization['website']),
                      _profileLine('Country', organization['country']),
                      _profileLine('Currency', organization['currency']),
                      _profileLine('Timezone', organization['timezone']),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _loading ? null : _editBusinessProfile,
                        icon: const Icon(Icons.edit),
                        label: const Text('Edit business profile'),
                      ),
                    ],
                  ),
                ),
              ),
              if (_billing.isNotEmpty) ...[
                Card(
                    child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Icon(_billingLocked
                              ? Icons.lock_outline
                              : Icons.workspace_premium_outlined),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text('Business workspace billing',
                                  style:
                                      Theme.of(context).textTheme.titleMedium)),
                          if (_billingBusy || _loading)
                            const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2)),
                        ]),
                        const SizedBox(height: 6),
                        Text(
                            'Status: ${_billing['status'] ?? 'Unknown'} · Setup fee: ${_billing['setupFeePaid'] == true ? 'Paid' : 'Unpaid'}'),
                        if (organization['approvalStatus']
                                ?.toString()
                                .toUpperCase() ==
                            'PENDING')
                          const Text('Awaiting approval.'),
                        if (organization['approvalStatus']
                                ?.toString()
                                .toUpperCase() ==
                            'REJECTED')
                          const Text('Application rejected.'),
                        if (_billingLocked &&
                            organization['approvalStatus']
                                    ?.toString()
                                    .toUpperCase() ==
                                'APPROVED') ...[
                          const SizedBox(height: 8),
                          Text(_billing['setupFeePaid'] == true
                              ? 'The monthly workspace subscription must be paid before business operations unlock.'
                              : 'The one-time setup fee must be confirmed before business operations unlock.'),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: _billingBusy
                                ? null
                                : () => _payWorkspaceBilling(
                                    _billing['setupFeePaid'] == true
                                        ? 'workspace_subscription'
                                        : 'workspace_setup'),
                            icon: const Icon(Icons.payment),
                            label: Text(_billing['setupFeePaid'] == true
                                ? 'Pay monthly · KSh ${_count((_billing['prices'] as Map?)?['monthlyFee'] ?? 500)}'
                                : 'Pay setup · KSh ${_count((_billing['prices'] as Map?)?['setupFee'] ?? 1000)}'),
                          ),
                        ],
                      ]),
                )),
              ],
              if (_billingLocked) ...[
                const Card(
                    child: ListTile(
                  leading: Icon(Icons.lock_outline),
                  title: Text('Business operations are locked'),
                  subtitle:
                      Text('Complete the required payment to restore access.'),
                )),
                FilledButton.icon(
                    onPressed: widget.onManage,
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open business workspace')),
              ],
              if (!_billingLocked) ...[
                Text('Business overview',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                LayoutBuilder(builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 900
                      ? 4
                      : constraints.maxWidth >= 560
                          ? 3
                          : 2;
                  return GridView.count(
                    crossAxisCount: columns,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: constraints.maxWidth < 400 ? 1.35 : 1.55,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    children: values.entries
                        .map((entry) => _OwnerMetricCard(
                              label: entry.key,
                              value: _count(entry.value).toString(),
                              icon: _businessMetricIcon(entry.key),
                            ))
                        .toList(),
                  );
                }),
                const _OwnerSectionHeading('Operational focus'),
                if (_metrics['briefing'] is Map ||
                    (_metrics['briefing'] is String &&
                        (_metrics['briefing'] as String).trim().isNotEmpty))
                  _BusinessOwnerBriefingCard(
                    briefing: _metrics['briefing'],
                    currency: organization['currency']?.toString() ?? 'KES',
                  ),
                if ((_metrics['lowStockItems'] as List? ?? const []).isNotEmpty)
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  const Icon(Icons.inventory_2_outlined),
                                  const SizedBox(width: 8),
                                  Expanded(
                                      child: Text('Low-stock watchlist',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium
                                              ?.copyWith(
                                                  fontWeight:
                                                      FontWeight.w700))),
                                  Text(
                                      '${(_metrics['lowStockItems'] as List).length}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium)
                                ]),
                                const SizedBox(height: 8),
                                ...(_metrics['lowStockItems'] as List)
                                    .whereType<Map>()
                                    .take(5)
                                    .map((item) => ListTile(
                                          dense: true,
                                          contentPadding: EdgeInsets.zero,
                                          leading: const Icon(
                                              Icons.warning_amber_rounded),
                                          title: Text(
                                              (item['name'] ?? 'Unnamed item')
                                                  .toString()),
                                          subtitle: Text(
                                              'Stock: ${item['stock'] ?? '—'} · Reorder level: ${item['lowStockAt'] ?? '—'}'),
                                        )),
                              ]))),
                if ((_metrics['lowStockItems'] as List? ?? const []).isEmpty)
                  const Card(
                      child: ListTile(
                          leading: Icon(Icons.check_circle_outline),
                          title: Text('No low-stock alerts'))),
                const _OwnerSectionHeading('Manage your business'),
                _OwnerActionTile(
                    icon: Icons.point_of_sale_outlined,
                    title: 'Sales & documents',
                    onTap: widget.onManage),
                _OwnerActionTile(
                    icon: Icons.people_alt_outlined,
                    title: 'Customers',
                    onTap: widget.onManage),
                _OwnerActionTile(
                    icon: Icons.inventory_2_outlined,
                    title: 'Products & stock',
                    onTap: widget.onManage),
                _OwnerActionTile(
                    icon: Icons.task_alt_outlined,
                    title: 'Tasks & support cases',
                    onTap: widget.onManage),
                FilledButton.icon(
                    onPressed: widget.onManage,
                    icon: const Icon(Icons.dashboard_customize_outlined),
                    label: const Text('Manage business workspace')),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
