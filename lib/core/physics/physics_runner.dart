import 'dart:ffi';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:htg/core/game_object.dart';
import 'package:htg/core/physics/jolt_physics_binding.dart';
import 'package:just_jolt/ffi.dart';
import 'package:vector_math/vector_math_64.dart';

class PhysicsRunner {
  PhysicsRunner({
    Vector3? gravity,
    this.fixedTimeStep = 1 / 60,
    this.maxSubSteps = 5,
  }) : gravity = Vector3.copy(gravity ?? Vector3(0, -9.81, 0)) {
    if (!fixedTimeStep.isFinite || fixedTimeStep <= 0) {
      throw ArgumentError.value(fixedTimeStep, 'fixedTimeStep');
    }
    if (maxSubSteps <= 0) throw ArgumentError.value(maxSubSteps, 'maxSubSteps');
  }

  final Vector3 gravity;
  final double fixedTimeStep;
  final int maxSubSteps;
  final List<_PhysicsBodyBinding> _bodies = [];
  int _world = 0;
  double _accumulator = 0;
  bool _broadPhaseDirty = false;
  bool _disposed = false;

  void addAll(Iterable<GameObject> objects) {
    for (final object in objects) {
      add(object);
    }
  }

  bool remove(GameObject object) {
    _ensureUsable();
    final index = _bodies.indexWhere(
      (binding) => identical(binding.object, object),
    );
    if (index < 0) return false;
    final binding = _bodies.removeAt(index);
    if (_world != 0) {
      jj_body_destroy(binding.bodyId);
      _broadPhaseDirty = true;
    }
    return true;
  }

  void add(GameObject object) {
    _ensureUsable();
    final options = object.physics;
    if (options == null) {
      throw ArgumentError.value(
        object,
        'object',
        'GameObject must have PhysicsBodyOptions to join PhysicsRunner.',
      );
    }
    if (_bodies.any((binding) => identical(binding.object, object))) {
      throw StateError('GameObject "${object.name}" is already in this world.');
    }
    final scale = object.scale;
    if (!scale.x.isFinite ||
        !scale.y.isFinite ||
        !scale.z.isFinite ||
        scale.x <= 0 ||
        scale.y <= 0 ||
        scale.z <= 0) {
      throw ArgumentError.value(
        scale,
        'object.scale',
        'Scale must have finite positive components for physics.',
      );
    }
    object.syncTransforms();
    _ensureWorld();
    final shape = _createShape(options, object);
    try {
      final settings = calloc<JJ_BodySettings>();
      try {
        final rotation = object.rotation;
        final positionOffset = _scaledOffset(options.positionOffset, scale);
        final bodyPosition =
            object.position +
            rotation.asRotationMatrix().transformed(positionOffset);
        settings.ref
          ..position[0] = bodyPosition.x
          ..position[1] = bodyPosition.y
          ..position[2] = bodyPosition.z
          ..rotation[0] = rotation.x
          ..rotation[1] = rotation.y
          ..rotation[2] = rotation.z
          ..rotation[3] = rotation.w
          ..motionType = switch (options.motionType) {
            PhysicsMotionType.static => JJ_MOTION_STATIC,
            PhysicsMotionType.kinematic => JJ_MOTION_KINEMATIC,
            PhysicsMotionType.dynamic => JJ_MOTION_DYNAMIC,
          }
          ..motionQuality =
              (options.motionType == PhysicsMotionType.dynamic &&
                  options.continuousCollision)
              ? 1
              : 0
          ..friction = options.friction
          ..restitution = options.restitution
          ..linearDamping = options.linearDamping
          ..angularDamping = options.angularDamping
          ..gravityFactor = options.gravityFactor
          ..allowSleeping = options.allowSleeping
          ..enhancedInternalEdgeRemoval = true;
        final body = jj_body_create(_world, shape, settings);
        if (body == 0) {
          throw StateError(
            'Jolt body for "${object.name}" could not be created.',
          );
        }
        _bodies.add(_PhysicsBodyBinding(object, body));
        _broadPhaseDirty = true;
      } finally {
        calloc.free(settings);
      }
    } finally {
      jj_shape_release(shape.cast());
    }
  }

