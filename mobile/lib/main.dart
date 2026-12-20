// CHATIFY MOBILE APP — READING GUIDE
// This file contains the Flutter screens and much of the client-side state management.
// Api sends authenticated HTTP requests to the Express server; AppState stores session,
// conversations, contacts, memories, notifications and payment state; the widgets below
// turn that data into the welcome, sign-in, chat, memory, payment and profile screens.
// Real-time chat updates arrive through Socket.IO. Keep server-side authorization and
// payment decisions on the server; a mobile-side check is never a security boundary.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:file_saver/file_saver.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'security/chatify_e2ee.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'call_screen.dart';
import 'owner_dashboards.dart';
import 'features/auth/data/remembered_login_store.dart';
import 'core/network/api.dart';
import 'features/conversations/domain/conversation_helpers.dart';
import 'features/payments/domain/payment_helpers.dart';
import 'features/memories/domain/memory_candidate_extractor.dart';
export 'core/network/api.dart' show Api, ApiException, normalizeKenyanPhone;
export 'features/conversations/domain/conversation_helpers.dart'
    show mergeMessages, findReplyTarget, conversationPeerName;
export 'features/payments/domain/payment_helpers.dart' show mergePayment;
export 'features/memories/domain/memory_candidate_extractor.dart'
    show extractMemoryCandidatesLocally, memoryDateFromText;

part 'features/sparks/presentation/spark_widgets.dart';
part 'features/app/presentation/app_state.dart';
part 'features/admin/presentation/admin_dashboard.dart';
part 'features/schools/presentation/school_workspace_page.dart';
part 'features/home/presentation/home_page.dart';
part 'features/payments/presentation/payment_history.dart';
part 'features/conversations/presentation/chat_page.dart';
part 'features/profile/presentation/profile_page.dart';
part 'features/business/presentation/public_storefront_pages.dart';
part 'features/business/presentation/business_hub.dart';
part 'features/business/presentation/merchant_pos_pages.dart';
part 'features/business/presentation/business_enterprise_page.dart';

String _conversationParticipantId(Map participant) {
  final nested = participant['user'];
  final nestedId = nested is Map ? (nested['_id'] ?? nested['id']) : null;
  return (participant['_id'] ??
          participant['id'] ??
          participant['userId'] ??
          nestedId ??
          '')
      .toString();
}

String _authenticatedUserId(Map<String, dynamic>? user) =>
    (user?['id'] ?? user?['_id'] ?? user?['userId'] ?? '').toString();

// Stable public URL used in messages and social sharing. Keep the owner's
// existing website separate; the Chatify storefront is an additional channel.
const String _chatifyPublicWebOrigin = 'https://chatify-mobile.vercel.app';

String _publicStorefrontUrl(String slug) =>
    '$_chatifyPublicWebOrigin/store/${Uri.encodeComponent(slug)}';

Uri? _externalWebsiteUri(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  final candidate = trimmed.contains('://') ? trimmed : 'https://$trimmed';
  final uri = Uri.tryParse(candidate);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      !const {'http', 'https'}.contains(uri.scheme.toLowerCase())) {
    return null;
  }
  return uri;
}

List<Map<String, dynamic>> eligibleMentionParticipants(
  Iterable<dynamic> rawParticipants, {
  required String currentUserId,
  String query = '',
  int limit = 6,
}) {
  String foldSearchText(String value) => value
      .toLowerCase()
      .replaceAll(RegExp('[áàâäãå]'), 'a')
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[íìîï]'), 'i')
      .replaceAll(RegExp('[óòôöõ]'), 'o')
      .replaceAll(RegExp('[úùûü]'), 'u')
      .replaceAll('ý', 'y')
      .replaceAll('ñ', 'n')
      .replaceAll('ç', 'c');
  final normalizedQuery = foldSearchText(query.trim());
  final candidates = <Map<String, dynamic>>[];
  final seenIds = <String>{};
  for (final raw in rawParticipants) {
    if (raw is! Map) continue;
    final participant = Map<String, dynamic>.from(raw);
    final id = _conversationParticipantId(participant);
    final name = participant['name']?.toString().trim() ?? '';
    if (id.isEmpty ||
        id == currentUserId ||
        name.isEmpty ||
        !seenIds.add(id) ||
        !foldSearchText(name).contains(normalizedQuery)) {
      continue;
    }
    candidates.add(participant);
    if (candidates.length >= limit) break;
  }
  return candidates;
}

String _mentionDisambiguator(
  Map<String, dynamic> participant,
  Iterable<dynamic> participants,
) {
  final name = participant['name']?.toString().trim().toLowerCase() ?? '';
  final duplicates = participants.where((raw) {
    if (raw is! Map) return false;
    return raw['name']?.toString().trim().toLowerCase() == name;
  }).length;
  if (duplicates < 2) return '';
  final contact = (participant['email'] ?? participant['phone'])?.toString();
  if (contact != null && contact.isNotEmpty) return contact;
  final id = _conversationParticipantId(participant);
  return id.length > 6 ? 'ID …${id.substring(id.length - 6)}' : 'ID $id';
}

// Swipe gestures are reserved for compact Android/iOS layouts. Laptop and desktop
// users receive explicit delete buttons that work with a mouse or trackpad.
bool _useSwipeToDelete(BuildContext context) {
  final platform = Theme.of(context).platform;
  return (platform == TargetPlatform.android ||
          platform == TargetPlatform.iOS) &&
      MediaQuery.sizeOf(context).shortestSide < 600;
}

