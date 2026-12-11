import 'package:vector_math/vector_math_64.dart';

import 'scene.dart';

/// Returns the nearest world-space point hit by a ray, or `null` if it misses.
///
/// [direction] is normalized internally. [maxDistance] is measured in world
/// units from [origin]. [surfaceOffset] moves the result along the hit normal.
Vector3? raycast({
  required Vector3 origin,
  required Vector3 direction,
  required Iterable<MeshInstance> objects,
  double maxDistance = double.infinity,
  double surfaceOffset = 0,
}) {
  if (!_isFiniteVector(origin)) {
    throw ArgumentError.value(origin, 'origin', 'Must contain finite values.');
  }
  if (!_isFiniteVector(direction) || direction.length2 == 0) {
    throw ArgumentError.value(
      direction,
      'direction',
      'Must be a finite, non-zero vector.',
    );
  }
  if (maxDistance.isNaN || maxDistance < 0) {
    throw ArgumentError.value(
      maxDistance,
      'maxDistance',
      'Must be non-negative.',
    );
  }
  if (!surfaceOffset.isFinite || surfaceOffset < 0) {
    throw ArgumentError.value(
      surfaceOffset,
      'surfaceOffset',
      'Must be a finite, non-negative value.',
    );
  }

  final rayDirection = Vector3.copy(direction)..normalize();
  ({double distance, Vector3 normal})? nearestHit;

  for (final object in objects) {
    if (!object.visible) continue;

    final worldTransform = object.transform.matrix;
    final worldVertices = object.geometry.vertices
        .map(
          (vertex) => worldTransform.transform3(Vector3.copy(vertex.position)),
        )
        .toList(growable: false);
    final indices = object.geometry.indices;
    for (var i = 0; i < indices.length; i += 3) {
      final distance = _intersectTriangle(
        origin,
        rayDirection,
        worldVertices[indices[i]],
        worldVertices[indices[i + 1]],
        worldVertices[indices[i + 2]],
      );
      if (distance != null &&
          distance.distance <= maxDistance &&
          (nearestHit == null || distance.distance < nearestHit.distance)) {
        nearestHit = distance;
      }
    }
  }

  if (nearestHit == null) return null;
  return origin +
      rayDirection * nearestHit.distance +
      nearestHit.normal * surfaceOffset;
}

({double distance, Vector3 normal})? _intersectTriangle(
  Vector3 origin,
  Vector3 direction,
  Vector3 a,
  Vector3 b,
  Vector3 c,
) {
  final edge1 = b - a;
  final edge2 = c - a;
  final p = direction.cross(edge2);
  final determinant = edge1.dot(p);
  if (determinant.abs() < 1e-10) return null;

  final inverseDeterminant = 1 / determinant;
  final fromA = origin - a;
  final u = fromA.dot(p) * inverseDeterminant;
  if (u < 0 || u > 1) return null;

  final q = fromA.cross(edge1);
  final v = direction.dot(q) * inverseDeterminant;
  if (v < 0 || u + v > 1) return null;

  final distance = edge2.dot(q) * inverseDeterminant;
  if (distance < 0) return null;

  final normal = edge1.cross(edge2)..normalize();
  if (normal.dot(direction) > 0) normal.negate();
  return (distance: distance, normal: normal);
}

bool _isFiniteVector(Vector3 value) =>
    value.x.isFinite && value.y.isFinite && value.z.isFinite;
