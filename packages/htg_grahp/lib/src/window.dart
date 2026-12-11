import 'window_api.dart';
import 'window_stub.dart'
    if (dart.library.io) 'window_native.dart'
    as implementation;

export 'window_api.dart';

Future<GraphicsWindow> openGraphicsWindow({
  String title = 'htg_grahp',
  int width = 1280,
  int height = 720,
  int sampleCount = 4,
}) {
  return implementation.openGraphicsWindow(
    title: title,
    width: width,
    height: height,
    sampleCount: sampleCount,
  );
}
