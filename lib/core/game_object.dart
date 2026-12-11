import 'package:htg_grahp/htg_grahp.dart';
import 'package:vector_math/vector_math_64.dart';

typedef GameObjectInitScript = void Function(GameObject object);
typedef GameObjectLoopScript =
    void Function(GameObject object, double deltaSeconds);

enum PhysicsShapeType { box, sphere, mesh }

enum PhysicsMotionType { static, kinematic, dynamic }

class PhysicsBodyOptions {
  factory PhysicsBodyOptions.cube({
    double size = 1,
    PhysicsMotionType motionType = PhysicsMotionType.dynamic,
    double friction = 0.6,
    double restitution = 0,
    double linearDamping = 0.05,
    double angularDamping = 0.2,
    double gravityFactor = 1,
    bool allowSleeping = true,
    bool continuousCollision = true,
  }) {
    if (!size.isFinite || size <= 0) {
      throw ArgumentError.value(size, 'size');
    }
    return PhysicsBodyOptions.box(
      halfExtents: Vector3.all(size / 2),
      motionType: motionType,
      friction: friction,
      restitution: restitution,
      linearDamping: linearDamping,
      angularDamping: angularDamping,
      gravityFactor: gravityFactor,
      allowSleeping: allowSleeping,
      continuousCollision: continuousCollision,
    );
  }

  factory PhysicsBodyOptions.plane({
    double width = 1,
    double depth = 1,
    double thickness = 2,
    PhysicsMotionType motionType = PhysicsMotionType.static,
    Vector3? positionOffset,
    double friction = 0.6,
    double restitution = 0,
    double linearDamping = 0.05,
    double angularDamping = 0.2,
    double gravityFactor = 1,
    bool allowSleeping = true,
    bool continuousCollision = false,
  }) {
    if (!width.isFinite || width <= 0) {
      throw ArgumentError.value(width, 'width');
    }
    if (!depth.isFinite || depth <= 0) {
      throw ArgumentError.value(depth, 'depth');
    }
    if (!thickness.isFinite || thickness <= 0) {
      throw ArgumentError.value(thickness, 'thickness');
    }
    return PhysicsBodyOptions.box(
      halfExtents: Vector3(width / 2, thickness / 2, depth / 2),
      positionOffset: positionOffset ?? Vector3(0, -thickness / 2, 0),
      motionType: motionType,
      friction: friction,
      restitution: restitution,
      linearDamping: linearDamping,
      angularDamping: angularDamping,
      gravityFactor: gravityFactor,
      allowSleeping: allowSleeping,
      continuousCollision: continuousCollision,
    );
  }

  factory PhysicsBodyOptions.pyramid({
    PhysicsMotionType motionType = PhysicsMotionType.dynamic,
    double friction = 0.6,
    double restitution = 0,
    double linearDamping = 0.05,
    double angularDamping = 0.2,
    double gravityFactor = 1,
    bool allowSleeping = true,
    bool continuousCollision = true,
  }) => PhysicsBodyOptions.mesh(
    motionType: motionType,
    friction: friction,
    restitution: restitution,
    linearDamping: linearDamping,
    angularDamping: angularDamping,
    gravityFactor: gravityFactor,
    allowSleeping: allowSleeping,
    continuousCollision: continuousCollision,
  );

  PhysicsBodyOptions.mesh({
    this.motionType = PhysicsMotionType.static,
    this.friction = 0.6,
    this.restitution = 0,
    this.linearDamping = 0.05,
    this.angularDamping = 0.2,
    this.gravityFactor = 1,
    this.allowSleeping = true,
    this.continuousCollision = true,
    Vector3? positionOffset,
  }) : shape = PhysicsShapeType.mesh,
       halfExtents = null,
       radius = 0,
       positionOffset = positionOffset == null
           ? null
           : Vector3.copy(positionOffset) {
    _validateMaterial();
  }

