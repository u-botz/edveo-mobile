/// Accepts an academy code or an Edveo link, never a hostname to send credentials to.
String? creatorSlugFromInput(String input) {
  final raw = input.trim().toLowerCase();
  final slugPattern = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');
  if (raw.length <= 63 && slugPattern.hasMatch(raw)) return raw;
  final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  if (uri == null ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      !{'https', 'edveo'}.contains(uri.scheme)) {
    return null;
  }
  if (uri.scheme == 'edveo' &&
      uri.host == 'app' &&
      uri.pathSegments.length == 2 &&
      uri.pathSegments.first == 'join') {
    final value = uri.pathSegments[1];
    return value.length <= 63 && slugPattern.hasMatch(value) ? value : null;
  }
  if (uri.scheme == 'edveo' && uri.host == 'join') {
    final value =
        uri.queryParameters['tenant'] ??
        (uri.pathSegments.isEmpty ? '' : uri.pathSegments.first);
    return value.length <= 63 && slugPattern.hasMatch(value) ? value : null;
  }
  if (uri.host == 'edveo.co' || uri.host == 'www.edveo.co') {
    final value =
        uri.queryParameters['tenant'] ??
        (uri.pathSegments.length >= 2 && uri.pathSegments.first == 'join'
            ? uri.pathSegments[1]
            : '');
    return value.length <= 63 && slugPattern.hasMatch(value) ? value : null;
  }
  if (uri.host.endsWith('.edveo.co')) {
    final value = uri.host.substring(0, uri.host.length - '.edveo.co'.length);
    return value.length <= 63 &&
            slugPattern.hasMatch(value) &&
            !{'api', 'www', 'app'}.contains(value)
        ? value
        : null;
  }
  return null;
}
