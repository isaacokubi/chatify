part of '../../../main.dart';

class MerchantPosPage extends StatefulWidget {
  const MerchantPosPage(
      {super.key,
      required this.organizationId,
      required this.organizationName});
  final String organizationId, organizationName;
  @override
  State<MerchantPosPage> createState() => _MerchantPosPageState();
}

class _MerchantPosPageState extends State<MerchantPosPage> {
  AppState get app => context.read<AppState>();
  final till = TextEditingController(),
      paybill = TextEditingController(),
      amount = TextEditingController(),
      description = TextEditingController(),
      reference = TextEditingController(),
      darajaConsumerKey = TextEditingController(),
      darajaConsumerSecret = TextEditingController(),
      darajaPasskey = TextEditingController();
  String method = 'mpesa_till', darajaMode = 'production';
  bool loading = true, saving = false, darajaConfigured = false;
  Map<String, dynamic>? profile;
  List<dynamic> charges = [];
  String? error;
  String get base =>
      '/api/business/organizations/${Uri.encodeComponent(widget.organizationId)}/pos';
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    till.dispose();
    paybill.dispose();
    amount.dispose();
    description.dispose();
    reference.dispose();
    darajaConsumerKey.dispose();
    darajaConsumerSecret.dispose();
    darajaPasskey.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (mounted)
      setState(() {
        loading = true;
        error = null;
      });
    try {
      final r = await Future.wait([
        app.api.call('GET', '$base/payment-profile'),
        app.api.call('GET', '$base/charges')
      ]);
      profile = r[0]['paymentProfile'] is Map
          ? Map<String, dynamic>.from(r[0]['paymentProfile'])
          : null;
      darajaConfigured = r[0]['darajaConfigured'] == true;
      charges = List<dynamic>.from(r[1]['charges'] ?? []);
      if (profile != null) {
        method = profile!['method']?.toString() ?? 'mpesa_till';
        till.text = profile!['tillNumber']?.toString() ?? '';
        paybill.text = profile!['paybillNumber']?.toString() ?? '';
      }
    } catch (e) {
      error = friendlyErrorMessage(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> saveProfile() async {
    setState(() => saving = true);
    try {
      final body = <String, dynamic>{'method': method};
      if (method == 'mpesa_till') {
        body['tillNumber'] = till.text.trim();
      } else {
        body['paybillNumber'] = paybill.text.trim();
      }
      final hasAnyCredential = darajaConsumerKey.text.trim().isNotEmpty ||
          darajaConsumerSecret.text.trim().isNotEmpty ||
          darajaPasskey.text.trim().isNotEmpty;
      if (hasAnyCredential) {
        if (darajaConsumerKey.text.trim().isEmpty ||
            darajaConsumerSecret.text.trim().isEmpty ||
            darajaPasskey.text.trim().isEmpty) {
          throw Exception(
              'Enter the merchant consumer key, consumer secret and passkey together, or leave all three blank.');
        }
        body.addAll({
          'mode': darajaMode,
          'shortcode':
              method == 'mpesa_till' ? till.text.trim() : paybill.text.trim(),
          'consumerKey': darajaConsumerKey.text.trim(),
          'consumerSecret': darajaConsumerSecret.text.trim(),
          'passkey': darajaPasskey.text.trim()
        });
      }
      final r = await app.api.call('PUT', '$base/payment-profile', body);
      profile = Map<String, dynamic>.from(r['paymentProfile'] ?? body);
      darajaConfigured = r['darajaConfigured'] == true;
      darajaConsumerKey.clear();
      darajaConsumerSecret.clear();
      darajaPasskey.clear();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Merchant payment instructions saved.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> createCharge() async {
    final n = int.tryParse(amount.text.trim());
    if (n == null || n < 1 || n > 150000 || description.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Enter a description and whole-number amount from KSh 1 to KSh 150,000.')));
      return;
    }
    final accepted = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
              title: const Text('Confirm POS sale amount'),
              content: Text(
                  'Sale amount and customer total: KSh $n\nNo Chatify transaction commission is added. Safaricom charges, if applicable, are separate.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(d, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(d, true),
                    child: const Text('Create payment QR')),
              ],
            ));
    if (accepted != true) return;
    setState(() => saving = true);
    try {
      final r = await app.api.call('POST', '$base/charges', {
        'amount': n,
        'description': description.text.trim(),
        if (reference.text.trim().isNotEmpty)
          'reference': reference.text.trim(),
      });
      amount.clear();
      description.clear();
      reference.clear();
      if (mounted)
        await showCharge(Map<String, dynamic>.from(r['charge'] ?? {}));
      await load();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> initiateStk(Map<String, dynamic> item, String phone) async {
    if (phone.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enter the customer M-Pesa phone number first.')));
      return;
    }
    final baseAmount = (item['baseAmount'] as num?)?.toInt() ??
        (item['amount'] as num?)?.toInt() ??
        0;
    final feeConsent = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
              title: const Text('Confirm customer payment'),
              content: Text(
                  'Sale amount and customer total: KSh $baseAmount\nNo Chatify transaction commission is added. Confirm the customer has reviewed the amount.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(d, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(d, true),
                    child: const Text('Confirm and send STK')),
              ],
            ));
    if (feeConsent != true) return;
    try {
      await app.api.call(
          'POST',
          '$base/charges/${Uri.encodeComponent(item['paymentId'].toString())}/stk',
          {'phone': phone.trim()});
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'STK prompt sent. The sale remains pending until Safaricom confirms payment.')));
      }
      await load();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  Future<void> reconcileCharge(Map<String, dynamic> item) async {
    final receipt = TextEditingController();
    bool verified = false;
    final accepted = await showDialog<bool>(
        context: context,
        builder: (d) => StatefulBuilder(
              builder: (context, setDialogState) => AlertDialog(
                title: const Text('Verify M-Pesa receipt'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                      'Sale reference: ${item['reference'] ?? ''} · KSh ${item['amount'] ?? ''}'),
                  TextField(
                      controller: receipt,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                          labelText: 'M-Pesa receipt number')),
                  CheckboxListTile(
                      value: verified,
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                          'I checked the receipt in the official merchant M-Pesa account or statement'),
                      onChanged: (value) =>
                          setDialogState(() => verified = value ?? false)),
                  const Text(
                      'This records a manual finance reconciliation; it does not verify the receipt with Safaricom.',
                      style: TextStyle(fontSize: 12)),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(d, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: verified && receipt.text.trim().isNotEmpty
                          ? () => Navigator.pop(d, true)
                          : null,
                      child: const Text('Record as verified')),
                ],
              ),
            ));
    if (accepted == true) {
      try {
        await app.api.call(
            'POST',
            '$base/charges/${Uri.encodeComponent(item['paymentId'].toString())}/reconcile',
            {
              'receipt': receipt.text.trim().toUpperCase(),
              'verified': verified,
            });
        await load();
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Receipt recorded as manually reconciled.')));
      } catch (e) {
        if (mounted)
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
      }
    }
    receipt.dispose();
  }

  Future<void> showCharge(Map<String, dynamic> item) async {
    if (item['qrPayload'] == null && item['paymentId'] != null) {
      try {
        final details = await app.api.call('GET',
            '$base/charges/${Uri.encodeComponent(item['paymentId'].toString())}');
        item = Map<String, dynamic>.from(details['charge'] ?? item);
      } catch (e) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  'Could not load payment QR: ${friendlyErrorMessage(e)}')));
        return;
      }
    }
    if (!mounted) return;
    final payload = item['qrPayload']?.toString() ?? '';
    final dynamicQrImage = item['dynamicQrImage']?.toString() ?? '';
    final stkPhone = TextEditingController();
    final isSafaricomQr = item['qrProvider'] == 'safaricom_dynamic_qr' &&
        dynamicQrImage.isNotEmpty;
    await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
              title: const Text('Customer checkout'),
              content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (isSafaricomQr)
                  Image.memory(base64Decode(dynamicQrImage),
                      width: 220,
                      height: 220,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Text(
                          'Could not display the M-Pesa QR image. Refresh and try again.'))
                else if (payload.isNotEmpty)
                  QrImageView(
                      data: payload,
                      version: QrVersions.auto,
                      size: 220,
                      backgroundColor: Colors.white),
                Text(widget.organizationName,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium),
                Text('Customer total: KSh ${item['amount'] ?? ''}',
                    style: Theme.of(context).textTheme.headlineSmall),
                Text('Sale amount: KSh ${item['amount'] ?? ''}',
                    textAlign: TextAlign.center),
                const Text(
                    'No Chatify transaction commission is added. Safaricom charges, if applicable, are separate.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12)),
                Text(item['description']?.toString() ?? ''),
                SelectableText('Reference: ${item['reference'] ?? ''}'),
                Text('Status: ${item['status'] ?? 'PENDING'}'),
                const SizedBox(height: 8),
                Text(
                    isSafaricomQr
                        ? 'Scan this Safaricom Dynamic QR with the M-Pesa app to pay the merchant. The sale remains pending until the provider callback confirms the matching transaction.'
                        : 'Demo/instruction QR only. Customer scans with Chatify to view the merchant details, then pays in M-Pesa. This does not confirm payment.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12)),
                if (!isSafaricomQr)
                  TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: payload));
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy QR payload')),
                const Divider(height: 24),
                TextField(
                    controller: stkPhone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                        labelText: 'Customer M-Pesa phone',
                        hintText: '0712345678 or 254712345678')),
                const SizedBox(height: 6),
                Text(
                    darajaConfigured
                        ? 'STK uses this merchant\'s own authorized Daraja shortcode.'
                        : 'Configure authorized merchant Daraja credentials to enable direct STK Push.',
                    style: const TextStyle(fontSize: 12)),
              ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(d),
                    child: const Text('Close')),
                FilledButton.icon(
                    onPressed: saving || !darajaConfigured
                        ? null
                        : () => initiateStk(item, stkPhone.text),
                    icon: const Icon(Icons.phone_android),
                    label: const Text('Send STK Push')),
              ],
            ));
    stkPhone.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
        appBar: AppBar(title: const Text('In-person POS payments'), actions: [
          IconButton(onPressed: load, icon: const Icon(Icons.refresh))
        ]),
        body: RefreshIndicator(
            onRefresh: load,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Text(widget.organizationName,
                  style: Theme.of(context).textTheme.headlineSmall),
              if (error != null)
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Merchant payment destination',
                                style: Theme.of(context).textTheme.titleLarge),
                            DropdownButtonFormField<String>(
                                initialValue: method,
                                decoration:
                                    const InputDecoration(labelText: 'Method'),
                                items: const [
                                  DropdownMenuItem(
                                      value: 'mpesa_till',
                                      child: Text('M-Pesa Buy Goods / Till')),
                                  DropdownMenuItem(
                                      value: 'mpesa_paybill',
                                      child: Text('M-Pesa Paybill')),
                                ],
                                onChanged: saving
                                    ? null
                                    : (v) {
                                        if (v != null)
                                          setState(() => method = v);
                                      }),
                            if (method == 'mpesa_till')
                              TextField(
                                  controller: till,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                      labelText: 'Merchant Till number')),
                            if (method == 'mpesa_paybill') ...[
                              TextField(
                                  controller: paybill,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                      labelText: 'Merchant Paybill number')),
                            ],
                            const SizedBox(height: 8),
                            const SizedBox(height: 12),
                            Text('Merchant Daraja authorization',
                                style: Theme.of(context).textTheme.titleMedium),
                            DropdownButtonFormField<String>(
                                initialValue: darajaMode,
                                decoration: const InputDecoration(
                                    labelText: 'Daraja environment'),
                                items: const [
                                  DropdownMenuItem(
                                      value: 'sandbox',
                                      child: Text('Sandbox / testing')),
                                  DropdownMenuItem(
                                      value: 'production',
                                      child:
                                          Text('Production / live payments')),
                                ],
                                onChanged: saving
                                    ? null
                                    : (v) {
                                        if (v != null)
                                          setState(() => darajaMode = v);
                                      }),
                            TextField(
                                controller: darajaConsumerKey,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: const InputDecoration(
                                    labelText:
                                        'Merchant Daraja consumer key (optional)')),
                            TextField(
                                controller: darajaConsumerSecret,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: const InputDecoration(
                                    labelText:
                                        'Merchant Daraja consumer secret (optional)')),
                            TextField(
                                controller: darajaPasskey,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: const InputDecoration(
                                    labelText:
                                        'Merchant STK passkey (optional)')),
                            const SizedBox(height: 6),
                            Text(
                                darajaConfigured
                                    ? 'Authorized merchant credentials are stored encrypted. Leave secret fields blank to keep the existing credentials.'
                                    : 'Enter all three secrets from the merchant\'s authorized Daraja app. The shortcode must match the Till or Paybill above.',
                                style: const TextStyle(fontSize: 12)),
                            FilledButton.icon(
                                onPressed: saving ? null : saveProfile,
                                icon: const Icon(Icons.lock_outline),
                                label: const Text(
                                    'Save destination and secure credentials')),
                          ]))),
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Create checkout',
                                style: Theme.of(context).textTheme.titleLarge),
                            TextField(
                                controller: description,
                                decoration: const InputDecoration(
                                    labelText: 'Purchase / bill description',
                                    hintText:
                                        'Groceries, dinner, room deposit…')),
                            TextField(
                                controller: amount,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                    labelText: 'Amount (KES)',
                                    prefixText: 'KSh ')),
                            TextField(
                                controller: reference,
                                decoration: const InputDecoration(
                                    labelText:
                                        'Optional order / table / room reference')),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                                onPressed: saving || profile == null
                                    ? null
                                    : createCharge,
                                icon: const Icon(Icons.qr_code_2),
                                label: const Text('Create payment QR')),
                            if (profile == null)
                              const Text(
                                  'Save your payment destination before creating a checkout.',
                                  style: TextStyle(fontSize: 12)),
                          ]))),
              Text('Recent payment requests',
                  style: Theme.of(context).textTheme.titleLarge),
              if (charges.isEmpty) const Text('No POS payment requests yet.'),
              ...charges.map((raw) {
                final item = Map<String, dynamic>.from(raw as Map);
                final st =
                    (item['status']?.toString() ?? 'PENDING').toUpperCase();
                final source = item['confirmationSource']?.toString() ?? '';
                final receipt = item['providerReceipt']?.toString() ?? '';
                final subtitle =
                    '${item['reference'] ?? ''} · $st\n${item['createdAt'] ?? ''}'
                    '${receipt.isNotEmpty ? '\nReceipt: $receipt' : ''}'
                    '${source == 'manual_merchant_reconciliation' ? '\nManually verified by merchant' : source == 'safaricom_c2b' ? '\nConfirmed by Safaricom C2B' : ''}';
                return Card(
                    child: ListTile(
                  leading: Icon(st == 'SUCCESS'
                      ? Icons.check_circle
                      : st == 'FAILED'
                          ? Icons.error_outline
                          : Icons.hourglass_top),
                  title: Text(
                      'KSh ${item['amount'] ?? ''} · ${item['description'] ?? 'Sale'}'),
                  subtitle: Text(subtitle),
                  isThreeLine: true,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        tooltip: 'Show payment QR',
                        icon: const Icon(Icons.qr_code_2),
                        onPressed: () => showCharge(item)),
                    if (st == 'PENDING')
                      IconButton(
                          tooltip: 'Record receipt after official verification',
                          icon: const Icon(Icons.fact_check_outlined),
                          onPressed: () => reconcileCharge(item)),
                  ]),
                ));
              }),
              const Text(
                  'Do not release goods or close a bill based on a QR scan or screenshot. Wait for independently verified payment confirmation.',
                  style: TextStyle(fontSize: 12)),
            ])));
  }
}

