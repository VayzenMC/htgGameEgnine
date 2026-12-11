import 'package:vector_math/vector_math_64.dart';

import 'scene.dart';

class TransformKeyframe {
  TransformKeyframe({
    required this.time,
    required Vector3 position,
    required Quaternion rotation,
    required Vector3 scale,
  }) : position = Vector3.copy(position),
       rotation = Quaternion.copy(rotation),
       scale = Vector3.copy(scale) {
    if (!time.isFinite || time < 0) {
      throw ArgumentError.value(time, 'time', 'Must be finite and >= 0.');
    }
  }

  final double time;
  final Vector3 position;
  final Quaternion rotation;
  final Vector3 scale;
}

enum AnimationInterpolation { linear, step }

class TransformAnimation {
  TransformAnimation(
    List<TransformKeyframe> keyframes, {
    this.interpolation = AnimationInterpolation.linear,
  }) : keyframes = List.unmodifiable(keyframes) {
    if (keyframes.isEmpty) {
      throw ArgumentError.value(keyframes, 'keyframes', 'Must not be empty.');
    }
    for (var i = 1; i < keyframes.length; i++) {
      if (keyframes[i].time <= keyframes[i - 1].time) {
        throw ArgumentError('Keyframe times must be strictly increasing.');
      }
    }
  }

  final List<TransformKeyframe> keyframes;
  final AnimationInterpolation interpolation;
  double get duration => keyframes.last.time;

  Transform3D sample(double time, {bool loop = true}) {
    if (!time.isFinite || time < 0) {
      throw ArgumentError.value(time, 'time', 'Must be finite and >= 0.');
    }
    final sampleTime = loop && duration > 0 ? time % duration : time;
    if (sampleTime <= keyframes.first.time) {
      return _asTransform(keyframes.first);
    }
    if (sampleTime >= duration) {
      return _asTransform(keyframes.last);
    }

    var upperIndex = 1;
    while (keyframes[upperIndex].time < sampleTime) {
      upperIndex++;
    }
    final lower = keyframes[upperIndex - 1];
    final upper = keyframes[upperIndex];
    final t = interpolation == AnimationInterpolation.step
        ? 0.0
        : (sampleTime - lower.time) / (upper.time - lower.time);
    final rotation = _nlerp(lower.rotation, upper.rotation, t);
    return Transform3D(
      position: lower.position + (upper.position - lower.position) * t,
      rotation: rotation,
      scale: lower.scale + (upper.scale - lower.scale) * t,
    );
  }

  Transform3D _asTransform(TransformKeyframe frame) => Transform3D(
    position: frame.position,
    rotation: frame.rotation,
    scale: frame.scale,
  );

  Quaternion _nlerp(Quaternion a, Quaternion b, double t) {
    final dot = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
    final direction = dot < 0 ? -1.0 : 1.0;
    final result = Quaternion(
      a.x + (b.x * direction - a.x) * t,
      a.y + (b.y * direction - a.y) * t,
      a.z + (b.z * direction - a.z) * t,
      a.w + (b.w * direction - a.w) * t,
    );
    result.normalize();
    return result;
  }
}
