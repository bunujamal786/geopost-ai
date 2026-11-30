/// Which server the app talks to (A1).
///
/// Demo mode is the default: with no `API_BASE_URL` at build time the app uses
/// demo data only, exactly as before. Server mode is switched on only by
///   `flutter run --profile --dart-define=API_BASE_URL=http://<mac-ip>:8000`
/// (backend/tool/run_lan.sh prints the exact line).
abstract final class ApiConfig {
  static const _raw = String.fromEnvironment('API_BASE_URL');

  /// The server's address (scheme, host, port only), or null in demo mode.
  /// A value with a path, query, fragment or user name/password is refused:
  /// debug builds stop at the assert, other builds fall back to demo mode.
  static final Uri? baseUri = _checked(_raw);

  /// The address as text, or '' in demo mode.
  static String get baseUrl => baseUri?.toString() ?? '';

  static bool get isServerMode => baseUri != null;

  static Uri? _checked(String raw) {
    final uri = parseApiBaseUrl(raw);
    assert(
      raw.trim().isEmpty || uri != null,
      'API_BASE_URL must look like http://192.168.1.12:8000 '
      '(no path, query or user name).',
    );
    return uri;
  }
}

/// `http(s)://host[:port]` (one trailing "/" allowed) -> that address without
/// the slash. Anything else (empty, another scheme, a path, query, fragment or
/// user name/password) -> null.
Uri? parseApiBaseUrl(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text);
  if (uri == null) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  if (uri.path.isNotEmpty && uri.path != '/') return null;
  if (uri.hasQuery || uri.hasFragment) return null;
  if (text.contains('@')) return null;
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
  );
}
