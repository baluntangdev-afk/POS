import 'package:hooks_riverpod/hooks_riverpod.dart';

abstract class AppEnv {
  String get backendApiBaseUrl;
  String get secureStorageKey;

  /// URL of the update manifest JSON (see `features/app_update`). Empty = update
  /// checks are disabled.
  String get updateManifestUrl;
  bool get isDev;
}

/// Overridden in bootstrap with the concrete env (Env or EnvProd).
final appEnvProvider = Provider<AppEnv>((_) => throw UnimplementedError('appEnvProvider not overridden'));
