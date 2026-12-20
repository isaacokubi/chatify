part of '../../../main.dart';

class SchoolWorkspacePage extends StatefulWidget {
  const SchoolWorkspacePage(
      {super.key, this.initialSection = 0, this.initialSchoolId});
  final int initialSection;
  final String? initialSchoolId;
  @override
  State<SchoolWorkspacePage> createState() => _SchoolWorkspacePageState();
}

class _SchoolWorkspacePageState extends State<SchoolWorkspacePage> {
  AppState get app => context.read<AppState>();
  final Set<String> _pendingSchoolDeletions = <String>{};
  List<dynamic> schools = [],
      messages = [],
      fees = [],
      feeStructures = [],
      schoolClasses = [],
      feeBalances = [],
      members = [],
      students = [],
      feeStudents = [],
      attendance = [],
      assessments = [],
      schoolVerificationRequests = [];
  List<Map<String, dynamic>> schoolDirectoryResults = [];
  bool schoolDirectoryLoading = false;
  bool schoolDirectoryHasSearched = false;
  final TextEditingController schoolDirectoryQuery = TextEditingController();
  Map<String, dynamic> feePaymentOptions = {};
  String receiptStampDataUrl = '';
  String feeStudentName = '';
  String parentFeePaymentMethod = '';
  String? schoolId, role, error;
  bool isOwner = false;
  bool isSchoolVerificationReviewer = false;
  Map<String, dynamic> schoolBilling = {};
  bool schoolBillingLoading = false;
  bool loading = false;
  int section = 0, recordPage = 1, recordTotal = 0;
  // Local search and class filtering for school record views.
  String schoolSearchQuery = '';
  String schoolClassFilter = 'all';
  String messageAudienceFilter = 'all';
  String messagePeriodFilter = 'all';
  bool scheduleSchoolEvent = false;
  final TextEditingController schoolSearchController = TextEditingController();
  static const int _recordPageSize = 50;
  final schoolName = TextEditingController(),
      schoolCode = TextEditingController(),
      schoolCounty = TextEditingController(),
      schoolOfficialEmail = TextEditingController(),
      schoolOfficialPhone = TextEditingController(),
      joinSchoolCode = TextEditingController(),
      joinStaffCode = TextEditingController(),
      staffInviteCode = TextEditingController();
  final memberEmail = TextEditingController(),
      studentNames = TextEditingController(),
      recipientIdController = TextEditingController();
  final messageBody = TextEditingController(),
      messageSubject = TextEditingController();
  final amount = TextEditingController(),
      feeStudent = TextEditingController(),
      feeTerm = TextEditingController(),
      payerPhone = TextEditingController();
  final newSchoolClass = TextEditingController();
  final feeStructureClass = TextEditingController(),
      feeStructureYear =
          TextEditingController(text: DateTime.now().year.toString()),
      feeStructureTerm = TextEditingController(text: 'Term 1'),
      feeStructureItems = TextEditingController();
  final paybill = TextEditingController(),
      till = TextEditingController(),
      bank = TextEditingController(),
      account = TextEditingController();
  final darajaConsumerKey = TextEditingController(),
      darajaConsumerSecret = TextEditingController(),
      darajaPasskey = TextEditingController();
  final conferenceTitle = TextEditingController(),
      conferenceAgenda = TextEditingController(),
      conferenceLocation = TextEditingController();
  final conferenceDate = TextEditingController(
      text: DateTime.now()
          .add(const Duration(days: 1))
          .toIso8601String()
          .substring(0, 10));
  final conferenceStartTime = TextEditingController(text: '10:00'),
      conferenceEndTime = TextEditingController(text: '11:00');
  final admissionNumber = TextEditingController(),
      registeredStudentName = TextEditingController(),
      studentClass = TextEditingController(),
      guardianName = TextEditingController(),
      guardianPhone = TextEditingController(),
      guardianEmail = TextEditingController();
  final promotionFromClass = TextEditingController(),
      promotionToClass = TextEditingController(),
      promotionYear =
          TextEditingController(text: DateTime.now().year.toString());
  final attendanceDate = TextEditingController(
          text: DateTime.now().toIso8601String().substring(0, 10)),
      attendanceNote = TextEditingController();
  final subjectName = TextEditingController(),
      assessmentName = TextEditingController(),
      assessmentTerm = TextEditingController(),
      assessmentStrand = TextEditingController(),
      assessmentSubStrand = TextEditingController(),
      assessmentYear =
          TextEditingController(text: DateTime.now().year.toString()),
      assessmentScore = TextEditingController(),
      assessmentOutOf = TextEditingController(text: '100'),
      teacherNote = TextEditingController();
  String attendanceStudentId = '',
      attendanceStatus = 'present',
      assessmentStudentId = '',
      competencyLevel = 'ME';
  String memberRole = 'parent',
      staffDesignation = 'Teacher',
      audience = 'direct',
      paymentMethod = 'mpesa_paybill',
      darajaMode = 'production';

  @override
  void initState() {
    super.initState();
    section = widget.initialSection < 0
        ? 0
        : (widget.initialSection > 10 ? 10 : widget.initialSection);
    payerPhone.text =
        (app.user?['mpesaPhone'] ?? app.user?['phone'] ?? '').toString();
    loadSchools();
  }

  @override
  void dispose() {
    for (final c in [
      schoolName,
      schoolCode,
      schoolCounty,
      schoolOfficialEmail,
      schoolOfficialPhone,
      joinSchoolCode,
      joinStaffCode,
      staffInviteCode,
      memberEmail,
      studentNames,
      messageBody,
      messageSubject,
      recipientIdController,
      amount,
      feeStudent,
      feeTerm,
      payerPhone,
      newSchoolClass,
      feeStructureClass,
      feeStructureYear,
      feeStructureTerm,
      feeStructureItems,
      paybill,
      till,
      bank,
      account,
      darajaConsumerKey,
      darajaConsumerSecret,
      darajaPasskey,
      conferenceTitle,
      conferenceAgenda,
      conferenceLocation,
      conferenceDate,
      conferenceStartTime,
      conferenceEndTime,
      admissionNumber,
      registeredStudentName,
      studentClass,
      guardianName,
      guardianPhone,
      guardianEmail,
      promotionFromClass,
      promotionToClass,
      promotionYear,
      attendanceDate,
      attendanceNote,
      subjectName,
      assessmentName,
      assessmentTerm,
      assessmentStrand,
      assessmentSubStrand,
      assessmentYear,
      assessmentScore,
      assessmentOutOf,
      teacherNote
    ]) {
      c.dispose();
    }
    schoolSearchController.dispose();
    schoolDirectoryQuery.dispose();
    super.dispose();
  }

