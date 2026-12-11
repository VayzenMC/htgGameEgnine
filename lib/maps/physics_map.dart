import 'package:htg/core/free_camera.dart';
import 'package:htg/core/game_object.dart';
import 'package:htg/core/game_scene.dart';
import 'package:htg/core/physics/jolt_physics_binding.dart';
import 'package:htg/core/physics/physics_runner.dart';
import 'package:htg_grahp/htg_grahp.dart';
import 'package:vector_math/vector_math_64.dart';

class PhysicsMap {
  final windowTitle = 'HTG - Jolt fizika sinovi';
  final windowWidth = 900;
  final windowHeight = 600;

  Future<void> run(GraphicsWindow window) async {
    final ground = GameObject.plane(
      name: 'Ground',
      scale: Vector3(20, 1, 20),
      color: const ColorRgba(0.16, 0.19, 0.24),
      physics: PhysicsBodyOptions.box(
        halfExtents: Vector3(0.5, 0.5, 0.5),
        positionOffset: Vector3(0, -0.5, 0),
        motionType: PhysicsMotionType.static,
      ),
    );
    final ball = GameObject.sphere(
      name: 'Ball',
      color: const ColorRgba(0.95, 0.3, 0.12),
      position: Vector3(0, 5, 0),
      roughness: 0.35,
      metallic: 0.1,
      physics: PhysicsBodyOptions.sphere(
        radius: 0.5,
        restitution: 0.55,
        friction: 0.45,
        allowSleeping: false,
      ),
    );
    final scene = GameScene(objects: [ground, ball]);
    final physics = PhysicsRunner();
    try {
      physics
        ..add(ground)
        ..add(ball);
      print('Jolt Physics ${JoltPhysicsBinding.version} ishga tushdi.');

      final camera = PerspectiveCamera(
        position: Vector3(9, 7, 11),
        target: Vector3(0, 2, 0),
        far: 1000,
      );
      final freeCamera = FreeCameraController();
      final timer = Stopwatch()..start();
      var previousFrame = timer.elapsed;
      var reportElapsed = 0.0;

      ScaneObjectRun(scene);
      while (window.pumpEvents()) {
        final now = timer.elapsed;
        final frameTime = now - previousFrame;
        final deltaSeconds =
            frameTime.inMicroseconds / Duration.microsecondsPerSecond;
        previousFrame = now;

        if (freeCamera.update(
          camera,
          window,
          deltaSeconds.clamp(0, 0.1).toDouble(),
        )) {
          break;
        }

        ScaneObjectLoopedRun(scene, deltaSeconds);
        physics.step(deltaSeconds);
        reportElapsed += deltaSeconds;

        await window.render(
          scene: scene.renderScene(
            ambientLight: const AmbientLight(
              color: ColorRgba(0.72, 0.78, 0.9),
              intensity: 0.3,
            ),
            directionalLight: DirectionalLight(
              color: const ColorRgba(1, 0.92, 0.78),
              intensity: 1.2,
            ),
            background: const ColorRgba(0.04, 0.06, 0.1),
          ),
          camera: camera,
        );

        if (reportElapsed >= 1) {
          print('Shar balandligi: ${ball.position.y.toStringAsFixed(2)} m');
          reportElapsed = 0;
        }
        await Future<void>.delayed(Duration.zero);
      }
    } finally {
      physics.dispose();
    }
  }
}