String schoolPaymentMethodLabel(dynamic value) {
  final raw = value
      ?.toString()
      .trim()
      .toLowerCase()
      .replaceAll('-', '_')
      .replaceAll(' ', '_');
  return switch (raw) {
    'mpesa_paybill' ||
    'paybill' ||
    'mpesa' ||
    'm_pesa_paybill' =>
      'M-Pesa Paybill',
    'mpesa_till' || 'till' || 'buy_goods' || 'm_pesa_till' => 'M-Pesa Till',
    'mpesa_send_money' ||
    'send_money' ||
    'm_pesa_send_money' =>
      'M-Pesa Send Money',
    'bank' || 'bank_transfer' || 'banktransfer' => 'Bank transfer',
    'stk' ||
    'stk_push' ||
    'mpesa_stk' ||
    'mpesa_stk_push' ||
    'm_pesa_(stk_push)' ||
    'daraja' =>
      'M-Pesa (STK Push)',
    _ => '—',
  };
}

String schoolPaymentMethodForRecord(Map<String, dynamic> payment) {
  for (final candidate in [
    payment['paymentMethod'],
    payment['method'],
    payment['paymentMethodLabel'],
    payment['paymentDestination'] is Map
        ? payment['paymentDestination']['method']
        : null,
  ]) {
    if (candidate == null || candidate.toString().trim().isEmpty) continue;
    final label = schoolPaymentMethodLabel(candidate);
    if (label != '—') return label;
  }
  return 'Not recorded';
}

Size? _schoolReceiptJpegDimensions(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
  var offset = 2;
  const sof = {
    0xC0,
    0xC1,
    0xC2,
    0xC3,
    0xC5,
    0xC6,
    0xC7,
    0xC9,
    0xCA,
    0xCB,
    0xCD,
    0xCE,
    0xCF
  };
  while (offset + 8 < bytes.length) {
    if (bytes[offset] != 0xFF) {
      offset++;
      continue;
    }
    final marker = bytes[offset + 1];
    offset += 2;
    if (marker == 0xD8 ||
        marker == 0xD9 ||
        marker == 0x01 ||
        (marker >= 0xD0 && marker <= 0xD7)) continue;
    if (offset + 4 > bytes.length) return null;
    final length = (bytes[offset] << 8) | bytes[offset + 1];
    if (length < 2 || offset + length > bytes.length) return null;
    if (sof.contains(marker) && length >= 7) {
      final height = (bytes[offset + 3] << 8) | bytes[offset + 4];
      final width = (bytes[offset + 5] << 8) | bytes[offset + 6];
      if (width > 0 && height > 0)
        return Size(width.toDouble(), height.toDouble());
      return null;
    }
    offset += length;
  }
  return null;
}