  PhysicsBodyOptions.box({
    required Vector3 halfExtents,
    this.motionType = PhysicsMotionType.static,
    Vector3? positionOffset,
    this.friction = 0.6,
    this.restitution = 0,
    this.linearDamping = 0.05,
    this.angularDamping = 0.2,
    this.gravityFactor = 1,
    this.allowSleeping = true,
    this.continuousCollision = true,
  }) : shape = PhysicsShapeType.box,
       halfExtents = Vector3.copy(halfExtents),
       positionOffset = positionOffset == null
           ? null
           : Vector3.copy(positionOffset),
       radius = 0 {
    if (halfExtents.x <= 0 ||
        halfExtents.y <= 0 ||
        halfExtents.z <= 0 ||
        !halfExtents.x.isFinite ||
        !halfExtents.y.isFinite ||
        !halfExtents.z.isFinite) {
      throw ArgumentError.value(halfExtents, 'halfExtents');
    }
    _validateMaterial();
  }

  PhysicsBodyOptions.sphere({
    this.radius = 0.5,
    this.motionType = PhysicsMotionType.dynamic,
    Vector3? positionOffset,
    this.friction = 0.6,
    this.restitution = 0,
    this.linearDamping = 0.05,
    this.angularDamping = 0.2,
    this.gravityFactor = 1,
    this.allowSleeping = true,
    this.continuousCollision = true,
  }) : shape = PhysicsShapeType.sphere,
       halfExtents = null,
       positionOffset = positionOffset == null
           ? null
           : Vector3.copy(positionOffset) {
    if (!radius.isFinite || radius <= 0) {
      throw ArgumentError.value(radius, 'radius');
    }
    _validateMaterial();
  }

  final PhysicsShapeType shape;
  final Vector3? halfExtents;
  final double radius;
  final PhysicsMotionType motionType;
  final Vector3? positionOffset;
  final double friction;
  final double restitution;
  final double linearDamping;
  final double angularDamping;
  final double gravityFactor;
  final bool allowSleeping;
  final bool continuousCollision;

  void _validateMaterial() {
    final offset = positionOffset;
    if (offset != null &&
        (!offset.x.isFinite || !offset.y.isFinite || !offset.z.isFinite)) {
      throw ArgumentError.value(offset, 'positionOffset');
    }
    if (!friction.isFinite || friction < 0) {
      throw ArgumentError.value(friction, 'friction');
    }
    if (!restitution.isFinite || restitution < 0) {
      throw ArgumentError.value(restitution, 'restitution');
    }
    if (!linearDamping.isFinite || linearDamping < 0) {
      throw ArgumentError.value(linearDamping, 'linearDamping');
    }
    if (!angularDamping.isFinite || angularDamping < 0) {
      throw ArgumentError.value(angularDamping, 'angularDamping');
    }
    if (!gravityFactor.isFinite) {
      throw ArgumentError.value(gravityFactor, 'gravityFactor');
    }
  }
}

class GameObject {
  factory GameObject({
    required Iterable<MeshInstance> meshes,
    String? name,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    PhysicsBodyOptions? physics,
    GameObjectInitScript? scriptOnes,
    GameObjectLoopScript? scriptLoop,
  }) {
    final meshList = List<MeshInstance>.unmodifiable(meshes);
    if (meshList.isEmpty) {
      throw ArgumentError.value(meshes, 'meshes', 'Must contain a mesh.');
    }
    final localTransforms = List<Transform3D>.unmodifiable([
      for (final mesh in meshList)
        Transform3D(
          position: Vector3.copy(mesh.transform.position),
          rotation: Quaternion.copy(mesh.transform.rotation),
          scale: Vector3.copy(mesh.transform.scale),
        ),
    ]);
    return GameObject._(
      meshes: meshList,
      localTransforms: localTransforms,
      name:
          name ??
          (meshList.first.name.isEmpty ? 'GameObject' : meshList.first.name),
      position: position,
      rotation: rotation,
      scale: scale,
      physics: physics,
      scriptOnes: scriptOnes,
      scriptLoop: scriptLoop,
    );
  }

  GameObject._({
    required this._meshes,
    required this._localTransforms,
    required this.name,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    required this.physics,
    this._scriptOnes,
    this.scriptLoop,
  }) : _position = position == null ? Vector3.zero() : Vector3.copy(position),
       _rotation = rotation == null
           ? Quaternion.identity()
           : Quaternion.copy(rotation),
       _scale = scale == null ? Vector3.all(1) : Vector3.copy(scale) {
    syncTransforms();
  }

