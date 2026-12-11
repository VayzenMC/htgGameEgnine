import 'package:htg_grahp/htg_grahp.dart';

import 'game_object.dart';

class GameScene {
  GameScene({Iterable<GameObject> objects = const []})
    : objects = List.of(objects);

  final List<GameObject> objects;

  List<MeshInstance> get meshes => [
    for (final object in objects) ...object.meshes,
  ];

  void add(GameObject object) => objects.add(object);

  void addAll(Iterable<GameObject> newObjects) => objects.addAll(newObjects);

  bool remove(GameObject object) => objects.remove(object);

  RenderScene renderScene({
    ColorRgba background = ColorRgba.black,
    AmbientLight ambientLight = const AmbientLight(),
    DirectionalLight? directionalLight,
    IrradianceEnvironment? environment,
    double time = 0,
    double shadowDistance = 100,
  }) {
    return RenderScene(
      meshes: meshes,
      background: background,
      ambientLight: ambientLight,
      directionalLight: directionalLight,
      environment: environment,
      time: time,
      shadowDistance: shadowDistance,
    );
  }
}

/// Runs each object's one-time [GameObject.scriptOnes] in [scene].
// ignore: non_constant_identifier_names
void ScaneObjectRun(GameScene scene) {
  for (final object in List<GameObject>.of(scene.objects)) {
    object.runScriptOnes();
  }
}

/// Runs each object's per-frame [GameObject.scriptLoop] in [scene].
// ignore: non_constant_identifier_names
void ScaneObjectLoopedRun(GameScene scene, [double deltaSeconds = 0]) {
  for (final object in List<GameObject>.of(scene.objects)) {
    object.runScriptLoop(deltaSeconds);
  }
}