Uint8List _buildSchoolFeeReceiptPdf(Map<String, dynamic> payment) {
  String safe(dynamic value) => (value ?? '')
      .toString()
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '?')
      .replaceAll(r'\', r'\\')
      .replaceAll('(', r'\(')
      .replaceAll(')', r'\)');

  final reference =
      payment['paymentReference'] ?? payment['reference'] ?? 'N/A';
  final amount = payment['amount'] ?? payment['amountPaid'] ?? 'N/A';
  final school = [
    payment['schoolName'],
    payment['school'] is Map ? payment['school']['name'] : null,
    payment['schoolDisplayName'],
  ].map((value) => (value ?? '').toString().trim()).firstWhere(
      (value) => value.isNotEmpty,
      orElse: () => 'School name unavailable');
  final paidAt = payment['paidAt'] ??
      payment['confirmedAt'] ??
      payment['updatedAt'] ??
      payment['createdAt'] ??
      DateTime.now().toIso8601String();
  final method = schoolPaymentMethodForRecord(payment);
  final formattedAmount =
      double.tryParse(amount.toString())?.toStringAsFixed(2) ??
          amount.toString();
  final stampDataUrl = payment['receiptStampDataUrl']?.toString() ?? '';
  Uint8List? stampBytes;
  if (stampDataUrl.startsWith('data:image/jpeg;base64,')) {
    try {
      stampBytes =
          base64Decode(stampDataUrl.substring(stampDataUrl.indexOf(',') + 1));
    } catch (_) {}
  }
  final stampSize =
      stampBytes == null ? null : _schoolReceiptJpegDimensions(stampBytes);
  final lines = <String>[
    'School: ' + safe(school),
    'Receipt number: ' + safe(payment['mpesaReceipt'] ?? reference),
    'Chatify payment reference: ' + safe(reference),
    'Student: ' + safe(payment['studentName'] ?? 'Not provided'),
    'Term / fee period: ' + safe(payment['term'] ?? 'Not provided'),
    'Amount received: KES ' + safe(formattedAmount),
    'Payment status: ' + safe(payment['status'] ?? 'CONFIRMED'),
    'Verification source: ' +
        safe(payment['confirmationSource'] == 'manual_review'
            ? 'Manually reviewed by school; not a provider callback confirmation'
            : payment['confirmationSource'] == 'provider_callback'
                ? 'Validated provider callback'
                : 'Not recorded'),
    'Date confirmed: ' + safe(paidAt),
    'Payment method: ' + safe(method),
    'Total term charge: KES ' +
        safe(payment['totalFeeDue'] ??
            payment['chargeAmount'] ??
            'Refer to fee statement'),
    'Remaining balance: KES ' +
        safe(payment['outstandingBalance'] ??
            payment['balance'] ??
            'Refer to fee statement'),
  ];

  final wrapped = <String>[];
  for (final line in lines) {
    if (line.isEmpty) {
      wrapped.add('');
      continue;
    }
    var remaining = line;
    while (remaining.length > 78) {
      var cut = remaining.lastIndexOf(' ', 78);
      if (cut < 1) cut = 78;
      wrapped.add(remaining.substring(0, cut));
      remaining = remaining.substring(cut).trimLeft();
    }
    wrapped.add(remaining);
  }

  final content = StringBuffer()
    // Strong outer frame and branded header.
    ..write('0.07 0.19 0.34 RG\n3 w\n28 28 539 786 re S\n')
    ..write('0.07 0.19 0.34 rg\n30 750 535 92 re f\n')
    ..write('0.10 0.63 0.55 rg\n30 742 535 8 re f\n')
    ..write('BT\n/F2 18 Tf\n1 1 1 rg\n50 805 Td\n(' +
        safe('OFFICIAL SCHOOL FEE RECEIPT') +
        ') Tj\nET\n')
    ..write('BT\n/F2 11 Tf\n0.88 0.95 1 rg\n50 781 Td\n(' +
        safe(school) +
        ') Tj\nET\n')
    // Amount card with a thick teal rule.
    ..write('0.91 0.96 1 rg\n40 670 515 55 re f\n')
    ..write('0.10 0.63 0.55 RG\n3 w\n40 670 515 55 re S\n')
    ..write('BT\n/F2 9 Tf\n0.20 0.34 0.47 rg\n55 706 Td\n(' +
        safe('AMOUNT RECEIVED') +
        ') Tj\nET\n')
    ..write('BT\n/F2 21 Tf\n0.07 0.19 0.34 rg\n55 682 Td\n(' +
        safe('KES ' + formattedAmount) +
        ') Tj\nET\n')
    ..write('0.07 0.19 0.34 RG\n2 w\n40 655 m\n555 655 l\nS\n');
  var detailY = 632.0;
  var detailIndex = 0;
  for (final line in wrapped.skip(1)) {
    final isMethod = line.toLowerCase().startsWith('payment method:');
    final isBalance = line.toLowerCase().startsWith('remaining balance:');
    final rowY = detailY - 7;
    if (isMethod) {
      content.write('0.87 0.97 0.93 rg\n40 ' +
          (rowY - 5).toStringAsFixed(2) +
          ' 515 21 re f\n');
      content.write('0.10 0.63 0.55 RG\n1.5 w\n40 ' +
          (rowY - 5).toStringAsFixed(2) +
          ' 515 21 re S\n');
    } else if (isBalance) {
      content.write('1 0.96 0.86 rg\n40 ' +
          (rowY - 5).toStringAsFixed(2) +
          ' 515 21 re f\n');
      content.write('0.80 0.48 0.06 RG\n1.5 w\n40 ' +
          (rowY - 5).toStringAsFixed(2) +
          ' 515 21 re S\n');
    } else if (detailIndex.isEven) {
      content.write('0.95 0.97 0.99 rg\n40 ' +
          (rowY - 5).toStringAsFixed(2) +
          ' 515 21 re f\n');
    }
    content.write('BT\n' +
        (isMethod || isBalance ? '/F2 10 Tf\n' : '/F1 10 Tf\n') +
        (isMethod
            ? '0.04 0.40 0.31 rg\n'
            : isBalance
                ? '0.55 0.31 0.02 rg\n'
                : '0.10 0.17 0.25 rg\n') +
        '50 ' +
        detailY.toStringAsFixed(2) +
        ' Td\n(' +
        safe(line) +
        ') Tj\nET\n');
    detailY -= 22;
    detailIndex++;
  }
  content
    ..write('0.07 0.19 0.34 RG\n2 w\n40 88 m\n555 88 l\nS\n')
    ..write('BT\n/F1 8 Tf\n0.25 0.34 0.43 rg\n50 68 Td\n(' +
        safe(
            'Please retain this receipt. Quote the Chatify reference for any enquiry.') +
        ') Tj\nET\n');
  if (stampBytes != null && stampSize != null) {
    final scale = math.min(120 / stampSize.width, 66 / stampSize.height);
    final width = stampSize.width * scale;
    final height = stampSize.height * scale;
    content.write('q\n' +
        width.toStringAsFixed(2) +
        ' 0 0 ' +
        height.toStringAsFixed(2) +
        ' 425 100 cm\n/Stamp Do\nQ\n');
  }
  final stream = content.toString();
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R /F2 6 0 R >>' +
        (stampBytes != null && stampSize != null
            ? ' /XObject << /Stamp 7 0 R >>'
            : '') +
        ' >> /Contents 5 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
    '<< /Length ' +
        utf8.encode(stream).length.toString() +
        ' >>\nstream\n' +
        stream +
        'endstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
  ];
  if (stampBytes != null && stampSize != null) {
    final hex = stampBytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
    objects.add('<< /Type /XObject /Subtype /Image /Width ' +
        stampSize.width.toInt().toString() +
        ' /Height ' +
        stampSize.height.toInt().toString() +
        ' /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter [/ASCIIHexDecode /DCTDecode] /Length ' +
        (hex.length + 1).toString() +
        ' >>\nstream\n' +
        hex +
        '>\nendstream');
  }
  final output = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(utf8.encode(output.toString()).length);
    output.write((i + 1).toString() + ' 0 obj\n' + objects[i] + '\nendobj\n');
  }
  final xrefOffset = utf8.encode(output.toString()).length;
  output.write(
      'xref\n0 ' + (objects.length + 1).toString() + '\n0000000000 65535 f \n');
  for (var i = 1; i < offsets.length; i++) {
    output.write(offsets[i].toString().padLeft(10, '0') + ' 00000 n \n');
  }
  output.write('trailer\n<< /Size ' +
      (objects.length + 1).toString() +
      ' /Root 1 0 R >>\nstartxref\n' +
      xrefOffset.toString() +
      '\n%%EOF\n');
  return Uint8List.fromList(utf8.encode(output.toString()));
}

