part of '../../../main.dart';

class Profile extends StatefulWidget {
  const Profile({super.key});
  @override
  State<Profile> createState() => _ProfileState();
}

// Loads profile data and submits profile/privacy/notification preference changes.
class _ProfileState extends State<Profile> {
  late TextEditingController name, phone;
  bool removingProfilePicture = false;
  bool profilePictureRemovalInProgress = false;
  bool lastSeen = true,
      receipts = true,
      messages = true,
      mentions = true,
      memories = true;
  @override
  void initState() {
    super.initState();
    final u = context.read<AppState>().user ?? {};
    name = TextEditingController(text: u['name']?.toString() ?? '');
    phone = TextEditingController(text: u['phone']?.toString() ?? '');
    final p = Map<String, dynamic>.from(u['privacy'] ?? {}),
        n = Map<String, dynamic>.from(u['notificationPreferences'] ?? {});
    lastSeen = p['lastSeen'] ?? true;
    receipts = p['readReceipts'] ?? true;
    messages = n['messages'] ?? true;
    mentions = n['mentions'] ?? true;
    memories = n['memories'] ?? true;
  }

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final api = context.read<AppState>().api;
    try {
      final d = await api.call('PATCH', '/api/users/me', {
        'name': name.text.trim(),
        'phone': phone.text.trim(),
        'privacy': {'lastSeen': lastSeen, 'readReceipts': receipts},
        'notificationPreferences': {
          'messages': messages,
          'mentions': mentions,
          'memories': memories
        },
      });
      if (!mounted) return;
      context.read<AppState>().user = Map<String, dynamic>.from(d['user']);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile saved')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  Future<void> chooseProfilePicture() async {
    final api = context.read<AppState>().api;
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 82,
        maxWidth: 1200,
        maxHeight: 1200,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        throw Exception('Choose an image smaller than 10 MB.');
      }
      final path = picked.path.toLowerCase();
      final mimeType = path.endsWith('.png')
          ? 'image/png'
          : path.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      if (!mounted) return;
      final upload = await api.call('POST', '/api/media', {
        'data': base64Encode(bytes),
        'mimeType': mimeType,
      });
      final mediaUrl = upload['mediaUrl']?.toString();
      if (mediaUrl == null || !mediaUrl.startsWith('https://')) {
        throw Exception('Image upload did not return a secure image URL.');
      }
      final saved =
          await api.call('PATCH', '/api/users/me', {'profileImage': mediaUrl});
      if (!mounted) return;
      context.read<AppState>().updateCurrentUser(
            Map<String, dynamic>.from(saved['user']),
          );
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile picture updated.')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not update picture: ${friendlyErrorMessage(error)}')));
      }
    }
  }

  Future<void> removeProfilePicture() async {
    if (removingProfilePicture) return;
    final current = context.read<AppState>().user?['profileImage']?.toString();
    if (current == null || !current.startsWith('https://')) return;
    setState(() => removingProfilePicture = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Remove profile picture?'),
          content:
              const Text('Your account and other profile details will remain.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Remove')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => profilePictureRemovalInProgress = true);
      final saved = await context.read<AppState>().api.call(
        'PATCH',
        '/api/users/me',
        {'profileImage': null},
      );
      if (!mounted) return;
      context.read<AppState>().updateCurrentUser(
            Map<String, dynamic>.from(saved['user']),
          );
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile picture removed.')),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Could not remove profile picture: ${friendlyErrorMessage(error)}')),
        );
    } finally {
      if (mounted) {
        setState(() {
          removingProfilePicture = false;
          profilePictureRemovalInProgress = false;
        });
      }
    }
  }

  Future<void> viewProfilePicture(String imageUrl) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        child: SizedBox(
          width: MediaQuery.sizeOf(dialogContext).width * .9,
          height: MediaQuery.sizeOf(dialogContext).height * .78,
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: OfflineCachedImage(
                    imageUrl,
                    fit: BoxFit.contain,
                    width: double.infinity,
                    height: double.infinity,
                    errorBuilder: (_, __, ___) => const Center(
                      child: Icon(Icons.broken_image_outlined, size: 48),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  tooltip: 'Close enlarged profile picture',
                  onPressed: () => Navigator.pop(dialogContext),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> saveDefaultPhone() async {
    final normalized = normalizeKenyanPhone(phone.text);
    if (normalized == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Enter a valid Kenyan M-Pesa number, e.g. 0712345678')));
      return;
    }
    try {
      final d = await context
          .read<AppState>()
          .api
          .call('PATCH', '/api/users/me', {'phone': normalized});
      if (!mounted) return;
      final app = context.read<AppState>();
      app.user = Map<String, dynamic>.from(d['user']);
      phone.text = normalized;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Default M-Pesa number saved. Payment requests will use it automatically.')));
      setState(() {});
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
    }
  }

  Future<void> exportEncryptionKey() async {
    final passphrase = TextEditingController();
    String? bundle;
    try {
      await showDialog<void>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
                builder: (dialogContext, setDialogState) => AlertDialog(
                  title: const Text('Transfer encryption to another device'),
                  content: SingleChildScrollView(
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        const Text(
                            'Use a passphrase of at least 12 characters. Keep it private.'),
                        const SizedBox(height: 12),
                        TextField(
                            controller: passphrase,
                            obscureText: true,
                            decoration: const InputDecoration(
                                labelText: 'Transfer passphrase')),
                        if (bundle != null) ...[
                          const SizedBox(height: 12),
                          const Text(
                              'Copy this complete transfer code to your new device:'),
                          SelectableText(bundle!,
                              style: const TextStyle(fontSize: 11)),
                        ],
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Close')),
                    if (bundle == null)
                      FilledButton(
                          onPressed: () async {
                            try {
                              final id = _authenticatedUserId(
                                  context.read<AppState>().user);
                              final value = await ChatifyE2EE.instance
                                  .exportKeyTransfer(id, passphrase.text);
                              setDialogState(() => bundle = value);
                            } catch (error) {
                              if (mounted)
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                        content:
                                            Text(friendlyErrorMessage(error))));
                            }
                          },
                          child: const Text('Create transfer code')),
                  ],
                ),
              ));
    } finally {
      passphrase.dispose();
    }
  }

  Future<void> importEncryptionKey() async {
    final passphrase = TextEditingController();
    final bundle = TextEditingController();
    try {
      await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                title: const Text('Restore encryption on this device'),
                content: SizedBox(
                    width: 520,
                    child: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text(
                          'Enter the transfer code and passphrase from your old device.'),
                      const SizedBox(height: 12),
                      TextField(
                          controller: bundle,
                          minLines: 3,
                          maxLines: 6,
                          decoration: const InputDecoration(
                              labelText: 'Transfer code',
                              border: OutlineInputBorder())),
                      const SizedBox(height: 12),
                      TextField(
                          controller: passphrase,
                          obscureText: true,
                          decoration: const InputDecoration(
                              labelText: 'Transfer passphrase',
                              border: OutlineInputBorder())),
                    ]))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () async {
                        try {
                          final appState = context.read<AppState>();
                          final id = _authenticatedUserId(appState.user);
                          final registered =
                              appState.user?['encryptionPublicKey']?.toString();
                          await ChatifyE2EE.instance.importKeyTransfer(
                              id, passphrase.text, bundle.text.trim(),
                              registeredPublicKey: registered);
                          await appState.ensureEncryptionKey();
                          appState.clearEncryptionError();
                          if (dialogContext.mounted)
                            Navigator.pop(dialogContext);
                          if (mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Encryption key restored.')));
                        } catch (error) {
                          if (mounted)
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                content: Text(
                                    'Key transfer failed: ${friendlyErrorMessage(error)}')));
                        }
                      },
                      child: const Text('Restore key')),
                ],
              ));
    } finally {
      passphrase.dispose();
      bundle.dispose();
    }
  }

  Future<void> resetEncryptionKey() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Start fresh on this device?'),
        content: const Text(
          'Use this only when your old phone and every saved recovery code are unavailable. Chatify will create a new encryption identity for this account. You will be able to send and receive new encrypted messages, but messages encrypted for your previous key cannot be recovered and will remain locked. Other devices using the old key will need to be set up again.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Create new key')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<AppState>().resetEncryptionForThisDevice();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'New encryption identity created. You can now send and receive new encrypted messages. Old encrypted history cannot be opened without the previous key.'),
      ));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Could not reset encryption: ${friendlyErrorMessage(error)}')));
    }
  }

  Future<void> changePassword() async {
    final current = TextEditingController();
    final next = TextEditingController();
    try {
      await showDialog<void>(
          context: context,
          builder: (d) => AlertDialog(
                  title: const Text('Change password'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: current,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'Current password')),
                    TextField(
                        controller: next,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'New password (8+ characters)'))
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () async {
                          try {
                            final appState = context.read<AppState>();
                            final passwordResult = await appState.api.call(
                                'POST', '/api/auth/change-password', {
                              'currentPassword': current.text,
                              'newPassword': next.text
                            });
                            if (passwordResult['token'] is String) {
                              await appState.api
                                  .saveToken(passwordResult['token'] as String);
                              appState.refreshRealtimeAuthentication();
                            }
                            if (d.mounted) Navigator.pop(d);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('Password changed')));
                            }
                          } catch (error) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content:
                                          Text(friendlyErrorMessage(error))));
                            }
                          }
                        },
                        child: const Text('Update'))
                  ]));
    } finally {
      current.dispose();
      next.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final profileImage = app.user?['profileImage']?.toString();
    return ListView(padding: const EdgeInsets.all(18), children: [
      Center(
        child: Column(children: [
          Semantics(
            button: profileImage != null && profileImage.startsWith('https://'),
            label: 'View profile picture full size',
            child: InkWell(
              key: const ValueKey('profile-picture-preview'),
              borderRadius: BorderRadius.circular(14),
              onTap: profileImage != null && profileImage.startsWith('https://')
                  ? () => viewProfilePicture(profileImage)
                  : null,
              child: Container(
                width: 180,
                height: 220,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                clipBehavior: Clip.antiAlias,
                child:
                    profileImage != null && profileImage.startsWith('https://')
                        ? OfflineCachedImage(
                            profileImage,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Center(
                              child: Icon(Icons.person_outline, size: 56),
                            ),
                          )
                        : const Center(
                            child: Icon(Icons.person_outline, size: 56),
                          ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: chooseProfilePicture,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Change profile picture'),
          ),
          if (profileImage != null && profileImage.startsWith('https://'))
            TextButton.icon(
              onPressed: removingProfilePicture ? null : removeProfilePicture,
              icon: profilePictureRemovalInProgress
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.delete_outline),
              label: Text(profilePictureRemovalInProgress
                  ? 'Removing picture…'
                  : 'Remove profile picture'),
            ),
        ]),
      ),
      SwitchListTile(
        value: app.themeMode == ThemeMode.dark,
        onChanged: app.setDarkMode,
        secondary: Icon(app.themeMode == ThemeMode.dark
            ? Icons.dark_mode_outlined
            : Icons.light_mode_outlined),
        title: const Text('Dark mode'),
      ),
      Card(
        key: const ValueKey('profile-encryption-card'),
        margin: const EdgeInsets.symmetric(vertical: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.lock_outline,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                const Expanded(
                    child: Text('Encryption & key recovery',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold))),
              ]),
              const SizedBox(height: 8),
              const SizedBox(height: 10),
              SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                      onPressed: exportEncryptionKey,
                      icon: const Icon(Icons.ios_share),
                      label: const Text('Transfer key from this device'))),
              SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                      onPressed: importEncryptionKey,
                      icon: const Icon(Icons.key),
                      label: const Text('Restore key on this device'))),
              SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                      onPressed: resetEncryptionKey,
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Lost old phone? Set up a new key'))),
              if (app.encryptionError != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('Encryption setup: ${app.encryptionError}',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error))),
            ],
          ),
        ),
      ),
      TextField(
          controller: name,
          decoration: const InputDecoration(
              labelText: 'Name', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      const Text('Default M-Pesa number',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const SizedBox(height: 10),
      TextField(
          controller: phone,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
              labelText: 'M-Pesa phone number',
              hintText: '0712345678 or 254712345678',
              border: const OutlineInputBorder())),
      const SizedBox(height: 8),
      OutlinedButton.icon(
          onPressed: saveDefaultPhone,
          icon: const Icon(Icons.account_balance_wallet_outlined),
          label: const Text('Save default M-Pesa number')),
      const SizedBox(height: 18),
      const Text('Privacy',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      SwitchListTile(
          value: lastSeen,
          onChanged: (v) => setState(() => lastSeen = v),
          title: const Text('Show last seen')),
      SwitchListTile(
          value: receipts,
          onChanged: (v) => setState(() => receipts = v),
          title: const Text('Read receipts')),
      const Text('Notifications',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      SwitchListTile(
          value: messages,
          onChanged: (v) => setState(() => messages = v),
          title: const Text('New messages')),
      SwitchListTile(
          value: mentions,
          onChanged: (v) => setState(() => mentions = v),
          title: const Text('Mentions')),
      SwitchListTile(
          value: memories,
          onChanged: (v) => setState(() => memories = v),
          title: const Text('Memory suggestions')),
      AsyncActionButton(label: 'Save changes', onPressed: save),
      TextButton(
          onPressed: changePassword, child: const Text('Change password')),
      TextButton(
          onPressed: () => context.read<AppState>().logout(),
          child: const Text('Sign out'))
    ]);
  }
}

/// Opens a catalogue/product image in a dark, zoomable viewer.
