import 'package:htg/core/game_object.dart';
import 'package:htg/core/game_scene.dart';
import 'package:htg_grahp/htg_grahp.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart';

void main() {
  test('primitive collider presets match their primitive dimensions', () {
    final cube = PhysicsBodyOptions.cube(size: 2);
    final plane = PhysicsBodyOptions.plane(width: 4, depth: 6, thickness: 2);
    final sphere = PhysicsBodyOptions.sphere(radius: 0.75);
    final pyramid = PhysicsBodyOptions.pyramid();
    final mesh = PhysicsBodyOptions.mesh();

    expect(cube.shape, PhysicsShapeType.box);
    expect(cube.halfExtents, Vector3.all(1));
    expect(plane.shape, PhysicsShapeType.box);
    expect(plane.halfExtents, Vector3(2, 1, 3));
    expect(plane.positionOffset, Vector3(0, -1, 0));
    expect(plane.motionType, PhysicsMotionType.static);
    expect(sphere.shape, PhysicsShapeType.sphere);
    expect(sphere.radius, 0.75);
    expect(pyramid.shape, PhysicsShapeType.mesh);
    expect(pyramid.motionType, PhysicsMotionType.dynamic);
    expect(mesh.shape, PhysicsShapeType.mesh);
    expect(mesh.motionType, PhysicsMotionType.static);
  });

  test('GameObject factories create primitives with name, position, rotation, scale', () {
    final physics = PhysicsBodyOptions.sphere(radius: 0.5);
    final rotation = Quaternion.axisAngle(Vector3(0, 1, 0), 0.5);
    final ball = GameObject.sphere(
      name: 'PlayerBall',
      position: Vector3(1, 2, 3),
      rotation: rotation,
      scale: Vector3(1.5, 1.5, 1.5),
      physics: physics,
    );

    expect(ball.name, 'PlayerBall');
    expect(ball.meshes, hasLength(1));
    expect(ball.position, Vector3(1, 2, 3));
    expect(ball.rotation.x, closeTo(rotation.x, 1e-6));
    expect(ball.rotation.y, closeTo(rotation.y, 1e-6));
    expect(ball.rotation.z, closeTo(rotation.z, 1e-6));
    expect(ball.rotation.w, closeTo(rotation.w, 1e-6));
    expect(ball.scale, Vector3(1.5, 1.5, 1.5));
    expect(ball.meshes.single.transform.position, Vector3(1, 2, 3));
    expect(ball.meshes.single.transform.scale, Vector3(1.5, 1.5, 1.5));
    expect(ball.physics, same(physics));

    final plane = GameObject.plane(
      name: 'Floor',
      scale: Vector3(10, 1, 20),
    );
    expect(plane.name, 'Floor');
    expect(plane.scale, Vector3(10, 1, 20));
    expect(plane.meshes.single.transform.scale, Vector3(10, 1, 20));
  });

  test('GameObject transform updates apply to multi-mesh children', () {
    final root = GraphicsObject.cube(position: Vector3.zero());
    final child = GraphicsObject.cube(position: Vector3(1, 0, 0));
    final object = GameObject(
      meshes: [root, child],
      name: 'Rig',
      position: Vector3(5, 0, 0),
      scale: Vector3(2, 3, 4),
    );

    expect(root.transform.position, Vector3(5, 0, 0));
    expect(child.transform.position, Vector3(7, 0, 0));
    expect(child.transform.scale, Vector3(2, 3, 4));

    object.position.y += 2;
    object.scale = Vector3(3, 1, 1);
    expect(object.meshes[1].transform.position, Vector3(8, 2, 0));
    expect(object.meshes[1].transform.scale, Vector3(3, 1, 1));
  });

  test('GameScene flattens objects into a render scene', () {
    final cube = GameObject.cube();
    final sphere = GameObject.sphere();
    final scene = GameScene(objects: [cube]);
    scene.add(sphere);

    final renderScene = scene.renderScene(time: 2, shadowDistance: 30);

    expect(renderScene.meshes, [cube.meshes.single, sphere.meshes.single]);
    expect(renderScene.time, 2);
    expect(renderScene.shadowDistance, 30);
  });

  test('physics pose sync preserves child offsets while rotating', () {
    final root = GraphicsObject.cube(position: Vector3.zero());
    final child = GraphicsObject.cube(position: Vector3(1, 0, 0));
    final object = GameObject(meshes: [root, child]);
    final rotation = Quaternion.axisAngle(Vector3(0, 0, 1), 1.57079632679);

    object.syncPhysicsPose(Vector3(2, 0, 0), rotation);

    expect(root.transform.position.x, closeTo(2, 1e-6));
    expect(root.transform.position.y, closeTo(0, 1e-6));
    expect(child.transform.position.x, closeTo(2, 1e-6));
    expect(child.transform.position.y, closeTo(1, 1e-6));
  });

  test('GameObject materializes a one-shot mesh iterable only once', () {
    var iteratorCount = 0;
    final object = GameObject(
      meshes: Iterable<MeshInstance>.generate(1, (_) {
        iteratorCount++;
        if (iteratorCount > 1) {
          throw StateError('Iterable was consumed more than once.');
        }
        return GraphicsObject.cube();
      }),
    );

    expect(object.meshes, hasLength(1));
    expect(iteratorCount, 1);
  });

  test('ScaneObjectRun executes scriptOnes once per object in scene', () {
    var firstCount = 0;
    var secondCount = 0;
    final first = GameObject.cube(
      name: 'First',
      scriptOnes: (object) {
        firstCount++;
        object.position.x += 3;
      },
    );
    final scene = GameScene(objects: [first]);

    ScaneObjectRun(scene);
    ScaneObjectRun(scene);

    expect(firstCount, 1);
    expect(first.hasRunScriptOnes, isTrue);
    expect(first.position.x, 3);
    expect(first.meshes.single.transform.position.x, 3);

    final second = GameObject.sphere(
      name: 'Second',
      scriptOnes: (object) {
        secondCount++;
        object.scale = Vector3(2, 2, 2);
      },
    );
    scene.add(second);
    ScaneObjectRun(scene);

    expect(firstCount, 1);
    expect(secondCount, 1);
    expect(second.scale, Vector3(2, 2, 2));
  });

  test('ScaneObjectLoopedRun executes scriptLoop every frame for all objects', () {
    final mover = GameObject.cube(
      name: 'Mover',
      scriptLoop: (object, deltaSeconds) {
        object.position.x += 2 * deltaSeconds;
      },
    );
    var zeroDtCalls = 0;
    final counter = GameObject.cube(
      name: 'Counter',
      scriptLoop: (object, deltaSeconds) {
        zeroDtCalls++;
      },
    );
    final scene = GameScene(objects: [mover, counter]);

    ScaneObjectLoopedRun(scene, 0.5);
    ScaneObjectLoopedRun(scene, 0.25);
    ScaneObjectLoopedRun(scene);

    expect(mover.position.x, closeTo(1.5, 1e-9));
    expect(mover.meshes.single.transform.position.x, closeTo(1.5, 1e-9));
    expect(zeroDtCalls, 3);
  });

  test('GameObject.clone shares geometry while keeping transforms independent', () {
    final original = GameObject.cube(position: Vector3(1, 2, 3));
    final copy = original.clone(position: Vector3(4, 5, 6));

    expect(copy.meshes.single.geometry, same(original.meshes.single.geometry));
    expect(copy.meshes.single.material, same(original.meshes.single.material));
    expect(copy.position, Vector3(4, 5, 6));
    expect(original.position, Vector3(1, 2, 3));

    copy.position.y += 10;
    expect(original.position.y, 2);
    expect(copy.meshes.single.transform.position.y, 15);
  });
}