String friendlyErrorMessage(Object error,
    {String fallback = 'Something went wrong. Please try again.'}) {
  final raw = error is ApiException ? error.message : error.toString();
  final message =
      raw.replaceFirst(RegExp(r'^(Exception|StateError):\s*'), '').trim();
  final lower = message.toLowerCase();
  final offline = error is TimeoutException ||
      lower.contains('socketexception') ||
      lower.contains('clientexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection refused') ||
      lower.contains('network is unreachable') ||
      lower.contains('no address associated') ||
      lower.contains('connection reset') ||
      lower.contains('handshakeexception') ||
      lower.contains('network request failed') ||
      lower.contains('xmlhttprequest error') ||
      lower.contains('failed to fetch') ||
      lower.contains('connectionerror') ||
      lower.contains('networkerror') ||
      lower.contains('connection lost') ||
      lower.contains('connection terminated') ||
      lower.contains('no internet') ||
      lower.contains('internet connection') ||
      lower.contains('errno = 101') ||
      lower.contains('errno = 113') ||
      lower.contains('timed out') ||
      lower.contains('timeout');
  if (error is ApiException) {
    if (error.statusCode == 408) {
      return 'Connect to the internet or switch on Wi-Fi to continue.';
    }
    if (error.statusCode == 401) {
      return 'Your session has expired. Please sign in again.';
    }
    if (error.statusCode == 403) {
      return 'You don’t have permission to do that.';
    }
    if (error.statusCode == 404) {
      return 'This information is not available.';
    }
    if (error.statusCode >= 500) {
      return 'Service is temporarily unavailable. Please try again shortly.';
    }
  }
  if (offline) {
    return 'Connect to the internet or switch on Wi-Fi to continue.';
  }

  // Keep clear validation and business messages, but never show implementation
  // details, server paths, hostnames, stack traces, or raw transport diagnostics.
  final technicalDetail = RegExp(
    r'(#\d+\s|package:|file://|https?://|mongodb|mongoose|mongoservererror|'
    r'socketexception|clientexception|handshakeexception|httpexception|'
    r'xmlhttprequest|stack trace|stacktrace|\bat \S+\.dart:\d+|'
    r'\b(exception|typeerror|referenceerror|syntaxerror|formatexception)\b|'
    r'\b(econnreset|econnrefused|enotfound|errno)\b|'
    r'\b(500 internal server error|bad gateway|service unavailable)\b)',
    caseSensitive: false,
  ).hasMatch(message);
  if (technicalDetail ||
      message.contains('<') ||
      message.contains('\n') ||
      message.length > 180 ||
      message.isEmpty) {
    return fallback;
  }
  return message;
}

// Buttons that perform asynchronous work disable themselves while the action is running.
// This prevents rapid repeat taps and gives a consistent inline progress indicator.
void main() => runApp(ChangeNotifierProvider(
    create: (_) => AppState(), child: const ChatifyApp()));

// Chatify's visual identity: calm navy foundations, confident teal actions,
 // and restrained warm-metal accents. Keep both brightness modes aligned.
ThemeData _buildChatifyLightTheme() {
  const ink = Color(0xFF172B3A);
  const mutedInk = Color(0xFF526575);
  const canvas = Color(0xFFF4F7F9);
  const teal = Color(0xFF176477);
  const tealSoft = Color(0xFFDDECEF);
  const border = Color(0xFFDCE5E9);
  const bronze = Color(0xFFAD7435);
  final colors = ColorScheme.fromSeed(
    seedColor: teal,
    brightness: Brightness.light,
  ).copyWith(
    primary: teal,
    onPrimary: Colors.white,
    secondary: bronze,
    onSecondary: Colors.white,
    tertiary: const Color(0xFF477E75),
    onTertiary: Colors.white,
    surface: Colors.white,
    onSurface: ink,
    error: const Color(0xFFB42318),
    outline: border,
    outlineVariant: const Color(0xFFE8EEF1),
  );
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(13),
    borderSide: const BorderSide(color: border),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    visualDensity: VisualDensity.standard,
    colorScheme: colors,
    scaffoldBackgroundColor: canvas,
    canvasColor: canvas,
    cardColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: canvas,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.35,
      ),
    ),
    textTheme: const TextTheme(
      displayLarge: TextStyle(
        color: ink,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.1,
      ),
      headlineMedium: TextStyle(
        color: ink,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.55,
      ),
      titleLarge: TextStyle(
        color: ink,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.25,
      ),
      titleMedium: TextStyle(
        color: ink,
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: TextStyle(color: ink, fontSize: 16, height: 1.45),
      bodyMedium: TextStyle(color: mutedInk, fontSize: 14, height: 1.45),
      bodySmall: TextStyle(color: mutedInk, fontSize: 12, height: 1.4),
      labelLarge: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.05),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      hintStyle: const TextStyle(color: Color(0xFF8998A3), fontSize: 14),
      labelStyle: const TextStyle(color: mutedInk, fontSize: 14),
      helperStyle: const TextStyle(color: mutedInk, fontSize: 12),
      errorStyle: const TextStyle(color: Color(0xFFB42318), fontSize: 12),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: teal, width: 1.7),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: Color(0xFFB42318)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: Color(0xFFB42318), width: 1.7),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: teal,
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFFE5EAED),
        disabledForegroundColor: const Color(0xFF87949D),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(44, 46),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: teal,
        minimumSize: const Size(40, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: mutedInk,
        minimumSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: tealSoft,
      elevation: 0,
      height: 70,
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: Colors.white,
      selectedItemColor: teal,
      unselectedItemColor: mutedInk,
      type: BottomNavigationBarType.fixed,
      elevation: 0,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: teal,
      foregroundColor: Colors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF203747),
      contentTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: const Color(0xFFF0F4F6),
      selectedColor: tealSoft,
      secondarySelectedColor: tealSoft,
      disabledColor: canvas,
      labelStyle: const TextStyle(color: ink, fontSize: 12, fontWeight: FontWeight.w600),
      side: const BorderSide(color: border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: mutedInk,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
    dividerTheme: const DividerThemeData(color: border, thickness: 1, space: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: teal,
      linearTrackColor: tealSoft,
      circularTrackColor: tealSoft,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: const TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.w700),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: teal,
      selectionColor: Color(0x5576B7C1),
      selectionHandleColor: teal,
    ),
  );
}

