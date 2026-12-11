import 'camera.dart';
import 'scene.dart';

abstract interface class GraphicsWindow {
  int get width;
  int get height;
  bool get isOpen;
  bool get isFocused;

  bool pumpEvents();

  /// Returns whether a Win32 virtual key is down while this window is focused.
  bool isKeyDown(int virtualKey);

  Future<void> render({
    required RenderScene scene,
    required PerspectiveCamera camera,
  });

  Future<void> close();
}

extension GraphicsWindowObjectRendering on GraphicsWindow {
  Future<void> renderObjects({
    required Iterable<MeshInstance> objects,
    required PerspectiveCamera camera,
    double time = 0,
    ColorRgba background = ColorRgba.black,
    AmbientLight ambientLight = const AmbientLight(),
    DirectionalLight? directionalLight,
    IrradianceEnvironment? environment,
  }) {
    return render(
      scene: RenderScene(
        meshes: objects.toList(growable: false),
        background: background,
        time: time,
        ambientLight: ambientLight,
        directionalLight: directionalLight,
        environment: environment,
      ),
      camera: camera,
    );
  }
}
