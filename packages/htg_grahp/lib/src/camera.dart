import 'dart:math' as math;

import 'package:vector_math/vector_math_64.dart';

class PerspectiveCamera {
  PerspectiveCamera({
    Vector3? position,
    Vector3? target,
    Vector3? up,
    this.verticalFieldOfView = 45,
    this.near = 0.1,
    this.far = 1000,
  }) : position = position ?? Vector3(0, 0, 5),
       target = target ?? Vector3.zero(),
       up = up ?? Vector3(0, 1, 0) {
    if (verticalFieldOfView <= 0 || verticalFieldOfView >= 180) {
      throw ArgumentError.value(
        verticalFieldOfView,
        'verticalFieldOfView',
        'Must be between 0 and 180 degrees.',
      );
    }
    if (near <= 0 || far <= near) {
      throw ArgumentError('Camera planes require 0 < near < far.');
    }
    if ((this.target - this.position).length2 == 0 || this.up.length2 == 0) {
      throw ArgumentError('Camera direction and up vector must not be zero.');
    }
  }

  final Vector3 position;
  final Vector3 target;
  final Vector3 up;
  final double verticalFieldOfView;
  final double near;
  final double far;

  Matrix4 viewMatrix() => makeViewMatrix(position, target, up);

  Matrix4 projectionMatrix(double aspectRatio) {
    if (!aspectRatio.isFinite || aspectRatio <= 0) {
      throw ArgumentError.value(aspectRatio, 'aspectRatio');
    }
    final focalLength = 1 / math.tan(radians(verticalFieldOfView) / 2);
    final matrix = Matrix4.zero();
    matrix
      ..setEntry(0, 0, focalLength / aspectRatio)
      ..setEntry(1, 1, focalLength)
      ..setEntry(2, 2, far / (near - far))
      ..setEntry(3, 2, -1)
      ..setEntry(2, 3, near * far / (near - far));
    return matrix;
  }
}