// Customer scans the Chatify checkout QR and reads the payment destination.
class MerchantQrScannerPage extends StatefulWidget {
  const MerchantQrScannerPage({super.key});
  @override
  State<MerchantQrScannerPage> createState() => _MerchantQrScannerPageState();
}

class _MerchantQrScannerPageState extends State<MerchantQrScannerPage> {
  Map<String, dynamic>? charge;
  String? error;
  bool handled = false;
  void onDetect(BarcodeCapture capture) {
    if (handled) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.isEmpty) continue;
      try {
        final d = jsonDecode(raw);
        if (d is! Map ||
            d['type'] != 'chatify_pos_payment' ||
            d['currency'] != 'KES' ||
            d['paymentId'] == null ||
            d['reference'] == null ||
            d['amount'] is! num ||
            d['amount'] < 1 ||
            d['amount'] > 150000) {
          throw const FormatException('Invalid Chatify merchant payment QR.');
        }
        handled = true;
        if (mounted)
          setState(() {
            charge = Map<String, dynamic>.from(d);
            error = null;
          });
        return;
      } catch (_) {
        handled = true;
        if (mounted)
          setState(() => error =
              'This may be a Safaricom Dynamic QR. Scan that QR with the M-Pesa app; Chatify reads its own checkout-instruction QR only.');
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = charge;
    final dest = c == null
        ? ''
        : c['method'] == 'mpesa_till'
            ? 'M-Pesa Till: ${c['tillNumber'] ?? ''}'
            : 'M-Pesa Paybill: ${c['paybillNumber'] ?? ''}\nAccount/reference: ${c['accountNumber'] ?? ''}';
    return Scaffold(
        appBar: AppBar(title: const Text('Pay a merchant')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (c == null) ...[
            const Text(
                'Scan the cashier’s Chatify QR and verify the merchant and amount.'),
            SizedBox(
                height: 320,
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: MobileScanner(onDetect: onDetect))),
            if (error != null)
              Text(error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            OutlinedButton.icon(
                onPressed: () => setState(() {
                      handled = false;
                      error = null;
                    }),
                icon: const Icon(Icons.refresh),
                label: const Text('Scan again')),
          ] else
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Icon(Icons.storefront, size: 48),
                          Text(c['merchantName']?.toString() ?? 'Merchant',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineSmall),
                          Text('KSh ${c['amount']}',
                              textAlign: TextAlign.center,
                              style:
                                  Theme.of(context).textTheme.headlineMedium),
                          Text(c['description']?.toString() ?? 'Purchase',
                              textAlign: TextAlign.center),
                          const Divider(height: 24),
                          SelectableText(dest),
                          SelectableText('Reference: ${c['reference']}'),
                          const SizedBox(height: 12),
                          const Text(
                              'Open M-Pesa and use Buy Goods or Paybill. Enter the exact merchant details and verify the amount before confirming. Scanning this QR does not transfer money or prove payment.',
                              style: TextStyle(fontSize: 13)),
                          FilledButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(
                                    ClipboardData(text: dest));
                              },
                              icon: const Icon(Icons.copy),
                              label: const Text('Copy payment details')),
                          OutlinedButton.icon(
                              onPressed: () => setState(() {
                                    charge = null;
                                    handled = false;
                                    error = null;
                                  }),
                              icon: const Icon(Icons.qr_code_scanner),
                              label: const Text('Scan another payment')),
                        ]))),
        ]));
  }
}

// A single, permission-aware screen exposes the enterprise APIs without duplicating business data.
// Every operation is scoped by the selected organization ID and re-authorized by the server.
