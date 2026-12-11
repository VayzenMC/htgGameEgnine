import 'package:htg_grahp/htg_grahp.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:win32/win32.dart' as win32;

Future<void> main() async {
  final cube = GraphicsObject.cube(color: const ColorRgba(0.2, 0.6, 0.9));
  final camera = PerspectiveCamera();
  final window = await openGraphicsWindow(
    title: 'htg_grahp window demo',
    width: 1280,
    height: 720,
  );

  print('WASD: harakat, Q/E: past/yuqori, Esc: yopish.');
  final timer = Stopwatch()..start();
  var previousFrame = timer.elapsed;

  try {
    while (window.pumpEvents()) {
      final now = timer.elapsed;
      final deltaSeconds =
          (now - previousFrame).inMicroseconds / Duration.microsecondsPerSecond;
      previousFrame = now;

      if (window.isFocused) {
        if (window.isKeyDown(win32.VK_ESCAPE)) break;
        _moveCamera(camera, window, deltaSeconds.clamp(0, 0.1).toDouble());
      }

      await window.renderObjects(objects: [cube], camera: camera);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  } finally {
    await window.close();
  }
}

void _moveCamera(
  PerspectiveCamera camera,
  GraphicsWindow window,
  double deltaSeconds,
) {
  final forward = camera.target - camera.position;
  forward.y = 0;
  if (forward.length2 == 0) return;
  forward.normalize();

  final right = forward.cross(camera.up)..y = 0;
  if (right.length2 > 0) right.normalize();

  final movement = Vector3.zero();
  if (window.isKeyDown(win32.VK_W)) movement.add(forward);
  if (window.isKeyDown(win32.VK_S)) movement.sub(forward);
  if (window.isKeyDown(win32.VK_D)) movement.add(right);
  if (window.isKeyDown(win32.VK_A)) movement.sub(right);
  if (window.isKeyDown(win32.VK_E)) movement.add(camera.up);
  if (window.isKeyDown(win32.VK_Q)) movement.sub(camera.up);
  if (movement.length2 == 0) return;

  movement.normalize();
  movement.scale(3 * deltaSeconds);
  camera.position.add(movement);
  camera.target.add(movement);
}