ThemeData _buildChatifyDarkTheme() {
  const ink = Color(0xFFE8F0F4);
  const mutedInk = Color(0xFFA8BAC5);
  const canvas = Color(0xFF0C1721);
  const surface = Color(0xFF142431);
  const teal = Color(0xFF79C7C2);
  const tealSoft = Color(0xFF23434B);
  const border = Color(0xFF344B59);
  const bronze = Color(0xFFE1B779);
  final colors = ColorScheme.fromSeed(
    seedColor: teal,
    brightness: Brightness.dark,
  ).copyWith(
    primary: teal,
    onPrimary: const Color(0xFF082E34),
    secondary: bronze,
    onSecondary: const Color(0xFF3B2A12),
    tertiary: const Color(0xFF9ABBD6),
    onTertiary: const Color(0xFF102B40),
    surface: surface,
    onSurface: ink,
    error: const Color(0xFFFFB4AB),
    outline: border,
    outlineVariant: const Color(0xFF263C49),
  );
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(13),
    borderSide: const BorderSide(color: border),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colors,
    scaffoldBackgroundColor: canvas,
    canvasColor: canvas,
    cardColor: surface,
    appBarTheme: const AppBarTheme(
      backgroundColor: canvas,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.w700),
    ),
    textTheme: const TextTheme(
      displayLarge: TextStyle(color: ink, fontWeight: FontWeight.w800, letterSpacing: -1.1),
      headlineMedium: TextStyle(color: ink, fontWeight: FontWeight.w700, letterSpacing: -0.55),
      titleLarge: TextStyle(color: ink, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(color: ink, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(color: ink, fontSize: 16, height: 1.45),
      bodyMedium: TextStyle(color: mutedInk, fontSize: 14, height: 1.45),
      bodySmall: TextStyle(color: mutedInk, fontSize: 12, height: 1.4),
      labelLarge: TextStyle(fontWeight: FontWeight.w700),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      hintStyle: const TextStyle(color: Color(0xFF8FA4B1), fontSize: 14),
      labelStyle: const TextStyle(color: mutedInk, fontSize: 14),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: teal, width: 1.7),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: teal,
        foregroundColor: const Color(0xFF082E34),
        disabledBackgroundColor: const Color(0xFF293A45),
        disabledForegroundColor: const Color(0xFF82949E),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(44, 46),
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: teal),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: mutedInk),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: surface,
      indicatorColor: tealSoft,
      elevation: 0,
      height: 70,
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: surface,
      selectedItemColor: teal,
      unselectedItemColor: mutedInk,
      type: BottomNavigationBarType.fixed,
      elevation: 0,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: teal,
      foregroundColor: const Color(0xFF082E34),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF263B49),
      contentTextStyle: const TextStyle(color: ink, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: const Color(0xFF1B303D),
      selectedColor: tealSoft,
      secondarySelectedColor: tealSoft,
      disabledColor: canvas,
      labelStyle: const TextStyle(color: ink, fontSize: 12, fontWeight: FontWeight.w600),
      side: const BorderSide(color: border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: mutedInk,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
    dividerTheme: const DividerThemeData(color: border, thickness: 1, space: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: teal,
      linearTrackColor: tealSoft,
      circularTrackColor: tealSoft,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: const TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.w700),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: teal,
      selectionColor: Color(0x5579C7C2),
      selectionHandleColor: teal,
    ),
  );
}

