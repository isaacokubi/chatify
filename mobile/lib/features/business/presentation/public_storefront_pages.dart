part of '../../../main.dart';

Future<void> _showExpandedCatalogueImage(BuildContext context, String imageUrl,
    {String title = 'Product image'}) async {
  if (!imageUrl.startsWith('https://')) return;
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(12),
      child: SizedBox(
        width: MediaQuery.sizeOf(dialogContext).width * .96,
        height: MediaQuery.sizeOf(dialogContext).height * .82,
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 5,
                child: Center(
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white,
                      size: 56,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 8,
              right: 56,
              top: 8,
              child: Text(title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                tooltip: 'Close enlarged image',
                onPressed: () => Navigator.pop(dialogContext),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Customer-facing public marketplace for discovering businesses and their published catalogue.
class StoreDirectoryPage extends StatefulWidget {
  const StoreDirectoryPage({super.key});
  @override
  State<StoreDirectoryPage> createState() => _StoreDirectoryPageState();
}

class _StoreDirectoryPageState extends State<StoreDirectoryPage> {
  final search = TextEditingController();
  final location = TextEditingController();
  final category = TextEditingController();
  List<dynamic> stores = [], products = [];
  bool loading = true, showingProducts = false;
  String country = 'KE';
  String? error;
  AppState get app => context.read<AppState>();

  @override
  void initState() {
    super.initState();
    loadResults();
  }

  @override
  void dispose() {
    search.dispose();
    location.dispose();
    category.dispose();
    super.dispose();
  }

  Future<void> loadResults() async {
    if (mounted) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final parameters = <String, String>{
        if (search.text.trim().isNotEmpty) 'q': search.text.trim(),
        if (category.text.trim().isNotEmpty) 'category': category.text.trim(),
        if (country.isNotEmpty) 'country': country,
        if (location.text.trim().isNotEmpty) 'location': location.text.trim(),
        'page': '1',
        'pageSize': '50',
      };
      final endpoint =
          showingProducts ? '/api/marketplace/products' : '/api/marketplace';
      final result = await app.api
          .call('GET', '$endpoint?${Uri(queryParameters: parameters).query}');
      if (!mounted) return;
      setState(() {
        if (showingProducts) {
          products = List<dynamic>.from(result['products'] ?? []);
        } else {
          stores = List<dynamic>.from(result['businesses'] ?? []);
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = showingProducts ? products : stores;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Explore marketplace'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PaymentHistory()),
            ),
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: const Text('Payments'),
          ),
          IconButton(
              tooltip: 'Refresh marketplace',
              onPressed: loadResults,
              icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment<bool>(
                  value: false,
                  icon: Icon(Icons.storefront_outlined),
                  label: Text('Businesses')),
              ButtonSegment<bool>(
                  value: true,
                  icon: Icon(Icons.shopping_bag_outlined),
                  label: Text('Products')),
            ],
            selected: {showingProducts},
            onSelectionChanged: (selection) {
              setState(() => showingProducts = selection.first);
              loadResults();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => loadResults(),
            decoration: InputDecoration(
              hintText: showingProducts
                  ? 'Search products and services'
                  : 'Store name, @handle, product, service or industry',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        search.clear();
                        loadResults();
                      },
                      icon: const Icon(Icons.close),
                    ),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: category,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => loadResults(),
                decoration: InputDecoration(
                  labelText: 'Category',
                  hintText: 'e.g. retail',
                  prefixIcon: const Icon(Icons.category_outlined),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 105,
              child: DropdownButtonFormField<String>(
                initialValue: country,
                decoration: InputDecoration(
                  labelText: 'Country',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14)),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                ),
                items: const [
                  DropdownMenuItem(value: 'KE', child: Text('Kenya')),
                  DropdownMenuItem(value: 'UG', child: Text('Uganda')),
                  DropdownMenuItem(value: 'TZ', child: Text('Tanzania')),
                  DropdownMenuItem(value: 'RW', child: Text('Rwanda')),
                  DropdownMenuItem(value: 'US', child: Text('USA')),
                  DropdownMenuItem(value: 'GB', child: Text('UK')),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => country = value);
                  loadResults();
                },
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: location,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => loadResults(),
                decoration: InputDecoration(
                  labelText: 'Town or branch',
                  hintText: 'e.g. Nairobi',
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
                onPressed: loadResults,
                icon: const Icon(Icons.tune),
                label: const Text('Filter')),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: loadResults,
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : error != null
                    ? ListView(children: [
                        const SizedBox(height: 90),
                        const Icon(Icons.cloud_off_outlined, size: 48),
                        Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(error!, textAlign: TextAlign.center)),
                        Center(
                            child: FilledButton(
                                onPressed: loadResults,
                                child: const Text('Try again'))),
                      ])
                    : entries.isEmpty
                        ? ListView(children: [
                            const SizedBox(height: 80),
                            const Icon(Icons.storefront_outlined,
                                size: 56, color: Color(0xFF77758B)),
                            const SizedBox(height: 12),
                            Center(
                                child: Text(
                              showingProducts
                                  ? 'No products match these filters.'
                                  : 'No businesses match these filters.',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            )),
                            const SizedBox(height: 6),
                            const Center(
                                child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 28),
                              child: Text(
                                  'Published businesses and active catalogue items appear here. Clear a filter or try another search.',
                                  textAlign: TextAlign.center),
                            )),
                          ])
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                            itemCount: entries.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final entry = Map<String, dynamic>.from(
                                  entries[index] as Map);
                              if (showingProducts) {
                                final business = entry['business'] is Map
                                    ? Map<String, dynamic>.from(
                                        entry['business'] as Map)
                                    : <String, dynamic>{};
                                final images = entry['images'] is List
                                    ? List<dynamic>.from(entry['images'])
                                    : <dynamic>[];
                                final image = images.isNotEmpty
                                    ? images.first.toString()
                                    : '';
                                final currency =
                                    entry['currency']?.toString() ?? 'KES';
                                final price = entry['price']?.toString() ?? '—';
                                return Card(
                                  clipBehavior: Clip.antiAlias,
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.all(12),
                                    leading: image.startsWith('https://')
                                        ? GestureDetector(
                                            onTap: () =>
                                                _showExpandedCatalogueImage(
                                              context,
                                              image,
                                              title:
                                                  entry['name']?.toString() ??
                                                      'Product image',
                                            ),
                                            child: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              child: Image.network(
                                                image,
                                                width: 64,
                                                height: 64,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) =>
                                                    const SizedBox(
                                                  width: 64,
                                                  height: 64,
                                                  child: Icon(Icons
                                                      .broken_image_outlined),
                                                ),
                                              ),
                                            ),
                                          )
                                        : const CircleAvatar(
                                            radius: 28,
                                            backgroundColor: Color(0xFFDDF5F2),
                                            child: Icon(
                                                Icons.inventory_2_outlined,
                                                color: Color(0xFF087F8C)),
                                          ),
                                    title: Text(
                                        entry['name']?.toString() ??
                                            'Product or service',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800)),
                                    subtitle: Text(
                                        '${business['name'] ?? 'Chatify business'} · ${entry['category'] ?? 'General'}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis),
                                    trailing: Text('$currency $price',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800)),
                                    onTap: business['slug'] == null
                                        ? null
                                        : () => Navigator.of(context).push(
                                              MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      StorefrontPage(
                                                          slug: business['slug']
                                                              .toString())),
                                            ),
                                  ),
                                );
                              }
                              final name = entry['name']?.toString() ??
                                  'Chatify business';
                              final logo = entry['logo']?.toString() ?? '';
                              final count =
                                  entry['itemCount']?.toString() ?? '0';
                              final industry = entry['industry']
                                      ?.toString()
                                      .replaceAll('_', ' ') ??
                                  '';
                              return Card(
                                clipBehavior: Clip.antiAlias,
                                child: ListTile(
                                  contentPadding: const EdgeInsets.all(12),
                                  leading: CircleAvatar(
                                    radius: 28,
                                    backgroundColor: const Color(0xFFDDF5F2),
                                    backgroundImage: logo.startsWith('https://')
                                        ? NetworkImage(logo)
                                        : null,
                                    child: logo.startsWith('https://')
                                        ? null
                                        : const Icon(Icons.storefront_rounded,
                                            color: Color(0xFF087F8C)),
                                  ),
                                  title: Text(name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800)),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Text(
                                        [
                                          if (industry.isNotEmpty)
                                            industry[0].toUpperCase() +
                                                industry.substring(1),
                                          '$count product/service(s)',
                                          if ((entry['country']?.toString() ??
                                                  '')
                                              .isNotEmpty)
                                            entry['country'].toString(),
                                          if ((entry['description']
                                                      ?.toString() ??
                                                  '')
                                              .isNotEmpty)
                                            entry['description'].toString(),
                                        ].join(' · '),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis),
                                  ),
                                  trailing: const Icon(
                                      Icons.arrow_forward_ios_rounded,
                                      size: 16),
                                  onTap: () => Navigator.of(context)
                                      .push(MaterialPageRoute<void>(
                                    builder: (_) => StorefrontPage(
                                        slug: entry['slug'].toString()),
                                  )),
                                ),
                              );
                            },
                          ),
          ),
        ),
      ]),
    );
  }
}

