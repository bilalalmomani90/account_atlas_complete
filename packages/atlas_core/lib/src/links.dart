/// Returns an http(s) [Uri] that is safe to hand to the system browser, or null.
/// Accepts "github.com/me" (adds https://). Rejects every other scheme (javascript:, file:,
/// mailto:, intent:, ...), whitespace, and user-info tricks like https://google.com@evil.com.
Uri? safeWebUri(String? raw) {
  var s = raw?.trim() ?? '';
  if (s.isEmpty || RegExp(r'\s').hasMatch(s)) return null;
  if (!s.contains('://')) {
    // "host:port/..." is fine; any other "scheme:" form is not.
    if (s.contains(':') && !RegExp(r'^[\w.-]+:\d+(/|$)').hasMatch(s)) return null;
    s = 'https://$s';
  }
  final u = Uri.tryParse(s);
  if (u == null) return null;
  if (u.scheme != 'http' && u.scheme != 'https') return null;
  if (u.userInfo.isNotEmpty || u.host.isEmpty) return null;
  if (!u.host.contains('.') && u.host != 'localhost') return null;
  return u;
}