// Root widget that configures app-wide Material styling and chooses the first screen.
class ChatifyApp extends StatelessWidget {
  const ChatifyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        themeMode: context.watch<AppState>().themeMode,
        darkTheme: _buildChatifyDarkTheme(),
        debugShowCheckedModeBanner: false,
        title: 'Chatify',
        navigatorKey: chatifyNavigatorKey,
        scaffoldMessengerKey: chatifyScaffoldMessengerKey,
        theme: _buildChatifyLightTheme(),
        home: Consumer<AppState>(
          builder: (_, appState, __) {
            // Shared storefront URLs must work in a fresh, signed-out browser.
            // The public API endpoint does not require an authenticated session, so
            // render the storefront before waiting for private session restoration.
            final pathSegments = Uri.base.pathSegments;
            if (pathSegments.length == 2 &&
                pathSegments.first == 'store' &&
                pathSegments[1].trim().isNotEmpty) {
              return StorefrontPage(slug: pathSegments[1]);
            }
            if (pathSegments.length == 2 &&
                pathSegments.first == 'school' &&
                pathSegments[1].trim().isNotEmpty) {
              return SchoolPublicPage(code: pathSegments[1]);
            }
            if (!appState.ready) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            if (appState.restoreError != null) {
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Could not restore your session.'),
                        const SizedBox(height: 12),
                        Text(appState.restoreError!,
                            textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        AsyncActionButton(
                          label: 'Retry',
                          icon: Icons.refresh,
                          onPressed: appState.init,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            if (appState.user != null) return const Home();
            // Open directly to authentication; the marketing homepage is no longer
            // a mandatory stop before a user can sign in or create an account.
            return Auth(startWithRegistration: appState.startRegistration);
          },
        ),
      );
}

// Public welcome/marketing screen shown before a user enters the authenticated app.
class Welcome extends StatelessWidget {
  const Welcome({
    super.key,
    required this.onSignIn,
    required this.onGetStarted,
  });

  final VoidCallback onSignIn;
  final VoidCallback onGetStarted;

  static const ink = Color(0xFF123B67);
  static const muted = Color(0xFF68788D);
  static const violet = Color(0xFF087F8C);
  static const mint = Color(0xFF7EDBD0);

  // Let customers discover published stores instead of needing to know a store slug.
  void _browseStore(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const StoreDirectoryPage(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F5FA),
      body: LayoutBuilder(
        builder: (context, viewport) {
          final wide = viewport.maxWidth >= 820;
          final mobile = viewport.maxWidth < 820;
          return SingleChildScrollView(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1160),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      mobile ? 16 : 30, 18, mobile ? 16 : 30, 30),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Use a separate action row on narrow screens so Explore stores
                      // never gets pushed off-screen by the sign-in and account buttons.
                      if (mobile) ...[
                        Row(children: [
                          Container(
                            height: 42,
                            width: 42,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [
                                Color(0xFF087F8C),
                                Color(0xFF065F68)
                              ]),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.forum_rounded,
                                color: Colors.white, size: 22),
                          ),
                          const SizedBox(width: 11),
                          const Text('Chatify',
                              style: TextStyle(
                                  color: ink,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.8)),
                        ]),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.start,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _browseStore(context),
                              icon: const Icon(Icons.storefront_outlined),
                              label: const Text('Explore stores'),
                            ),
                            TextButton(
                                onPressed: onSignIn,
                                child: const Text('Sign in')),
                            FilledButton(
                              onPressed: onGetStarted,
                              style: FilledButton.styleFrom(
                                backgroundColor: violet,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 13),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13)),
                              ),
                              child: const Text('Create account'),
                            ),
                          ],
                        ),
                      ] else
                        Row(children: [
                          Container(
                            height: 42,
                            width: 42,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [
                                Color(0xFF087F8C),
                                Color(0xFF065F68)
                              ]),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.forum_rounded,
                                color: Colors.white, size: 22),
                          ),
                          const SizedBox(width: 11),
                          const Text('Chatify',
                              style: TextStyle(
                                  color: ink,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.8)),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () => _browseStore(context),
                            icon: const Icon(Icons.storefront_outlined),
                            label: const Text('Explore stores'),
                          ),
                          TextButton(
                              onPressed: onSignIn,
                              child: const Text('Sign in')),
                          const SizedBox(width: 5),
                          FilledButton(
                            onPressed: onGetStarted,
                            style: FilledButton.styleFrom(
                              backgroundColor: violet,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 13),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13)),
                            ),
                            child: const Text('Create account'),
                          ),
                        ]),
                      SizedBox(height: wide ? 34 : 22),
                      if (wide)
                        Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                flex: 4,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 26),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 7),
                                          decoration: BoxDecoration(
                                              color: const Color(0xFFDDF5F2),
                                              borderRadius:
                                                  BorderRadius.circular(30)),
                                          child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.circle,
                                                    color: Color(0xFF7EDBD0),
                                                    size: 8),
                                                SizedBox(width: 7),
                                                Text('YOUR PEOPLE, RIGHT HERE',
                                                    style: TextStyle(
                                                        color:
                                                            Color(0xFF087F8C),
                                                        fontSize: 9,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        letterSpacing: 0.8)),
                                              ]),
                                        ),
                                        const SizedBox(height: 20),
                                        const Text('Just chat.',
                                            style: TextStyle(
                                                color: ink,
                                                fontSize: 54,
                                                height: 1.0,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: -2.8)),
                                        const SizedBox(height: 10),
                                        const Text('The moments matter.',
                                            style: TextStyle(
                                                color: violet,
                                                fontSize: 30,
                                                height: 1.1,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -1.2)),
                                        const SizedBox(height: 16),
                                        const Text(
                                            'Real conversations. Memories worth keeping.',
                                            style: TextStyle(
                                                color: muted,
                                                fontSize: 14,
                                                height: 1.6)),
                                        const SizedBox(height: 24),
                                        FilledButton.icon(
                                          onPressed: onGetStarted,
                                          icon: const Icon(
                                              Icons.chat_bubble_outline_rounded,
                                              size: 18),
                                          label: const Text('Start chatting'),
                                          style: FilledButton.styleFrom(
                                            backgroundColor: violet,
                                            minimumSize: const Size(190, 50),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(14)),
                                          ),
                                        ),
                                      ]),
                                ),
                              ),
                              const Expanded(
                                  flex: 6, child: _ConversationPreview()),
                            ])
                      else ...[
                        const Text('Your people. Your conversations.',
                            style: TextStyle(
                                color: ink,
                                fontSize: 27,
                                height: 1.1,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -1)),
                        const SizedBox(height: 7),
                        const Text('Chat, remember, let go.',
                            style: TextStyle(color: muted, fontSize: 13)),
                        const SizedBox(height: 20),
                        const _ConversationPreview(),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: onGetStarted,
                          icon: const Icon(Icons.chat_bubble_outline_rounded,
                              size: 18),
                          label: const Text('Start chatting'),
                          style: FilledButton.styleFrom(
                            backgroundColor: violet,
                            minimumSize: const Size.fromHeight(50),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.lock_outline_rounded,
                                color: muted, size: 15),
                            SizedBox(width: 7),
                            Flexible(
                                child: Text(
                                    'Private by design · Yours to manage',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        color: muted,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600))),
                          ]),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// Small illustrative conversation used by the welcome screen; it is presentation-only, not a real chat.