/// Public read-only school profile opened from a shared school URL.
class SchoolPublicPage extends StatefulWidget {
  const SchoolPublicPage({super.key, required this.code});
  final String code;
  @override
  State<SchoolPublicPage> createState() => _SchoolPublicPageState();
}

class _SchoolPublicPageState extends State<SchoolPublicPage> {
  Map<String, dynamic>? school;
  bool loading = true;
  String? error;
  AppState get app => context.read<AppState>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await app.api.call(
          'GET', '/api/schools/public/${Uri.encodeComponent(widget.code)}');
      if (mounted)
        setState(
            () => school = Map<String, dynamic>.from(result['school'] ?? {}));
    } catch (e) {
      if (mounted) setState(() => error = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = school;
    return Scaffold(
      appBar: AppBar(title: const Text('School profile')),
      body: Center(
          child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: ListView(
            padding: const EdgeInsets.all(20),
            shrinkWrap: true,
            children: [
              const SizedBox(height: 28),
              const Icon(Icons.school_outlined, size: 64),
              const SizedBox(height: 16),
              if (loading) const LinearProgressIndicator(),
              if (error != null) ...[
                Text(error!, textAlign: TextAlign.center),
                OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Try again')),
              ],
              if (!loading && error == null && profile != null) ...[
                Text(profile['name']?.toString() ?? 'School',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                const Text('Verified school on Chatify',
                    textAlign: TextAlign.center),
                const SizedBox(height: 20),
                Card(
                    child: ListTile(
                  leading: const Icon(Icons.confirmation_number_outlined),
                  title: const Text('School invitation code'),
                  subtitle: Text(profile['code']?.toString() ?? widget.code),
                )),
                if ((profile['county']?.toString() ?? '').isNotEmpty)
                  Card(
                      child: ListTile(
                          leading: const Icon(Icons.location_on_outlined),
                          title: const Text('County'),
                          subtitle: Text(profile['county'].toString()))),
                if ((profile['officialPhone']?.toString() ?? '').isNotEmpty)
                  Card(
                      child: ListTile(
                          leading: const Icon(Icons.phone_outlined),
                          title: const Text('Official phone'),
                          subtitle: Text(profile['officialPhone'].toString()),
                          onTap: () => launchUrl(Uri.parse(
                              'tel:${Uri.encodeComponent(profile['officialPhone'].toString())}')))),
                if ((profile['officialEmail']?.toString() ?? '').isNotEmpty)
                  Card(
                      child: ListTile(
                          leading: const Icon(Icons.email_outlined),
                          title: const Text('Official email'),
                          subtitle: Text(profile['officialEmail'].toString()),
                          onTap: () => launchUrl(Uri.parse(
                              'mailto:${Uri.encodeComponent(profile['officialEmail'].toString())}')))),
                const SizedBox(height: 12),
                if (app.user != null)
                  FilledButton.icon(
                      onPressed: () async {
                        final name = TextEditingController();
                        final requestedClass = TextEditingController();
                        final phone = TextEditingController(
                            text: app.user?['phone']?.toString() ?? '');
                        final guardian = TextEditingController(
                            text: app.user?['name']?.toString() ?? '');
                        final email = TextEditingController(
                            text: app.user?['email']?.toString() ?? '');
                        final notes = TextEditingController();
                        final formKey = GlobalKey<FormState>();
                        final submitted = await showDialog<bool>(
                            context: context,
                            builder: (dialog) => AlertDialog(
                                  title: const Text('Apply for admission'),
                                  content: SizedBox(
                                      width: 420,
                                      child: Form(
                                          key: formKey,
                                          child: SingleChildScrollView(
                                              child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                TextFormField(
                                                    controller: name,
                                                    decoration:
                                                        const InputDecoration(
                                                            labelText:
                                                                'Learner full name'),
                                                    validator: (v) =>
                                                        (v ?? '').trim().isEmpty
                                                            ? 'Required'
                                                            : null),
                                                TextFormField(
                                                    controller: requestedClass,
                                                    decoration:
                                                        const InputDecoration(
                                                            labelText:
                                                                'Requested class / grade'),
                                                    validator: (v) =>
                                                        (v ?? '').trim().isEmpty
                                                            ? 'Required'
                                                            : null),
                                                TextFormField(
                                                    controller: guardian,
                                                    decoration:
                                                        const InputDecoration(
                                                            labelText:
                                                                'Guardian name')),
                                                TextFormField(
                                                    controller: phone,
                                                    decoration:
                                                        const InputDecoration(
                                                            labelText:
                                                                'Guardian phone')),
                                                TextFormField(
                                                    controller: email,
                                                    decoration:
                                                        const InputDecoration(
                                                            labelText:
                                                                'Guardian email')),
                                                TextFormField(
                                                    controller: notes,
                                                    maxLines: 2,
                                                    decoration:
                                                        const InputDecoration(
                                                            labelText:
                                                                'Additional information')),
                                              ])))),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, false),
                                        child: const Text('Cancel')),
                                    FilledButton(
                                        onPressed: () => Navigator.pop(
                                            dialog,
                                            formKey.currentState?.validate() ??
                                                false),
                                        child: const Text('Submit application'))
                                  ],
                                ));
                        if (submitted == true) {
                          try {
                            await app.api.call(
                                'POST',
                                '/api/schools/${Uri.encodeComponent((profile['id'] ?? '').toString())}/admissions',
                                {
                                  'studentName': name.text.trim(),
                                  'requestedClass': requestedClass.text.trim(),
                                  'guardianName': guardian.text.trim(),
                                  'guardianPhone': phone.text.trim(),
                                  'guardianEmail': email.text.trim(),
                                  'notes': notes.text.trim(),
                                });
                            if (context.mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text(
                                          'Admission application submitted. The school will follow up.')));
                          } catch (error) {
                            if (context.mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content:
                                          Text(friendlyErrorMessage(error))));
                          }
                        }
                        name.dispose();
                        requestedClass.dispose();
                        phone.dispose();
                        guardian.dispose();
                        email.dispose();
                        notes.dispose();
                      },
                      icon: const Icon(Icons.school_outlined),
                      label: const Text('Apply for admission')),
                const Text(
                    'To access student information, fees, attendance and school messages, sign in and request membership using an invitation from the school.',
                    textAlign: TextAlign.center),
              ],
            ]),
      )),
    );
  }
}