  factory GameObject.fromMesh(
    MeshInstance mesh, {
    String? name,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    PhysicsBodyOptions? physics,
    GameObjectInitScript? scriptOnes,
    GameObjectLoopScript? scriptLoop,
  }) {
    return GameObject._(
      meshes: List<MeshInstance>.unmodifiable([mesh]),
      localTransforms: List<Transform3D>.unmodifiable([Transform3D()]),
      name: name ?? (mesh.name.isEmpty ? 'GameObject' : mesh.name),
      position: position ?? mesh.transform.position,
      rotation: rotation ?? mesh.transform.rotation,
      scale: scale ?? mesh.transform.scale,
      physics: physics,
      scriptOnes: scriptOnes,
      scriptLoop: scriptLoop,
    );
  }

  factory GameObject.cube({
    String name = 'Cube',
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    ColorRgba color = ColorRgba.white,
    Texture2D? texture,
    double roughness = 1,
    double metallic = 0,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    PhysicsBodyOptions? physics,
    GameObjectInitScript? scriptOnes,
    GameObjectLoopScript? scriptLoop,
  }) => GameObject.fromMesh(
    GraphicsObject.cube(
      color: color,
      texture: texture,
      roughness: roughness,
      metallic: metallic,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
      name: name,
    ),
    name: name,
    position: position,
    rotation: rotation,
    scale: scale,
    physics: physics,
    scriptOnes: scriptOnes,
    scriptLoop: scriptLoop,
  );

  factory GameObject.sphere({
    String name = 'Sphere',
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    int latitudeSegments = 16,
    int longitudeSegments = 24,
    ColorRgba color = ColorRgba.white,
    Texture2D? texture,
    double roughness = 1,
    double metallic = 0,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    PhysicsBodyOptions? physics,
    GameObjectInitScript? scriptOnes,
    GameObjectLoopScript? scriptLoop,
  }) => GameObject.fromMesh(
    GraphicsObject.sphere(
      latitudeSegments: latitudeSegments,
      longitudeSegments: longitudeSegments,
      color: color,
      texture: texture,
      roughness: roughness,
      metallic: metallic,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
      name: name,
    ),
    name: name,
    position: position,
    rotation: rotation,
    scale: scale,
    physics: physics,
    scriptOnes: scriptOnes,
    scriptLoop: scriptLoop,
  );

  factory GameObject.pyramid({
    String name = 'Pyramid',
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    ColorRgba color = ColorRgba.white,
    Texture2D? texture,
    double roughness = 1,
    double metallic = 0,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    PhysicsBodyOptions? physics,
    GameObjectInitScript? scriptOnes,
    GameObjectLoopScript? scriptLoop,
  }) => GameObject.fromMesh(
    GraphicsObject.pyramid(
      color: color,
      texture: texture,
      roughness: roughness,
      metallic: metallic,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
      name: name,
    ),
    name: name,
    position: position,
    rotation: rotation,
    scale: scale,
    physics: physics,
    scriptOnes: scriptOnes,
    scriptLoop: scriptLoop,
  );

  factory GameObject.plane({
    String name = 'Plane',
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    ColorRgba color = ColorRgba.white,
    Texture2D? texture,
    double roughness = 1,
    double metallic = 0,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    PhysicsBodyOptions? physics,
    GameObjectInitScript? scriptOnes,
    GameObjectLoopScript? scriptLoop,
  }) => GameObject.fromMesh(
    GraphicsObject.plane(
      color: color,
      texture: texture,
      roughness: roughness,
      metallic: metallic,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
      name: name,
    ),
    name: name,
    position: position,
    rotation: rotation,
    scale: scale,
    physics: physics,
    scriptOnes: scriptOnes,
    scriptLoop: scriptLoop,
  );

  static Future<GameObject> model(
    String path, {
    String? name,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    PhysicsBodyOptions? physics,
    GameObjectInitScript? scriptOnes,
    GameObjectLoopScript? scriptLoop,
  }) async {
    final meshes = await ModelLoader.load(
      path,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
    );
    return GameObject(
      meshes: meshes,
      name: name ?? path,
      position: position,
      rotation: rotation,
      scale: scale,
      physics: physics,
      scriptOnes: scriptOnes,
      scriptLoop: scriptLoop,
    );
  }

