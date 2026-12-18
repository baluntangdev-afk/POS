import 'package:shared_preferences/shared_preferences.dart';

/// Where this device looks for new releases. Set once per device in
/// Settings > App updates (the POS app itself is offline-first, so it has no
/// API host of its own). A build can ship a default with
/// `--dart-define=UPDATE_SERVER_URL=https://host/api`.
class UpdateServerStore {
  const UpdateServerStore();

  static const _key = 'update_server_url';
  static const _buildDefault = String.fromEnvironment('UPDATE_SERVER_URL');

  Future<String> read() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_key) ?? _buildDefault;
  }

  Future<void> write(String value) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, trimmed);
    }
  }
}