  Future<void> loadSchools() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await app.api.call('GET', '/api/schools');
      schools = List<dynamic>.from(result['schools'] ?? []);
      try {
        final verification =
            await app.api.call('GET', '/api/schools/verification-requests');
        schoolVerificationRequests =
            List<dynamic>.from(verification['requests'] ?? []);
        isSchoolVerificationReviewer = verification['reviewer'] == true;
      } catch (_) {
        // Existing school access remains usable if verification-request listing is unavailable.
      }
      if (schoolId == null && schools.isNotEmpty) {
        final preferred = schools
            .where((school) =>
                school is Map &&
                school['id']?.toString() == widget.initialSchoolId)
            .toList();
        _selectSchool(Map<String, dynamic>.from(
            preferred.isNotEmpty ? preferred.first : schools.first));
      }
      if (mounted) setState(() {});
    } catch (e) {
      error = friendlyErrorMessage(e);
    }
    if (mounted) setState(() => loading = false);
  }

  void _selectSchool(Map<String, dynamic> s) {
    schoolId = s['id']?.toString();
    // A previous school's class/search filters must never leak into another workspace.
    schoolSearchQuery = '';
    schoolSearchController.clear();
    schoolClassFilter = 'all';
    messageAudienceFilter = 'all';
    messagePeriodFilter = 'all';
    role = s['role']?.toString();
    isOwner = s['isOwner'] == true;
    schoolCode.text = (s['code'] ?? '').toString();
    staffInviteCode.text = (s['staffInviteCode'] ?? '').toString();
    final p = s['paymentProfile'];
    if (p is Map) {
      paymentMethod = (p['method'] ?? 'mpesa_paybill').toString();
      paybill.text = (p['paybillNumber'] ?? '').toString();
      till.text = (p['tillNumber'] ?? '').toString();
      bank.text = (p['bankName'] ?? '').toString();
      account.text = (p['accountNumber'] ?? '').toString();
      darajaMode = (p['darajaMode'] ?? darajaMode).toString();
    }
    loadSection();
    loadSchoolBilling();
    loadReceiptStampSettings();
  }

  Future<void> loadReceiptStampSettings() async {
    final id = schoolId;
    if (id == null || role != 'admin') {
      if (mounted) setState(() => receiptStampDataUrl = '');
      return;
    }
    try {
      final result =
          await app.api.call('GET', '/api/schools/$id/receipt-settings');
      if (mounted && schoolId == id)
        setState(() => receiptStampDataUrl =
            (result['receiptStampDataUrl'] ?? '').toString());
    } catch (_) {}
  }

  Future<void> pickReceiptStamp() async {
    final id = schoolId;
    if (id == null || role != 'admin') return;
    try {
      final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['jpg', 'jpeg'],
          withData: true);
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty)
        throw const FormatException('The selected image could not be read.');
      if (bytes.length > 700 * 1024)
        throw const FormatException(
            'Choose a JPEG stamp image smaller than 700 KB.');
      if (_schoolReceiptJpegDimensions(bytes) == null)
        throw const FormatException(
            'Choose a valid JPEG image of the school stamp.');
      final dataUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      await app.api.call('PUT', '/api/schools/$id/receipt-settings',
          {'receiptStampDataUrl': dataUrl});
      if (mounted)
        setState(() {
          receiptStampDataUrl = dataUrl;
          feePaymentOptions['receiptStampDataUrl'] = dataUrl;
        });
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('School stamp saved and will appear on receipts.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not save school stamp: ${friendlyErrorMessage(e)}')));
    }
  }

  Future<void> removeReceiptStamp() async {
    final id = schoolId;
    if (id == null || role != 'admin') return;
    await _action(() async {
      await app.api.call('PUT', '/api/schools/$id/receipt-settings',
          {'receiptStampDataUrl': ''});
      if (mounted)
        setState(() {
          receiptStampDataUrl = '';
          feePaymentOptions['receiptStampDataUrl'] = '';
        });
    });
  }

  Future<void> loadSchoolBilling() async {
    final id = schoolId;
    if (id == null || !isOwner) {
      if (mounted) setState(() => schoolBilling = {});
      return;
    }
    if (mounted) setState(() => schoolBillingLoading = true);
    try {
      final result = await app.api.call(
          'GET', '/api/workspace-billing/school/${Uri.encodeComponent(id)}');
      if (mounted && schoolId == id)
        setState(() =>
            schoolBilling = Map<String, dynamic>.from(result['billing'] ?? {}));
    } catch (e) {
      if (mounted && schoolId == id)
        setState(() => error = friendlyErrorMessage(e));
    } finally {
      if (mounted && schoolId == id)
        setState(() => schoolBillingLoading = false);
    }
  }

  Future<void> paySchoolWorkspaceBilling(String billingType) async {
    final id = schoolId;
    if (id == null || !isOwner || schoolBillingLoading) return;
    final phoneController = TextEditingController(text: payerPhone.text.trim());
    final phone = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: const Text('Workspace subscription payment'),
              content: TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                      labelText: 'M-Pesa phone number',
                      hintText: '07XXXXXXXX or 2547XXXXXXXX')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(
                        dialogContext, phoneController.text.trim()),
                    child: const Text('Continue to M-Pesa'))
              ],
            ));
    phoneController.dispose();
    if (phone == null || phone.isEmpty || !mounted) return;
    setState(() => schoolBillingLoading = true);
    try {
      final checkout = await app.api.call(
          'POST',
          '/api/workspace-billing/school/${Uri.encodeComponent(id)}/checkout',
          {'billingType': billingType});
      if (checkout['paid'] == true) {
        await loadSchoolBilling();
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content:
                  Text(checkout['notice']?.toString() ?? 'Billing updated.')));
        return;
      }
      final payment = Map<String, dynamic>.from(checkout['payment'] ?? {});
      final paymentId = payment['paymentId']?.toString();
      if (paymentId == null || paymentId.isEmpty)
        throw Exception(
            'The billing checkout did not return a payment reference.');
      if (payment['initiatedAt'] == null) {
        await app.api.call(
            'POST',
            '/api/payments/${Uri.encodeComponent(paymentId)}/initiate',
            {'phone': phone});
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'M-Pesa prompt requested. Approve it on your phone; the workspace unlocks only after confirmation.')));
      for (var attempt = 0; attempt < 20 && mounted; attempt++) {
        await Future.delayed(const Duration(seconds: 3));
        final statusResult = await app.api
            .call('GET', '/api/payments/${Uri.encodeComponent(paymentId)}');
        final current =
            Map<String, dynamic>.from(statusResult['payment'] ?? {});
        final status = current['status']?.toString().toUpperCase();
        if (status == 'SUCCESS') {
          await loadSchoolBilling();
          await loadSchools();
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text(
                    'Payment confirmed. Refreshing school workspace access.')));
          return;
        }
        if (status == 'FAILED' || status == 'CANCELLED')
          throw Exception(
              'M-Pesa payment $status. You can retry from workspace billing.');
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Payment is still pending. Refresh billing shortly; do not pay again unless the first payment has failed.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    } finally {
      if (mounted) setState(() => schoolBillingLoading = false);
    }
  }

  Future<void> showSchoolSupportOptions() async {
    final id = schoolId;
    if (id == null || !mounted) return;
    final donationAmount = TextEditingController();
    final donationPhone = TextEditingController(text: payerPhone.text.trim());
    final formKey = GlobalKey<FormState>();
    var busy = false;
    final submitted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Row(children: [
            Icon(Icons.volunteer_activism_outlined),
            SizedBox(width: 8),
            Expanded(child: Text('Donate / Support Us')),
          ]),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    'Enter your donation amount and M-Pesa number. Safaricom will send an STK prompt to your phone. Payment goes to the school’s configured Paybill or Till.'),
                const SizedBox(height: 12),
                TextFormField(
                  controller: donationAmount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Donation amount (KSh)',
                      border: OutlineInputBorder()),
                  validator: (value) {
                    final n = int.tryParse((value ?? '').trim());
                    return n == null || n < 1 || n > 150000
                        ? 'Enter KSh 1–150,000'
                        : null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: donationPhone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                      labelText: 'M-Pesa phone number',
                      hintText: '07XXXXXXXX or 2547XXXXXXXX',
                      border: OutlineInputBorder()),
                  validator: (value) =>
                      normalizeKenyanPhone((value ?? '').trim()) == null
                          ? 'Enter a valid Kenyan mobile number'
                          : null,
                ),
              ],
            )),
          ),
          actions: [
            TextButton(
                onPressed:
                    busy ? null : () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      setDialogState(() => busy = true);
                      try {
                        final result = await app.api
                            .call('POST', '/api/schools/$id/donations', {
                          'amount': int.parse(donationAmount.text.trim()),
                          'phone': donationPhone.text.trim(),
                        });
                        if (dialogContext.mounted)
                          Navigator.pop(dialogContext, true);
                        if (mounted) {
                          final reference =
                              result['donation']?['paymentReference'] ?? '';
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(
                                  '${result['note'] ?? 'M-Pesa prompt requested.'} Reference: $reference')));
                        }
                      } catch (error) {
                        setDialogState(() => busy = false);
                        if (dialogContext.mounted)
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                              SnackBar(
                                  content: Text(friendlyErrorMessage(error))));
                      }
                    },
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.lock_outline),
              label: Text(busy ? 'Requesting prompt…' : 'Send M-Pesa prompt'),
            ),
          ],
        ),
      ),
    );
    donationAmount.dispose();
    donationPhone.dispose();
    if (submitted == true) return;
  }

  Future<void> loadSection() async {
    final id = schoolId;
    if (id == null) return;
    setState(() {
      loading = true;
      error = null;
    });
    final pageQuery = '?page=$recordPage&limit=$_recordPageSize';
    try {
      if (section == 0) {
        final r = await app.api.call('GET',
            '/api/schools/$id/messages$pageQuery${schoolSearchQuery.trim().isEmpty ? '' : '&q=${Uri.encodeQueryComponent(schoolSearchQuery.trim())}'}${messageAudienceFilter == 'all' ? '' : '&audience=$messageAudienceFilter'}${messagePeriodFilter == 'all' ? '' : '&period=$messagePeriodFilter'}');
        recordTotal = (r['total'] as num?)?.toInt() ?? 0;
        messages = List<dynamic>.from(r['messages'] ?? []);
        final directory = await app.api.call('GET',
            '/api/schools/$id/members?page=1&limit=50${schoolSearchQuery.trim().isEmpty ? '' : '&q=${Uri.encodeQueryComponent(schoolSearchQuery.trim())}'}');
        members = List<dynamic>.from(directory['members'] ?? []);
      } else if (section == 9) {
        final results = await Future.wait([
          app.api.call('GET',
              '/api/schools/$id/fee-structures?page=$recordPage&limit=$_recordPageSize&includeArchived=true'),
          app.api.call('GET', '/api/schools/$id/fee-balances'),
          app.api.call('GET', '/api/schools/$id/classes'),
        ]);
        feeStructures = List<dynamic>.from(results[0]['structures'] ?? []);
        feeBalances = List<dynamic>.from(results[1]['balances'] ?? []);
        schoolClasses = List<dynamic>.from(results[2]['classes'] ?? []);
        if (feeStructureClass.text.trim().isNotEmpty &&
            !schoolClasses
                .map((v) => v.toString())
                .contains(feeStructureClass.text.trim())) {
          schoolClasses = [...schoolClasses, feeStructureClass.text.trim()];
        }
        recordTotal =
            (results[0]['total'] as num?)?.toInt() ?? feeStructures.length;
      } else if (section == 2 || section == 8) {
        final feesResult = await app.api.call('GET',
            '/api/schools/$id/fees$pageQuery${schoolSearchQuery.trim().isEmpty ? '' : '&q=${Uri.encodeQueryComponent(schoolSearchQuery.trim())}'}');
        Map<String, dynamic> studentResult = {};
        try {
          // The roster is useful for fee filters and parent student selection,
          // but a roster failure must not hide the fee payment form.
          studentResult = await app.api
              .call('GET', '/api/schools/$id/students?page=1&limit=100');
          students = List<dynamic>.from(studentResult['students'] ?? []);
        } catch (_) {
          students = [];
        }
        final r = feesResult;
        recordTotal = (r['total'] as num?)?.toInt() ?? 0;
        fees = List<dynamic>.from(r['payments'] ?? []);
        feePaymentOptions = r['paymentOptions'] is Map
            ? Map<String, dynamic>.from(r['paymentOptions'])
            : {};
        // Older or partially migrated API responses may omit paymentOptions.
        // Fall back to the selected school's saved profile rather than hiding
        // valid payment choices from parents.
        if (section == 2 && role == 'parent' && feePaymentOptions.isEmpty) {
          final selectedSchool = schools.cast<Map>().firstWhere(
                (school) => school['id']?.toString() == id,
                orElse: () => <String, dynamic>{},
              );
          final profile = selectedSchool['paymentProfile'];
          if (profile is Map) {
            final method = profile['method']?.toString() ?? '';
            feePaymentOptions = <String, dynamic>{
              'configured': method == 'mpesa_till'
                  ? (profile['tillNumber']?.toString().isNotEmpty ?? false)
                  : method == 'mpesa_paybill'
                      ? (profile['paybillNumber']?.toString().isNotEmpty ??
                          false)
                      : method == 'bank',
              'method': method,
              'tillNumber': profile['tillNumber'],
              'paybillNumber': profile['paybillNumber'],
              'officialPhone': profile['officialPhone'] ??
                  selectedSchool['officialPhone'] ??
                  selectedSchool['phone'],
            };
          }
        }
        if (section == 2) {
          // Fee balances are supplementary to the payment form. A failure to
          // load them must not prevent parents from seeing configured payment
          // methods or entering the phone used for an M-Pesa STK prompt.
          try {
            final balanceResult =
                await app.api.call('GET', '/api/schools/$id/fee-balances');
            feeBalances = List<dynamic>.from(balanceResult['balances'] ?? []);
          } catch (_) {
            feeBalances = [];
          }
        }
        if (section == 2 && role == 'parent') {
          final options = _parentFeePaymentOptions();
          if (!options
              .any((option) => option['value'] == parentFeePaymentMethod)) {
            parentFeePaymentMethod =
                options.isEmpty ? '' : options.first['value']!.toString();
          }
        }
        if (section == 2 && role == 'parent') {
          feeStudents = List<dynamic>.from(studentResult['students'] ?? []);
          if (!feeStudents.any(
              (student) => student['fullName']?.toString() == feeStudentName)) {
            feeStudentName = feeStudents.isNotEmpty
                ? (feeStudents.first['fullName'] ?? '').toString()
                : '';
          }
          feeStudent.text = feeStudentName;
        }
      } else if (section == 3 && role != 'parent') {
        final r = await app.api.call('GET',
            '/api/schools/$id/members?page=$recordPage&limit=$_recordPageSize&includeInactive=true');
        members = List<dynamic>.from(r['members'] ?? []);
        recordTotal = (r['total'] as num?)?.toInt() ?? 0;
      } else if (section == 5 || section == 6 || section == 7) {
        final results = await Future.wait([
          app.api.call(
              'GET',
              section == 5
                  ? '/api/schools/$id/students?page=$recordPage&limit=$_recordPageSize'
                  : '/api/schools/$id/students?page=1&limit=100'),
          if (section == 6)
            app.api.call('GET', '/api/schools/$id/attendance$pageQuery'),
          if (section == 7)
            app.api.call('GET', '/api/schools/$id/academics$pageQuery'),
        ]);
        students = List<dynamic>.from(results.first['students'] ?? []);
        recordTotal = (results.first['total'] as num?)?.toInt() ?? 0;
        if (section == 6 && results.length > 1) {
          attendance = List<dynamic>.from(results[1]['attendance'] ?? []);
          recordTotal = (results[1]['total'] as num?)?.toInt() ?? 0;
        }
        if (section == 7 && results.length > 1) {
          assessments = List<dynamic>.from(results[1]['assessments'] ?? []);
          recordTotal = (results[1]['total'] as num?)?.toInt() ?? 0;
        }
        if (!students.any(
            (student) => student['_id']?.toString() == attendanceStudentId)) {
          attendanceStudentId = students.isNotEmpty
              ? (students.first['_id']?.toString() ?? '')
              : '';
        }
        if (!students.any(
            (student) => student['_id']?.toString() == assessmentStudentId)) {
          assessmentStudentId = students.isNotEmpty
              ? (students.first['_id']?.toString() ?? '')
              : '';
        }
      }
    } catch (e) {
      error = friendlyErrorMessage(e);
    }
    if (mounted) setState(() => loading = false);
  }

  String _selectedParentFeePaymentMethod() {
    final options = _parentFeePaymentOptions();
    if (options.any((option) => option['value'] == parentFeePaymentMethod)) {
      return parentFeePaymentMethod;
    }
    return options.isEmpty ? '' : options.first['value']!;
  }

  List<Map<String, String>> _parentFeePaymentOptions() {
    final options = <Map<String, String>>[];
    final configuredMethod = feePaymentOptions['method']?.toString();
    if (feePaymentOptions['configured'] == true &&
        configuredMethod == 'mpesa_till' &&
        (feePaymentOptions['tillNumber']?.toString().isNotEmpty ?? false)) {
      options.add({
        'value': 'mpesa_till',
        'label': 'Lipa na Till (${feePaymentOptions['tillNumber']})',
      });
    }
    if (feePaymentOptions['configured'] == true &&
        configuredMethod == 'mpesa_paybill' &&
        (feePaymentOptions['paybillNumber']?.toString().isNotEmpty ?? false)) {
      options.add({
        'value': 'mpesa_paybill',
        'label': 'Lipa na Paybill (${feePaymentOptions['paybillNumber']})',
      });
    }
    final schoolMpesaPhone =
        feePaymentOptions['officialPhone']?.toString() ?? '';
    if (normalizeKenyanPhone(schoolMpesaPhone) != null) {
      options.add({
        'value': 'mpesa_send_money',
        'label': 'Send Money ($schoolMpesaPhone)',
      });
    }
    if (configuredMethod == 'bank') {
      options.add({'value': 'bank', 'label': 'Bank transfer'});
    }
    return options;
  }

  // Keep billing UI implementation available for a future compact settings screen while hiding the large banner.
  // ignore: unused_element
  Widget _schoolBillingCard() {
    final prices = schoolBilling['prices'] is Map
        ? Map<String, dynamic>.from(schoolBilling['prices'] as Map)
        : <String, dynamic>{};
    final setupPaid = schoolBilling['setupFeePaid'] == true;
    final locked = schoolBilling['locked'] == true;
    final status = schoolBilling['status']?.toString() ?? 'Loading';
    final legacy = status == 'LEGACY_GRANDFATHERED';
    final setupFee = (prices['setupFee'] as num?)?.toInt() ?? 5000;
    final monthlyFee = (prices['monthlyFee'] as num?)?.toInt() ?? 2500;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.workspace_premium_outlined),
            const SizedBox(width: 8),
            const Expanded(
                child: Text('School workspace billing',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
            if (schoolBillingLoading)
              const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
          const SizedBox(height: 6),
          Text('Status: $status${locked ? ' · Workspace locked' : ''}'),
          if (legacy)
            const Text(
                'This existing workspace is grandfathered. No new billing lock or setup payment is being enforced yet.'),
          if (!legacy)
            Text(
                'One-time setup: KSh $setupFee${setupPaid ? ' · Paid' : ' · Unpaid'}'),
          if (!legacy) Text('Monthly subscription: KSh $monthlyFee'),
          if (schoolBilling['subscriptionExpiresAt'] != null)
            Text(
                'Subscription expiry: ${schoolBilling['subscriptionExpiresAt']}'),
          const SizedBox(height: 8),
          const Text(
              'School fee payments collected from parents are separate from this Chatify workspace subscription. No 0.5% Chatify transaction commission is charged.'),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (!legacy && !setupPaid)
              FilledButton.icon(
                  onPressed: schoolBillingLoading
                      ? null
                      : () => paySchoolWorkspaceBilling('workspace_setup'),
                  icon: const Icon(Icons.payment),
                  label: Text('Pay setup · KSh $setupFee')),
            if (!legacy && setupPaid)
              FilledButton.icon(
                  onPressed: schoolBillingLoading
                      ? null
                      : () =>
                          paySchoolWorkspaceBilling('workspace_subscription'),
                  icon: const Icon(Icons.autorenew),
                  label: Text('Pay monthly · KSh $monthlyFee')),
            OutlinedButton.icon(
                onPressed: schoolBillingLoading ? null : loadSchoolBilling,
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh billing')),
          ]),
        ]),
      ),
    );
  }

  Widget _schoolPager() {
    final pages = recordTotal == 0 ? 0 : (recordTotal / _recordPageSize).ceil();
    if (pages <= 1) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        Expanded(
            child: Text('Page $recordPage of $pages · $recordTotal records')),
        IconButton(
            tooltip: 'Previous page',
            onPressed: recordPage > 1
                ? () {
                    setState(() => recordPage--);
                    loadSection();
                  }
                : null,
            icon: const Icon(Icons.chevron_left)),
        IconButton(
            tooltip: 'Next page',
            onPressed: recordPage < pages
                ? () {
                    setState(() => recordPage++);
                    loadSection();
                  }
                : null,
            icon: const Icon(Icons.chevron_right)),
      ]),
    );
  }

  Widget _responsiveSchoolTable({
    required List<DataColumn> columns,
    required List<DataRow> rows,
  }) {
    return LayoutBuilder(builder: (context, constraints) {
      // Wide tables are difficult to scan and operate on a phone. Present the
      // same records as labelled cards on narrow screens, retaining every
      // action cell and keeping the desktop/tablet DataTable unchanged.
      if (constraints.maxWidth < 640) {
        if (rows.isEmpty) return const SizedBox.shrink();
        return Column(
          children: rows.map((row) {
            final cells = row.cells;
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var index = 0;
                        index < cells.length && index < columns.length;
                        index++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DefaultTextStyle(
                              style: Theme.of(context).textTheme.labelSmall!
                                  .copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                    fontWeight: FontWeight.w700,
                                  ),
                              child: columns[index].label,
                            ),
                            const SizedBox(height: 3),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: cells[index].child,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            );
          }).toList(growable: false),
        );
      }
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: DataTable(columns: columns, rows: rows),
        ),
      );
    });
  }

  Future<void> _removeSchoolRecord(
      {required String label, required String endpoint}) async {
    final key = '$schoolId/$endpoint';
    if (_pendingSchoolDeletions.contains(key)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete $label?'),
        content: Text(label == 'student'
            ? 'This archives the student and preserves historical school records.'
            : 'This action cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _deleteSchoolRecord(label: label, endpoint: endpoint, key: key);
  }

  Future<void> _deleteSchoolRecord(
      {required String label,
      required String endpoint,
      required String key}) async {
    if (_pendingSchoolDeletions.contains(key)) return;
    _pendingSchoolDeletions.add(key);
    try {
      await app.api.call('DELETE', '/api/schools/$schoolId/$endpoint');
      await loadSection();
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$label removed.')));
    } catch (error) {
      if (!mounted) return;
      await loadSection();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not delete $label: ${friendlyErrorMessage(error)}')));
    } finally {
      _pendingSchoolDeletions.remove(key);
    }
  }

  Widget _swipeSchoolRecord(
      {required String id,
      required String label,
      required String endpoint,
      required Widget child,
      bool showDeleteButton = true}) {
    final swipe = Dismissible(
      key: ValueKey('school-$section-$id'),
      direction: DismissDirection.startToEnd,
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 20),
        margin: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(12)),
        child: Icon(Icons.delete_outline,
            color: Theme.of(context).colorScheme.onErrorContainer),
      ),
      confirmDismiss: (_) async {
        if (_pendingSchoolDeletions.contains('$schoolId/$endpoint')) {
          return false;
        }
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text('Delete $label?'),
            content: Text(label == 'student'
                ? 'This archives the student and preserves historical school records.'
                : 'This action cannot be undone.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Delete')),
            ],
          ),
        );
        return confirmed == true;
      },
      onDismissed: (_) async {
        await _deleteSchoolRecord(
            label: label, endpoint: endpoint, key: '$schoolId/$endpoint');
      },
      child: child,
    );
    if (_useSwipeToDelete(context)) return swipe;
    if (!showDeleteButton) return child;
    return Row(children: [
      Expanded(child: child),
      IconButton(
        tooltip: 'Delete $label',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => _removeSchoolRecord(label: label, endpoint: endpoint),
      ),
    ]);
  }

  Future<void> _action(Future<void> Function() action) async {
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Saved successfully.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  Future<void> createSchool() async {
    if (schoolName.text.trim().isEmpty ||
        schoolCode.text.trim().isEmpty ||
        schoolCounty.text.trim().isEmpty ||
        schoolOfficialEmail.text.trim().isEmpty ||
        schoolOfficialPhone.text.trim().isEmpty) {
      setState(() => error =
          'Complete all school verification details before submitting.');
      return;
    }
    await _action(() async {
      await app.api.call('POST', '/api/schools/verification-requests', {
        'schoolName': schoolName.text.trim(),
        'proposedCode': schoolCode.text.trim(),
        'county': schoolCounty.text.trim(),
        'officialEmail': schoolOfficialEmail.text.trim(),
        'officialPhone': schoolOfficialPhone.text.trim(),
      });
      schoolName.clear();
      schoolCode.clear();
      schoolCounty.clear();
      schoolOfficialEmail.clear();
      schoolOfficialPhone.clear();
      await loadSchools();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'Verification request submitted. The workspace will only be created after Chatify verifies the school.')),
        );
    });
  }

  Future<void> reviewSchoolVerification(
      Map<String, dynamic> request, String decision) async {
    final requestId = request['id']?.toString();
    if (!isSchoolVerificationReviewer || requestId == null) return;
    await _action(() async {
      await app.api.call(
          'POST', '/api/schools/verification-requests/$requestId/review', {
        'decision': decision,
        'reviewNote': decision == 'APPROVE'
            ? 'School identity verified by Chatify reviewer.'
            : 'School identity could not be verified.',
      });
      await loadSchools();
    });
  }

  Future<void> sendMessage() async {
    final id = schoolId;
    if (id == null) return;
    final schoolInboxOnly = role == 'parent' || role == 'staff';
    DateTime? startsAt;
    DateTime? endsAt;
    if (scheduleSchoolEvent) {
      final dateText = conferenceDate.text.trim();
      final startText = conferenceStartTime.text.trim();
      final endText = conferenceEndTime.text.trim();
      if (role != 'admin' ||
          conferenceTitle.text.trim().isEmpty ||
          conferenceAgenda.text.trim().isEmpty ||
          !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateText) ||
          !RegExp(r'^\d{2}:\d{2}$').hasMatch(startText) ||
          !RegExp(r'^\d{2}:\d{2}$').hasMatch(endText)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Enter an event title, agenda, date and valid start/end times.')));
        return;
      }
      final d = dateText.split('-').map(int.parse).toList();
      final st = startText.split(':').map(int.parse).toList();
      final et = endText.split(':').map(int.parse).toList();
      startsAt = DateTime(d[0], d[1], d[2], st[0], st[1]);
      endsAt = DateTime(d[0], d[1], d[2], et[0], et[1]);
      if (startsAt.year != d[0] ||
          startsAt.month != d[1] ||
          startsAt.day != d[2] ||
          st[0] > 23 ||
          et[0] > 23 ||
          st[1] > 59 ||
          et[1] > 59 ||
          !startsAt.isAfter(DateTime.now()) ||
          !endsAt.isAfter(startsAt)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Choose a valid future date and an end time after the start time.')));
        return;
      }
    } else if (messageBody.text.trim().isEmpty) {
      return;
    }
    await _action(() async {
      await app.api.call('POST', '/api/schools/$id/messages', {
        'body': scheduleSchoolEvent
            ? conferenceAgenda.text.trim()
            : messageBody.text.trim(),
        'subject': scheduleSchoolEvent
            ? conferenceTitle.text.trim()
            : messageSubject.text.trim(),
        'audience': schoolInboxOnly ? 'school_inbox' : audience,
        if (!schoolInboxOnly && audience == 'direct' && !scheduleSchoolEvent)
          'recipientId': recipientIdController.text.trim(),
        if (scheduleSchoolEvent) ...{
          'messageType': 'conference',
          'startsAt': startsAt!.toUtc().toIso8601String(),
          'endsAt': endsAt!.toUtc().toIso8601String(),
          'location': conferenceLocation.text.trim(),
        },
      });
      messageBody.clear();
      messageSubject.clear();
      conferenceTitle.clear();
      conferenceAgenda.clear();
      conferenceLocation.clear();
      setState(() => scheduleSchoolEvent = false);
      await loadSection();
    });
  }

  Future<void> searchSchoolDirectory() async {
    final query = schoolDirectoryQuery.text.trim();
    if (query.length < 2) {
      setState(() {
        schoolDirectoryResults = [];
        error = 'Enter at least two letters to search verified schools.';
      });
      return;
    }
    setState(() {
      schoolDirectoryLoading = true;
      schoolDirectoryHasSearched = true;
      schoolDirectoryResults = [];
    });
    try {
      final result = await app.api.call(
          'GET', '/api/schools/directory?q=${Uri.encodeQueryComponent(query)}');
      if (!mounted) return;
      setState(() {
        schoolDirectoryResults = List<Map<String, dynamic>>.from(
            (result['schools'] as List? ?? const [])
                .whereType<Map>()
                .map((s) => Map<String, dynamic>.from(s)));
      });
    } catch (e) {
      if (mounted) setState(() => error = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => schoolDirectoryLoading = false);
    }
  }

  Future<void> joinSchool() async {
    final code = joinSchoolCode.text.trim();
    if (code.isEmpty) {
      setState(() => error = 'Enter the school invite code.');
      return;
    }
    await _action(() async {
      final joined = await app.api.call('POST', '/api/schools/join', {
        'code': code,
        'role': memberRole,
        if (memberRole == 'staff') 'staffDesignation': staffDesignation,
        if (memberRole == 'staff') 'staffInviteCode': joinStaffCode.text.trim(),
        'studentNames': studentNames.text
            .split(',')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .toList(),
      });
      joinSchoolCode.clear();
      joinStaffCode.clear();
      studentNames.clear();
      await loadSchools();
      if (joined['member'] is Map &&
          joined['member']['active'] == false &&
          mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(joined['message']?.toString() ??
                'Membership request submitted for school approval.')));
      }
      final joinedId =
          (joined['school'] is Map) ? joined['school']['id']?.toString() : null;
      final joinedSchool = schools
          .where((x) => x is Map && x['id']?.toString() == joinedId)
          .toList();
      if (joinedSchool.isNotEmpty)
        setState(
            () => _selectSchool(Map<String, dynamic>.from(joinedSchool.first)));
    });
  }

  Future<void> addMember() async {
    final id = schoolId;
    if (id == null || memberEmail.text.trim().isEmpty) return;
    await _action(() async {
      await app.api.call('POST', '/api/schools/$id/members', {
        'email': memberEmail.text.trim(),
        'role': memberRole,
        if (memberRole == 'staff') 'staffDesignation': staffDesignation,
        'studentNames': studentNames.text
            .split(',')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .toList()
      });
      memberEmail.clear();
      studentNames.clear();
      await loadSection();
    });
  }

  Future<void> editParentPupilInfo(Map<String, dynamic> member) async {
    final id = schoolId;
    if (id == null ||
        !isOwner ||
        role != 'admin' ||
        !['parent', 'staff'].contains(member['role'])) return;
    final namesController = TextEditingController(
      text: (member['studentNames'] is List
          ? (member['studentNames'] as List)
              .map((value) => value.toString())
              .join(', ')
          : ''),
    );
    final correctedNames = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Correct linked pupil information'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  '${member['role'] == 'staff' ? 'Staff member' : 'Parent'}: ${member['name'] ?? member['email'] ?? 'Member'}'),
              const SizedBox(height: 8),
              const Text(
                  'Set the exact pupil name(s) this member is authorized to view. Use names from the school register and separate multiple pupils with commas.'),
              const SizedBox(height: 12),
              TextField(
                controller: namesController,
                autofocus: true,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Linked pupil name(s)',
                  hintText: 'e.g. Brian Otieno, Mary Otieno',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, namesController.text),
              child: const Text('Save corrections')),
        ],
      ),
    );
    final input = correctedNames;
    if (input == null) {
      namesController.dispose();
      return;
    }
    final names = input
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList();
    namesController.dispose();
    if (names.isEmpty ||
        names.length > 10 ||
        names.any((name) => name.length > 100)) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'Enter 1–10 pupil names, each no longer than 100 characters.')),
        );
      return;
    }
    await _action(() async {
      await app.api.call(
        'PUT',
        '/api/schools/$id/members/${member['id']}/student-info',
        {'studentNames': names},
      );
      await loadSection();
    });
  }

  Future<void> savePaymentProfile() async {
    final id = schoolId;
    if (id == null) return;
    await _action(() async {
      await app.api.call('PUT', '/api/schools/$id/payment-profile', {
        'method': paymentMethod,
        'paybillNumber': paybill.text.trim(),
        'tillNumber': till.text.trim(),
        'bankName': bank.text.trim(),
        'accountNumber': account.text.trim(),
        if (paymentMethod != 'bank') 'darajaMode': darajaMode,
        if (paymentMethod != 'bank')
          'darajaConsumerKey': darajaConsumerKey.text.trim(),
        if (paymentMethod != 'bank')
          'darajaConsumerSecret': darajaConsumerSecret.text.trim(),
        if (paymentMethod != 'bank') 'darajaPasskey': darajaPasskey.text.trim(),
      });
      darajaConsumerKey.clear();
      darajaConsumerSecret.clear();
      darajaPasskey.clear();
      await loadSchools();
    });
  }

  Future<void> downloadSchoolFeeReceipt(Map<String, dynamic> payment) async {
    final id = schoolId;
    final reference = payment['paymentReference']?.toString() ?? '';
    if (id == null || reference.isEmpty) return;
    if (payment['status'] != 'CONFIRMED') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'A receipt is available only after payment is confirmed.')),
      );
      return;
    }
    try {
      final uri =
          Uri.parse('${app.api.base}/api/schools/$id/fees/$reference/receipt');
      final response = await app.api.client.get(
        uri,
        headers: {
          if (app.api.token != null) 'Authorization': 'Bearer ${app.api.token}'
        },
      );
      if (response.statusCode >= 400) {
        throw ApiException(response.statusCode,
            'Receipt is unavailable. Refresh the fee records and try again.');
      }
      Map<String, dynamic> receiptSettings = {};
      try {
        receiptSettings =
            await app.api.call('GET', '/api/schools/$id/receipt-settings');
      } catch (_) {
        // Receipts remain downloadable even if optional stamp settings are unavailable.
      }
      await FileSaver.instance.saveFile(
        name: 'school-fee-receipt-$reference',
        bytes: _buildSchoolFeeReceiptPdf({
          ...Map<String, dynamic>.from(payment),
          'schoolName': (payment['schoolName'] ??
              feePaymentOptions['schoolName'] ??
              (payment['school'] is Map ? payment['school']['name'] : null)),
          'paymentMethod': schoolPaymentMethodForRecord(payment),
          'receiptStampDataUrl': receiptSettings['receiptStampDataUrl'] ??
              feePaymentOptions['receiptStampDataUrl'] ??
              '',
        }),
        fileExtension: 'pdf',
      );
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('School fee receipt downloaded successfully.')),
        );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  Future<void> verifyFee(Map<String, dynamic> payment) async {
    final id = schoolId;
    if (id == null) return;
    final receiptController = TextEditingController();
    final evidenceController = TextEditingController();
    final reasonController = TextEditingController();
    final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Verify school fee payment'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(
                    'Verify the transaction in the school statement before recording it. This creates a school manual-review record; it is not a Safaricom callback confirmation. Reference: ${payment['paymentReference'] ?? ''}'),
                const SizedBox(height: 12),
                TextField(
                    controller: receiptController,
                    decoration: const InputDecoration(
                        labelText:
                            'Actual payment receipt / transaction reference')),
                TextField(
                    controller: evidenceController,
                    decoration: const InputDecoration(
                        labelText: 'Statement line / provider case reference')),
                TextField(
                    controller: reasonController,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'Review reason (at least 20 characters)')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Record manual review'))
              ],
            ));
    if (approved == true && mounted) {
      final method = payment['paymentMethod']?.toString() ?? '';
      await _action(() async {
        await app.api.call('POST',
            '/api/schools/$id/fees/${payment['paymentReference']}/verify', {
          'mpesaReceipt': receiptController.text.trim(),
          'amount': payment['amount'],
          'currency': 'KES',
          'payerPhone': payment['payerPhone'],
          'destinationNumber': payment['destinationNumber'],
          'evidenceType':
              method == 'bank' ? 'bank_statement' : 'mpesa_statement',
          'evidenceReference': evidenceController.text.trim(),
          'reason': reasonController.text.trim(),
        });
        await loadSection();
      });
    }
    receiptController.dispose();
    evidenceController.dispose();
    reasonController.dispose();
  }

  Future<void> showFeePaymentStatus(Map<String, dynamic> payment) async {
    final method = schoolPaymentMethodForRecord(payment);
    final manualReview = payment['manualVerificationDetails'] is Map
        ? Map<String, dynamic>.from(payment['manualVerificationDetails'] as Map)
        : null;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Payment status'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Student: ${payment['studentName'] ?? 'Student'}'),
            Text('Status: ${payment['status'] ?? 'Unknown'}'),
            Text(
                'Verification: ${payment['confirmationSource'] == 'manual_review' ? 'Manually reviewed by school; not provider callback confirmed' : payment['confirmationSource'] == 'provider_callback' ? 'Validated provider callback' : 'Not recorded'}'),
            Text('Amount: KSh ${payment['amount'] ?? '—'}'),
            Text('Method: $method'),
            Text('Reference: ${payment['paymentReference'] ?? '—'}'),
            if (role == 'admin' && manualReview != null) ...[
              Text('Reviewer: ${manualReview['reviewerId'] ?? '—'}'),
              Text(
                  'Evidence: ${manualReview['evidenceType'] ?? '—'} · ${manualReview['evidenceReference'] ?? '—'}'),
              Text('Review reason: ${manualReview['reason'] ?? '—'}'),
              Text('Reviewed at: ${manualReview['reviewedAt'] ?? '—'}'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> resendSchoolReceipt(Map<String, dynamic> payment) async {
    final id = schoolId;
    if (id == null) return;
    try {
      final result = await app.api.call('POST',
          '/api/schools/$id/fees/${payment['paymentReference']}/receipt/resend');
      final delivery = Map<String, dynamic>.from(result['emailDelivery'] ?? {});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(delivery['pending'] == true
              ? 'Receipt remains stored and downloadable; email delivery is still pending. Check SMTP configuration.'
              : 'Receipt email sent to the parent and school administrators.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  Future<void> saveSchoolClass() async {
    final id = schoolId;
    final name = newSchoolClass.text.trim();
    if (id == null || name.isEmpty) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Enter a class or grade name first.')));
      return;
    }
    await _action(() async {
      final result = await app.api
          .call('POST', '/api/schools/$id/classes', {'className': name});
      schoolClasses = List<dynamic>.from(result['classes'] ?? schoolClasses);
      final savedName = (result['className'] ?? name).toString();
      feeStructureClass.text = savedName;
      newSchoolClass.clear();
      if (mounted) setState(() {});
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Class/grade "$savedName" is configured and available in fee setup.')));
    });
  }

  /// Saves a new class/academic-period fee template version.
  /// The API validates amounts and leaves previously issued charges unchanged.
  Future<void> saveFeeStructure() async {
    final id = schoolId;
    final className = feeStructureClass.text.trim();
    final academicYear = feeStructureYear.text.trim();
    final term = feeStructureTerm.text.trim();
    final items = <Map<String, dynamic>>[];
    for (final line in feeStructureItems.text.split(RegExp(r'\r?\n'))) {
      final value = line.trim();
      if (value.isEmpty) continue;
      final separator = value.lastIndexOf(':');
      final description =
          separator > 0 ? value.substring(0, separator).trim() : '';
      final itemAmount = separator > 0
          ? int.tryParse(value.substring(separator + 1).trim())
          : null;
      if (description.isEmpty || itemAmount == null || itemAmount <= 0) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Enter each fee as Description:Amount, for example Tuition:12000.')));
        return;
      }
      items.add({'description': description, 'amount': itemAmount});
    }
    if (id == null ||
        className.isEmpty ||
        academicYear.isEmpty ||
        term.isEmpty ||
        items.isEmpty) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Complete the class, academic year, term and at least one fee item.')));
      return;
    }
    await _action(() async {
      final result =
          await app.api.call('POST', '/api/schools/$id/fee-structures', {
        'className': className,
        'academicYear': academicYear,
        'term': term,
        'items': items,
      });
      feeStructureItems.clear();
      await loadSection();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                (result['note'] ?? 'Fee structure saved as a new version.')
                    .toString())));
    });
  }

  Future<void> issueFeeStructure(Map<String, dynamic> structure) async {
    final id = schoolId;
    final structureId = structure['_id']?.toString() ?? '';
    if (id == null || structureId.isEmpty) return;
    await _action(() async {
      final result = await app.api.call(
          'POST', '/api/schools/$id/fee-structures/$structureId/issue', {});
      await loadSection();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Charges created: ${result['chargesCreated'] ?? 0}; existing charges preserved: ${result['existingChargesPreserved'] ?? 0}.')));
    });
  }

  Future<void> startFeePayment() async {
    final id = schoolId;
    if (id == null) return;
    if (_parentFeePaymentOptions().isEmpty ||
        _selectedParentFeePaymentMethod().isEmpty) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'The school has not configured a supported payment destination. Please contact the school office.'),
        ));
      return;
    }
    final n = int.tryParse(amount.text.trim());
    if (n == null ||
        n < 1 ||
        feeStudent.text.trim().isEmpty ||
        feeTerm.text.trim().isEmpty ||
        parentFeePaymentMethod.isEmpty) return;
    await _action(() async {
      final r = await app.api.call('POST', '/api/schools/$id/fees', {
        'studentName': feeStudent.text.trim(),
        'amount': n,
        'term': feeTerm.text.trim(),
        'phone': payerPhone.text.trim(),
        'paymentMethod': parentFeePaymentMethod,
      });
      final p = Map<String, dynamic>.from(r['paymentDestination'] ?? {});
      final method = switch (p['method']) {
        'mpesa_send_money' => 'Send Money to ${p['officialPhone']}',
        'mpesa_paybill' => 'Paybill: ${p['paybillNumber']}',
        'mpesa_till' => 'Till: ${p['tillNumber']}',
        'bank' => 'Bank: ${p['bankName']} / ${p['accountNumber']}',
        _ => 'School payment destination',
      };
      final isManualMpesa = p['method'] == 'mpesa_send_money';
      if (mounted)
        showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: Text((r['payment']?['status'] ?? '').toString() ==
                            'PENDING_STK'
                        ? 'M-Pesa prompt requested'
                        : 'Fee payment recorded as pending'),
                    content: Text(
                        '${r['note'] ?? ''}\n\nSchool destination: $method${isManualMpesa ? '\nSend KSh $n using M-Pesa Send Money, then share the M-Pesa receipt with the school. This payment remains pending until the school verifies it.' : ''}\nReference: ${r['payment']?['paymentReference'] ?? ''}'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Close'))
                    ]));
      amount.clear();
      await loadSection();
    });
  }

  Future<void> registerStudent() async {
    final id = schoolId;
    if (id == null ||
        admissionNumber.text.trim().isEmpty ||
        registeredStudentName.text.trim().isEmpty ||
        studentClass.text.trim().isEmpty) return;
    await _action(() async {
      await app.api.call('POST', '/api/schools/$id/students', {
        'admissionNumber': admissionNumber.text.trim(),
        'fullName': registeredStudentName.text.trim(),
        'className': studentClass.text.trim(),
        'guardianName': guardianName.text.trim(),
        'guardianPhone': guardianPhone.text.trim(),
        'guardianEmail': guardianEmail.text.trim()
      });
      admissionNumber.clear();
      registeredStudentName.clear();
      studentClass.clear();
      guardianName.clear();
      guardianPhone.clear();
      guardianEmail.clear();
      await loadSection();
    });
  }

  Future<void> promoteSchoolClass() async {
    final id = schoolId;
    final fromClass = promotionFromClass.text.trim();
    final toClass = promotionToClass.text.trim();
    final academicYear = promotionYear.text.trim();
    if (id == null ||
        fromClass.isEmpty ||
        toClass.isEmpty ||
        academicYear.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Enter the current class, next class and academic year first.'),
        ));
      }
      return;
    }
    if (fromClass.toLowerCase() == toClass.toLowerCase()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('The next class must be different from the current class.'),
      ));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Promote the whole class?'),
        content: Text(
            'Move every active pupil in "$fromClass" to "$toClass" for academic year $academicYear? This operation is recorded in each pupil’s promotion history and cannot be repeated for the same class and year.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Promote class')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _action(() async {
      final result = await app.api
          .call('POST', '/api/schools/$id/students/promote-class', {
        'fromClass': fromClass,
        'toClass': toClass,
        'academicYear': academicYear,
      });
      await loadSection();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(result['message']?.toString() ?? 'Class promotion completed.'),
      ));
      promotionFromClass.clear();
      promotionToClass.clear();
    });
  }

  Future<void> _transferSchoolStudent(
      String studentId, String studentName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Remove transferred pupil?'),
        content: Text(
            'Mark $studentName as transferred and remove them from this school’s active register? Historical fees, receipts, attendance and academic records will be preserved.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Mark transferred')),
        ],
      ),
    );
    if (confirmed != true || !mounted || schoolId == null) return;
    try {
      await app.api.call(
          'POST', '/api/schools/$schoolId/students/$studentId/transfer', {});
      await loadSection();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            '$studentName was removed from the active register. Historical records were preserved.'),
      ));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Could not mark pupil as transferred: ${friendlyErrorMessage(error)}'),
      ));
    }
  }

  Future<void> saveAttendance() async {
    final id = schoolId;
    if (id == null || attendanceStudentId.isEmpty) return;
    await _action(() async {
      await app.api.call('POST', '/api/schools/$id/attendance', {
        'studentId': attendanceStudentId,
        'date': attendanceDate.text.trim(),
        'status': attendanceStatus,
        'note': attendanceNote.text.trim()
      });
      attendanceNote.clear();
      await loadSection();
    });
  }

  Future<void> saveAssessment() async {
    final id = schoolId;
    if (id == null ||
        assessmentStudentId.isEmpty ||
        subjectName.text.trim().isEmpty ||
        assessmentName.text.trim().isEmpty ||
        assessmentTerm.text.trim().isEmpty) return;
    await _action(() async {
      await app.api.call('POST', '/api/schools/$id/academics', {
        'studentId': assessmentStudentId,
        'gradingMode': 'CBC',
        'subject': subjectName.text.trim(),
        'learningArea': subjectName.text.trim(),
        'assessment': assessmentName.text.trim(),
        'term': assessmentTerm.text.trim(),
        'academicYear': assessmentYear.text.trim(),
        'strand': assessmentStrand.text.trim(),
        'subStrand': assessmentSubStrand.text.trim(),
        'competencyLevel': competencyLevel,
        'teacherNote': teacherNote.text.trim()
      });
      subjectName.clear();
      assessmentName.clear();
      assessmentStrand.clear();
      assessmentSubStrand.clear();
      teacherNote.clear();
      await loadSection();
    });
  }

  Future<void> _editAttendanceRecord(Map<String, dynamic> record) async {
    final id = schoolId;
    if (id == null) return;
    final dateController = TextEditingController(
        text: record['date']?.toString().split('T').first ?? '');
    final noteController =
        TextEditingController(text: (record['note'] ?? '').toString());
    var status = (record['status'] ?? 'present').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Edit attendance'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: dateController,
                  decoration:
                      const InputDecoration(labelText: 'Date (YYYY-MM-DD)')),
              DropdownButtonFormField<String>(
                initialValue: status,
                decoration:
                    const InputDecoration(labelText: 'Attendance status'),
                items: const [
                  DropdownMenuItem(value: 'present', child: Text('Present')),
                  DropdownMenuItem(value: 'absent', child: Text('Absent')),
                  DropdownMenuItem(value: 'late', child: Text('Late')),
                  DropdownMenuItem(value: 'excused', child: Text('Excused')),
                ],
                onChanged: (value) =>
                    setDialogState(() => status = value ?? 'present'),
              ),
              TextField(
                  controller: noteController,
                  decoration: const InputDecoration(labelText: 'Note')),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Save changes')),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await _action(() async {
        await app.api
            .call('PATCH', '/api/schools/$id/attendance/${record['_id']}', {
          'date': dateController.text.trim(),
          'status': status,
          'note': noteController.text.trim(),
        });
        await loadSection();
      });
    }
    dateController.dispose();
    noteController.dispose();
  }

  Future<void> _editAcademicRecord(Map<String, dynamic> record) async {
    final id = schoolId;
    if (id == null) return;
    final subject =
        TextEditingController(text: (record['subject'] ?? '').toString());
    final assessment =
        TextEditingController(text: (record['assessment'] ?? '').toString());
    final term = TextEditingController(text: (record['term'] ?? '').toString());
    final year = TextEditingController(
        text: (record['academicYear'] ?? DateTime.now().year).toString());
    final strand =
        TextEditingController(text: (record['strand'] ?? '').toString());
    final subStrand =
        TextEditingController(text: (record['subStrand'] ?? '').toString());
    final note =
        TextEditingController(text: (record['teacherNote'] ?? '').toString());
    var level = (record['competencyLevel'] ?? 'ME').toString();
    if (!['EE', 'ME', 'AE', 'BE', 'NE'].contains(level)) level = 'ME';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Edit CBC assessment'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: subject,
                  decoration: const InputDecoration(
                      labelText: 'Learning area / subject')),
              TextField(
                  controller: assessment,
                  decoration: const InputDecoration(
                      labelText: 'Assessment / activity')),
              TextField(
                  controller: term,
                  decoration: const InputDecoration(labelText: 'Term')),
              TextField(
                  controller: year,
                  decoration:
                      const InputDecoration(labelText: 'Academic year')),
              TextField(
                  controller: strand,
                  decoration: const InputDecoration(labelText: 'Strand')),
              TextField(
                  controller: subStrand,
                  decoration: const InputDecoration(labelText: 'Sub-strand')),
              DropdownButtonFormField<String>(
                initialValue: level,
                decoration:
                    const InputDecoration(labelText: 'CBC achievement level'),
                items: const [
                  DropdownMenuItem(
                      value: 'EE', child: Text('EE — Exceeding Expectations')),
                  DropdownMenuItem(
                      value: 'ME', child: Text('ME — Meeting Expectations')),
                  DropdownMenuItem(
                      value: 'AE',
                      child: Text('AE — Approaching Expectations')),
                  DropdownMenuItem(
                      value: 'BE', child: Text('BE — Below Expectations')),
                  DropdownMenuItem(
                      value: 'NE', child: Text('NE — Not Evaluated')),
                ],
                onChanged: (value) =>
                    setDialogState(() => level = value ?? 'ME'),
              ),
              TextField(
                  controller: note,
                  decoration:
                      const InputDecoration(labelText: 'Teacher observation')),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Save changes')),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await _action(() async {
        await app.api
            .call('PATCH', '/api/schools/$id/academics/${record['_id']}', {
          'gradingMode': 'CBC',
          'subject': subject.text.trim(),
          'learningArea': subject.text.trim(),
          'assessment': assessment.text.trim(),
          'term': term.text.trim(),
          'academicYear': year.text.trim(),
          'strand': strand.text.trim(),
          'subStrand': subStrand.text.trim(),
          'competencyLevel': level,
          'teacherNote': note.text.trim(),
        });
        await loadSection();
      });
    }
    for (final controller in [
      subject,
      assessment,
      term,
      year,
      strand,
      subStrand,
      note
    ]) {
      controller.dispose();
    }
  }

  Future<void> _openPrivateParentChat(String userId) async {
    if (!['admin', 'staff', 'parent'].contains(role) ||
        userId.isEmpty ||
        userId == 'null' ||
        userId == app.user?['id']?.toString()) return;
    // Parents may only start school-private chats with an active school
    // administrator/staff member returned by this school's member directory.
    if (role == 'parent' &&
        !members.whereType<Map>().any((member) =>
            member['userId']?.toString() == userId &&
            ['admin', 'staff'].contains(member['role']?.toString()))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Choose an administrator or staff member from this school.')));
      return;
    }
    try {
      final result = await app.api
          .call('POST', '/api/conversations/direct', {'userId': userId});
      if (!mounted) return;
      final conversation = Map<String, dynamic>.from(result['conversation']);
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => Chat(conversation: conversation)));
      if (mounted) loadSection();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not open private chat: ${friendlyErrorMessage(error)}')));
    }
  }

  Future<void> _startPrivateSchoolConversation() async {
    if (role != 'parent') return;

    // Parents should contact the school office or staff linked to their own
    // children, rather than unrelated staff such as cooks or cleaners.
    final parentStudentNames = students
        .whereType<Map>()
        .map((student) => (student['fullName'] ?? '').toString().trim())
        .where((name) => name.isNotEmpty)
        .toSet();
    final linkedClassByStudent = <String, String>{};
    for (final student in students.whereType<Map>()) {
      final name = (student['fullName'] ?? '').toString().trim();
      final className = (student['className'] ?? '').toString().trim();
      if (name.isNotEmpty && className.isNotEmpty) {
        linkedClassByStudent[name.toLowerCase()] = className;
      }
    }

    String contactDescription(Map member) {
      final contactRole = (member['role'] ?? '').toString().toLowerCase();
      if (contactRole == 'admin') return 'School administrator';
      final designation = (member['staffDesignation'] ?? '').toString().trim();
      final linkedNames = (member['studentNames'] as List? ?? [])
          .map((name) => name.toString().trim())
          .where((name) =>
              name.isNotEmpty &&
              parentStudentNames.any((parentName) =>
                  parentName.toLowerCase() == name.toLowerCase()))
          .toList();
      final classes = linkedNames
          .map((name) => linkedClassByStudent[name.toLowerCase()] ?? '')
          .where((name) => name.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      final label = designation.isNotEmpty ? designation : 'Staff';
      if (classes.isNotEmpty) return '$label • ${classes.join(', ')}';
      if (linkedNames.isNotEmpty) return '$label • linked to your child';
      return label;
    }

    final contacts = members.whereType<Map>().where((member) {
      final contactRole = member['role']?.toString();
      final userId = member['userId']?.toString() ?? '';
      if (userId.isEmpty || !['admin', 'staff'].contains(contactRole))
        return false;
      if (contactRole == 'admin') return true;
      final designation =
          (member['staffDesignation'] ?? '').toString().trim().toLowerCase();
      if (!['teacher', 'class teacher', 'subject teacher', 'head teacher']
          .contains(designation)) return false;
      final linkedNames = (member['studentNames'] as List? ?? [])
          .map((name) => name.toString().trim().toLowerCase())
          .where((name) => name.isNotEmpty)
          .toSet();
      // Teachers are selectable even when the school has not linked individual pupils to them.
      return linkedNames.isEmpty ||
          linkedNames.any((name) => parentStudentNames
              .any((parentName) => parentName.toLowerCase() == name));
    }).toList()
      ..sort((a, b) {
        final roleOrder = (a['role'] == 'admin' ? 0 : 1)
            .compareTo(b['role'] == 'admin' ? 0 : 1);
        if (roleOrder != 0) return roleOrder;
        return (a['name'] ?? a['email'] ?? '')
            .toString()
            .toLowerCase()
            .compareTo(
                (b['name'] ?? b['email'] ?? '').toString().toLowerCase());
      });

    if (contacts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'No school administrator or teaching staff contact is available yet.')));
      return;
    }
    String? selectedUserId = contacts.first['userId'].toString();
    final recipient = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Start a private school conversation'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'Choose the school administrator or a teacher (class teacher, subject teacher, or head teacher). Non-teaching staff such as cooks and cleaners are not listed. Only you and the selected contact will see this private conversation.'),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: selectedUserId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'School contact',
                  border: OutlineInputBorder(),
                ),
                items: contacts
                    .map((member) => DropdownMenuItem<String>(
                          value: member['userId'].toString(),
                          child: Text(
                            '${member['name'] ?? member['email'] ?? 'School contact'} • ${contactDescription(member)}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                    .toList(),
                onChanged: (value) =>
                    setDialogState(() => selectedUserId = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: selectedUserId == null
                  ? null
                  : () => Navigator.pop(dialogContext, selectedUserId),
              icon: const Icon(Icons.lock_outline),
              label: const Text('Open private chat'),
            ),
          ],
        ),
      ),
    );
    if (recipient != null && mounted) await _openPrivateParentChat(recipient);
  }

  Widget field(TextEditingController c, String label,
          {String? hint, TextInputType? keyboard}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
              controller: c,
              keyboardType: keyboard,
              decoration: InputDecoration(
                  labelText: label,
                  hintText: hint,
                  border: const OutlineInputBorder())));
  Widget secretField(TextEditingController c, String label) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
          controller: c,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder())));
  Widget actionButton(String label, FutureOr<void> Function() onPressed,
          {IconData icon = Icons.check}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SizedBox(
              width: double.infinity,
              child: AsyncActionButton(
                  label: label, onPressed: onPressed, icon: icon)));

  @override
  Widget build(BuildContext context) {
    final isAdmin = role == 'admin' && isOwner;
    final searchNeedle = schoolSearchQuery.trim().toLowerCase();
    final schoolClasses = students
        .whereType<Map>()
        .map((student) => (student['className'] ?? '').toString().trim())
        .where((name) => name.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    String searchableSchoolText(dynamic value) {
      if (value == null) return '';
      if (value is Map) {
        return value.entries
            .map((entry) => '${entry.key} ${searchableSchoolText(entry.value)}')
            .join(' ')
            .toLowerCase();
      }
      if (value is Iterable) {
        return value.map(searchableSchoolText).join(' ').toLowerCase();
      }
      return value.toString().toLowerCase();
    }

    bool matchesSchoolRecord(dynamic raw, {bool applyClassFilter = true}) {
      if (raw is! Map) return false;
      if (applyClassFilter && schoolClassFilter != 'all') {
        final rawClass = (raw['className'] ?? '').toString().trim();
        if (rawClass != schoolClassFilter) {
          final studentId = (raw['studentId'] ?? '').toString();
          final studentName =
              (raw['studentName'] ?? '').toString().trim().toLowerCase();
          final linked = students
              .whereType<Map>()
              .where((student) =>
                  (studentId.isNotEmpty &&
                      (student['_id'] ?? '').toString() == studentId) ||
                  (studentName.isNotEmpty &&
                      (student['fullName'] ?? '')
                              .toString()
                              .trim()
                              .toLowerCase() ==
                          studentName))
              .toList();
          if (linked.isEmpty ||
              (linked.first['className'] ?? '').toString().trim() !=
                  schoolClassFilter) {
            return false;
          }
        }
      }
      return searchNeedle.isEmpty ||
          searchableSchoolText(raw).contains(searchNeedle);
    }

    List<dynamic> filterSchoolRecords(
      List<dynamic> records, {
      bool applyClassFilter = true,
    }) =>
        records
            .where((record) => matchesSchoolRecord(
                  record,
                  applyClassFilter: applyClassFilter,
                ))
            .toList();

    final visibleStudents = filterSchoolRecords(students);
    final visibleMembers =
        filterSchoolRecords(members, applyClassFilter: false);
    final visibleFees = filterSchoolRecords(fees);
    final visibleReceipts = visibleFees
        .where((payment) => payment is Map && payment['status'] == 'CONFIRMED')
        .toList();
    final visibleFeeBalances = filterSchoolRecords(feeBalances);
    final visibleAttendance = filterSchoolRecords(
        role == 'parent' && attendanceStudentId.isNotEmpty
            ? attendance
                .where((item) =>
                    item is Map &&
                    item['studentId']?.toString() == attendanceStudentId)
                .toList()
            : attendance);
    final visibleAssessments = filterSchoolRecords(
        role == 'parent' && assessmentStudentId.isNotEmpty
            ? assessments
                .where((item) =>
                    item is Map &&
                    item['studentId']?.toString() == assessmentStudentId)
                .toList()
            : assessments);
    return Scaffold(
      body: RefreshIndicator(
          onRefresh: loadSchools,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text('School workspace',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const SizedBox(height: 14),
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Find your school',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          const Text(
                              'Search verified schools by name. Finding a school does not grant access; membership still requires an invitation.'),
                          const SizedBox(height: 8),
                          TextField(
                            controller: schoolDirectoryQuery,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => searchSchoolDirectory(),
                            decoration: InputDecoration(
                              labelText: 'Search school name',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: IconButton(
                                tooltip: 'Search schools',
                                onPressed: schoolDirectoryLoading
                                    ? null
                                    : searchSchoolDirectory,
                                icon: schoolDirectoryLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                    : const Icon(Icons.arrow_forward),
                              ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          if (schoolDirectoryResults.isNotEmpty)
                            ...schoolDirectoryResults.map((school) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const CircleAvatar(
                                      child: Icon(Icons.school_outlined)),
                                  title: Text(
                                      school['name']?.toString() ?? 'School'),
                                  subtitle:
                                      Text('Code: ${school['code'] ?? ''}'),
                                  trailing: const Icon(Icons.add_link),
                                  onTap: () => setState(() {
                                    joinSchoolCode.text =
                                        school['code']?.toString() ?? '';
                                  }),
                                )),
                          if (schoolDirectoryHasSearched &&
                              schoolDirectoryResults.isEmpty &&
                              schoolDirectoryQuery.text.trim().length >= 2 &&
                              !schoolDirectoryLoading)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                  'No verified schools found. You can still join with an invitation code below.'),
                            ),
                          const Divider(height: 24),
                          const Text('Or join with an invitation code',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          field(joinSchoolCode, 'School invitation code'),
                          DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: memberRole,
                              decoration: const InputDecoration(
                                  labelText: 'Join as',
                                  border: OutlineInputBorder()),
                              items: const [
                                DropdownMenuItem(
                                    value: 'parent',
                                    child: Text('Parent / guardian')),
                                DropdownMenuItem(
                                    value: 'staff',
                                    child: Text('Teacher / staff'))
                              ],
                              onChanged: (v) =>
                                  setState(() => memberRole = v ?? 'parent')),
                          if (memberRole == 'staff') ...[
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: staffDesignation,
                              decoration: const InputDecoration(
                                  labelText: 'Staff role / designation',
                                  border: OutlineInputBorder()),
                              items: const [
                                DropdownMenuItem(
                                    value: 'Teacher', child: Text('Teacher')),
                                DropdownMenuItem(
                                    value: 'Class teacher',
                                    child: Text('Class teacher')),
                                DropdownMenuItem(
                                    value: 'Subject teacher',
                                    child: Text('Subject teacher')),
                                DropdownMenuItem(
                                    value: 'Head teacher',
                                    child: Text('Head teacher')),
                                DropdownMenuItem(
                                    value: 'Cook', child: Text('Cook')),
                                DropdownMenuItem(
                                    value: 'Cleaner', child: Text('Cleaner')),
                                DropdownMenuItem(
                                    value: 'Other staff',
                                    child: Text('Other staff')),
                              ],
                              onChanged: (value) => setState(
                                  () => staffDesignation = value ?? 'Teacher'),
                            ),
                            field(joinStaffCode, 'Staff invitation code'),
                          ],
                          field(studentNames, 'Linked student name(s)'),
                          actionButton('Join school', joinSchool,
                              icon: Icons.group_add),
                        ]))),
            if (schools.isNotEmpty)
              DropdownButtonFormField<String>(
                  initialValue: schoolId,
                  decoration: const InputDecoration(
                      labelText: 'Your school', border: OutlineInputBorder()),
                  items: schools
                      .map((s) => DropdownMenuItem<String>(
                          value: s['id'].toString(),
                          child: Text(s['name'].toString(),
                              overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (id) {
                    final s =
                        schools.cast<Map>().firstWhere((x) => x['id'] == id);
                    setState(() => _selectSchool(Map<String, dynamic>.from(s)));
                  }),
            if (schoolId != null)
              Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      isOwner
                          ? 'Owner verified: you created this school workspace. Only your account can change school settings and administer it.'
                          : "Membership verified: your account is not this school's owner. Owner-only settings and administration are locked.",
                      style: TextStyle(
                          color: isOwner
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.secondary,
                          fontWeight: FontWeight.w600))),
            if (isAdmin && schoolCode.text.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      'Share this school invitation code with parents and staff: ${schoolCode.text}',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600))),
            if (isAdmin && staffInviteCode.text.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                      'Private staff invitation code (share with staff only): ${staffInviteCode.text}',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.secondary,
                          fontWeight: FontWeight.w600))),
            ...[
              field(schoolName, 'Official school name'),
              field(schoolCode, 'Proposed unique school code',
                  hint: 'e.g. NAIROBI-PRI'),
              field(schoolCounty, 'County where the school is located'),
              field(schoolOfficialEmail, 'Official school email',
                  hint: 'Use the school’s official contact email'),
              field(schoolOfficialPhone, 'Official school phone number',
                  hint: 'The school office contact number',
                  keyboard: TextInputType.phone),
              actionButton('Create a school workspace', createSchool,
                  icon: Icons.add_business),
            ],
            if (schoolVerificationRequests.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('School verification requests',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ...schoolVerificationRequests.map((raw) {
                final request = Map<String, dynamic>.from(raw as Map);
                final status = (request['status'] ?? 'PENDING').toString();
                return Card(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  (request['schoolName'] ?? 'School request')
                                      .toString(),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              Text(
                                  'Code: ${request['proposedCode'] ?? ''} • County: ${request['county'] ?? ''}'),
                              Text(
                                  'Official contact: ${request['officialEmail'] ?? ''} • ${request['officialPhone'] ?? ''}'),
                              Text('Status: $status'),
                              if ((request['reviewNote'] ?? '')
                                  .toString()
                                  .isNotEmpty)
                                Text((request['reviewNote']).toString()),
                              if (isSchoolVerificationReviewer &&
                                  status == 'PENDING')
                                Wrap(spacing: 8, children: [
                                  FilledButton.icon(
                                      onPressed: () => reviewSchoolVerification(
                                          request, 'APPROVE'),
                                      icon: const Icon(Icons.verified),
                                      label: const Text('Approve')),
                                  OutlinedButton.icon(
                                      onPressed: () => reviewSchoolVerification(
                                          request, 'REJECT'),
                                      icon: const Icon(Icons.block),
                                      label: const Text('Reject')),
                                ]),
                            ])));
              }),
            ],
            if (schoolId != null && isOwner) ...[
              const SizedBox(height: 12),
              // Billing logic remains available for future settings screens, but the large billing banner is intentionally hidden.
            ],
            if (schoolId != null) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(
                    label: const Text('Messages'),
                    selected: section == 0,
                    onSelected: (_) {
                      setState(() {
                        section = 0;
                        recordPage = 1;
                      });
                      loadSection();
                    }),
                ChoiceChip(
                    label: const Text('Fees'),
                    selected: section == 2,
                    onSelected: (_) {
                      setState(() {
                        section = 2;
                        recordPage = 1;
                      });
                      loadSection();
                    }),
                ChoiceChip(
                    label: const Text('Receipts'),
                    selected: section == 8,
                    onSelected: (_) {
                      setState(() {
                        section = 8;
                        recordPage = 1;
                      });
                      loadSection();
                    }),
                if (role == 'staff' || isAdmin)
                  ChoiceChip(
                      label: const Text('Members'),
                      selected: section == 3,
                      onSelected: (_) {
                        setState(() {
                          section = 3;
                          recordPage = 1;
                        });
                        loadSection();
                      }),
                if (isAdmin)
                  ChoiceChip(
                      label: const Text('Fee setup'),
                      selected: section == 9,
                      onSelected: (_) {
                        setState(() {
                          section = 9;
                          recordPage = 1;
                        });
                        loadSection();
                      }),
                if (isAdmin)
                  ChoiceChip(
                      label: const Text('Payment setup'),
                      selected: section == 4,
                      onSelected: (_) {
                        setState(() => section = 4);
                      }),
                ChoiceChip(
                    label: const Text('Students'),
                    selected: section == 5,
                    onSelected: (_) {
                      setState(() {
                        section = 5;
                        recordPage = 1;
                      });
                      loadSection();
                    }),
                ChoiceChip(
                    label: const Text('Attendance'),
                    selected: section == 6,
                    onSelected: (_) {
                      setState(() {
                        section = 6;
                        recordPage = 1;
                      });
                      loadSection();
                    }),
                ChoiceChip(
                    label: const Text('Academics'),
                    selected: section == 7,
                    onSelected: (_) {
                      setState(() {
                        section = 7;
                        recordPage = 1;
                      });
                      loadSection();
                    }),
              ]),
              const SizedBox(height: 12),
              if (schoolId != null &&
                  [0, 2, 3, 5, 6, 7, 8].contains(section)) ...[
                TextField(
                  key: ValueKey('school-record-search-$schoolId-$section'),
                  controller: schoolSearchController,
                  onChanged: (value) =>
                      setState(() => schoolSearchQuery = value),
                  onSubmitted: (_) {
                    setState(() => recordPage = 1);
                    loadSection();
                  },
                  decoration: InputDecoration(
                    labelText: section == 0
                        ? 'Search messages and parent/staff names'
                        : 'Search school records',
                    hintText: section == 0
                        ? 'Type a parent/staff name or message text, then submit'
                        : 'Student, admission number, subject, status or receipt',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: schoolSearchQuery.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              schoolSearchController.clear();
                              setState(() => schoolSearchQuery = '');
                            },
                            icon: const Icon(Icons.clear)),
                    border: const OutlineInputBorder(),
                    filled: true,
                  ),
                ),
                if (section != 3 && schoolClasses.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('school-record-class-filter'),
                    initialValue: schoolClassFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Filter by class / grade',
                      prefixIcon: Icon(Icons.class_outlined),
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(
                          value: 'all', child: Text('All classes / grades')),
                      ...schoolClasses.map((name) =>
                          DropdownMenuItem(value: name, child: Text(name))),
                    ],
                    onChanged: (value) =>
                        setState(() => schoolClassFilter = value ?? 'all'),
                  ),
                ],
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 14),
              if (loading)
                const Center(
                    child: Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator())),
              if (error != null)
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              if (section == 0) ...[
                if (role == 'parent')
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.lock_outline,
                                  color: Colors.indigo),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Private conversation with school',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          const Text(
                              'Send a confidential message directly to a school administrator or staff member. Other parents cannot see this chat.'),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _startPrivateSchoolConversation,
                              icon: const Icon(Icons.chat_bubble_outline),
                              label: const Text('Start private conversation'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        role == 'parent'
                            ? 'Filter school messages'
                            : 'Filter messages by date',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final option in const [
                            ('today', 'Today'),
                            ('week', 'This week'),
                            ('month', 'This month'),
                            ('all', 'All messages'),
                          ])
                            ChoiceChip(
                              label: Text(option.$2),
                              selected: messagePeriodFilter == option.$1,
                              onSelected: (selected) {
                                if (!selected) return;
                                setState(() {
                                  messagePeriodFilter = option.$1;
                                  recordPage = 1;
                                });
                                loadSection();
                              },
                            ),
                        ],
                      ),
                      if (role == 'parent')
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text(
                            'Choose a period to view school announcements and messages sent to parents.',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
                if (isAdmin)
                  DropdownButtonFormField<String>(
                    initialValue: messageAudienceFilter,
                    decoration: const InputDecoration(
                        labelText: 'Filter messages by audience',
                        border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(
                          value: 'all', child: Text('All message types')),
                      DropdownMenuItem(
                          value: 'school_inbox',
                          child: Text('Parent/staff inbox replies')),
                      DropdownMenuItem(
                          value: 'direct', child: Text('Direct messages')),
                      DropdownMenuItem(
                          value: 'all_parents',
                          child: Text('Parents announcements')),
                      DropdownMenuItem(
                          value: 'all_staff',
                          child: Text('Staff announcements')),
                      DropdownMenuItem(
                          value: 'all_school',
                          child: Text('Whole school announcements')),
                    ],
                    onChanged: (value) {
                      setState(() {
                        messageAudienceFilter = value ?? 'all';
                        recordPage = 1;
                      });
                      loadSection();
                    },
                  ),
                if (role == 'parent' || role == 'staff')
                  const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Text(
                          'Messages are sent to this school workspace inbox. Chatify platform administrators are not selectable recipients.')),
                if (role == 'admin')
                  DropdownButtonFormField<String>(
                      initialValue: audience,
                      decoration: const InputDecoration(labelText: 'Send to'),
                      items: [
                        if (!scheduleSchoolEvent)
                          const DropdownMenuItem(
                              value: 'direct',
                              child: Text('One parent or staff member')),
                        const DropdownMenuItem(
                            value: 'all_parents', child: Text('All parents')),
                        const DropdownMenuItem(
                            value: 'all_staff', child: Text('All staff')),
                        const DropdownMenuItem(
                            value: 'all_school', child: Text('Whole school'))
                      ],
                      onChanged: (v) =>
                          setState(() => audience = v ?? 'all_parents')),
                if (role == 'admin' && audience == 'direct')
                  DropdownButtonFormField<String>(
                      initialValue: members.any((m) =>
                              m['userId']?.toString() ==
                              recipientIdController.text)
                          ? recipientIdController.text
                          : null,
                      decoration: const InputDecoration(
                          labelText: 'Message recipient',
                          border: OutlineInputBorder()),
                      items: members
                          .map((m) => DropdownMenuItem<String>(
                              value: m['userId'].toString(),
                              child: Text(
                                  '${m['name'] ?? m['email'] ?? 'School contact'} • ${m['role']}',
                                  overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) =>
                          setState(() => recipientIdController.text = v ?? '')),
                if (!scheduleSchoolEvent) ...[
                  field(messageSubject, 'Subject (optional)'),
                  field(messageBody, 'Message'),
                ],
                if (role == 'admin')
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Schedule a school conference/event'),
                    subtitle: const Text(
                        'Publish it inside Messages with date, time and location.'),
                    value: scheduleSchoolEvent,
                    onChanged: (value) => setState(() {
                      scheduleSchoolEvent = value;
                      if (value && audience == 'direct')
                        audience = 'all_parents';
                    }),
                  ),
                if (scheduleSchoolEvent && role == 'admin') ...[
                  field(conferenceTitle, 'Event / conference title'),
                  field(conferenceAgenda, 'Agenda / details'),
                  field(conferenceDate, 'Event date (YYYY-MM-DD)',
                      hint: '2026-10-25'),
                  field(conferenceStartTime, 'Start time (24-hour HH:MM)',
                      hint: '10:00'),
                  field(conferenceEndTime, 'End time (24-hour HH:MM)',
                      hint: '11:00'),
                  field(conferenceLocation, 'Location (optional)'),
                ],
                actionButton(
                    scheduleSchoolEvent
                        ? 'Publish event in messages'
                        : 'Send message / announcement',
                    sendMessage,
                    icon: scheduleSchoolEvent ? Icons.event : Icons.send),
                ...messages.map((m) => _swipeSchoolRecord(
                    id: m['_id'].toString(),
                    label: 'message',
                    endpoint: 'messages/${m['_id']}',
                    child: Card(
                        child: ListTile(
                            leading:
                                const Icon(Icons.mark_chat_unread_outlined),
                            title: Text(
                                (m['subject'] ?? 'School message').toString()),
                            subtitle: Text([
                              '${m['sender'] is Map ? (m['sender']['name'] ?? 'School member') : 'School member'}',
                              if (m['messageType'] == 'conference')
                                'EVENT • ${m['startsAt'] ?? ''} – ${m['endsAt'] ?? ''}',
                              if ((m['location'] ?? '').toString().isNotEmpty)
                                m['location'].toString(),
                              (m['body'] ?? '').toString(),
                            ].where((line) => line.isNotEmpty).join(' • ')),
                            isThreeLine: true,
                            trailing: (role == 'admin' || role == 'staff') &&
                                    m['senderId'] != null &&
                                    m['senderId'].toString() !=
                                        app.user?['id']?.toString()
                                ? IconButton(
                                    tooltip: 'Reply privately to sender',
                                    icon: const Icon(Icons.lock_outline),
                                    onPressed: () => _openPrivateParentChat(
                                        m['senderId'].toString()))
                                : null)))),
                _schoolPager(),
              ],
              if (section == 2) ...[
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!isOwner) ...[
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: FilledButton.icon(
                                    onPressed: showSchoolSupportOptions,
                                    icon: const Icon(
                                        Icons.volunteer_activism_outlined),
                                    label: const Text('Donate / Support Us'),
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                              Text(
                                  (feePaymentOptions['schoolName'] ?? 'School')
                                          .toString() +
                                      ' payment options',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16)),
                              if ((feePaymentOptions['officialPhone'] ?? '')
                                  .toString()
                                  .isNotEmpty)
                                Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                        'School phone: ${feePaymentOptions['officialPhone']}')),
                              const SizedBox(height: 6),
                              if (feePaymentOptions['configured'] != true &&
                                  (feePaymentOptions['officialPhone']
                                          ?.toString()
                                          .isEmpty ??
                                      true))
                                const Text(
                                    'The school has not configured a fee payment method yet. Do not send money to an unverified number. Contact the school office.'),
                              if (feePaymentOptions['method'] ==
                                  'mpesa_paybill')
                                Text(
                                    'M-Pesa Paybill: ${feePaymentOptions['paybillNumber'] ?? 'Not provided'}'),
                              if (feePaymentOptions['method'] == 'mpesa_till')
                                Text(
                                    'M-Pesa Buy Goods Till: ${feePaymentOptions['tillNumber'] ?? 'Not provided'}'),
                              if (feePaymentOptions['method'] == 'bank')
                                Text(
                                    'Bank: ${feePaymentOptions['bankName'] ?? 'Not provided'} • Account: ${feePaymentOptions['accountNumber'] ?? 'Contact school office'}'),
                              if (feePaymentOptions['method'] != null &&
                                  feePaymentOptions['method'] != 'bank' &&
                                  feePaymentOptions['darajaConfigured'] != true)
                                const Text(
                                    'The school payment number is saved, but its Daraja STK Push credentials are not complete. No STK prompt can be sent yet.'),
                              if (fees.isNotEmpty)
                                Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(
                                        'Records on this page: ${fees.length} • Confirmed/paid: ${fees.where((p) => p['status'] == 'CONFIRMED').length} • Pending: ${fees.where((p) => p['status'] != 'CONFIRMED' && p['status'] != 'FAILED' && p['status'] != 'CANCELLED' && p['status'] != 'REJECTED').length}')),
                            ]))),
                if (role == 'parent') ...[
                  if (feeStudents.isEmpty)
                    const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text(
                            'No attached students were found for this school. Ask the school administrator to link your registered student to your parent account.')),
                  if (feeStudents.isNotEmpty)
                    DropdownButtonFormField<String>(
                        key: ValueKey('fee-student-$feeStudentName'),
                        initialValue: feeStudents.any((student) =>
                                student['fullName']?.toString() ==
                                feeStudentName)
                            ? feeStudentName
                            : null,
                        decoration: const InputDecoration(
                            labelText: 'Student to pay fees for',
                            border: OutlineInputBorder()),
                        items: feeStudents
                            .map((student) => DropdownMenuItem<String>(
                                value: student['fullName'].toString(),
                                child: Text(
                                    '${student['fullName']} • ${student['className'] ?? ''}')))
                            .toList(),
                        onChanged: (value) => setState(() {
                              feeStudentName = value ?? '';
                              feeStudent.text = feeStudentName;
                            })),
                  field(amount, 'Amount in KSh',
                      keyboard: TextInputType.number),
                  field(feeTerm, 'Term / year'),
                  if (_parentFeePaymentOptions().isEmpty)
                    const Text(
                        'The school has not configured an M-Pesa destination or official phone number for fee payments.'),
                  if (_parentFeePaymentOptions().isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      key:
                          ValueKey('parent-fee-method-$parentFeePaymentMethod'),
                      initialValue: _selectedParentFeePaymentMethod(),
                      decoration: const InputDecoration(
                        labelText: 'How would you like to pay?',
                        border: OutlineInputBorder(),
                      ),
                      items: _parentFeePaymentOptions()
                          .map((option) => DropdownMenuItem<String>(
                                value: option['value'],
                                child: Text(option['label']!),
                              ))
                          .toList(),
                      onChanged: (value) => setState(() {
                        parentFeePaymentMethod = value ?? '';
                      }),
                    ),
                    if (_selectedParentFeePaymentMethod() == 'mpesa_till' ||
                        _selectedParentFeePaymentMethod() == 'mpesa_paybill')
                      field(payerPhone,
                          'Your M-Pesa phone receiving the STK prompt',
                          hint: '07XXXXXXXX or 2547XXXXXXXX',
                          keyboard: TextInputType.phone),
                    if (_selectedParentFeePaymentMethod() == 'mpesa_send_money')
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          'Send Money to ${feePaymentOptions['officialPhone']}. The app will record this as pending until the school verifies your M-Pesa receipt.',
                        ),
                      ),
                  ],
                  actionButton(
                      _selectedParentFeePaymentMethod() == 'mpesa_send_money'
                          ? 'Continue with Send Money'
                          : _selectedParentFeePaymentMethod() == 'bank'
                              ? 'Record bank transfer'
                              : 'Pay Fees',
                      startFeePayment,
                      icon: Icons.payment)
                ],
                if (fees.isNotEmpty)
                  _responsiveSchoolTable(
                    columns: [
                      const DataColumn(label: Text('Student')),
                      const DataColumn(label: Text('Parent / guardian')),
                      const DataColumn(label: Text('Guardian phone')),
                      const DataColumn(label: Text('Term')),
                      const DataColumn(label: Text('Amount due')),
                      const DataColumn(label: Text('Payment method')),
                      const DataColumn(label: Text('Reference')),
                      const DataColumn(label: Text('Status')),
                      const DataColumn(label: Text('Actions')),
                    ],
                    rows: visibleFees.map((raw) {
                      final payment = Map<String, dynamic>.from(raw as Map);
                      final status = payment['status']?.toString() ?? 'PENDING';
                      return DataRow(cells: [
                        DataCell(Text(
                            (payment['studentName'] ?? 'Student').toString())),
                        DataCell(Text(
                            (payment['guardianName'] ?? 'Not recorded')
                                .toString())),
                        DataCell(
                            Text((payment['guardianPhone'] ?? '—').toString())),
                        DataCell(Text((payment['term'] ?? '').toString())),
                        DataCell(Text('KSh ${payment['amount'] ?? '—'}')),
                        DataCell(Text(schoolPaymentMethodForRecord(payment))),
                        DataCell(Text(
                            (payment['paymentReference'] ?? '—').toString())),
                        DataCell(Text(
                            payment['confirmationSource'] == 'manual_review'
                                ? '$status · MANUALLY REVIEWED'
                                : status)),
                        DataCell(PopupMenuButton<String>(
                          tooltip: 'Payment actions',
                          onSelected: (action) {
                            switch (action) {
                              case 'status':
                                showFeePaymentStatus(payment);
                              case 'verify':
                                verifyFee(payment);
                              case 'download':
                                downloadSchoolFeeReceipt(payment);
                              case 'email':
                                resendSchoolReceipt(payment);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'status',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.info_outline),
                                title: Text('View payment status'),
                              ),
                            ),
                            if (isAdmin &&
                                (status == 'PENDING_VERIFICATION' ||
                                    status == 'PENDING_STK'))
                              const PopupMenuItem(
                                value: 'verify',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.verified_outlined),
                                  title: Text('Verify payment'),
                                ),
                              ),
                            if (status == 'CONFIRMED') ...[
                              const PopupMenuItem(
                                value: 'download',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.download_outlined),
                                  title: Text('Download receipt'),
                                ),
                              ),
                              if (isAdmin)
                                const PopupMenuItem(
                                  value: 'email',
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading:
                                        Icon(Icons.forward_to_inbox_outlined),
                                    title: Text('Retry receipt email'),
                                  ),
                                ),
                            ],
                          ],
                        )),
                      ]);
                    }).toList(),
                  ),
                if (isAdmin)
                  ...visibleReceipts.map((p) => actionButton(
                      'Retry receipt email • ${p['paymentReference']}',
                      () => resendSchoolReceipt(Map<String, dynamic>.from(p)),
                      icon: Icons.forward_to_inbox)),
              ],
              if (section == 2) ...[
                const SizedBox(height: 18),
                const Text('Issued student fee balances',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                if (visibleFeeBalances.isEmpty)
                  Text(schoolSearchQuery.isNotEmpty ||
                          schoolClassFilter != 'all'
                      ? 'No fee balances match the current search / class filter.'
                      : 'No student charges have been issued yet. An administrator can configure fees in Fee setup and issue them to enrolled students.'),
                if (visibleFeeBalances.isNotEmpty)
                  _responsiveSchoolTable(
                    columns: const [
                      DataColumn(label: Text('Student')),
                      DataColumn(label: Text('Admission no.')),
                      DataColumn(label: Text('Class / grade')),
                      DataColumn(label: Text('Academic year')),
                      DataColumn(label: Text('Term')),
                      DataColumn(label: Text('Charges')),
                      DataColumn(label: Text('Confirmed paid')),
                      DataColumn(label: Text('Balance')),
                      DataColumn(label: Text('Status')),
                    ],
                    rows: visibleFeeBalances.map((raw) {
                      final balance = Map<String, dynamic>.from(raw as Map);
                      return DataRow(cells: [
                        DataCell(Text(
                            (balance['studentName'] ?? 'Student').toString())),
                        DataCell(Text(
                            (balance['admissionNumber'] ?? '—').toString())),
                        DataCell(
                            Text((balance['className'] ?? '—').toString())),
                        DataCell(
                            Text((balance['academicYear'] ?? '—').toString())),
                        DataCell(Text((balance['term'] ?? '—').toString())),
                        DataCell(Text(
                            'KSh ${balance['chargeAmount'] ?? balance['totalAmount'] ?? 0}')),
                        DataCell(Text('KSh ${balance['confirmedPaid'] ?? 0}')),
                        DataCell(Text('KSh ${balance['balance'] ?? 0}')),
                        DataCell(
                            Text((balance['status'] ?? 'UNPAID').toString())),
                      ]);
                    }).toList(),
                  ),
              ],
              if (section == 8) ...[
                const Text('School fee receipts',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                const Text(
                    'Receipts are available for confirmed payments only. Pending or failed payments cannot receive an official receipt.'),
                if (visibleReceipts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                        'No confirmed fee payments with receipts are available on this page yet. Check the Fees section or move to another page.'),
                  ),
                if (visibleReceipts.isNotEmpty)
                  _responsiveSchoolTable(
                    columns: [
                      const DataColumn(label: Text('Receipt no.')),
                      const DataColumn(label: Text('Payment reference')),
                      const DataColumn(label: Text('Student')),
                      const DataColumn(label: Text('Parent / guardian')),
                      const DataColumn(label: Text('Term')),
                      const DataColumn(label: Text('Paid on')),
                      const DataColumn(label: Text('Amount')),
                      const DataColumn(label: Text('Method')),
                      const DataColumn(label: Text('Status')),
                      const DataColumn(label: Text('Actions')),
                    ],
                    rows: visibleReceipts.map((raw) {
                      final payment = Map<String, dynamic>.from(raw as Map);
                      final confirmedAt = payment['verifiedAt'] ??
                          payment['updatedAt'] ??
                          payment['createdAt'];
                      return DataRow(cells: [
                        DataCell(
                            Text((payment['mpesaReceipt'] ?? '—').toString())),
                        DataCell(Text(
                            (payment['paymentReference'] ?? '—').toString())),
                        DataCell(Text(
                            (payment['studentName'] ?? 'Student').toString())),
                        DataCell(Text(
                            (payment['guardianName'] ?? 'Not recorded')
                                .toString())),
                        DataCell(Text((payment['term'] ?? '—').toString())),
                        DataCell(Text(
                            confirmedAt?.toString().split('T').first ?? '—')),
                        DataCell(Text('KSh ${payment['amount'] ?? '—'}')),
                        DataCell(Text(schoolPaymentMethodForRecord(payment))),
                        DataCell(Text((payment['status'] ?? '').toString())),
                        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'Download printable receipt',
                            icon: const Icon(Icons.download),
                            onPressed: () => downloadSchoolFeeReceipt(payment),
                          ),
                          if (isAdmin)
                            IconButton(
                              tooltip: 'Resend receipt email',
                              icon: const Icon(Icons.forward_to_inbox),
                              onPressed: () => resendSchoolReceipt(payment),
                            ),
                        ])),
                      ]);
                    }).toList(),
                  ),
                _schoolPager(),
              ],
              if (section == 9) ...[
                const Text('Configure class fees',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const Text(
                    'Enter one fee item per line as Description:Amount. Saving creates a new version; previously issued student charges are not overwritten.'),
                const Text('School classes / grades',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const Text(
                    'Add the classes or grades used by your school. They will appear in this fee setup dropdown. Existing classes already used by students or fee records are also included.'),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                      child: field(newSchoolClass, 'New class / grade',
                          hint: 'e.g. PP1, Grade 4, Form 2')),
                  const SizedBox(width: 8),
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: IconButton.filled(
                          tooltip: 'Add class or grade',
                          onPressed: saveSchoolClass,
                          icon: const Icon(Icons.add))),
                ]),
                DropdownButtonFormField<String>(
                  initialValue: schoolClasses
                              .map((v) => v.toString())
                              .contains(feeStructureClass.text.trim()) &&
                          feeStructureClass.text.trim().isNotEmpty
                      ? feeStructureClass.text.trim()
                      : null,
                  decoration: const InputDecoration(
                      labelText: 'Class / grade for this fee structure'),
                  hint: const Text('Choose a configured class / grade'),
                  items: schoolClasses
                      .map((raw) => DropdownMenuItem<String>(
                          value: raw.toString(), child: Text(raw.toString())))
                      .toList(),
                  onChanged: (value) =>
                      setState(() => feeStructureClass.text = value ?? ''),
                ),
                field(feeStructureYear, 'Academic year (for example 2027)'),
                field(
                    feeStructureTerm, 'Term / fee period (for example Term 1)'),
                field(feeStructureItems, 'Fee items',
                    hint: 'Tuition:12000\\nTransport:2500\\nActivities:1000'),
                actionButton('Save fee structure version', saveFeeStructure,
                    icon: Icons.save_outlined),
                const SizedBox(height: 12),
                const Text('Existing fee structure versions',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(
                    'Review each class fee plan, its academic period, total and status. Swipe a row to delete an unused structure, or use the delete action. Structures already issued to students are protected to preserve charges and payment history.',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 10),
                if (feeStructures.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.receipt_long_outlined,
                                size: 36,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant),
                            const SizedBox(height: 8),
                            const Text('No fee structures yet',
                                style: TextStyle(fontWeight: FontWeight.bold)),
                            const Text(
                                'Create a class fee plan above to get started.'),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  LayoutBuilder(builder: (context, constraints) {
                    final compact = constraints.maxWidth < 680;
                    Widget cell(String label, String value,
                            {double? width,
                            bool strong = false,
                            bool showLabel = true}) =>
                        SizedBox(
                          width: width ??
                              (compact ? constraints.maxWidth - 32 : 130),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 9),
                            child: showLabel
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(label.toUpperCase(),
                                          style: TextStyle(
                                              fontSize: 10,
                                              letterSpacing: .6,
                                              fontWeight: FontWeight.w700,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant)),
                                      const SizedBox(height: 3),
                                      Text(value,
                                          style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: strong
                                                  ? FontWeight.w700
                                                  : FontWeight.w500),
                                          maxLines: compact ? 3 : 2,
                                          overflow: TextOverflow.ellipsis),
                                    ],
                                  )
                                : Text(value,
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: strong
                                            ? FontWeight.w700
                                            : FontWeight.w500),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                          ),
                        );
                    return Column(
                      children: [
                        if (!compact)
                          Container(
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(10)),
                              border: Border.all(
                                  color: Theme.of(context).dividerColor),
                            ),
                            child: Row(children: [
                              cell('Class / grade', 'Class / grade',
                                  width: 150, strong: true, showLabel: false),
                              cell('Academic year', 'Academic year',
                                  width: 110, strong: true, showLabel: false),
                              cell('Term', 'Term',
                                  width: 100, strong: true, showLabel: false),
                              cell('Total fees', 'Total fees',
                                  width: 120, strong: true, showLabel: false),
                              cell('Version / status', 'Version / status',
                                  width: 140, strong: true, showLabel: false),
                              const Spacer(),
                              cell('Actions', 'Actions',
                                  width: 105, strong: true, showLabel: false),
                            ]),
                          ),
                        ...feeStructures.map((raw) {
                          final structure =
                              Map<String, dynamic>.from(raw as Map);
                          final structureId =
                              (structure['_id'] ?? '').toString();
                          final items = (structure['items'] as List? ??
                                  const [])
                              .whereType<Map>()
                              .map((item) =>
                                  '${item['description']}: KSh ${item['amount']}')
                              .join(' • ');
                          final active = structure['status'] == 'ACTIVE';
                          final row = Card(
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(
                                  color: Theme.of(context).dividerColor),
                            ),
                            child: compact
                                ? Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(children: [
                                          Expanded(
                                              child: Text(
                                                  '${structure['className'] ?? 'Class'} • ${structure['academicYear'] ?? ''}',
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 14))),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 9, vertical: 4),
                                            decoration: BoxDecoration(
                                                color: active
                                                    ? Colors.green
                                                        .withValues(alpha: .12)
                                                    : Theme.of(context)
                                                        .colorScheme
                                                        .surfaceContainerHighest,
                                                borderRadius:
                                                    BorderRadius.circular(20)),
                                            child: Text(
                                                (structure['status'] ??
                                                        'UNKNOWN')
                                                    .toString(),
                                                style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: active
                                                        ? Colors.green.shade800
                                                        : Theme.of(context)
                                                            .colorScheme
                                                            .onSurfaceVariant)),
                                          ),
                                        ]),
                                        const SizedBox(height: 6),
                                        Wrap(
                                            spacing: 8,
                                            runSpacing: 2,
                                            children: [
                                              Text(
                                                  'Term: ${structure['term'] ?? '—'}'),
                                              Text(
                                                  'Version: ${structure['version'] ?? '—'}'),
                                              Text(
                                                  'Total: KSh ${structure['totalAmount'] ?? 0}',
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700)),
                                            ]),
                                        if (items.isNotEmpty)
                                          Padding(
                                              padding:
                                                  const EdgeInsets.only(top: 6),
                                              child: Text(items,
                                                  style: TextStyle(
                                                      fontSize: 12,
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .onSurfaceVariant))),
                                        Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.end,
                                            children: [
                                              if (active)
                                                TextButton.icon(
                                                  onPressed: () =>
                                                      issueFeeStructure(
                                                          structure),
                                                  icon: const Icon(
                                                      Icons
                                                          .assignment_turned_in_outlined,
                                                      size: 18),
                                                  label: const Text(
                                                      'Issue charges'),
                                                ),
                                              IconButton(
                                                tooltip: 'Delete fee structure',
                                                icon: const Icon(
                                                    Icons.delete_outline,
                                                    color: Colors.red),
                                                onPressed: () =>
                                                    _removeSchoolRecord(
                                                        label: 'fee structure',
                                                        endpoint:
                                                            'fee-structures/$structureId'),
                                              ),
                                            ]),
                                      ],
                                    ),
                                  )
                                : SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(children: [
                                      cell(
                                          'Class / grade',
                                          (structure['className'] ?? '—')
                                              .toString(),
                                          width: 150,
                                          strong: true,
                                          showLabel: false),
                                      cell(
                                          'Year',
                                          (structure['academicYear'] ?? '—')
                                              .toString(),
                                          width: 110,
                                          showLabel: false),
                                      cell('Term',
                                          (structure['term'] ?? '—').toString(),
                                          width: 100, showLabel: false),
                                      cell('KSh',
                                          'KSh ${structure['totalAmount'] ?? 0}',
                                          width: 120,
                                          strong: true,
                                          showLabel: false),
                                      cell('Version',
                                          'v${structure['version'] ?? 1} • ${structure['status'] ?? 'UNKNOWN'}',
                                          width: 140, showLabel: false),
                                      SizedBox(
                                          width: 105,
                                          child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (active)
                                                  IconButton(
                                                      tooltip:
                                                          'Issue charges to students',
                                                      icon: const Icon(Icons
                                                          .assignment_turned_in_outlined),
                                                      onPressed: () =>
                                                          issueFeeStructure(
                                                              structure)),
                                                IconButton(
                                                    tooltip:
                                                        'Delete fee structure',
                                                    icon: const Icon(
                                                        Icons.delete_outline,
                                                        color: Colors.red),
                                                    onPressed: () =>
                                                        _removeSchoolRecord(
                                                            label:
                                                                'fee structure',
                                                            endpoint:
                                                                'fee-structures/$structureId')),
                                              ])),
                                    ]),
                                  ),
                          );
                          return _swipeSchoolRecord(
                            id: structureId,
                            label: 'fee structure',
                            endpoint: 'fee-structures/$structureId',
                            showDeleteButton: false,
                            child: row,
                          );
                        }),
                      ],
                    );
                  }),
                _schoolPager(),
              ],
              if (section == 3 && (role == 'staff' || isAdmin)) ...[
                field(memberEmail, 'Existing Chatify account email'),
                DropdownButtonFormField<String>(
                    initialValue: memberRole,
                    decoration: const InputDecoration(labelText: 'Role'),
                    items: const [
                      DropdownMenuItem(value: 'parent', child: Text('Parent')),
                      DropdownMenuItem(value: 'staff', child: Text('Staff'))
                    ],
                    onChanged: (v) =>
                        setState(() => memberRole = v ?? 'parent')),
                field(studentNames, 'Linked student names',
                    hint: 'Exact names from the school register'),
                actionButton('Add school member', addMember,
                    icon: Icons.person_add),
                if (visibleMembers.isNotEmpty)
                  _responsiveSchoolTable(
                    columns: [
                      const DataColumn(label: Text('Member')),
                      const DataColumn(label: Text('Role')),
                      const DataColumn(label: Text('Email')),
                      const DataColumn(label: Text('Linked students')),
                      const DataColumn(label: Text('Status')),
                      if (isAdmin) const DataColumn(label: Text('Actions')),
                    ],
                    rows: visibleMembers.map((raw) {
                      final member = Map<String, dynamic>.from(raw as Map);
                      final id = member['id']?.toString() ?? '';
                      return DataRow(cells: [
                        DataCell(Text((member['name'] ?? 'Member').toString())),
                        DataCell(Text((member['role'] ?? '—').toString())),
                        DataCell(Text((member['email'] ?? '—').toString())),
                        DataCell(Text((member['studentNames'] is List
                            ? (member['studentNames'] as List).join(', ')
                            : '—'))),
                        DataCell(Text(member['membershipStatus'] == 'PENDING'
                            ? 'Pending approval'
                            : (member['active'] == true
                                ? 'Active'
                                : 'Deactivated'))),
                        if (isAdmin)
                          DataCell(
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            if (['parent', 'staff'].contains(member['role']))
                              IconButton(
                                tooltip: 'Edit linked pupil access',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => editParentPupilInfo(member),
                              ),
                            PopupMenuButton<String>(
                              tooltip: 'Manage role and access',
                              onSelected: (action) async {
                                try {
                                  if (action == 'deactivate' ||
                                      action == 'activate') {
                                    await app.api.call(
                                        'PATCH',
                                        '/api/schools/$id/members/$id',
                                        {'active': action == 'activate'});
                                  } else if (action == 'make_staff' ||
                                      action == 'make_parent') {
                                    final role = action == 'make_staff'
                                        ? 'staff'
                                        : 'parent';
                                    final designation =
                                        role == 'staff' ? 'Teacher' : '';
                                    await app.api.call('PATCH',
                                        '/api/schools/$id/members/$id', {
                                      'role': role,
                                      'staffDesignation': designation
                                    });
                                  }
                                  await loadSection();
                                } catch (error) {
                                  if (context.mounted)
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                            content: Text(
                                                friendlyErrorMessage(error))));
                                }
                              },
                              itemBuilder: (_) => [
                                if (member['active'] == true)
                                  const PopupMenuItem(
                                      value: 'deactivate',
                                      child: Text('Deactivate access'))
                                else
                                  PopupMenuItem(
                                      value: 'activate',
                                      child: Text(member['membershipStatus'] ==
                                              'PENDING'
                                          ? 'Approve membership'
                                          : 'Reactivate access')),
                                if (member['role'] == 'parent')
                                  const PopupMenuItem(
                                      value: 'make_staff',
                                      child: Text('Change role to staff')),
                                if (member['role'] == 'staff')
                                  const PopupMenuItem(
                                      value: 'make_parent',
                                      child: Text('Change role to parent')),
                              ],
                            ),
                            IconButton(
                              tooltip: 'Remove school member',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _removeSchoolRecord(
                                  label: 'member', endpoint: 'members/$id'),
                            ),
                          ])),
                      ]);
                    }).toList(),
                  ),
                if (schoolSearchQuery.isNotEmpty && visibleMembers.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('No members match your search.')),
                _schoolPager()
              ],
              if (section == 5) ...[
                if (role == 'admin') ...[
                  const Text('Year-end class promotion',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const Text(
                      'Promote every active pupil in a class at once. Use the exact current class name shown in the register; promotion is recorded by academic year and cannot be repeated for the same class/year.'),
                  field(promotionFromClass, 'Current class / grade to promote'),
                  field(promotionToClass, 'Next class / grade'),
                  field(promotionYear, 'Academic year being completed'),
                  actionButton('Promote whole class', promoteSchoolClass,
                      icon: Icons.school_outlined),
                  const Divider(height: 28),
                ],
                if (role == 'admin') ...[
                  const Text('Student admission register',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  field(admissionNumber, 'Admission / student number'),
                  field(registeredStudentName, 'Student full name'),
                  field(studentClass, 'Class / grade'),
                  field(guardianName, 'Parent / guardian name'),
                  field(guardianPhone, 'Guardian phone',
                      keyboard: TextInputType.phone),
                  field(guardianEmail, 'Guardian email',
                      keyboard: TextInputType.emailAddress),
                  actionButton('Register student', registerStudent,
                      icon: Icons.person_add_alt_1),
                ] else if (role == 'staff')
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                        'Only the school administrator can register or remove learners. Teachers can update attendance and CBC assessments.'),
                  ),
                Text(
                    'Enrolled students: ${visibleStudents.length} of ${students.length} loaded',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                if (visibleStudents.isEmpty)
                  Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(schoolSearchQuery.isNotEmpty ||
                              schoolClassFilter != 'all'
                          ? 'No students match the current search / class filter.'
                          : 'No student records yet. Ask the school administrator to register learners.')),
                if (visibleStudents.isNotEmpty)
                  _responsiveSchoolTable(
                    columns: [
                      const DataColumn(label: Text('Admission no.')),
                      const DataColumn(label: Text('Learner')),
                      const DataColumn(label: Text('Class / grade')),
                      const DataColumn(label: Text('Parent / guardian')),
                      const DataColumn(label: Text('Phone')),
                      const DataColumn(label: Text('Email')),
                      if (role == 'admin')
                        const DataColumn(label: Text('Actions')),
                    ],
                    rows: visibleStudents.map((raw) {
                      final student = Map<String, dynamic>.from(raw as Map);
                      return DataRow(cells: [
                        DataCell(Text(
                            (student['admissionNumber'] ?? '').toString())),
                        DataCell(Text(
                            (student['fullName'] ?? 'Student').toString())),
                        DataCell(Text((student['className'] ?? '').toString())),
                        DataCell(Text(
                            (student['guardianName'] ?? 'Not recorded')
                                .toString())),
                        DataCell(
                            Text((student['guardianPhone'] ?? '').toString())),
                        DataCell(
                            Text((student['guardianEmail'] ?? '').toString())),
                        if (role == 'admin')
                          DataCell(IconButton(
                            tooltip:
                                'Mark transferred and remove from active register',
                            icon:
                                const Icon(Icons.person_remove_alt_1_outlined),
                            onPressed: () => _transferSchoolStudent(
                              student['_id'].toString(),
                              (student['fullName'] ?? 'Pupil').toString(),
                            ),
                          )),
                      ]);
                    }).toList(),
                  ),
                _schoolPager(),
              ],
              if (section == 6) ...[
                if (students.isNotEmpty) ...[
                  Text(
                      role == 'parent'
                          ? 'Your linked students'
                          : 'Daily attendance',
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  DropdownButtonFormField<String>(
                      key: ValueKey('attendance-student-$attendanceStudentId'),
                      initialValue: students.any((s) =>
                              s['_id']?.toString() == attendanceStudentId)
                          ? attendanceStudentId
                          : students.first['_id']?.toString(),
                      decoration:
                          const InputDecoration(labelText: 'Select student'),
                      items: students
                          .map((s) => DropdownMenuItem<String>(
                              value: s['_id'].toString(),
                              child:
                                  Text('${s['fullName']} • ${s['className']}')))
                          .toList(),
                      onChanged: (v) =>
                          setState(() => attendanceStudentId = v ?? '')),
                ],
                if (role != 'parent' && students.isNotEmpty) ...[
                  field(attendanceDate, 'Attendance date (YYYY-MM-DD)'),
                  DropdownButtonFormField<String>(
                      initialValue: attendanceStatus,
                      decoration:
                          const InputDecoration(labelText: 'Attendance status'),
                      items: const [
                        DropdownMenuItem(
                            value: 'present', child: Text('Present')),
                        DropdownMenuItem(
                            value: 'absent', child: Text('Absent')),
                        DropdownMenuItem(value: 'late', child: Text('Late')),
                        DropdownMenuItem(
                            value: 'excused', child: Text('Excused absence'))
                      ],
                      onChanged: (v) =>
                          setState(() => attendanceStatus = v ?? 'present')),
                  field(attendanceNote, 'Note (optional)'),
                  actionButton('Save attendance', saveAttendance,
                      icon: Icons.fact_check_outlined),
                ],
                Text('Attendance records: ${visibleAttendance.length}',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                if (students.isEmpty && role == 'parent')
                  const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                          'No students are linked to your parent account in this school. Ask the school office to update your student links.')),
                if (visibleAttendance.isEmpty &&
                    !(students.isEmpty && role == 'parent'))
                  const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                          'No attendance records have been recorded yet.')),
                if (visibleAttendance.isNotEmpty)
                  _responsiveSchoolTable(
                    columns: [
                      const DataColumn(label: Text('Student')),
                      const DataColumn(label: Text('Admission no.')),
                      const DataColumn(label: Text('Class / grade')),
                      const DataColumn(label: Text('Date')),
                      const DataColumn(label: Text('Status')),
                      const DataColumn(label: Text('Note')),
                      if (role != 'parent')
                        const DataColumn(label: Text('Actions')),
                    ],
                    rows: visibleAttendance.whereType<Map>().map((raw) {
                      final record = Map<String, dynamic>.from(raw);
                      final date =
                          record['date']?.toString().split('T').first ?? '—';
                      return DataRow(cells: [
                        DataCell(Text(
                            (record['studentName'] ?? 'Student').toString())),
                        DataCell(Text(
                            (record['admissionNumber'] ?? '—').toString())),
                        DataCell(Text((record['className'] ?? '—').toString())),
                        DataCell(Text(date)),
                        DataCell(Text((record['status'] ?? '—')
                            .toString()
                            .toUpperCase())),
                        DataCell(Text((record['note'] ?? '').toString())),
                        if (role != 'parent')
                          DataCell(
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: 'Edit attendance',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => _editAttendanceRecord(record),
                            ),
                            IconButton(
                              tooltip: 'Delete attendance record',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _removeSchoolRecord(
                                label: 'attendance record',
                                endpoint: 'attendance/${record['_id']}',
                              ),
                            ),
                          ])),
                      ]);
                    }).toList(),
                  ),
                _schoolPager(),
              ],
              if (section == 7) ...[
                if (students.isNotEmpty) ...[
                  Text(
                      role == 'parent'
                          ? 'Your linked students'
                          : 'Academic results',
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  DropdownButtonFormField<String>(
                      key: ValueKey('academic-student-$assessmentStudentId'),
                      initialValue: students.any((s) =>
                              s['_id']?.toString() == assessmentStudentId)
                          ? assessmentStudentId
                          : students.first['_id']?.toString(),
                      decoration:
                          const InputDecoration(labelText: 'Select student'),
                      items: students
                          .map((s) => DropdownMenuItem<String>(
                              value: s['_id'].toString(),
                              child:
                                  Text('${s['fullName']} • ${s['className']}')))
                          .toList(),
                      onChanged: (v) =>
                          setState(() => assessmentStudentId = v ?? '')),
                ],
                if (role != 'parent' && students.isNotEmpty) ...[
                  field(subjectName, 'Learning area / subject'),
                  field(assessmentName, 'Assessment / activity name'),
                  field(assessmentTerm, 'Term'),
                  field(assessmentYear, 'Academic year'),
                  field(assessmentStrand, 'Strand (optional)'),
                  field(assessmentSubStrand, 'Sub-strand (optional)'),
                  DropdownButtonFormField<String>(
                    key: ValueKey('cbc-level-$competencyLevel'),
                    initialValue: competencyLevel,
                    decoration: const InputDecoration(
                      labelText: 'CBC achievement level',
                      helperText:
                          'EE: Exceeding • ME: Meeting • AE: Approaching • BE: Below • NE: Not Evaluated',
                    ),
                    items: const [
                      DropdownMenuItem(
                          value: 'EE',
                          child: Text('EE — Exceeding Expectations')),
                      DropdownMenuItem(
                          value: 'ME',
                          child: Text('ME — Meeting Expectations')),
                      DropdownMenuItem(
                          value: 'AE',
                          child: Text('AE — Approaching Expectations')),
                      DropdownMenuItem(
                          value: 'BE', child: Text('BE — Below Expectations')),
                      DropdownMenuItem(
                          value: 'NE', child: Text('NE — Not Evaluated')),
                    ],
                    onChanged: (value) =>
                        setState(() => competencyLevel = value ?? 'ME'),
                  ),
                  field(teacherNote,
                      'Teacher observation / next steps (optional)'),
                  actionButton('Save assessment result', saveAssessment,
                      icon: Icons.grading_outlined),
                ],
                Text('Assessment results: ${visibleAssessments.length}',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                if (students.isEmpty && role == 'parent')
                  const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                          'No students are linked to your parent account in this school. Ask the school office to update your student links.')),
                if (visibleAssessments.isEmpty &&
                    !(students.isEmpty && role == 'parent'))
                  const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                          'No assessment results have been recorded yet.')),
                if (visibleAssessments.isNotEmpty)
                  _responsiveSchoolTable(
                    columns: [
                      const DataColumn(label: Text('Admission no.')),
                      const DataColumn(label: Text('Student')),
                      const DataColumn(label: Text('Class / grade')),
                      const DataColumn(label: Text('Subject')),
                      const DataColumn(label: Text('Term')),
                      const DataColumn(label: Text('Assessment')),
                      const DataColumn(label: Text('CBC level')),
                      const DataColumn(label: Text('Strand')),
                      const DataColumn(label: Text('Teacher observation')),
                      if (role != 'parent')
                        const DataColumn(label: Text('Actions')),
                    ],
                    rows: visibleAssessments.map((raw) {
                      final record = Map<String, dynamic>.from(raw as Map);
                      return DataRow(cells: [
                        DataCell(
                            Text((record['admissionNumber'] ?? '').toString())),
                        DataCell(Text(
                            (record['studentName'] ?? 'Student').toString())),
                        DataCell(Text((record['className'] ?? '').toString())),
                        DataCell(Text((record['subject'] ?? '').toString())),
                        DataCell(Text((record['term'] ?? '').toString())),
                        DataCell(Text((record['assessment'] ?? '').toString())),
                        DataCell(Text(
                            '${record['competencyLevel'] ?? (record['score'] != null ? '${record['score']} / ${record['outOf'] ?? '—'}' : '—')}')),
                        DataCell(Text((record['strand'] ?? '—').toString())),
                        DataCell(
                            Text((record['teacherNote'] ?? '').toString())),
                        if (role != 'parent')
                          DataCell(
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: 'Edit CBC assessment',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => _editAcademicRecord(record),
                            ),
                            IconButton(
                              tooltip: 'Delete academic record',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _removeSchoolRecord(
                                label: 'academic record',
                                endpoint: 'academics/${record['_id']}',
                              ),
                            ),
                          ])),
                      ]);
                    }).toList(),
                  ),
                _schoolPager(),
              ],
              if (section == 4 && isAdmin) ...[
                DropdownButtonFormField<String>(
                    initialValue: paymentMethod,
                    decoration: const InputDecoration(
                        labelText: 'School payment method'),
                    items: const [
                      DropdownMenuItem(
                          value: 'mpesa_paybill',
                          child: Text('M-Pesa Paybill')),
                      DropdownMenuItem(
                          value: 'mpesa_till', child: Text('M-Pesa Till')),
                      DropdownMenuItem(
                          value: 'bank', child: Text('Bank transfer'))
                    ],
                    onChanged: (v) =>
                        setState(() => paymentMethod = v ?? 'mpesa_paybill')),
                if (paymentMethod == 'mpesa_paybill')
                  field(paybill, 'School Paybill number'),
                if (paymentMethod == 'mpesa_till')
                  field(till, 'School Till number'),
                if (paymentMethod == 'bank') ...[
                  field(bank, 'Bank name'),
                  field(account, 'Account number')
                ],
                if (paymentMethod != 'bank') ...[
                  DropdownButtonFormField<String>(
                      initialValue: darajaMode,
                      decoration: const InputDecoration(
                          labelText: 'Safaricom Daraja environment'),
                      items: const [
                        DropdownMenuItem(
                            value: 'production',
                            child: Text('Live production')),
                        DropdownMenuItem(
                            value: 'sandbox',
                            child: Text('Sandbox testing only'))
                      ],
                      onChanged: (v) =>
                          setState(() => darajaMode = v ?? 'production')),
                  secretField(darajaConsumerKey, 'School Daraja consumer key'),
                  secretField(
                      darajaConsumerSecret, 'School Daraja consumer secret'),
                  secretField(darajaPasskey, 'School shortcode passkey'),
                  const Text(
                      'Use the credentials issued for this school merchant and shortcode. Credentials are sent over HTTPS and encrypted on the API before storage; they are never displayed again.',
                      style: TextStyle(fontSize: 12)),
                ],
                actionButton('Save school payment setup', savePaymentProfile,
                    icon: Icons.save),
                const SizedBox(height: 18),
                const Divider(),
                const Text('Official school stamp',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text(
                    'Upload the school’s authorised rubber-stamp image. Use a clear JPEG image; the stamp is added to the official receipt and PDF. Maximum size: 700 KB.',
                    style: TextStyle(fontSize: 12)),
                const SizedBox(height: 10),
                if (receiptStampDataUrl.isNotEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: const Color(0xFFF4F7FB),
                        border: Border.all(color: const Color(0xFFD7E1ED)),
                        borderRadius: BorderRadius.circular(12)),
                    child: Column(children: [
                      Image.memory(
                          base64Decode(receiptStampDataUrl
                              .substring(receiptStampDataUrl.indexOf(',') + 1)),
                          height: 90,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) =>
                              const Text('Saved stamp preview unavailable')),
                      const SizedBox(height: 6),
                      const Text('Saved school stamp',
                          style: TextStyle(
                              fontSize: 12, color: Color(0xFF53657D))),
                    ]),
                  )
                else
                  const Text('No official stamp uploaded yet.',
                      style: TextStyle(color: Color(0xFF6B7C93))),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                      onPressed: pickReceiptStamp,
                      icon: const Icon(Icons.upload_file),
                      label: Text(receiptStampDataUrl.isEmpty
                          ? 'Upload school stamp'
                          : 'Replace stamp')),
                  if (receiptStampDataUrl.isNotEmpty)
                    TextButton.icon(
                        onPressed: removeReceiptStamp,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Remove stamp')),
                ]),
                const Text(
                    'Live STK Push requires the API server to have SCHOOL_PAYMENT_ENCRYPTION_KEY and PUBLIC_API_URL (or API_URL) configured, plus SMTP_URL and SMTP_FROM for automatic receipt emails. Never paste Daraja secrets into chat or GitHub.',
                    style: TextStyle(color: Colors.deepOrange)),
              ],
            ],
          ])),
    );
  }
}