  void step(double deltaSeconds) {
    _ensureUsable();
    if (!deltaSeconds.isFinite || deltaSeconds < 0) {
      throw ArgumentError.value(deltaSeconds, 'deltaSeconds');
    }
    if (_world == 0 || _bodies.isEmpty) return;

    if (_broadPhaseDirty) {
      jj_world_optimize(_world);
      _broadPhaseDirty = false;
    }

    _accumulator += deltaSeconds.clamp(0, fixedTimeStep * maxSubSteps);
    while (_accumulator >= fixedTimeStep) {
      final errors = jj_world_step(_world, fixedTimeStep, 2);
      if (errors != 0) {
        throw StateError('Jolt world step failed with error bits $errors.');
      }
      _accumulator -= fixedTimeStep;
    }
    _syncTransforms();
  }

  void _syncTransforms() {
    final bodyIds = calloc<Int64>(_bodies.length);
    final transforms = calloc<Float>(_bodies.length * JJ_TRANSFORM_FLOATS);
    try {
      for (var i = 0; i < _bodies.length; i++) {
        bodyIds[i] = _bodies[i].bodyId;
      }
      final count = jj_get_transforms(
        _world,
        bodyIds,
        _bodies.length,
        transforms,
      );
      if (count != _bodies.length) {
        throw StateError(
          'Jolt returned $count transforms for ${_bodies.length} bodies.',
        );
      }
      for (var i = 0; i < _bodies.length; i++) {
        final base = i * JJ_TRANSFORM_FLOATS;
        final rotation = Quaternion(
          transforms[base + 3],
          transforms[base + 4],
          transforms[base + 5],
          transforms[base + 6],
        );
        final binding = _bodies[i];
        final options = binding.object.physics!;
        final positionOffset = _scaledOffset(
          options.positionOffset,
          binding.object.scale,
        );
        final objectPosition = Vector3(
          transforms[base],
          transforms[base + 1],
          transforms[base + 2],
        )..sub(rotation.asRotationMatrix().transformed(positionOffset));
        binding.object.syncPhysicsPose(objectPosition, rotation);
      }
    } finally {
      calloc.free(transforms);
      calloc.free(bodyIds);
    }
  }

  Pointer<JPH_Shape> _createShape(
    PhysicsBodyOptions options,
    GameObject object,
  ) {
    switch (options.shape) {
      case PhysicsShapeType.sphere:
        final scale = object.scale;
        final radiusScale = math.max(scale.x, math.max(scale.y, scale.z));
        final shape = JPH_SphereShape_Create(
          options.radius * radiusScale,
        ).cast<JPH_Shape>();
        if (shape.address == 0) {
          throw StateError('Jolt sphere shape could not be created.');
        }
        return shape;
      case PhysicsShapeType.box:
        final halfExtents = calloc<JPH_Vec3>();
        try {
          final extents = options.halfExtents!;
          final scale = object.scale;
          halfExtents.ref
            ..x = extents.x * scale.x
            ..y = extents.y * scale.y
            ..z = extents.z * scale.z;
          final shapeSettings = JPH_BoxShapeSettings_Create(halfExtents, 0.05);
          if (shapeSettings.address == 0) {
            throw StateError('Jolt box shape settings could not be created.');
          }
          try {
            final shape = JPH_BoxShapeSettings_CreateShape(shapeSettings);
            if (shape.address == 0) {
              throw StateError('Jolt box shape could not be created.');
            }
            return shape.cast<JPH_Shape>();
          } finally {
            JPH_ShapeSettings_Destroy(shapeSettings.cast());
          }
        } finally {
          calloc.free(halfExtents);
        }
      case PhysicsShapeType.mesh:
        return _createMeshShape(object, options);
    }
  }

  Pointer<JPH_Shape> _createMeshShape(
    GameObject object,
    PhysicsBodyOptions options,
  ) {
    final rootPosition = object.position;
    final inverseRotationMatrix = Quaternion.copy(
      object.rotation,
    ).inverted().asRotationMatrix();
    final localOffset = _scaledOffset(options.positionOffset, object.scale);
    final points = <Vector3>[];
    final triangleIndices = <(int, int, int)>[];

    for (final mesh in object.meshes) {
      final vertexOffset = points.length;
      final transform = mesh.transform.matrix;
      for (final vertex in mesh.geometry.vertices) {
        final worldPosition = transform.transform3(
          Vector3.copy(vertex.position),
        );
        final localPoint = inverseRotationMatrix.transform(
          worldPosition - rootPosition,
        )..sub(localOffset);
        points.add(localPoint);
      }
      final indices = mesh.geometry.indices;
      for (var index = 0; index < indices.length; index += 3) {
        triangleIndices.add((
          vertexOffset + indices[index],
          vertexOffset + indices[index + 1],
          vertexOffset + indices[index + 2],
        ));
      }
    }

    if (options.motionType == PhysicsMotionType.static) {
      return _createStaticMeshShape(points, triangleIndices);
    }
    return _createConvexMeshShape(points);
  }