/// Customer-facing storefront. Product prices are display-only until the server creates
/// an order from its own catalogue records; successful payment is confirmed by Daraja callback.
class StorefrontPage extends StatefulWidget {
  final String slug;
  const StorefrontPage({super.key, required this.slug});
  @override
  State<StorefrontPage> createState() => _StorefrontPageState();
}

class _StorefrontPageState extends State<StorefrontPage> {
  Map<String, dynamic> storefront = {};
  List<dynamic> products = [];
  final Map<String, int> cart = {};
  final phone = TextEditingController();
  bool loading = true, checkingOut = false;
  String? error, paymentId, notice;
  AppState get app => context.read<AppState>();
  bool get orderCheckoutSupported =>
      storefront['orderCheckoutSupported'] == true;

  @override
  void initState() {
    super.initState();
    phone.text = app.user?['phone']?.toString() ?? '';
    loadStore();
  }

  @override
  void dispose() {
    phone.dispose();
    super.dispose();
  }

  Future<void> loadStore() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await app.api
          .call('GET', '/api/storefront/${Uri.encodeComponent(widget.slug)}');
      if (!mounted) return;
      setState(() {
        storefront = Map<String, dynamic>.from(result['storefront'] ?? {});
        products = List<dynamic>.from(result['items'] ?? []);
      });
    } catch (e) {
      if (mounted) setState(() => error = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  double get total => products.whereType<Map>().fold<double>(0, (sum, raw) {
        final item = Map<String, dynamic>.from(raw);
        return sum +
            (double.tryParse(item['price']?.toString() ?? '') ?? 0) *
                (cart[item['_id']?.toString()] ?? 0);
      });

  void addProduct(Map<String, dynamic> item) {
    final id = item['_id']?.toString();
    if (id == null) return;
    final current = cart[id] ?? 0;
    final stock = int.tryParse(item['stock']?.toString() ?? '') ?? 0;
    if (stock > 0 && current >= stock) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('You have selected all available stock for this product.')));
      return;
    }
    setState(() => cart[id] = current + 1);
  }

  // Open a private customer/seller conversation without exposing the seller's contact details.
  // The normal Chat screen retains end-to-end encryption and existing payment tools.
  Future<void> chatWithSeller({Map<String, dynamic>? item}) async {
    final sellerId = storefront['sellerUserId']?.toString() ?? '';
    if (sellerId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'This seller has not enabled direct Chatify messaging yet.')));
      return;
    }
    if (app.user == null) {
      final shouldSignIn = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Chat with seller'),
          content: const Text(
              'Sign in to discuss products, delivery and payment securely with this seller.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Not now')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Sign in')),
          ],
        ),
      );
      if (shouldSignIn == true && mounted) app.openAuth();
      return;
    }
    final currentUserId =
        app.user?['_id']?.toString() ?? app.user?['id']?.toString() ?? '';
    if (sellerId == currentUserId) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Open this store using a customer account to contact the seller.')));
      return;
    }
    try {
      final result = await app.api
          .call('POST', '/api/conversations/direct', {'userId': sellerId});
      final conversation =
          Map<String, dynamic>.from(result['conversation'] ?? {});
      // Preserve the storefront context locally so chat payment forms can load this exact
      // merchant's public Till/Paybill instructions instead of guessing by seller name.
      final storefrontSlug = storefront['slug']?.toString();
      if (storefrontSlug != null && storefrontSlug.isNotEmpty) {
        conversation['businessStorefrontSlug'] = storefrontSlug;
      }
      if (!mounted || conversation.isEmpty) return;
      if (item != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Chat opened. Ask about ' +
              (item['name']?.toString() ?? 'this item') +
              '; ask the seller to confirm an available payment method.'),
        ));
      }
      final draft = item == null
          ? null
          : 'Hi, I am interested in ' +
              (item['name']?.toString() ?? 'this item') +
              ' from ' +
              (storefront['name']?.toString() ?? 'your store') +
              '. Could you share availability, delivery options and the best way to pay?';
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Chat(conversation: conversation, initialMessage: draft),
      ));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Unable to open seller chat: ${friendlyErrorMessage(e)}')),
        );
    }
  }

  Future<void> showProduct(Map<String, dynamic> item) async {
    final id = item['_id']?.toString() ?? '';
    final image =
        (item['images'] is List && (item['images'] as List).isNotEmpty)
            ? (item['images'] as List).first.toString()
            : '';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item['name']?.toString() ?? 'Product'),
        content: SingleChildScrollView(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (image.startsWith('https://'))
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: OfflineCachedImage(image,
                    height: 170,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
            const SizedBox(height: 8),
            Text('KSh ${item['price'] ?? '—'}',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(item['description']?.toString() ??
                'No product description yet.'),
            if ((item['category']?.toString() ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Chip(label: Text(item['category'].toString())),
              ),
          ],
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close')),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              chatWithSeller(item: item);
            },
            icon: const Icon(Icons.chat_bubble_outline),
            label: const Text('Ask seller'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              addProduct(item);
            },
            icon: const Icon(Icons.add_shopping_cart),
            label: Text(cart[id] == null ? 'Add to cart' : 'Add another'),
          ),
        ],
      ),
    );
  }

  Future<void> checkout() async {
    if (cart.isEmpty || checkingOut) return;
    if (app.user == null) {
      final signIn = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Sign in to pay'),
          content: const Text(
              'You can browse products without an account. Sign in or create an account to place an order. The store will confirm its available payment method.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Not now')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Continue')),
          ],
        ),
      );
      if (signIn == true && mounted) app.openAuth(register: true);
      return;
    }
    if (normalizeKenyanPhone(phone.text) == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enter a valid Kenyan M-Pesa phone number.')));
      return;
    }
    setState(() {
      checkingOut = true;
      notice = null;
      error = null;
    });
    try {
      final result = await app.api.call('POST',
          '/api/storefront/${Uri.encodeComponent(widget.slug)}/checkout', {
        'phone': phone.text.trim(),
        'items': cart.entries
            .map((entry) => {'itemId': entry.key, 'quantity': entry.value})
            .toList(),
      });
      final payment = Map<String, dynamic>.from(result['payment'] ?? {});
      final id = payment['paymentId']?.toString();
      if (id == null || id.isEmpty) {
        throw const FormatException(
            'Order was created but no payment reference was returned.');
      }
      final baseAmount = (payment['baseAmount'] as num?)?.toInt() ??
          (payment['amount'] as num?)?.toInt() ??
          0;
      if (!mounted) return;
      final consent = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                title: const Text('Confirm checkout total'),
                content: Text(
                    'Order total: KSh $baseAmount\nNo Chatify transaction commission is added. Safaricom charges, if applicable, are separate.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Continue to M-Pesa')),
                ],
              ));
      if (consent != true) {
        if (mounted)
          setState(() {
            paymentId = id;
            notice =
                'Order saved, but no M-Pesa prompt was sent. You can refresh this payment or contact the store.';
          });
        return;
      }
      if (mounted) {
        setState(() {
          paymentId = id;
          notice = 'Order created. Requesting M-Pesa payment prompt…';
        });
      }
      final initiated = await app.api.call(
          'POST',
          '/api/payments/${Uri.encodeComponent(id)}/initiate',
          {'phone': phone.text.trim()});
      if (!mounted) return;
      final isMock = initiated['mock'] == true;
      setState(() {
        notice = isMock
            ? 'Order created, but the server is in demo M-Pesa mode. No real Safaricom prompt was sent.'
            : 'Check your phone and enter your M-Pesa PIN to approve the payment. Then refresh payment status below.';
        cart.clear();
      });
    } catch (e) {
      if (mounted) setState(() => error = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => checkingOut = false);
    }
  }

  Future<void> refreshPayment() async {
    final id = paymentId;
    if (id == null) return;
    try {
      final result =
          await app.api.call('GET', '/api/payments/${Uri.encodeComponent(id)}');
      final payment = Map<String, dynamic>.from(result['payment'] ?? {});
      final status = payment['status']?.toString() ?? 'PENDING';
      if (mounted) {
        setState(() => notice = status == 'SUCCESS'
            ? 'Payment confirmed. Thank you for your order!'
            : status == 'PENDING'
                ? 'Payment is still pending. Complete the M-Pesa prompt on your phone, then refresh.'
                : 'Payment status: $status. You can contact the store if you need help.');
      }
    } catch (e) {
      if (mounted) setState(() => error = friendlyErrorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (error != null && storefront.isEmpty) {
      return Scaffold(
          appBar: AppBar(title: const Text('Storefront')),
          body: Center(
              child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.storefront_outlined, size: 48),
              const SizedBox(height: 12),
              Text(error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              AsyncActionButton(
                  label: 'Retry store',
                  icon: Icons.refresh,
                  onPressed: loadStore),
            ]),
          )));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(storefront['name']?.toString() ?? 'Storefront'),
        actions: [
          TextButton.icon(
            onPressed: () => chatWithSeller(),
            icon: const Icon(Icons.chat_bubble_outline),
            label: const Text('Chat seller'),
          ),
          // Keep payment history visible from the customer storefront, not hidden behind an icon-only menu.
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PaymentHistory()),
            ),
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: const Text('Payments'),
          ),
          IconButton(
            tooltip: 'Share store',
            onPressed: () {
              final name = storefront['name']?.toString() ?? 'Our store';
              final website =
                  _externalWebsiteUri(storefront['website']?.toString() ?? '');
              final message = StringBuffer(
                  'Visit $name on Chatify: ${_publicStorefrontUrl(widget.slug)}');
              if (website != null) message.write('\nOur website: $website');
              Share.share(message.toString(), subject: 'Visit $name');
            },
            icon: const Icon(Icons.share_outlined),
          ),
          IconButton(
              tooltip: 'Refresh products',
              onPressed: loadStore,
              icon: const Icon(Icons.refresh)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: loadStore,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: const LinearGradient(
                    colors: [Color(0xFF082F49), Color(0xFF087F8C)]),
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.storefront_rounded,
                        color: Colors.white, size: 30),
                    const SizedBox(height: 10),
                    Text(storefront['name']?.toString() ?? 'Shop',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 5),
                    Text(
                        storefront['description']?.toString() ??
                            'Browse products, add what you need to your cart, and pay securely with M-Pesa.',
                        style: const TextStyle(color: Colors.white70)),
                    if (_externalWebsiteUri(
                            storefront['website']?.toString() ?? '')
                        case final websiteUri?) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: () => launchUrl(
                          websiteUri,
                          mode: LaunchMode.externalApplication,
                        ),
                        style:
                            TextButton.styleFrom(foregroundColor: Colors.white),
                        icon: const Icon(Icons.language_outlined),
                        label: const Text('Visit our website'),
                      ),
                    ],
                    const SizedBox(height: 10),
                    const Text('Payment method confirmed with seller',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                    if ((storefront['sellerMpesaPhone']?.toString() ?? '')
                        .isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text('Seller M-Pesa: ${storefront['sellerMpesaPhone']}',
                          style: const TextStyle(color: Colors.white70)),
                    ],
                  ]),
            ),
            const SizedBox(height: 16),
            Text('Products',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (products.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('This store has no active products yet.',
                    textAlign: TextAlign.center),
              ),
            ...products.whereType<Map>().map((raw) {
              final item = Map<String, dynamic>.from(raw);
              final id = item['_id']?.toString() ?? '';
              final image = (item['images'] is List &&
                      (item['images'] as List).isNotEmpty)
                  ? (item['images'] as List).first.toString()
                  : '';
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => showProduct(item),
                  child: Row(children: [
                    if (image.startsWith('https://'))
                      GestureDetector(
                        onTap: () => _showExpandedCatalogueImage(context, image,
                            title: item['name']?.toString() ?? 'Product image'),
                        child: SizedBox(
                          width: 100,
                          height: 110,
                          child: OfflineCachedImage(image,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  const Icon(Icons.inventory_2_outlined)),
                        ),
                      )
                    else
                      Container(
                          width: 100,
                          height: 110,
                          color: const Color(0xFFF0F5FA),
                          child:
                              const Icon(Icons.inventory_2_outlined, size: 34)),
                    Expanded(
                        child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item['name']?.toString() ?? 'Product',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800)),
                            const SizedBox(height: 4),
                            Text(item['description']?.toString() ?? '',
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 6),
                            Text('KSh ${item['price'] ?? '—'}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF087F8C))),
                            const SizedBox(height: 5),
                            Row(children: [
                              Expanded(
                                  child: Text(
                                      (cart[id] ?? 0) > 0
                                          ? 'In cart: ${cart[id]}'
                                          : 'Tap to view details',
                                      style: const TextStyle(fontSize: 11))),
                              IconButton(
                                  onPressed: () => addProduct(item),
                                  icon: const Icon(Icons.add_circle_outline),
                                  tooltip: 'Add to cart'),
                            ]),
                          ]),
                    )),
                  ]),
                ),
              );
            }),
            if (cart.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Your cart · ${cart.values.fold<int>(0, (sum, value) => sum + value)} item(s)',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        ...cart.entries.map((entry) {
                          final item = products.whereType<Map>().firstWhere(
                              (p) => p['_id']?.toString() == entry.key,
                              orElse: () => <String, dynamic>{});
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(item['name']?.toString() ?? 'Product'),
                            subtitle: Text(
                                '${entry.value} × KSh ${item['price'] ?? ''}'),
                            trailing:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                  onPressed: () => setState(() {
                                        if (entry.value <= 1) {
                                          cart.remove(entry.key);
                                        } else {
                                          cart[entry.key] = entry.value - 1;
                                        }
                                      }),
                                  icon:
                                      const Icon(Icons.remove_circle_outline)),
                              IconButton(
                                  onPressed: () {
                                    final product = products
                                        .whereType<Map>()
                                        .firstWhere(
                                            (p) =>
                                                p['_id']?.toString() ==
                                                entry.key,
                                            orElse: () => <String, dynamic>{});
                                    if (product.isNotEmpty) {
                                      addProduct(
                                          Map<String, dynamic>.from(product));
                                    }
                                  },
                                  icon: const Icon(Icons.add_circle_outline)),
                            ]),
                          );
                        }),
                        const Divider(),
                        Row(children: [
                          const Expanded(
                              child: Text('Total',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800))),
                          Text('KSh ${total.toStringAsFixed(0)}',
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w900)),
                        ]),
                        const SizedBox(height: 12),
                        TextField(
                          controller: phone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'M-Pesa phone number',
                            hintText: '0712345678',
                            prefixIcon: Icon(Icons.phone_android),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: checkingOut || !orderCheckoutSupported
                                  ? null
                                  : checkout,
                              icon: checkingOut
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white))
                                  : const Icon(Icons.lock_outline),
                              label: Text(checkingOut
                                  ? 'Starting secure checkout…'
                                  : orderCheckoutSupported
                                      ? 'Checkout with M-Pesa'
                                      : 'Online checkout unavailable'),
                            )),
                        if (!orderCheckoutSupported)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              'This store has not enabled online order settlement. Chat with the seller to arrange payment; no M-Pesa prompt will be sent here.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ]),
                ),
              ),
            if (notice != null)
              Card(
                  color: const Color(0xFFE9F8F2),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(notice!,
                              style: const TextStyle(color: Color(0xFF155E48))),
                          if (paymentId != null) ...[
                            const SizedBox(height: 8),
                            SelectableText('Payment reference: $paymentId'),
                            Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                    onPressed: refreshPayment,
                                    icon: const Icon(Icons.refresh),
                                    label:
                                        const Text('Refresh payment status'))),
                          ],
                        ]),
                  )),
            if (error != null)
              Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error))),
          ],
        ),
      ),
    );
  }
}

/// Business operations workspace: lightweight mobile entry points to the authenticated
/// organization, catalogue, customer CRM, sales documents and follow-up task APIs.
