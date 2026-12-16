import 'package:shared_preferences/shared_preferences.dart';

import 'app_env.dart';

const _serverAddressKey = 'server_base_url';

/// Turns what a person typed ("192.168.1.10:3100", "http://pos-pc:3100/") into a clean
/// `scheme://host[:port]` origin, or null when it can't be a valid server address.
String? normalizeServerAddress(String input) {
  var text = input.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) text = 'http://$text';

  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) return null;

  // The API paths (/api/v1/...) are added by the app, so keep only the origin.
  return uri.origin;
}

/// The backend address the cashier chose on this device (Android). It overrides the
/// address built into the app, so one APK works at any store.
class ServerAddressStorage {
  const ServerAddressStorage._();

  static Future<String?> read() async {
    final saved = await SharedPreferencesAsync().getString(_serverAddressKey);
    if (saved == null) return null;
    return normalizeServerAddress(saved);
  }

  static Future<void> save(String address) =>
      SharedPreferencesAsync().setString(_serverAddressKey, address);

  static Future<void> clear() => SharedPreferencesAsync().remove(_serverAddressKey);
}

/// [AppEnv] that keeps everything from [base] except the backend address.
class OverriddenBackendEnv implements AppEnv {
  const OverriddenBackendEnv(this.base, this.backendApiBaseUrl);

  final AppEnv base;

  @override
  final String backendApiBaseUrl;

  @override
  String get secureStorageKey => base.secureStorageKey;

  @override
  String get updateManifestUrl => base.updateManifestUrl;

  @override
  bool get isDev => base.isDev;
}
