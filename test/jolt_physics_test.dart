import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:htg/core/game_object.dart';
import 'package:htg/core/physics/jolt_physics_binding.dart';
import 'package:htg/core/physics/physics_runner.dart';
import 'package:htg/maps/game_map.dart';
import 'package:htg/maps/physics_map.dart';
import 'package:htg_grahp/htg_grahp.dart';
import 'package:just_jolt/ffi.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart';

void main() {
  test('initializes Jolt and exposes its version', () {
    JoltPhysicsBinding.initialize();

    expect(JoltPhysicsBinding.isInitialized, isTrue);
    expect(JoltPhysicsBinding.version, isNotNull);
    JoltPhysicsBinding.initialize();
  });

  test('dynamic sphere falls under gravity', () {
    JoltPhysicsBinding.initialize();

    using((Arena arena) {
      final settings = arena<JJ_WorldSettings>();
      settings.ref.gravity[1] = -9.81;
      for (var layer = 0; layer < JJ_LAYER_COUNT; layer++) {
        settings.ref.collides[layer] = 0xFFFF;
      }

      final world = jj_world_create(settings);
      if (world == 0) throw StateError('Jolt world could not be created.');

      final sphere = JPH_SphereShape_Create(0.5).cast<JPH_Shape>();
      try {
        final bodySettings = arena<JJ_BodySettings>();
        bodySettings.ref
          ..position[1] = 5
          ..rotation[3] = 1
          ..motionType = JJ_MOTION_DYNAMIC
          ..gravityFactor = 1
          ..allowSleeping = false;

        final body = jj_body_create(world, sphere, bodySettings);
        if (body == 0) throw StateError('Jolt body could not be created.');

        final bodyIds = arena<Int64>()..value = body;
        final transform = arena<Float>(JJ_TRANSFORM_FLOATS);
        for (var step = 0; step < 30; step++) {
          expect(jj_world_step(world, 1 / 60, 1), 0);
        }

        expect(jj_get_transforms(world, bodyIds, 1, transform), 1);
        expect(transform[1], lessThan(4.5));
        expect(transform[1], greaterThan(0.5));
      } finally {
        jj_shape_release(sphere.cast());
        jj_world_destroy(world);
      }
    });
  });

  test('PhysicsRunner drops a spawned cube onto the static floor', () {
    final floor = GameObject.plane(
      scale: Vector3(10, 1, 10),
      physics: PhysicsBodyOptions.box(
        halfExtents: Vector3(0.5, 0.5, 0.5),
        positionOffset: Vector3(0, -0.5, 0),
        motionType: PhysicsMotionType.static,
      ),
    );
    final cube = GameObject.cube(
      position: Vector3(0, 4, 0),
      scale: Vector3(1, 2, 1),
      physics: PhysicsBodyOptions.cube(),
    );
    final physics = PhysicsRunner();
    try {
      physics
        ..add(floor)
        ..add(cube);
      for (var step = 0; step < 120; step++) {
        physics.step(1 / 60);
      }

      expect(cube.position.y, greaterThan(0.9));
      expect(cube.position.y, lessThan(1.5));
    } finally {
      physics.dispose();
    }
    expect(Jolt.liveWorlds, 0);
  });

  test('dynamic pyramid uses a convex mesh collider', () {
    final floor = GameObject.plane(
      scale: Vector3(10, 1, 10),
      physics: PhysicsBodyOptions.box(
        halfExtents: Vector3(0.5, 0.5, 0.5),
        positionOffset: Vector3(0, -0.5, 0),
        motionType: PhysicsMotionType.static,
      ),
    );
    final pyramid = GameObject.pyramid(
      position: Vector3(0, 4, 0),
      physics: PhysicsBodyOptions.pyramid(),
    );
    final physics = PhysicsRunner();
    try {
      physics
        ..add(floor)
        ..add(pyramid);
      for (var step = 0; step < 120; step++) {
        physics.step(1 / 60);
      }

      expect(pyramid.position.y, closeTo(0, 0.1));
    } finally {
      physics.dispose();
    }
    expect(Jolt.liveWorlds, 0);
  });

  test('static mesh collider supports a falling cube', () {
    final floor = GameObject.plane(
      scale: Vector3(10, 1, 10),
      physics: PhysicsBodyOptions.mesh(),
    );
    final cube = GameObject.cube(
      position: Vector3(0, 2, 0),
      physics: PhysicsBodyOptions.cube(),
    );
    final physics = PhysicsRunner();
    try {
      physics
        ..add(floor)
        ..add(cube);
      for (var step = 0; step < 90; step++) {
        physics.step(1 / 60);
      }

      expect(cube.position.y, greaterThan(0.4));
      expect(cube.position.y, lessThan(1));
    } finally {
      physics.dispose();
    }
    expect(Jolt.liveWorlds, 0);
  });

  test('physics map renders the falling Jolt body', () async {
    final window = _PhysicsTestWindow(frames: 30);

    await PhysicsMap().run(window);

    expect(window.renderedFrames, 30);
    expect(window.lastBallHeight, isNotNull);
    expect(window.lastBallHeight!, lessThan(4.5));
    expect(Jolt.liveWorlds, 0);
  });

  test('plane floor prevents spawned model from falling under ground', () async {
    final ground = GameObject.plane(
      scale: Vector3(100, 1, 100),
      physics: PhysicsBodyOptions.plane(thickness: 10),
    );
    final template = await GameObject.model('assets/television_02.glb');
    final physics = PhysicsRunner()..add(ground);
    try {
      for (final dropY in [2.5, 5.0, 20.0]) {
        final tv = template.clone(
          position: Vector3(0, dropY, 0),
          rotation: Quaternion.axisAngle(Vector3(1, 0, 1)..normalize(), 0.5),
          physics: PhysicsBodyOptions.mesh(
            motionType: PhysicsMotionType.dynamic,
            friction: 0.8,
            angularDamping: 0.4,
          ),
        );
        physics.add(tv);
        for (var step = 0; step < 240; step++) {
          physics.step(1 / 60);
        }
        var minVertexY = double.infinity;
        for (final mesh in tv.meshes) {
          final mat = mesh.transform.matrix;
          for (final vertex in mesh.geometry.vertices) {
            final p = mat.transform3(Vector3.copy(vertex.position));
            if (p.y < minVertexY) minVertexY = p.y;
          }
        }
        expect(minVertexY, greaterThan(-0.02));
        expect(tv.position.y, greaterThan(-0.05));
        expect(physics.remove(tv), isTrue);
      }
    } finally {
      physics.dispose();
    }
    expect(Jolt.liveWorlds, 0);
  });

  test('mesh collider respects positionOffset and addAll', () {
    final floor = GameObject.plane(
      scale: Vector3(20, 1, 20),
      physics: PhysicsBodyOptions.plane(),
    );
    final pyramid = GameObject.pyramid(
      position: Vector3(0, 2, 0),
      physics: PhysicsBodyOptions.mesh(
        motionType: PhysicsMotionType.dynamic,
        positionOffset: Vector3(0, 0.5, 0),
      ),
    );
    final physics = PhysicsRunner()..addAll([floor, pyramid]);
    try {
      for (var step = 0; step < 120; step++) {
        physics.step(1 / 60);
      }
      expect(pyramid.position.y, closeTo(0, 0.1));
    } finally {
      physics.dispose();
    }
    expect(Jolt.liveWorlds, 0);
  });

  test('GameMap runs physics for Ground, Cube, Sphere, and loaded model', () async {
    final gameMap = GameMap();
    final window = _PhysicsTestWindow(frames: 90);

    await gameMap.run(window);

    expect(window.renderedFrames, 90);
    final cube = gameMap.scene.objects.firstWhere((o) => o.name == 'Cube');
    final sphere = gameMap.scene.objects.firstWhere((o) => o.name == 'Sphere');
    expect(cube.position.y, closeTo(0.5, 0.05));
    expect(sphere.position.y, closeTo(1.0, 0.05));
    expect(Jolt.liveWorlds, 0);
  });
}

class _PhysicsTestWindow implements GraphicsWindow {
  _PhysicsTestWindow({required int frames}) : _framesRemaining = frames;

  int _framesRemaining;
  int renderedFrames = 0;
  double? lastBallHeight;

  @override
  int get width => 900;

  @override
  int get height => 600;

  @override
  bool get isOpen => _framesRemaining > 0;

  @override
  bool get isFocused => false;

  @override
  bool pumpEvents() {
    if (_framesRemaining == 0) return false;
    sleep(const Duration(milliseconds: 17));
    _framesRemaining--;
    return true;
  }

  @override
  bool isKeyDown(int virtualKey) => false;

  @override
  Future<void> render({
    required RenderScene scene,
    required PerspectiveCamera camera,
  }) async {
    renderedFrames++;
    lastBallHeight = scene.meshes.last.transform.position.y;
  }

  @override
  Future<void> close() async {}
}
