import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _restartChannel = MethodChannel('orbit/restart');

/// Relance l'application (Android uniquement). Rend `false` si impossible.
Future<bool> restartApp() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    return await _restartChannel.invokeMethod<bool>('restartApp') ?? false;
  } catch (_) {
    return false;
  }
}
