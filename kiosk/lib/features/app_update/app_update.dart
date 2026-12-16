import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Platforms the in-app updater can handle.
enum UpdatePlatform { android, windows }

UpdatePlatform? currentUpdatePlatform() {
  if (kIsWeb) return null;
  if (Platform.isAndroid) return UpdatePlatform.android;
  if (Platform.isWindows) return UpdatePlatform.windows;
  return null;
}

class AppUpdateOffer {
  const AppUpdateOffer({
    required this.versionCode,
    required this.versionName,
    required this.url,
    this.sha256,
    this.notes,
  });

  final int versionCode;
  final String versionName;

  /// Direct download URL of the APK (Android) or installer .exe (Windows).
  final String url;

  /// Optional lowercase hex SHA-256 of the downloaded file.
  final String? sha256;
  final String? notes;
}

/// Reads one manifest document. Shape (shared by both platforms):
///
/// ```json
/// {
///   "version_code": 10106,
///   "version_name": "1.1.6",
///   "apk_url": "https://host/pos/POSKiosk-1.1.6.apk",
///   "apk_sha256": "...",
///   "windows_url": "https://host/pos/POSKiosk-Setup-1.1.6.exe",
///   "windows_sha256": "...",
///   "notes": "optional text"
/// }
/// ```
///
/// Returns null when there is nothing newer than [currentCode] for [platform].
AppUpdateOffer? parseAppUpdate(
  Object? data, {
  required int currentCode,
  required UpdatePlatform platform,
}) {
  if (data is! Map) return null;
  final code = _asInt(data['version_code']);
  final urlKey = platform == UpdatePlatform.android ? 'apk_url' : 'windows_url';
  final shaKey = platform == UpdatePlatform.android ? 'apk_sha256' : 'windows_sha256';
  final url = '${data[urlKey] ?? ''}'.trim();
  if (code == null || code <= currentCode || url.isEmpty) return null;
  final name = '${data['version_name'] ?? ''}'.trim();
  final sha = '${data[shaKey] ?? ''}'.trim().toLowerCase();
  final notes = '${data['notes'] ?? ''}'.trim();
  return AppUpdateOffer(
    versionCode: code,
    versionName: name.isEmpty ? '$code' : name,
    url: url,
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

/// Result of asking the OS to start the installer.
enum InstallStatus {
  /// Installer launched. On Windows the app should exit right after.
  started,

  /// Android needs "Install unknown apps" enabled for this app first.
  needsPermission,
}

class AppUpdateClient {
  AppUpdateClient({
    Dio? dio,
    this.channel = const MethodChannel('com.example.pos_app/app_update'),
    UpdatePlatform? platform,
  })  : platform = platform ?? currentUpdatePlatform(),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(minutes: 10),
              ),
            );

  final Dio _dio;
  final MethodChannel channel;
  final UpdatePlatform? platform;

  Future<AppUpdateOffer?> check(String manifestUrl) async {
    final target = platform;
    final url = manifestUrl.trim();
    if (target == null || url.isEmpty) return null;
    final info = await PackageInfo.fromPlatform();
    final current = int.tryParse(info.buildNumber) ?? 0;
    final response = await _dio.get<dynamic>(
      url,
      options: Options(responseType: ResponseType.json),
    );
    return parseAppUpdate(response.data, currentCode: current, platform: target);
  }

  Future<String> download(
    AppUpdateOffer offer, {
    void Function(int received, int total)? onProgress,
  }) async {
    final dir = await getTemporaryDirectory();
    final fileName = platform == UpdatePlatform.windows ? 'pos-update-setup.exe' : 'pos-update.apk';
    final path = '${dir.path}${Platform.pathSeparator}$fileName';
    final file = File(path);
    if (await file.exists()) await file.delete();
    await _dio.download(offer.url, path, onReceiveProgress: onProgress);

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

  Future<InstallStatus> install(String path) async {
    switch (platform) {
      case UpdatePlatform.android:
        final value = await channel.invokeMethod<String>('installApk', {'path': path});
        return value == 'need_permission' ? InstallStatus.needsPermission : InstallStatus.started;
      case UpdatePlatform.windows:
        await _runWindowsInstaller(path);
        return InstallStatus.started;
      case null:
        throw UnsupportedError('In-app updates are not supported on this platform.');
    }
  }

  /// Runs the Inno Setup installer silently with an elevation prompt. The
  /// installer closes this app, replaces the files, restarts the services and
  /// relaunches the kiosk.
  Future<void> _runWindowsInstaller(String path) async {
    final escaped = path.replaceAll("'", "''");
    // powershell returns as soon as the installer process is launched, and exits
    // non-zero if the user declines the UAC prompt, so the app can stay open.
    final result = await Process.run('powershell.exe', [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-Command',
      "\$ErrorActionPreference='Stop'; "
          "Start-Process -FilePath '$escaped' "
          "-ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/CLOSEAPPLICATIONS' "
          '-Verb RunAs',
    ]);
    if (result.exitCode != 0) {
      throw ProcessException(
        'powershell.exe',
        const [],
        'Could not start the installer (permission declined?).',
        result.exitCode,
      );
    }
  }
}
