import 'package:htg_grahp/htg_grahp.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart';

void main() {
  group('raycast', () {
    test('returns the nearest world-space hit point', () {
      final objects = [
        GraphicsObject.cube(size: 2, position: Vector3(3, 0, -3)),
        GraphicsObject.cube(size: 2, position: Vector3(3, 0, 0)),
      ];

      final hit = raycast(
        origin: Vector3(3, 0, 5),
        direction: Vector3(0, 0, -4),
        objects: objects,
      );

      expect(hit, Vector3(3, 0, 1));
    });

    test('honors visibility and maximum distance', () {
      final objects = [
        GraphicsObject.cube(size: 2, visible: false),
        GraphicsObject.cube(size: 2),
      ];

      expect(
        raycast(
          origin: Vector3(0, 0, 5),
          direction: Vector3(0, 0, -1),
          objects: objects,
          maxDistance: 3.9,
        ),
        isNull,
      );
      expect(
        raycast(
          origin: Vector3(0, 0, 5),
          direction: Vector3(0, 0, -1),
          objects: objects,
          maxDistance: 4,
        ),
        Vector3(0, 0, 1),
      );
    });

    test('surface offset follows the hit face normal', () {
      final hit = raycast(
        origin: Vector3(0, 5, 0),
        direction: Vector3(0, -1, 0),
        objects: [GraphicsObject.plane(width: 4, depth: 4)],
        surfaceOffset: 0.5,
      );

      expect(hit, Vector3(0, 0.5, 0));
    });

    test('returns null on a miss and rejects invalid rays', () {
      expect(
        raycast(
          origin: Vector3(0, 0, 5),
          direction: Vector3(0, 1, 0),
          objects: [GraphicsObject.cube()],
        ),
        isNull,
      );
      expect(
        () => raycast(
          origin: Vector3.zero(),
          direction: Vector3.zero(),
          objects: const [],
        ),
        throwsArgumentError,
      );
    });
  });
}