  Pointer<JPH_Shape> _createStaticMeshShape(
    List<Vector3> points,
    List<(int, int, int)> triangles,
  ) {
    final vertices = calloc<JPH_Vec3>(points.length);
    final indices = calloc<JPH_IndexedTriangle>(triangles.length);
    try {
      for (var i = 0; i < points.length; i++) {
        vertices[i]
          ..x = points[i].x
          ..y = points[i].y
          ..z = points[i].z;
      }
      for (var i = 0; i < triangles.length; i++) {
        final triangle = triangles[i];
        indices[i]
          ..i1 = triangle.$1
          ..i2 = triangle.$2
          ..i3 = triangle.$3;
      }
      final settings = JPH_MeshShapeSettings_Create2(
        vertices,
        points.length,
        indices,
        triangles.length,
      );
      if (settings.address == 0) {
        throw StateError('Jolt mesh collider settings could not be created.');
      }
      try {
        final shape = JPH_MeshShapeSettings_CreateShape(settings);
        if (shape.address == 0) {
          throw StateError('Jolt mesh collider could not be created.');
        }
        return shape.cast<JPH_Shape>();
      } finally {
        JPH_ShapeSettings_Destroy(settings.cast());
      }
    } finally {
      calloc.free(indices);
      calloc.free(vertices);
    }
  }

  Pointer<JPH_Shape> _createConvexMeshShape(List<Vector3> vertices) {
    final uniquePoints = <(int, int, int), Vector3>{};
    for (final point in vertices) {
      final key = (
        (point.x * 100000).round(),
        (point.y * 100000).round(),
        (point.z * 100000).round(),
      );
      uniquePoints.putIfAbsent(key, () => point);
    }
    var points = uniquePoints.values.toList(growable: false);
    if (points.length > 65535) {
      // Sample evenly when high-poly models exceed Jolt's convex hull input limit.
      final stride = (points.length / 65535).ceil();
      points = [
        for (var i = 0; i < points.length; i += stride) points[i],
      ];
    }
    if (points.length < 4) {
      throw ArgumentError('A dynamic mesh collider needs at least 4 vertices.');
    }
    final nativePoints = calloc<JPH_Vec3>(points.length);
    try {
      for (var i = 0; i < points.length; i++) {
        nativePoints[i]
          ..x = points[i].x
          ..y = points[i].y
          ..z = points[i].z;
      }
      final settings = JPH_ConvexHullShapeSettings_Create(
        nativePoints,
        points.length,
        0.05,
      );
      if (settings.address == 0) {
        throw StateError(
          'Jolt convex mesh collider settings could not be created.',
        );
      }
      try {
        final shape = JPH_ConvexHullShapeSettings_CreateShape(settings);
        if (shape.address == 0) {
          throw StateError('Jolt convex mesh collider could not be created.');
        }
        return shape.cast<JPH_Shape>();
      } finally {
        JPH_ShapeSettings_Destroy(settings.cast());
      }
    } finally {
      calloc.free(nativePoints);
    }
  }

  void _ensureWorld() {
    if (_world != 0) return;
    JoltPhysicsBinding.initialize();
    final settings = calloc<JJ_WorldSettings>();
    try {
      settings.ref.gravity
        ..[0] = gravity.x
        ..[1] = gravity.y
        ..[2] = gravity.z;
      for (var layer = 0; layer < JJ_LAYER_COUNT; layer++) {
        settings.ref.collides[layer] = 0xFFFF;
      }
      _world = jj_world_create(settings);
      if (_world == 0) throw StateError('Jolt world could not be created.');
    } finally {
      calloc.free(settings);
    }
  }

  void _ensureUsable() {
    if (_disposed) throw StateError('PhysicsRunner has been disposed.');
  }

  Vector3 _scaledOffset(Vector3? offset, Vector3 scale) {
    if (offset == null) return Vector3.zero();
    return Vector3(
      offset.x * scale.x,
      offset.y * scale.y,
      offset.z * scale.z,
    );
  }

  void dispose() {
    if (_disposed) return;
    if (_world != 0) jj_world_destroy(_world);
    _world = 0;
    _bodies.clear();
    _disposed = true;
  }
}

class _PhysicsBodyBinding {
  const _PhysicsBodyBinding(this.object, this.bodyId);

  final GameObject object;
  final int bodyId;
}
