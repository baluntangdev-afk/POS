import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AppUpdateOffer {
  const AppUpdateOffer({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    this.sha256,
    this.notes,
  });

  final int versionCode;
  final String versionName;

  /// Direct download URL of the release APK.
  final String apkUrl;

  /// Optional lowercase hex SHA-256 of the APK, verified after download.
  final String? sha256;
  final String? notes;
}

/// The version file lives beside the API, not behind `/api`:
/// `https://host/api` -> `https://host/mobile/pos-mobile.json`.
/// A value that already ends in `.json` is used as-is.
String? appUpdateManifestUrl(String serverUrl) {
  final trimmed = serverUrl.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
  if (uri.path.toLowerCase().endsWith('.json')) return uri.toString();
  final path = uri.path.endsWith('/')
      ? uri.path.substring(0, uri.path.length - 1)
      : uri.path;
  final root = path.endsWith('/api') ? path.substring(0, path.length - 4) : path;
  final next = uri.replace(path: '$root/mobile/pos-mobile.json').toString();
  return next.endsWith('?') ? next.substring(0, next.length - 1) : next;
}

/// Manifest shape:
/// ```json
/// {
///   "version_code": 3,
///   "version_name": "1.2.0",
///   "apk_url": "https://host/mobile/pos-mobile-1.2.0.apk",
///   "apk_sha256": "...optional...",
///   "notes": "...optional..."
/// }
/// ```
/// Returns null when nothing newer than [currentCode] is published.
AppUpdateOffer? parseAppUpdate(Object? data, {required int currentCode}) {
  if (data is! Map) return null;
  final code = _asInt(data['version_code']);
  final apkUrl = '${data['apk_url'] ?? ''}'.trim();
  if (code == null || code <= currentCode || apkUrl.isEmpty) return null;
  final name = '${data['version_name'] ?? ''}'.trim();
  final sha = '${data['apk_sha256'] ?? ''}'.trim().toLowerCase();
  final notes = '${data['notes'] ?? ''}'.trim();
  return AppUpdateOffer(
    versionCode: code,
    versionName: name.isEmpty ? '$code' : name,
    apkUrl: apkUrl,
    sha256: sha.isEmpty ? null : sha,
    notes: notes.isEmpty ? null : notes,
  );
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value');
}

class UpdateChecksumException implements Exception {
  const UpdateChecksumException();

  @override
  String toString() => 'Downloaded update failed its integrity check.';
}

enum InstallStatus {
  /// The Android package installer was opened.
  started,

  /// Android must first allow installs from this app.
  needsPermission,
}

class AppUpdateClient {
  AppUpdateClient({
    Dio? dio,
    this.channel = const MethodChannel('com.dpo.mobile/app_update'),
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(minutes: 10),
              ),
            );

  final Dio _dio;
  final MethodChannel channel;

  Future<String> currentVersionLabel() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version} (${info.buildNumber})';
  }

  /// Returns the newer release, or null when this build is current or the
  /// server URL is not set.
  Future<AppUpdateOffer?> check(String serverUrl) async {
    final manifest = appUpdateManifestUrl(serverUrl);
    if (manifest == null) return null;
    final info = await PackageInfo.fromPlatform();
    final current = int.tryParse(info.buildNumber) ?? 0;
    final response = await _dio.get<dynamic>(
      manifest,
      options: Options(
        responseType: ResponseType.json,
        headers: const {'Cache-Control': 'no-cache'},
      ),
    );
    return parseAppUpdate(response.data, currentCode: current);
  }

  Future<String> download(
    AppUpdateOffer offer, {
    void Function(int received, int total)? onProgress,
  }) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}${Platform.pathSeparator}pos-mobile-update.apk';
    final file = File(path);
    if (await file.exists()) await file.delete();
    await _dio.download(offer.apkUrl, path, onReceiveProgress: onProgress);

    final expected = offer.sha256;
    if (expected != null) {
      final digest = await sha256.bind(File(path).openRead()).first;
      if (digest.toString() != expected) {
        await File(path).delete();
        throw const UpdateChecksumException();
      }
    }
    return path;
  }

  /// Whether Android currently lets this app install APKs.
  Future<bool> canInstall() async =>
      await channel.invokeMethod<bool>('canInstall') ?? true;

  /// Opens Android's "Install unknown apps" page for this app.
  Future<void> openInstallSettings() => channel.invokeMethod<void>('openInstallSettings');

  Future<InstallStatus> install(String path) async {
    final value = await channel.invokeMethod<String>('installApk', {'path': path});
    return value == 'need_permission'
        ? InstallStatus.needsPermission
        : InstallStatus.started;
  }
}
