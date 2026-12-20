part of '../../../main.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

enum _AdminSection { overview, approvals, people, payments, billing }

class _AdminDashboardState extends State<AdminDashboard> {
  Map<String, dynamic> overview = {};
  Map<String, dynamic> platformStatus = {};
  List<dynamic> users = [],
      payments = [],
      schoolApprovals = [],
      businessApprovals = [];
  bool approvalsLoading = false;
  String? approvalsError;
  List<dynamic> workspaceBillingRows = [];
  bool workspaceBillingRowsLoading = false;
  String? workspaceBillingRowsError;
  List<dynamic> backupRows = [];
  bool backupsLoading = false, backupActionRunning = false;
  String? backupsError;
  bool backupDirectoryConfigured = false,
      restoreConfigured = false,
      backupToolConfigured = false;
  bool loading = true,
      usersLoading = false,
      paymentsLoading = false,
      statusLoading = false;
  String? error;
  String userQuery = '', paymentStatus = '';
  String? statusError;
  Map<String, dynamic> feeWalletSettings = {};
  bool feeWalletLoading = false,
      feeWalletSaving = false,
      feeWalletEnabled = true;
  String feeWalletType = 'mpesa_phone';
  final TextEditingController feeRateController =
      TextEditingController(text: '0.5');
  final TextEditingController feeWalletPhoneController =
      TextEditingController();
  final TextEditingController feePaybillController = TextEditingController();
  final TextEditingController feeTillController = TextEditingController();
  final TextEditingController feeAccountReferenceController =
      TextEditingController(text: 'CHATIFY-FEE');
  Map<String, dynamic> workspaceBillingSettings = {};
  bool workspaceBillingSettingsLoading = false,
      workspaceBillingSettingsSaving = false;
  final TextEditingController businessSetupFeeController =
      TextEditingController(text: '1000');
  final TextEditingController businessMonthlyFeeController =
      TextEditingController(text: '500');
  final TextEditingController schoolSetupFeeController =
      TextEditingController(text: '5000');
  final TextEditingController schoolMonthlyFeeController =
      TextEditingController(text: '2500');
  final TextEditingController billingGraceDaysController =
      TextEditingController(text: '3');
  int userPage = 1, paymentPage = 1, userTotal = 0, paymentTotal = 0;
  DateTime? refreshedAt;
  _AdminSection section = _AdminSection.overview;
  final TextEditingController searchController = TextEditingController();
  Api get api => context.read<AppState>().api;

  Future<void> loadOverview() async {
    if (mounted && overview.isEmpty) setState(() => loading = true);
    try {
      final result = await api.call('GET', '/api/admin/overview');
      if (!mounted) return;
      setState(() {
        overview = Map<String, dynamic>.from(result['stats'] ?? {});
        users = List<dynamic>.from(result['recentUsers'] ?? []);
        payments = List<dynamic>.from(result['recentPayments'] ?? []);
        userTotal = result['userTotal'] is num
            ? (result['userTotal'] as num).toInt()
            : userTotal;
        refreshedAt = DateTime.now();
        error = null;
        loading = false;
      });
    } catch (e) {
      if (mounted)
        setState(() {
          error = friendlyErrorMessage(e);
          loading = false;
        });
    }
  }

  Future<void> loadPlatformStatus() async {
    if (mounted) setState(() => statusLoading = true);
    try {
      final result = await api.publicStatus();
      if (!mounted) return;
      setState(() {
        platformStatus = result;
        statusError = null;
      });
    } catch (e) {
      if (mounted)
        setState(() {
          statusError = friendlyErrorMessage(e);
        });
    } finally {
      if (mounted) setState(() => statusLoading = false);
    }
  }

  Future<void> refreshDashboard() async {
    await loadOverview();
    if (!mounted) return;
    await Future.wait([loadUsers(), loadPayments(), loadPlatformStatus()]);
  }

