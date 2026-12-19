/// Only a recently authenticated learner can reopen downloads offline. This is a local UI
/// identity, never a replacement for server authorisation of an API call or a download.
Map<String, dynamic>? offlineLearnerIdentity(
  Map<String, dynamic> snapshot,
  String tenantSlug,
  DateTime now,
) {
  final checked = snapshot['checked_at'];
  final user = snapshot['user'];
  if (checked is! String || user is! Map || user['role'] != 'student') {
    return null;
  }
  final tenant = user['tenant'];
  if (tenant is! Map || tenant['slug'] != tenantSlug) return null;
  final when = DateTime.tryParse(checked);
  if (when == null) return null;
  final age = now.difference(when);
  if (age > const Duration(days: 7) || age < const Duration(minutes: -5)) {
    return null;
  }
  return {...Map<String, dynamic>.from(user), 'offline_session': true};
}
