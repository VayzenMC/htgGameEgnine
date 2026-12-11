import 'window_api.dart';

Future<GraphicsWindow> openGraphicsWindow({
  required String title,
  required int width,
  required int height,
  int sampleCount = 4,
}) {
  throw UnsupportedError(
    'Opening native windows is currently supported on Windows desktop only.',
  );
}