  Future<void> loadUsers() async {
    if (mounted) setState(() => usersLoading = true);
    try {
      final query = userQuery.trim();
      final path = '/api/admin/users?page=$userPage&limit=20' +
          (query.isEmpty ? '' : '&q=' + Uri.encodeQueryComponent(query));
      final result = await api.call('GET', path);
      if (mounted)
        setState(() {
          users = List<dynamic>.from(result['users'] ?? []);
          userTotal = (result['total'] as num?)?.toInt() ?? users.length;
        });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(friendlyErrorMessage(e,
              fallback: 'Could not load users. Please try again.'))));
    } finally {
      if (mounted) setState(() => usersLoading = false);
    }
  }

  Future<void> loadPayments() async {
    if (mounted) setState(() => paymentsLoading = true);
    try {
      final path = '/api/admin/payments?page=$paymentPage&limit=20' +
          (paymentStatus.isEmpty ? '' : '&status=' + paymentStatus);
      final result = await api.call('GET', path);
      if (mounted)
        setState(() {
          payments = List<dynamic>.from(result['payments'] ?? []);
          paymentTotal = (result['total'] as num?)?.toInt() ?? payments.length;
        });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(friendlyErrorMessage(e,
              fallback: 'Could not load payments. Please try again.'))));
    } finally {
      if (mounted) setState(() => paymentsLoading = false);
    }
  }

  Future<void> reviewUncertainPayment(Map<String, dynamic> payment) async {
    final receipt = TextEditingController();
    final evidence = TextEditingController();
    final reason = TextEditingController();
    final transactionAt = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Review uncertain M-Pesa attempt'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Payment ${payment['paymentId']} · KES ${payment['amount']}'),
            const SizedBox(height: 8),
            const Text(
                'Check the Daraja portal or Safaricom statement. Screenshots or client claims alone are not evidence. Confirmation will be recorded as manual review, not provider callback confirmation.'),
            TextField(
                controller: receipt,
                decoration: const InputDecoration(
                    labelText: 'Actual provider receipt')),
            TextField(
                controller: evidence,
                decoration: const InputDecoration(
                    labelText: 'Statement / support reference')),
            TextField(
                controller: transactionAt,
                decoration: const InputDecoration(
                    labelText: 'Provider transaction time (ISO 8601)')),
            TextField(
                controller: reason,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                    labelText: 'Review reason (20–500 characters)')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Record review')),
        ],
      ),
    );
    if (accepted == true && mounted) {
      try {
        final paymentReference =
            payment['paymentId'].toString().replaceAll('-', '');
        final accountReference = paymentReference.length <= 12
            ? paymentReference
            : paymentReference.substring(paymentReference.length - 12);
        await api.call(
            'POST', '/api/admin/payments/${payment['paymentId']}/review', {
          'decision': 'confirm',
          'providerReceipt': receipt.text.trim(),
          'evidenceType': 'safaricom_statement',
          'evidenceReference': evidence.text.trim(),
          'providerTransactionAt': transactionAt.text.trim(),
          'reason': reason.text.trim(),
          'amount': payment['amount'],
          'currency': payment['currency'] ?? 'KES',
          'payerPhone': payment['payerPhone'],
          'shortcode': payment['providerShortcode'],
          'accountReference': accountReference,
        });
        await loadPayments();
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Manual review recorded. This is not provider callback confirmation.')));
      } catch (error) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  'Payment review was not applied: ${friendlyErrorMessage(error)}')));
      }
    }
    receipt.dispose();
    evidence.dispose();
    reason.dispose();
    transactionAt.dispose();
  }

  Future<void> loadApprovals() async {
    if (mounted)
      setState(() {
        approvalsLoading = true;
        approvalsError = null;
      });
    try {
      final schoolsResult =
          await api.call('GET', '/api/schools/verification-requests');
      if (schoolsResult['reviewer'] != true)
        throw Exception(
            'This account is not authorized to review school applications.');
      final businessesResult =
          await api.call('GET', '/api/admin/business-approvals');
      if (!mounted) return;
      setState(() {
        schoolApprovals = List<dynamic>.from(schoolsResult['requests'] ?? []);
        businessApprovals =
            List<dynamic>.from(businessesResult['businesses'] ?? []);
      });
    } catch (e) {
      if (mounted) setState(() => approvalsError = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => approvalsLoading = false);
    }
  }

  Future<void> reviewApproval(
      String type, Map<String, dynamic> item, String decision) async {
    final isSchool = type == 'school';
    final label = (item[isSchool ? 'schoolName' : 'name'] ?? type).toString();
    final approved = decision == 'APPROVE';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${approved ? 'Approve' : 'Reject'} $label?'),
        content: Text(approved
            ? 'This verifies the ${isSchool ? 'school' : 'business'} for Chatify. Workspace subscription payment remains a separate requirement.'
            : 'This marks the ${isSchool ? 'school' : 'business'} application as rejected.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
            style: approved
                ? null
                : FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(approved ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final id = (item['id'] ?? item['_id'] ?? '').toString();
      if (id.isEmpty) throw Exception('The application is missing its ID.');
      if (isSchool) {
        await api
            .call('POST', '/api/schools/verification-requests/$id/review', {
          'decision': decision,
          'reviewNote': approved
              ? 'Approved from Chatify Control Center.'
              : 'Rejected from Chatify Control Center.',
        });
      } else {
        await api.call('POST', '/api/admin/business-approvals/$id/review', {
          'decision': decision,
          'reviewNote': approved
              ? 'Approved from Chatify Control Center.'
              : 'Rejected from Chatify Control Center.',
        });
      }
      await loadApprovals();
      await loadOverview();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('$label ${approved ? 'approved' : 'rejected'}.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text('Could not review $label: ${friendlyErrorMessage(e)}')));
    }
  }

  Widget _approvalCard({
    required String name,
    required String detail,
    required String location,
    required VoidCallback onApprove,
    required VoidCallback onReject,
  }) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(Icons.verified_user_outlined,
                    color: theme.colorScheme.onPrimaryContainer)),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(name,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(detail, style: theme.textTheme.bodySmall),
                  if (location.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(location, style: theme.textTheme.bodySmall)
                  ],
                ])),
            _statusChip('PENDING', Colors.orange.shade800),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: onApprove,
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Approve')),
            OutlinedButton.icon(
                onPressed: onReject,
                icon: const Icon(Icons.close),
                label: const Text('Reject')),
          ]),
        ]),
      ),
    );
  }

  Widget _approvalsSection(ThemeData theme) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Applications and verification',
          style: theme.textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      const Text(
          'Review school identity requests and business workspace applications. Approval is separate from subscription payment.'),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
            child: _metric('Schools awaiting review', schoolApprovals.length,
                Icons.school_outlined)),
        const SizedBox(width: 10),
        Expanded(
            child: _metric('Businesses awaiting review',
                businessApprovals.length, Icons.business_outlined)),
      ]),
      const SizedBox(height: 12),
      Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
              onPressed: approvalsLoading ? null : loadApprovals,
              icon: const Icon(Icons.refresh),
              label: const Text('Refresh applications'))),
      if (approvalsLoading) const LinearProgressIndicator(),
      if (approvalsError != null)
        Card(
            child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('Applications could not be loaded'),
                subtitle: Text(approvalsError!),
                trailing: IconButton(
                    onPressed: loadApprovals,
                    icon: const Icon(Icons.refresh)))),
      Text('School applications',
          style: theme.textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      if (!approvalsLoading && schoolApprovals.isEmpty)
        const Card(
            child: ListTile(
                leading: Icon(Icons.school_outlined),
                title: Text('No pending school applications'))),
      ...schoolApprovals.map((raw) {
        final item = Map<String, dynamic>.from(raw as Map);
        return _approvalCard(
          name: (item['schoolName'] ?? 'Unnamed school').toString(),
          detail:
              'Code: ${item['proposedCode'] ?? '—'} · County: ${item['county'] ?? '—'}',
          location:
              '${item['officialEmail'] ?? ''} · ${item['officialPhone'] ?? ''}',
          onApprove: () => reviewApproval('school', item, 'APPROVE'),
          onReject: () => reviewApproval('school', item, 'REJECT'),
        );
      }),
      const SizedBox(height: 12),
      Text('Business applications',
          style: theme.textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      if (!approvalsLoading && businessApprovals.isEmpty)
        const Card(
            child: ListTile(
                leading: Icon(Icons.business_outlined),
                title: Text('No pending business applications'))),
      ...businessApprovals.map((raw) {
        final item = Map<String, dynamic>.from(raw as Map);
        final owner = item['owner'] is Map
            ? Map<String, dynamic>.from(item['owner'] as Map)
            : <String, dynamic>{};
        return _approvalCard(
          name: (item['name'] ?? 'Unnamed business').toString(),
          detail:
              '${item['industry'] ?? 'Business'} · Owner: ${owner['name'] ?? 'Unknown'}',
          location:
              '${owner['email'] ?? item['email'] ?? ''} · ${item['phone'] ?? owner['phone'] ?? ''}',
          onApprove: () => reviewApproval('business', item, 'APPROVE'),
          onReject: () => reviewApproval('business', item, 'REJECT'),
        );
      }),
    ]);
  }

  Future<void> loadWorkspaceBillingRows() async {
    if (mounted)
      setState(() {
        workspaceBillingRowsLoading = true;
        workspaceBillingRowsError = null;
      });
    try {
      final result =
          await api.call('GET', '/api/admin/workspace-billing-status');
      if (mounted)
        setState(() => workspaceBillingRows =
            List<dynamic>.from(result['workspaces'] ?? []));
    } catch (e) {
      if (mounted)
        setState(() => workspaceBillingRowsError = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => workspaceBillingRowsLoading = false);
    }
  }

  Future<void> loadBackups() async {
    if (mounted)
      setState(() {
        backupsLoading = true;
        backupsError = null;
      });
    try {
      final result = await api.call('GET', '/api/admin/backups');
      if (!mounted) return;
      setState(() {
        backupRows = List<dynamic>.from(result['backups'] ?? []);
        backupDirectoryConfigured = result['backupDirectoryConfigured'] == true;
        restoreConfigured = result['restoreConfigured'] == true;
        backupToolConfigured = result['backupToolConfigured'] == true;
      });
    } catch (e) {
      if (mounted) setState(() => backupsError = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => backupsLoading = false);
    }
  }

  Future<void> createSystemBackup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create system backup?'),
        content: const Text(
            'Chatify will create a compressed MongoDB archive and checksum in the configured backup directory. This does not replace encrypted off-site storage or a tested recovery drill.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Create backup')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      backupActionRunning = true;
      backupsError = null;
    });
    try {
      final result = await api.call('POST', '/api/admin/backups');
      await loadBackups();
      if (mounted) {
        final message =
            (result['message'] ?? 'Backup command completed.').toString();
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (e) {
      if (mounted) setState(() => backupsError = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => backupActionRunning = false);
    }
  }

  Future<void> restoreSystemBackup(Map<String, dynamic> backup) async {
    final filename = backup['filename']?.toString() ?? '';
    if (filename.isEmpty || backup['hasChecksum'] != true) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore backup to recovery database?'),
        content: Text(
            'This restores "$filename" only to the separately configured NON-PRODUCTION recovery database. It does not switch production traffic. You must validate the restored data and application before planning a cutover. Continue?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Restore to recovery database'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      backupActionRunning = true;
      backupsError = null;
    });
    try {
      final result = await api.call(
        'POST',
        '/api/admin/backups/${Uri.encodeComponent(filename)}/restore',
        {'confirmRestore': true},
      );
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Recovery command finished'),
            content:
                Text((result['message'] ?? 'Restore completed.').toString()),
            actions: [
              FilledButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Close'))
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => backupsError = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => backupActionRunning = false);
    }
  }

  Widget _backupRecoverySection(ThemeData theme) {
    String formatBytes(dynamic value) {
      final bytes = (value as num?)?.toDouble() ?? 0;
      if (bytes >= 1024 * 1024 * 1024)
        return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
      if (bytes >= 1024 * 1024)
        return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
      if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
      return '${bytes.toInt()} bytes';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Backup & recovery',
          style: theme.textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      const Text(
          'Create point-in-time database archives, verify their checksum availability, and restore into a separately configured recovery database after an incident. Production restore is intentionally blocked from this screen.'),
      const SizedBox(height: 12),
      Card(
          child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.security_outlined),
            const SizedBox(width: 10),
            Expanded(
                child: Text('Recovery readiness',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800))),
            IconButton(
                tooltip: 'Refresh backups',
                onPressed:
                    backupsLoading || backupActionRunning ? null : loadBackups,
                icon: const Icon(Icons.refresh)),
          ]),
          const SizedBox(height: 8),
          _backupStatusLine(
              'Database backup configuration',
              backupToolConfigured,
              'Database URI configured',
              'Missing database URI'),
          _backupStatusLine(
              'Persistent backup directory',
              backupDirectoryConfigured,
              'Custom backup directory configured',
              'Using default path; verify it persists across redeploys'),
          _backupStatusLine(
              'Non-production recovery target',
              restoreConfigured,
              'Recovery target configured',
              'Restore disabled until a separate recovery database is configured'),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: backupsLoading || backupActionRunning
                  ? null
                  : createSystemBackup,
              icon: backupActionRunning
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.backup_outlined),
              label:
                  Text(backupActionRunning ? 'Working…' : 'Create backup now'),
            ),
            OutlinedButton.icon(
              onPressed:
                  backupsLoading || backupActionRunning ? null : loadBackups,
              icon: const Icon(Icons.refresh),
              label: const Text('Refresh backup list'),
            ),
          ]),
        ]),
      )),
      if (backupsError != null)
        Card(
            child: ListTile(
                leading:
                    Icon(Icons.error_outline, color: theme.colorScheme.error),
                title: const Text('Backup operation needs attention'),
                subtitle: Text(backupsError!))),
      const SizedBox(height: 8),
      Text('Available backup archives',
          style: theme.textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      if (backupsLoading) const LinearProgressIndicator(),
      if (!backupsLoading && backupRows.isEmpty)
        const Card(
            child: ListTile(
                leading: Icon(Icons.backup_outlined),
                title: Text('No backup archives found'),
                subtitle: Text(
                    'Create a backup after configuring MongoDB Database Tools and persistent private storage.'))),
      ...backupRows.map((raw) {
        final backup = Map<String, dynamic>.from(raw as Map);
        final filename = backup['filename']?.toString() ?? 'Backup archive';
        final hasChecksum = backup['hasChecksum'] == true;
        final size = formatBytes(backup['sizeBytes']);
        final created = backup['createdAt']?.toString() ?? '';
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: Icon(
                hasChecksum
                    ? Icons.verified_outlined
                    : Icons.warning_amber_outlined,
                color: hasChecksum ? Colors.green : Colors.orange),
            title: Text(filename, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
                '$size · ${created.isEmpty ? 'Date unavailable' : created} · ${hasChecksum ? 'Checksum available' : 'Checksum missing — restore blocked'}'),
            trailing: restoreConfigured && hasChecksum
                ? IconButton(
                    tooltip: 'Restore to non-production recovery database',
                    onPressed: backupActionRunning
                        ? null
                        : () => restoreSystemBackup(backup),
                    icon: const Icon(Icons.settings_backup_restore_outlined),
                  )
                : null,
          ),
        );
      }),
      const SizedBox(height: 8),
      const Card(
          child: Padding(
        padding: EdgeInsets.all(14),
        child: Text(
            'Before relying on recovery: configure encrypted off-site replication and retention, restrict backup access, and periodically test a restore in isolated staging. A successful archive alone does not prove recovery readiness.'),
      )),
    ]);
  }

  Widget _backupStatusLine(
      String label, bool ready, String success, String warning) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(ready ? Icons.check_circle_outline : Icons.warning_amber_outlined,
            size: 19, color: ready ? Colors.green : Colors.orange),
        const SizedBox(width: 8),
        Expanded(child: Text('$label: ${ready ? success : warning}')),
      ]),
    );
  }

  Widget _workspaceBillingStatusSection(ThemeData theme) {
    final active = workspaceBillingRows.where((raw) {
      final row = raw is Map ? raw : <String, dynamic>{};
      final billing =
          row['billing'] is Map ? row['billing'] as Map : <String, dynamic>{};
      return billing['locked'] != true;
    }).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text('Workspace subscription monitor',
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800))),
            IconButton(
                tooltip: 'Refresh workspace billing',
                onPressed: workspaceBillingRowsLoading
                    ? null
                    : loadWorkspaceBillingRows,
                icon: const Icon(Icons.refresh)),
          ]),
          const SizedBox(height: 4),
          Text(
              '${workspaceBillingRows.length} workspaces tracked · $active currently within their billing access window'),
          const SizedBox(height: 10),
          if (workspaceBillingRowsLoading) const LinearProgressIndicator(),
          if (workspaceBillingRowsError != null)
            ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('Could not load workspace billing'),
                subtitle: Text(workspaceBillingRowsError!)),
          if (!workspaceBillingRowsLoading && workspaceBillingRows.isEmpty)
            const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('No school or business workspaces found')),
          ...workspaceBillingRows.map((raw) {
            final row = Map<String, dynamic>.from(raw as Map);
            final billing = row['billing'] is Map
                ? Map<String, dynamic>.from(row['billing'] as Map)
                : <String, dynamic>{};
            final owner = row['owner'] is Map
                ? Map<String, dynamic>.from(row['owner'] as Map)
                : <String, dynamic>{};
            final locked = billing['locked'] == true;
            final status =
                (billing['status'] ?? (locked ? 'PAYMENT REQUIRED' : 'ACTIVE'))
                    .toString()
                    .toUpperCase();
            final expiry = row['subscriptionExpiresAt']?.toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: CircleAvatar(
                    child: Icon(row['type'] == 'school'
                        ? Icons.school_outlined
                        : Icons.business_outlined)),
                title: Text((row['name'] ?? 'Unnamed workspace').toString(),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                    '${(row['type'] ?? 'workspace').toString().toUpperCase()} · ${owner['name'] ?? owner['email'] ?? 'Owner unavailable'}\nSetup: ${row['setupFeePaid'] == true ? 'Paid' : 'Unpaid'} · Subscription expiry: ${expiry == null ? 'Not active' : expiry.split('T').first}\nApproval: ${row['approvalStatus'] ?? '—'}'),
                isThreeLine: true,
                trailing: _statusChip(
                    status, locked ? theme.colorScheme.error : Colors.green),
              ),
            );
          }),
        ]),
      ),
    );
  }

  Future<void> loadFeeWalletSettings() async {
    if (mounted) setState(() => feeWalletLoading = true);
    try {
      final result = await api.call('GET', '/api/admin/platform-fee-settings');
      final settings = Map<String, dynamic>.from(result['settings'] ?? {});
      if (!mounted) return;
      setState(() {
        feeWalletSettings = settings;
        feeWalletEnabled = settings['enabled'] != false;
        feeWalletType = settings['walletType']?.toString() ?? 'mpesa_phone';
        feeRateController.text = (settings['feeRate'] ?? 0.5).toString();
        feeWalletPhoneController.text =
            settings['walletPhone']?.toString() ?? '';
        feePaybillController.text = settings['paybillNumber']?.toString() ?? '';
        feeTillController.text = settings['tillNumber']?.toString() ?? '';
        feeAccountReferenceController.text =
            settings['accountReference']?.toString() ?? 'CHATIFY-FEE';
      });
    } catch (e) {
      if (context.mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not load platform wallet settings: ${friendlyErrorMessage(e)}')));
    } finally {
      if (mounted) setState(() => feeWalletLoading = false);
    }
  }

  Future<void> saveFeeWalletSettings() async {
    final rate = double.tryParse(feeRateController.text.trim());
    if (rate == null || rate < 0 || rate > 5) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Legacy fee settings are retained for historical compatibility; they do not apply to new transactions.')));
      return;
    }
    setState(() => feeWalletSaving = true);
    try {
      final result = await api.call('PUT', '/api/admin/platform-fee-settings', {
        'enabled': feeWalletEnabled,
        'feeRate': rate,
        'walletType': feeWalletType,
        'walletPhone': feeWalletPhoneController.text.trim(),
        'paybillNumber': feePaybillController.text.trim(),
        'tillNumber': feeTillController.text.trim(),
        'accountReference': feeAccountReferenceController.text.trim(),
      });
      if (!mounted) return;
      setState(() => feeWalletSettings =
          Map<String, dynamic>.from(result['settings'] ?? {}));
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Legacy settings saved. These do not apply transaction commissions.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text('Settings were not saved: ${friendlyErrorMessage(e)}')));
    } finally {
      if (mounted) setState(() => feeWalletSaving = false);
    }
  }

  Future<void> loadWorkspaceBillingSettings() async {
    if (mounted) setState(() => workspaceBillingSettingsLoading = true);
    try {
      final result =
          await api.call('GET', '/api/admin/workspace-billing-settings');
      final settings = Map<String, dynamic>.from(result['settings'] ?? {});
      if (!mounted) return;
      setState(() {
        workspaceBillingSettings = settings;
        businessSetupFeeController.text =
            (settings['businessSetupFee'] ?? 1000).toString();
        businessMonthlyFeeController.text =
            (settings['businessMonthlyFee'] ?? 500).toString();
        schoolSetupFeeController.text =
            (settings['schoolSetupFee'] ?? 5000).toString();
        schoolMonthlyFeeController.text =
            (settings['schoolMonthlyFee'] ?? 2500).toString();
        billingGraceDaysController.text =
            (settings['gracePeriodDays'] ?? 3).toString();
      });
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not load workspace billing settings: ${friendlyErrorMessage(e)}')));
    } finally {
      if (mounted) setState(() => workspaceBillingSettingsLoading = false);
    }
  }

  Future<void> saveWorkspaceBillingSettings() async {
    int? parse(TextEditingController controller) =>
        int.tryParse(controller.text.trim());
    final businessSetup = parse(businessSetupFeeController);
    final businessMonthly = parse(businessMonthlyFeeController);
    final schoolSetup = parse(schoolSetupFeeController);
    final schoolMonthly = parse(schoolMonthlyFeeController);
    final graceDays = parse(billingGraceDaysController);
    final amounts = [
      businessSetup,
      businessMonthly,
      schoolSetup,
      schoolMonthly
    ];
    if (amounts.any((value) => value == null || value < 0 || value > 1000000) ||
        graceDays == null ||
        graceDays < 0 ||
        graceDays > 30) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Enter whole-number prices from KSh 0 to KSh 1,000,000 and a grace period from 0 to 30 days.')));
      return;
    }
    setState(() => workspaceBillingSettingsSaving = true);
    try {
      final result =
          await api.call('PUT', '/api/admin/workspace-billing-settings', {
        'businessSetupFee': businessSetup,
        'businessMonthlyFee': businessMonthly,
        'schoolSetupFee': schoolSetup,
        'schoolMonthlyFee': schoolMonthly,
        'gracePeriodDays': graceDays,
      });
      if (!mounted) return;
      setState(() => workspaceBillingSettings =
          Map<String, dynamic>.from(result['settings'] ?? {}));
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Workspace setup and subscription prices saved.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Billing settings were not saved: ${friendlyErrorMessage(e)}')));
    } finally {
      if (mounted) setState(() => workspaceBillingSettingsSaving = false);
    }
  }

  Widget _workspaceBillingSection(ThemeData theme) {
    Widget amountField(TextEditingController controller, String label) =>
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
              labelText: label,
              prefixText: 'KSh ',
              border: const OutlineInputBorder()),
        );
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Workspace setup and monthly subscriptions',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text(
                  'These prices apply to new workspaces. Setup is a one-time payment; subscriptions renew monthly. Existing workspaces are grandfathered until migrated deliberately.'),
              if (workspaceBillingSettingsLoading)
                const LinearProgressIndicator(),
              const SizedBox(height: 12),
              amountField(
                  businessSetupFeeController, 'Business one-time setup fee'),
              const SizedBox(height: 10),
              amountField(businessMonthlyFeeController,
                  'Business monthly subscription'),
              const SizedBox(height: 10),
              amountField(
                  schoolSetupFeeController, 'School one-time setup fee'),
              const SizedBox(height: 10),
              amountField(
                  schoolMonthlyFeeController, 'School monthly subscription'),
              const SizedBox(height: 10),
              TextField(
                  controller: billingGraceDaysController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Grace period after expiry (days)',
                      border: OutlineInputBorder(),
                      helperText: 'Allowed range: 0–30 days.')),
              const SizedBox(height: 12),
              FilledButton.icon(
                  onPressed: workspaceBillingSettingsSaving ||
                          workspaceBillingSettingsLoading
                      ? null
                      : saveWorkspaceBillingSettings,
                  icon: workspaceBillingSettingsSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save_outlined),
                  label: Text(workspaceBillingSettingsSaving
                      ? 'Saving…'
                      : 'Save workspace billing prices')),
            ])));
  }

  Future<void> changeStatus(Map<String, dynamic> user) async {
    final id = user['_id']?.toString() ?? user['id']?.toString();
    if (id == null || id.isEmpty) return;
    final current = user['status']?.toString() ?? 'active';
    final next = current == 'active' ? 'suspended' : 'active';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
            next == 'suspended' ? 'Suspend account?' : 'Reactivate account?'),
        content: Text(
            (user['email'] ?? user['name'] ?? 'This user').toString() +
                ' will ' +
                (next == 'suspended' ? 'lose access' : 'regain access') +
                ' to Chatify.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(next == 'suspended' ? 'Suspend' : 'Reactivate')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await api.call(
          'PATCH', '/api/admin/users/' + id + '/status', {'status': next});
      await loadOverview();
      await loadUsers();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Account ' +
              (next == 'active' ? 'reactivated.' : 'suspended.'))));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(friendlyErrorMessage(e,
              fallback: 'Account status was not changed. Please try again.'))));
    }
  }

  @override
  void initState() {
    super.initState();
    refreshDashboard();
  }

  @override
  void dispose() {
    searchController.dispose();
    feeRateController.dispose();
    feeWalletPhoneController.dispose();
    businessSetupFeeController.dispose();
    businessMonthlyFeeController.dispose();
    schoolSetupFeeController.dispose();
    schoolMonthlyFeeController.dispose();
    billingGraceDaysController.dispose();
    feePaybillController.dispose();
    feeTillController.dispose();
    feeAccountReferenceController.dispose();
    super.dispose();
  }

  Widget _metric(String label, dynamic value, IconData icon) {
    final shown = value is num ? value.toString() : (value?.toString() ?? '0');
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon,
                size: 21, color: theme.colorScheme.onPrimaryContainer),
          ),
          const SizedBox(height: 12),
          Text(shown,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(label, maxLines: 2, style: theme.textTheme.bodySmall),
        ]),
      ),
    );
  }

  Widget _healthPanel(ThemeData theme) {
    final components = (platformStatus['components'] as List?) ?? const [];
    final status = platformStatus['status']?.toString() ?? 'unknown';
    final healthy = status == 'operational';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(
                healthy
                    ? Icons.health_and_safety_outlined
                    : Icons.warning_amber_rounded,
                color: healthy
                    ? Colors.green.shade700
                    : theme.colorScheme.tertiary),
            const SizedBox(width: 10),
            Expanded(
                child: Text('Service health',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800))),
            if (statusLoading)
              const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            _statusChip(status.toUpperCase(),
                healthy ? Colors.green : theme.colorScheme.tertiary),
          ]),
          const SizedBox(height: 8),
          Text(
              statusError ??
                  platformStatus['notice']?.toString() ??
                  'Checking the public service status endpoint…',
              style: theme.textTheme.bodySmall),
          if (components.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
                spacing: 8,
                runSpacing: 8,
                children: components.whereType<Map>().map((item) {
                  final componentStatus =
                      item['status']?.toString() ?? 'unknown';
                  final color = componentStatus == 'operational'
                      ? Colors.green
                      : theme.colorScheme.tertiary;
                  return _statusChip(
                      '${item['name']}: $componentStatus', color);
                }).toList()),
          ],
        ]),
      ),
    );
  }

  Widget _statusChip(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(20)),
        child: Text(label,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      );

  Widget _pager(
      {required int page,
      required int total,
      required VoidCallback previous,
      required VoidCallback next}) {
    final pages = total == 0 ? 0 : (total / 20).ceil();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Text(total == 0
            ? 'No records'
            : 'Page $page of $pages · $total records'),
        const Spacer(),
        IconButton(
            tooltip: 'Previous page',
            onPressed: page > 1 ? previous : null,
            icon: const Icon(Icons.chevron_left)),
        IconButton(
            tooltip: 'Next page',
            onPressed: page < pages ? next : null,
            icon: const Icon(Icons.chevron_right)),
      ]),
    );
  }

  // Retained for compatibility with the legacy platform-fee settings API; it is intentionally not shown because new transactions use workspace subscriptions, not percentage commissions.
  // ignore: unused_element
  Widget _feeWalletSection(ThemeData theme) {
    final walletNeedsPhone = feeWalletType == 'mpesa_phone';
    final walletNeedsPaybill = feeWalletType == 'mpesa_paybill';
    final walletNeedsTill = feeWalletType == 'mpesa_till';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Platform fee and wallet',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          const Text(
              'Chatify no longer charges a percentage commission on transfers, business payments, POS sales or school-fee payments. Use Workspace billing to configure one-time setup and monthly subscription prices. These legacy settings do not control current transaction payments.'),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Legacy fee toggle (not used)'),
            subtitle: const Text(
                'Only eligible business checkout flows currently apply this setting.'),
            value: feeWalletEnabled,
            onChanged: feeWalletSaving
                ? null
                : (value) => setState(() => feeWalletEnabled = value),
          ),
          TextField(
            controller: feeRateController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                labelText: 'Legacy platform fee (%)',
                helperText:
                    'Historical setting only; current transactions are commission-free.'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: feeWalletType,
            decoration: const InputDecoration(
                labelText: 'Platform wallet account type'),
            items: const [
              DropdownMenuItem(
                  value: 'mpesa_phone', child: Text('M-Pesa phone')),
              DropdownMenuItem(value: 'mpesa_paybill', child: Text('Paybill')),
              DropdownMenuItem(value: 'mpesa_till', child: Text('Till')),
            ],
            onChanged: feeWalletSaving
                ? null
                : (value) {
                    if (value != null) setState(() => feeWalletType = value);
                  },
          ),
          if (walletNeedsPhone)
            TextField(
              controller: feeWalletPhoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                  labelText: 'Wallet phone (254XXXXXXXXX)'),
            ),
          if (walletNeedsPaybill)
            TextField(
              controller: feePaybillController,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'Platform Paybill number'),
            ),
          if (walletNeedsTill)
            TextField(
              controller: feeTillController,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'Platform Till number'),
            ),
          TextField(
            controller: feeAccountReferenceController,
            decoration:
                const InputDecoration(labelText: 'Account/reference label'),
          ),
          const SizedBox(height: 12),
          const Text(
              'Important: this saves the fee destination for reconciliation. Automatic splitting/transfer of collected funds requires the platform’s Safaricom merchant and disbursement integration; saving a wallet number alone does not move money.'),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: feeWalletSaving || feeWalletLoading
                ? null
                : saveFeeWalletSettings,
            icon: feeWalletSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save_outlined),
            label: Text(feeWalletSaving ? 'Saving…' : 'Save wallet settings'),
          ),
        ]),
      ),
    );
  }

  Widget _peopleSection(ThemeData theme) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('People and access',
          style: theme.textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(
          'Review account status and verification. Every change is checked by the server.',
          style: theme.textTheme.bodyMedium),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
            child: TextField(
          controller: searchController,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search name or email',
              border: OutlineInputBorder()),
          onSubmitted: (value) {
            userQuery = value;
            userPage = 1;
            loadUsers();
          },
        )),
        const SizedBox(width: 8),
        IconButton.filledTonal(
            tooltip: 'Search accounts',
            onPressed: () {
              userQuery = searchController.text;
              userPage = 1;
              loadUsers();
            },
            icon: const Icon(Icons.search)),
      ]),
      if (usersLoading) const LinearProgressIndicator(),
      if (!usersLoading && users.isEmpty)
        const Card(
            child: ListTile(
                leading: Icon(Icons.people_outline),
                title: Text('No accounts found'),
                subtitle: Text('Try a different name or email.'))),
      ...users.map((item) {
        final user = Map<String, dynamic>.from(item as Map);
        final role = user['role']?.toString() ?? 'user';
        final status = user['status']?.toString() ?? 'active';
        final name = user['name']?.toString() ?? 'Unnamed user';
        return Card(
            child: ListTile(
          leading: CircleAvatar(
              child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?')),
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
              '${user['email'] ?? ''}\n${role.toUpperCase()} · ${status.toUpperCase()} · ${user['emailVerified'] == true ? 'Verified' : 'Unverified'}'),
          isThreeLine: true,
          trailing: role == 'admin'
              ? const Chip(label: Text('Admin'))
              : PopupMenuButton<String>(
                  tooltip: 'Account actions',
                  onSelected: (_) => changeStatus(user),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                        value: 'toggle',
                        child: Text(status == 'active'
                            ? 'Suspend account'
                            : 'Reactivate account'))
                  ],
                ),
        ));
      }),
      _pager(
          page: userPage,
          total: userTotal,
          previous: () {
            setState(() => userPage--);
            loadUsers();
          },
          next: () {
            setState(() => userPage++);
            loadUsers();
          }),
    ]);
  }

  Widget _paymentsSection(ThemeData theme) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Payment operations',
          style: theme.textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(
          'Monitor transaction states and investigate pending or failed activity.',
          style: theme.textTheme.bodyMedium),
      const SizedBox(height: 12),
      Align(
          alignment: Alignment.centerLeft,
          child: DropdownButton<String>(
            value: paymentStatus,
            items: const [
              DropdownMenuItem(value: '', child: Text('All statuses')),
              DropdownMenuItem(value: 'PENDING', child: Text('Pending')),
              DropdownMenuItem(value: 'SUCCESS', child: Text('Successful')),
              DropdownMenuItem(value: 'FAILED', child: Text('Failed')),
              DropdownMenuItem(value: 'CANCELLED', child: Text('Cancelled')),
            ],
            onChanged: (value) {
              setState(() {
                paymentStatus = value ?? '';
                paymentPage = 1;
              });
              loadPayments();
            },
          )),
      if (paymentsLoading) const LinearProgressIndicator(),
      if (!paymentsLoading && payments.isEmpty)
        const Card(
            child: ListTile(
                leading: Icon(Icons.payments_outlined),
                title: Text('No payments found'),
                subtitle: Text('There are no transactions for this filter.'))),
      ...payments.map((item) {
        final payment = Map<String, dynamic>.from(item as Map);
        final amount = (payment['amount'] as num?)?.toDouble() ?? 0;
        final platformFee = (payment['platformFee'] as num?)?.toDouble() ?? 0;
        final totalAmount = (payment['totalAmount'] as num?)?.toDouble() ??
            amount + platformFee;
        final status = payment['status']?.toString() ?? 'Unknown';
        final confirmationSource = payment['confirmationSource']?.toString();
        final initiationState = payment['initiationState']?.toString();
        final resolutionLabel = confirmationSource == 'manual_review'
            ? ' · MANUALLY REVIEWED (not provider confirmed)'
            : confirmationSource == 'provider_callback'
                ? ' · Provider callback confirmed'
                : initiationState == 'REQUIRES_REVIEW'
                    ? ' · REQUIRES ADMIN REVIEW — do not retry STK'
                    : '';
        final color = status == 'SUCCESS'
            ? Colors.green
            : status == 'FAILED'
                ? theme.colorScheme.error
                : theme.colorScheme.tertiary;
        return Card(
            child: ListTile(
          leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: .1),
              child: Icon(
                  status == 'SUCCESS'
                      ? Icons.check_circle_outline
                      : status == 'FAILED'
                          ? Icons.error_outline
                          : Icons.payments_outlined,
                  color: color)),
          title: Text(payment['description']?.toString() ??
              payment['paymentId']?.toString() ??
              'Payment'),
          subtitle: Text(
              '${payment['provider'] ?? 'Provider'} · $status$resolutionLabel\n${payment['paymentId'] ?? ''}${platformFee > 0 ? '\nHistorical platform fee KSh ${platformFee.toStringAsFixed(0)} · ${payment['platformFeeStatus'] ?? 'PENDING_SETTLEMENT'}' : ''}'),
          isThreeLine: true,
          trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('KES ${totalAmount.toStringAsFixed(2)}',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                if (initiationState == 'REQUIRES_REVIEW' && status == 'PENDING')
                  TextButton.icon(
                    onPressed: () => reviewUncertainPayment(payment),
                    icon: const Icon(Icons.fact_check_outlined, size: 16),
                    label: const Text('Review'),
                  ),
              ]),
        ));
      }),
      _pager(
          page: paymentPage,
          total: paymentTotal,
          previous: () {
            setState(() => paymentPage--);
            loadPayments();
          },
          next: () {
            setState(() => paymentPage++);
            loadPayments();
          }),
      const SizedBox(height: 8),
      const Text(
          'A successful payment is recorded only after the provider confirmation is validated.'),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (loading && overview.isEmpty)
      return const Center(child: CircularProgressIndicator());
    if (error != null && overview.isEmpty)
      return Center(
          child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.admin_panel_settings_outlined, size: 48),
          const SizedBox(height: 12),
          Text('Administrator dashboard could not load',
              style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(error!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          AsyncActionButton(
              label: 'Try again', icon: Icons.refresh, onPressed: loadOverview),
        ]),
      ));
    final money =
        (overview['successfulPaymentAmount'] as num?)?.toDouble() ?? 0;
    final screenWidth = MediaQuery.sizeOf(context).width;
    return RefreshIndicator(
      onRefresh: refreshDashboard,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
            screenWidth > 900 ? 32 : 16, 20, screenWidth > 900 ? 32 : 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [
                theme.colorScheme.primary,
                theme.colorScheme.secondary
              ], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(children: [
              const CircleAvatar(
                  radius: 26,
                  backgroundColor: Colors.white24,
                  child: Icon(Icons.space_dashboard_rounded,
                      color: Colors.white, size: 28)),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('Chatify Control Center',
                        style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    if (refreshedAt != null) ...[
                      const SizedBox(height: 8),
                      Text(
                          'Updated ${TimeOfDay.fromDateTime(refreshedAt!).format(context)}',
                          style: theme.textTheme.labelSmall
                              ?.copyWith(color: Colors.white70)),
                    ],
                  ])),
              IconButton(
                  tooltip: 'Refresh control center',
                  onPressed: refreshDashboard,
                  color: Colors.white,
                  icon: const Icon(Icons.refresh_rounded)),
            ]),
          ),
          const SizedBox(height: 14),
          _healthPanel(theme),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<_AdminSection>(
              segments: const [
                ButtonSegment(
                    value: _AdminSection.overview,
                    label: Text('Overview'),
                    icon: Icon(Icons.dashboard_outlined)),
                ButtonSegment(
                    value: _AdminSection.approvals,
                    label: Text('Approvals'),
                    icon: Icon(Icons.fact_check_outlined)),
                ButtonSegment(
                    value: _AdminSection.people,
                    label: Text('People'),
                    icon: Icon(Icons.people_outline)),
                ButtonSegment(
                    value: _AdminSection.payments,
                    label: Text('Payments'),
                    icon: Icon(Icons.payments_outlined)),
                ButtonSegment(
                    value: _AdminSection.billing,
                    label: Text('Workspace billing'),
                    icon: Icon(Icons.workspace_premium_outlined)),
              ],
              selected: {section},
              onSelectionChanged: (value) {
                setState(() => section = value.first);
                if (section == _AdminSection.approvals) loadApprovals();
                if (section == _AdminSection.people && users.isEmpty)
                  loadUsers();
                if (section == _AdminSection.payments && payments.isEmpty)
                  loadPayments();
                if (section == _AdminSection.billing) {
                  loadWorkspaceBillingSettings();
                  loadWorkspaceBillingRows();
                  loadBackups();
                }
              },
            ),
          ),
          const SizedBox(height: 18),
          if (section == _AdminSection.overview) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Action center',
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    const Text(
                        'Open the queues and settings that let you operate the platform, not just monitor it.'),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.icon(
                        onPressed: () {
                          setState(() => section = _AdminSection.approvals);
                          loadApprovals();
                        },
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('Review applications'),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          setState(() => section = _AdminSection.people);
                          loadUsers();
                        },
                        icon: const Icon(Icons.manage_accounts_outlined),
                        label: const Text('Manage accounts'),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          setState(() => section = _AdminSection.payments);
                          loadPayments();
                        },
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('Resolve payments'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() => section = _AdminSection.billing);
                          loadWorkspaceBillingSettings();
                          loadWorkspaceBillingRows();
                          loadBackups();
                        },
                        icon: const Icon(Icons.tune_outlined),
                        label: const Text('Billing & recovery settings'),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text('Platform snapshot',
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: screenWidth > 1100
                  ? 4
                  : screenWidth > 700
                      ? 3
                      : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: screenWidth > 700 ? 1.4 : 1.2,
              children: [
                _metric('Accounts', overview['totalUsers'],
                    Icons.people_alt_outlined),
                _metric('Enabled accounts', overview['activeUsers'],
                    Icons.verified_user_outlined),
                _metric('Verified email', overview['verifiedUsers'],
                    Icons.mark_email_read_outlined),
                _metric('Businesses', overview['totalBusinesses'],
                    Icons.business_outlined),
                _metric('Business customers', overview['businessCustomers'],
                    Icons.groups_2_outlined),
                _metric('Published catalogue items', overview['catalogItems'],
                    Icons.inventory_2_outlined),
                _metric('Conversations', overview['totalConversations'],
                    Icons.forum_outlined),
                _metric('Messages', overview['totalMessages'],
                    Icons.chat_bubble_outline),
                _metric('Saved memories', overview['totalMemories'],
                    Icons.auto_awesome_outlined),
                _metric('Open business cases', overview['openCases'],
                    Icons.support_agent_outlined),
                _metric('Pending payments', overview['pendingPayments'],
                    Icons.hourglass_top),
                _metric('Failed payments', overview['failedPayments'],
                    Icons.error_outline),
                _metric('School workspaces', overview['totalSchools'],
                    Icons.school_outlined),
                _metric('Enrolled students', overview['totalStudents'],
                    Icons.groups_outlined),
                _metric(
                    'Attendance records',
                    overview['totalAttendanceRecords'],
                    Icons.fact_check_outlined),
                _metric('Academic assessments', overview['totalAssessments'],
                    Icons.grading_outlined),
                _metric('School fee records', overview['totalSchoolFees'],
                    Icons.receipt_long_outlined),
              ],
            ),
            const SizedBox(height: 12),
            Card(
                child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Last 24 hours',
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Wrap(spacing: 10, runSpacing: 8, children: [
                      Chip(
                          avatar: const Icon(Icons.person_add_alt_1, size: 18),
                          label: Text(
                              '${overview['newUsers24h'] ?? 0} new accounts')),
                      Chip(
                          avatar: const Icon(Icons.forum_outlined, size: 18),
                          label: Text(
                              '${overview['newMessages24h'] ?? 0} messages')),
                      Chip(
                          avatar:
                              const Icon(Icons.add_business_outlined, size: 18),
                          label: Text(
                              '${overview['newBusinesses24h'] ?? 0} new businesses')),
                    ]),
                  ]),
            )),
            Card(
                child: ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: const Text('Recorded successful payment volume'),
              subtitle: const Text(
                  'Gross confirmed transaction volume; it is not revenue or net profit.'),
              trailing: Text('KES ${money.toStringAsFixed(2)}',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800)),
            )),
            const SizedBox(height: 12),
            Card(
                child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Chatify income',
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    const Text(
                        'Confirmed school and business workspace setup fees and subscriptions only. School fees paid directly to schools and ordinary business sales are not counted as Chatify income.'),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                          child: _metric(
                              'Total earned',
                              'KSh ${((overview['chatifyTotalIncome'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}',
                              Icons.account_balance_wallet_outlined)),
                      const SizedBox(width: 10),
                      Expanded(
                          child: _metric(
                              'This month',
                              'KSh ${((overview['currentMonthChatifyIncome'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}',
                              Icons.calendar_month_outlined)),
                    ]),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                          child: _metric(
                              'Setup fees',
                              'KSh ${((overview['workspaceSetupIncome'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}',
                              Icons.receipt_long_outlined)),
                      const SizedBox(width: 10),
                      Expanded(
                          child: _metric(
                              'Subscriptions',
                              'KSh ${((overview['workspaceSubscriptionIncome'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}',
                              Icons.autorenew_outlined)),
                    ]),
                  ]),
            )),
            const SizedBox(height: 12),
            Card(
                child: ListTile(
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: const Text('Protected operations'),
              subtitle: const Text(
                  'Account actions and platform data are authorized by the API for administrator accounts.'),
              trailing: const Icon(Icons.lock_outline),
            )),
          ] else if (section == _AdminSection.approvals) ...[
            _approvalsSection(theme),
          ] else if (section == _AdminSection.people) ...[
            _peopleSection(theme),
          ] else if (section == _AdminSection.payments) ...[
            _paymentsSection(theme),
          ] else ...[
            _workspaceBillingSection(theme),
            const SizedBox(height: 12),
            _workspaceBillingStatusSection(theme),
            const SizedBox(height: 18),
            _backupRecoverySection(theme),
          ],
        ],
      ),
    );
  }
}

// Return the other participant's HTTPS profile image for a direct chat. Group chats
// intentionally use their title initial until a dedicated group image is configured.
String? _conversationProfileImage(dynamic conversation, dynamic currentUser) {
  // Only direct chats use a participant's profile photo. Group imagery is a
  // separate conversation-level field and must never inherit a member's avatar.
  if (conversation is! Map ||
      conversation['type'] != 'direct' ||
      conversation['participants'] is! List) return null;
  final currentId = currentUser is Map
      ? (currentUser['id'] ?? currentUser['_id'])?.toString()
      : null;
  for (final person
      in (conversation['participants'] as List).whereType<Map>()) {
    final personId = (person['_id'] ?? person['id'])?.toString();
    if (currentId != null && personId == currentId) continue;
    final image = person['profileImage'];
    if (image is String && image.startsWith('https://')) return image;
  }
  return null;
}

String? _conversationGroupImage(dynamic conversation) {
  if (conversation is! Map || conversation['type'] != 'group') return null;
  final image = conversation['image'];
  return image is String && image.startsWith('https://') ? image : null;
}

// Main authenticated workspace containing chats, contacts and saved memories.

/// School workspace UI for administrators, parents and staff.
