import 'package:just_jolt/just_jolt.dart';

abstract final class JoltPhysicsBinding {
  static bool _initialized = false;

  static bool get isInitialized => _initialized;

  static String? get version => _initialized ? Jolt.version : null;

  static void initialize({int workerThreads = -1}) {
    if (_initialized) return;

    final reason = Jolt.start(workerThreads: workerThreads);
    if (reason != null) {
      throw StateError('Jolt Physics binding initialization failed: $reason');
    }

    _initialized = true;
  }
}