class _ConversationPreview extends StatelessWidget {
  const _ConversationPreview();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: const LinearGradient(
          colors: [Color(0xFF082F49), Color(0xFF151B30)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
              color: Color(0x1C292C57), blurRadius: 44, offset: Offset(0, 22)),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.forum_rounded, color: Welcome.mint, size: 20),
              const SizedBox(width: 8),
              const Text('A little preview',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                    color: const Color(0x223DD7B0),
                    borderRadius: BorderRadius.circular(20)),
                child: const Row(
                  children: [
                    Icon(Icons.circle, color: Welcome.mint, size: 7),
                    SizedBox(width: 6),
                    Text('CONNECTED',
                        style: TextStyle(
                            color: Welcome.mint,
                            fontSize: 9,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [Color(0xFF7EDBD0), Color(0xFFB8A1FF)]),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: const Icon(Icons.people_alt_rounded,
                          color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Weekend plans',
                              style: TextStyle(
                                  color: Welcome.ink,
                                  fontWeight: FontWeight.w800)),
                          SizedBox(height: 3),
                          Text('Maya, Alex · 3 members',
                              style: TextStyle(
                                  color: Welcome.muted, fontSize: 11)),
                        ],
                      ),
                    ),
                    const Icon(Icons.more_horiz, color: Welcome.muted),
                  ],
                ),
                const SizedBox(height: 20),
                const _PreviewBubble(
                  initials: 'M',
                  name: 'Maya',
                  text: 'Let’s meet at 10 on Saturday ☀️',
                  mine: false,
                ),
                const SizedBox(height: 10),
                const _PreviewBubble(
                  initials: 'Y',
                  name: 'You',
                  text: 'Perfect! I’ll save that so we don’t forget.',
                  mine: true,
                ),
                const SizedBox(height: 15),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDDF5F2),
                    border: Border.all(color: const Color(0xFFDDF5F2)),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.auto_awesome_rounded,
                          color: Color(0xFF087F8C), size: 19),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('MEMORY CARD',
                                style: TextStyle(
                                    color: Color(0xFF087F8C),
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.1)),
                            SizedBox(height: 5),
                            Text('Saturday · 10:00 AM',
                                style: TextStyle(
                                    color: Color(0xFF082F49),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800)),
                            SizedBox(height: 3),
                            Text(
                                'A detail worth keeping, right when you need it.',
                                style: TextStyle(
                                    color: Color(0xFF52627A),
                                    fontSize: 11,
                                    height: 1.45)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.add_circle_outline_rounded,
                        color: Color(0xFF929AAF), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                            color: const Color(0xFFF4F7FB),
                            borderRadius: BorderRadius.circular(13)),
                        child: const Text('Write a message…',
                            style: TextStyle(
                                color: Color(0xFF929AAF), fontSize: 11)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      height: 38,
                      width: 38,
                      decoration: BoxDecoration(
                          color: Welcome.violet,
                          borderRadius: BorderRadius.circular(13)),
                      child: const Icon(Icons.arrow_upward_rounded,
                          color: Colors.white, size: 19),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_outline_rounded,
                  color: Color(0xFFDCE4EE), size: 14),
              SizedBox(width: 7),
              Text('Your conversations, with you in control',
                  style: TextStyle(color: Color(0xFFDCE4EE), fontSize: 10)),
            ],
          ),
        ],
      ),
    );
  }
}