  String name;
  final List<MeshInstance> _meshes;
  final List<Transform3D> _localTransforms;
  final PhysicsBodyOptions? physics;
  final Vector3 _position;
  final Quaternion _rotation;
  final Vector3 _scale;
  GameObjectInitScript? _scriptOnes;
  GameObjectLoopScript? scriptLoop;
  bool _hasRunScriptOnes = false;

  List<MeshInstance> get meshes {
    syncTransforms();
    return _meshes;
  }

  Vector3 get position => _position;

  set position(Vector3 value) {
    _position.setFrom(value);
    syncTransforms();
  }

  Quaternion get rotation => _rotation;

  set rotation(Quaternion value) {
    _rotation.setFrom(value);
    syncTransforms();
  }

  Vector3 get scale => _scale;

  set scale(Vector3 value) {
    _scale.setFrom(value);
    syncTransforms();
  }

  GameObjectInitScript? get scriptOnes => _scriptOnes;

  set scriptOnes(GameObjectInitScript? value) {
    _scriptOnes = value;
    _hasRunScriptOnes = false;
  }

  bool get hasRunScriptOnes => _hasRunScriptOnes;

  void runScriptOnes() {
    final script = _scriptOnes;
    if (script == null || _hasRunScriptOnes) return;
    _hasRunScriptOnes = true;
    script(this);
    syncTransforms();
  }

  void runScriptLoop(double deltaSeconds) {
    final script = scriptLoop;
    if (script == null) return;
    script(this, deltaSeconds);
    syncTransforms();
  }

  void syncTransforms() {
    final rotationMatrix = _rotation.asRotationMatrix();
    for (var i = 0; i < _meshes.length; i++) {
      final mesh = _meshes[i];
      final local = _localTransforms[i];
      final scaledLocalPosition = Vector3(
        local.position.x * _scale.x,
        local.position.y * _scale.y,
        local.position.z * _scale.z,
      );
      mesh.transform.position
        ..setFrom(_position)
        ..add(rotationMatrix.transform(scaledLocalPosition));
      mesh.transform.rotation.setFrom(_rotation * local.rotation);
      mesh.transform.scale.setValues(
        local.scale.x * _scale.x,
        local.scale.y * _scale.y,
        local.scale.z * _scale.z,
      );
    }
  }

  void syncPhysicsPose(Vector3 rootPosition, Quaternion rootRotation) {
    _position.setFrom(rootPosition);
    _rotation.setFrom(rootRotation);
    syncTransforms();
  }

  /// Creates a new [GameObject] reusing this object's geometries and materials
  /// with independent transforms and optional overrides.
  GameObject clone({
    String? name,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    PhysicsBodyOptions? physics,
    GameObjectInitScript? scriptOnes,
    GameObjectLoopScript? scriptLoop,
  }) {
    final clonedMeshes = List<MeshInstance>.unmodifiable([
      for (var i = 0; i < _meshes.length; i++)
        MeshInstance(
          geometry: _meshes[i].geometry,
          material: _meshes[i].material,
          transform: Transform3D(
            position: Vector3.copy(_localTransforms[i].position),
            rotation: Quaternion.copy(_localTransforms[i].rotation),
            scale: Vector3.copy(_localTransforms[i].scale),
          ),
          visible: _meshes[i].visible,
          castsShadow: _meshes[i].castsShadow,
          receivesShadow: _meshes[i].receivesShadow,
          shaderPreset: _meshes[i].shaderPreset,
          shaderParameters: _meshes[i].shaderParameters,
          name: _meshes[i].name,
        ),
    ]);
    return GameObject._(
      meshes: clonedMeshes,
      localTransforms: List<Transform3D>.unmodifiable([
        for (final local in _localTransforms)
          Transform3D(
            position: Vector3.copy(local.position),
            rotation: Quaternion.copy(local.rotation),
            scale: Vector3.copy(local.scale),
          ),
      ]),
      name: name ?? this.name,
      position: position ?? _position,
      rotation: rotation ?? _rotation,
      scale: scale ?? _scale,
      physics: physics ?? this.physics,
      scriptOnes: scriptOnes ?? _scriptOnes,
      scriptLoop: scriptLoop ?? this.scriptLoop,
    );
  }
}
