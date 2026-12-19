import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'storage/token_storage.dart';

/// Legal pages on the Edveo website (the stores ask for a privacy link inside the app).
const privacyPolicyUrl = 'https://www.edveo.co/privacy-policy';
const termsUrl = 'https://www.edveo.co/terms-of-service';

/// Only web URLs may leave the app. Access tokens never travel in a URL.
Future<void> openExternal(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  final messenger = ScaffoldMessenger.of(context);
  try {
    if (uri != null &&
        {'https', 'http'}.contains(uri.scheme) &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      return;
    }
  } catch (_) {
    /* Show the same actionable error for unavailable handlers. */
  }
  messenger.showSnackBar(
    const SnackBar(
      content: Text('Could not open this link. Please try again.'),
    ),
  );
}

Future<String?> tenantWebUrl(String path) async {
  final slug = await TokenStorage.getTenantSlug();
  if (slug == null || !RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(slug)) {
    return null;
  }
  if (!path.startsWith('/') || path.startsWith('//')) return null;
  return Uri.https('$slug.edveo.co', path).toString();
}

/// Bunny Stream only serves allowed referrers (403 without one): the website's browser sends
/// one, the native player doesn't. R2 ignores it. Same fix as edufill-app's `mediaHeaders`.
Future<Map<String, String>> mediaHeaders() async {
  final web = await tenantWebUrl('/');
  return web == null ? const {} : {'Referer': web};
}

/// Adds [mediaHeaders] to every request of a media Dio (never the API's Dio).
final mediaHeadersInterceptor = InterceptorsWrapper(
  onRequest: (options, handler) async {
    options.headers.addAll(await mediaHeaders());
    handler.next(options);
  },
);

Future<void> openTenantWeb(BuildContext context, String path) async {
  final url = await tenantWebUrl(path);
  if (!context.mounted) return;
  if (url != null) await openExternal(context, url);
}

/// Opens the phone's share menu (WhatsApp, SMS…) with the academy's website link.
Future<void> shareAcademy(BuildContext context) async {
  final url = await tenantWebUrl('/');
  if (!context.mounted) return;
  if (url == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Your academy link isn't available. Sign in again and retry.")),
    );
    return;
  }
  await SharePlus.instance.share(ShareParams(text: url, subject: 'Join my academy'));
}

Future<void> copyLink(BuildContext context, String link) async {
  final messenger = ScaffoldMessenger.of(context);
  await Clipboard.setData(ClipboardData(text: link));
  messenger.showSnackBar(
    const SnackBar(content: Text('Link copied. Share it with your audience.')),
  );
}