// Reusable message bubble for the welcome-screen preview.
class _PreviewBubble extends StatelessWidget {
  const _PreviewBubble({
    required this.initials,
    required this.name,
    required this.text,
    required this.mine,
  });
  final String initials;
  final String name;
  final String text;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: [
        if (!mine) ...[
          CircleAvatar(
              radius: 15,
              backgroundColor: const Color(0xFFDDF5F2),
              child: Text(initials,
                  style: const TextStyle(
                      color: Welcome.violet,
                      fontSize: 11,
                      fontWeight: FontWeight.w800))),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              color: mine ? const Color(0xFFDDF5F2) : const Color(0xFFF3F5FA),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(15),
                topRight: const Radius.circular(15),
                bottomLeft: Radius.circular(mine ? 15 : 5),
                bottomRight: Radius.circular(mine ? 5 : 15),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: const TextStyle(
                        color: Welcome.violet,
                        fontSize: 10,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(text,
                    style: const TextStyle(
                        color: Welcome.ink, fontSize: 12, height: 1.4)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// Reusable icon-and-text item for the welcome screen's feature/trust list.
class Auth extends StatefulWidget {
  const Auth({super.key, this.startWithRegistration = false});
  final bool startWithRegistration;
  @override
  State<Auth> createState() => _AuthState();
}

// Validates the form, calls the authentication API, and updates AppState after success.
class _AuthState extends State<Auth> {
  late bool reg;
  bool busy = false, hide = true;
  bool rememberEmail = true;

  final RememberedLoginStore _rememberedLoginStore = RememberedLoginStore();

  Future<void> _restoreRememberedEmail() async {
    final savedEmail = await _rememberedLoginStore.readEmail();
    if (!mounted || savedEmail == null || e.text.trim().isNotEmpty) return;
    e.text = savedEmail;
  }

  Future<void> _saveRememberedEmail() async {
    if (rememberEmail) {
      await _rememberedLoginStore.saveEmail(e.text);
    } else {
      await _rememberedLoginStore.clear();
    }
  }

  @override
  void initState() {
    super.initState();
    reg = widget.startWithRegistration;
    unawaited(_restoreRememberedEmail());
  }

  final n = TextEditingController(),
      e = TextEditingController(),
      p = TextEditingController(),
      mpesaPhone = TextEditingController();
  @override
  void dispose() {
    n.dispose();
    e.dispose();
    p.dispose();
    mpesaPhone.dispose();
    super.dispose();
  }

  Future<void> recover() async {
    final email = TextEditingController(text: e.text.trim());
    final token = TextEditingController();
    final password = TextEditingController();
    var requested = false;
    final key = GlobalKey<FormState>();
    await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
                title: const Text('Reset password'),
                content: Form(
                    key: key,
                    child: TextFormField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        decoration:
                            const InputDecoration(labelText: 'Account email'),
                        validator: (v) => v == null || !v.contains('@')
                            ? 'Enter a valid email'
                            : '')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(d),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () async {
                        if (!key.currentState!.validate()) return;
                        try {
                          await context.read<AppState>().api.call(
                              'POST',
                              '/api/auth/forgot-password',
                              {'email': email.text.trim()});
                          requested = true;
                          if (d.mounted) Navigator.pop(d);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'If the account exists, reset instructions will be sent.')));
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                content: Text(friendlyErrorMessage(e))));
                          }
                        }
                      },
                      child: const Text('Send instructions'))
                ]));
    email.dispose();
    if (requested && mounted) {
      await showDialog<void>(
          context: context,
          builder: (d) => AlertDialog(
                  title: const Text('Choose a new password'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: token,
                        decoration:
                            const InputDecoration(labelText: 'Reset token')),
                    TextField(
                        controller: password,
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
                            await context.read<AppState>().api.call(
                                'POST', '/api/auth/reset-password', {
                              'token': token.text.trim(),
                              'newPassword': password.text
                            });
                            if (d.mounted) Navigator.pop(d);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text(
                                          'Password updated. Sign in with your new password.')));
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
                        child: const Text('Reset password'))
                  ]));
    }
    token.dispose();
    password.dispose();
  }

  Future<void> submit() async {
    if (e.text.trim().isEmpty ||
        p.text.length < 8 ||
        (reg &&
            (n.text.trim().isEmpty ||
                normalizeKenyanPhone(mpesaPhone.text) == null))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Complete all fields. Password must be 8+ characters.')));
      return;
    }
    setState(() => busy = true);
    final err = await context.read<AppState>().auth(
        reg, n.text.trim(), e.text.trim(), p.text, mpesaPhone.text.trim());
    if (err == null) {
      if (!reg) await _saveRememberedEmail();
      // Let Android/iOS password managers offer to save credentials. Chatify
      // stores only the optional email preference, never the password itself.
      TextInput.finishAutofillContext(shouldSave: true);
    }
    if (mounted) {
      setState(() => busy = false);
      if (err != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(err)));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0D172033),
                        blurRadius: 36,
                        offset: Offset(0, 14),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            height: 56,
                            width: 56,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF7C4DFF), Color(0xFF065F68)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(18),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x264F46E5),
                                  blurRadius: 18,
                                  offset: Offset(0, 8),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.forum_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Chatify',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF123B67),
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Chat. Remember. Let Go.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF68788D),
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          reg ? 'Create your account' : 'Welcome back',
                          style: const TextStyle(
                            color: Color(0xFF123B67),
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.55,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          reg
                              ? 'Join the conversation and keep what matters.'
                              : 'Sign in to pick up where your conversations left off.',
                          style: const TextStyle(
                            color: Color(0xFF68788D),
                            fontSize: 14,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (reg)
                          TextField(
                            controller: n,
                            autofillHints: const [AutofillHints.name],
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Full name',
                              prefixIcon: Icon(Icons.person_outline_rounded),
                            ),
                          ),
                        if (reg) const SizedBox(height: 10),
                        if (reg)
                          TextField(
                            controller: mpesaPhone,
                            keyboardType: TextInputType.phone,
                            autofillHints: const [
                              AutofillHints.telephoneNumber
                            ],
                            decoration: const InputDecoration(
                              labelText: 'M-Pesa phone number',
                              hintText: '0712345678 or 254712345678',
                              helperText:
                                  'Your default payment number. You can change it per request.',
                              prefixIcon:
                                  Icon(Icons.account_balance_wallet_outlined),
                            ),
                          ),
                        if (reg) const SizedBox(height: 10),
                        TextField(
                          controller: e,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          decoration: const InputDecoration(
                            labelText: 'Email address',
                            prefixIcon: Icon(Icons.alternate_email_rounded),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: p,
                          obscureText: hide,
                          autofillHints: [
                            reg
                                ? AutofillHints.newPassword
                                : AutofillHints.password,
                          ],
                          onSubmitted: (_) => submit(),
                          decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: const Icon(Icons.lock_outline_rounded),
                            suffixIcon: IconButton(
                              tooltip: hide ? 'Show password' : 'Hide password',
                              onPressed: () => setState(() => hide = !hide),
                              icon: Icon(
                                hide
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                        ),
                        if (!reg)
                          Row(
                            children: [
                              Checkbox(
                                value: rememberEmail,
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                onChanged: busy
                                    ? null
                                    : (value) => setState(
                                          () => rememberEmail = value ?? false,
                                        ),
                              ),
                              const Expanded(
                                child: Text(
                                  'Remember email',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                              TextButton(
                                onPressed: busy ? null : recover,
                                child: const Text('Forgot password?'),
                              ),
                            ],
                          ),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: busy ? null : submit,
                          child: busy
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Text(reg ? 'Create account' : 'Sign in'),
                        ),
                        const SizedBox(height: 0),
                        const Divider(),
                        const SizedBox(height: 2),
                        TextButton(
                          onPressed:
                              busy ? null : () => setState(() => reg = !reg),
                          child: Text(
                            reg
                                ? 'Already have an account? Sign in'
                                : 'Create a new account',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

// Platform operations dashboard. Every action is re-authorized by the API.
