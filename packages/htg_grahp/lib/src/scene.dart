import 'package:vector_math/vector_math_64.dart';

import 'geometry.dart';
import 'texture.dart';

class ColorRgba {
  const ColorRgba(this.red, this.green, this.blue, [this.alpha = 1]);

  final double red;
  final double green;
  final double blue;
  final double alpha;

  static const black = ColorRgba(0, 0, 0);
  static const white = ColorRgba(1, 1, 1);
}

class GraphicsMaterial {
  const GraphicsMaterial({
    this.color = ColorRgba.white,
    this.baseColorTexture,
    this.roughness = 1,
    this.metallic = 0,
    this.alphaMode = MaterialAlphaMode.opaque,
    this.alphaCutoff = 0.5,
    this.doubleSided = false,
  });

  final ColorRgba color;
  final Texture2D? baseColorTexture;
  final double roughness;
  final double metallic;
  final MaterialAlphaMode alphaMode;
  final double alphaCutoff;
  final bool doubleSided;
}

enum MaterialAlphaMode { opaque, mask, blend }

enum ShaderPreset { standard, water }

class ShaderParameters {
  const ShaderParameters({
    this.waterOpacity = 0.5,
    this.refractionStrength = 12,
    this.waveScale = 0.8,
    this.waveSpeed = 1,
    this.waveHeight = 1.5,
  });

  final double waterOpacity;
  final double refractionStrength;
  final double waveScale;
  final double waveSpeed;
  final double waveHeight;

  void validate() {
    if (!waterOpacity.isFinite || waterOpacity < 0 || waterOpacity > 1) {
      throw ArgumentError.value(waterOpacity, 'waterOpacity', 'Use 0 to 1.');
    }
    if (!refractionStrength.isFinite || refractionStrength < 0) {
      throw ArgumentError.value(
        refractionStrength,
        'refractionStrength',
        'Must be finite and non-negative.',
      );
    }
    if (!waveScale.isFinite || waveScale <= 0) {
      throw ArgumentError.value(
        waveScale,
        'waveScale',
        'Must be finite and positive.',
      );
    }
    if (!waveSpeed.isFinite || waveSpeed < 0) {
      throw ArgumentError.value(
        waveSpeed,
        'waveSpeed',
        'Must be finite and non-negative.',
      );
    }
    if (!waveHeight.isFinite || waveHeight < 0) {
      throw ArgumentError.value(
        waveHeight,
        'waveHeight',
        'Must be finite and non-negative.',
      );
    }
  }
}

class Transform3D {
  Transform3D({Vector3? position, Quaternion? rotation, Vector3? scale})
    : position = position ?? Vector3.zero(),
      rotation = rotation ?? Quaternion.identity(),
      scale = scale ?? Vector3.all(1);

  final Vector3 position;
  final Quaternion rotation;
  final Vector3 scale;

  Matrix4 get matrix => Matrix4.compose(position, rotation, scale);
}

class MeshInstance {
  MeshInstance({
    required this.geometry,
    this.material = const GraphicsMaterial(),
    Transform3D? transform,
    this.visible = true,
    this.castsShadow = true,
    this.receivesShadow = true,
    this.shaderPreset = ShaderPreset.standard,
    this.shaderParameters = const ShaderParameters(),
    this.name = '',
  }) : transform = transform ?? Transform3D() {
    shaderParameters.validate();
  }

  final MeshGeometry geometry;
  final GraphicsMaterial material;
  final Transform3D transform;
  final bool visible;
  final bool castsShadow;
  final bool receivesShadow;
  final ShaderPreset shaderPreset;
  final ShaderParameters shaderParameters;
  final String name;
}

class GraphicsObject extends MeshInstance {
  GraphicsObject._({
    required super.geometry,
    required super.name,
    ColorRgba color = ColorRgba.white,
    Texture2D? texture,
    double roughness = 1,
    double metallic = 0,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    super.visible = true,
    super.castsShadow = true,
    super.receivesShadow = true,
    super.shaderPreset = ShaderPreset.standard,
    super.shaderParameters = const ShaderParameters(),
  }) : super(
         material: GraphicsMaterial(
           color: color,
           baseColorTexture: texture,
           roughness: roughness,
           metallic: metallic,
         ),
         transform: Transform3D(
           position: position,
           rotation: rotation,
           scale: scale,
         ),
       );

  factory GraphicsObject.cube({
    double size = 1,
    ColorRgba color = ColorRgba.white,
    Texture2D? texture,
    double roughness = 1,
    double metallic = 0,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    bool visible = true,
    bool castsShadow = true,
    bool receivesShadow = true,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    String name = 'Cube',
  }) {
    return GraphicsObject._(
      geometry: MeshGeometry.cube(size: size),
      name: name,
      color: color,
      texture: texture,
      roughness: roughness,
      metallic: metallic,
      position: position,
      rotation: rotation,
      scale: scale,
      visible: visible,
      castsShadow: castsShadow,
      receivesShadow: receivesShadow,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
    );
  }

  factory GraphicsObject.sphere({
    double radius = 0.5,
    int latitudeSegments = 16,
    int longitudeSegments = 24,
    ColorRgba color = ColorRgba.white,
    Texture2D? texture,
    double roughness = 1,
    double metallic = 0,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    bool visible = true,
    bool castsShadow = true,
    bool receivesShadow = true,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    String name = 'Sphere',
  }) {
    return GraphicsObject._(
      geometry: MeshGeometry.sphere(
        radius: radius,
        latitudeSegments: latitudeSegments,
        longitudeSegments: longitudeSegments,
      ),
      name: name,
      color: color,
      texture: texture,
      roughness: roughness,
      metallic: metallic,
      position: position,
      rotation: rotation,
      scale: scale,
      visible: visible,
      castsShadow: castsShadow,
      receivesShadow: receivesShadow,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
    );
  }

  factory GraphicsObject.pyramid({
    double size = 1,
    double height = 1,
    ColorRgba color = ColorRgba.white,
    Texture2D? texture,
    double roughness = 1,
    double metallic = 0,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    bool visible = true,
    bool castsShadow = true,
    bool receivesShadow = true,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    String name = 'Pyramid',
  }) {
    return GraphicsObject._(
      geometry: MeshGeometry.pyramid(size: size, height: height),
      name: name,
      color: color,
      texture: texture,
      roughness: roughness,
      metallic: metallic,
      position: position,
      rotation: rotation,
      scale: scale,
      visible: visible,
      castsShadow: castsShadow,
      receivesShadow: receivesShadow,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
    );
  }

  factory GraphicsObject.plane({
    double width = 1,
    double depth = 1,
    ColorRgba color = ColorRgba.white,
    Texture2D? texture,
    double roughness = 1,
    double metallic = 0,
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    bool visible = true,
    bool castsShadow = true,
    bool receivesShadow = true,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    String name = 'Plane',
  }) {
    return GraphicsObject._(
      geometry: MeshGeometry.plane(width: width, depth: depth),
      name: name,
      color: color,
      texture: texture,
      roughness: roughness,
      metallic: metallic,
      position: position,
      rotation: rotation,
      scale: scale,
      visible: visible,
      castsShadow: castsShadow,
      receivesShadow: receivesShadow,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
    );
  }

  factory GraphicsObject.grid({
    double width = 10,
    double depth = 10,
    int divisions = 10,
    double lineWidth = 0.02,
    ColorRgba color = const ColorRgba(0.3, 0.3, 0.3),
    Vector3? position,
    Quaternion? rotation,
    Vector3? scale,
    bool visible = true,
    bool castsShadow = false,
    bool receivesShadow = true,
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
    String name = 'Grid',
  }) {
    return GraphicsObject._(
      geometry: MeshGeometry.grid(
        width: width,
        depth: depth,
        divisions: divisions,
        lineWidth: lineWidth,
      ),
      name: name,
      color: color,
      position: position,
      rotation: rotation,
      scale: scale,
      visible: visible,
      castsShadow: castsShadow,
      receivesShadow: receivesShadow,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
    );
  }
}

class AmbientLight {
  const AmbientLight({this.color = ColorRgba.white, this.intensity = 0.2});

  final ColorRgba color;
  final double intensity;
}

class DirectionalLight {
  DirectionalLight({
    Vector3? direction,
    this.color = ColorRgba.white,
    this.intensity = 1,
  }) : direction = Vector3.copy(direction ?? Vector3(-1, -1, -1)) {
    if (this.direction.length2 == 0) {
      throw ArgumentError.value(direction, 'direction', 'Must not be zero.');
    }
    this.direction.normalize();
  }

  final Vector3 direction;
  final ColorRgba color;
  final double intensity;
}

class IrradianceEnvironment {
  IrradianceEnvironment(List<ColorRgba> sphericalHarmonics)
    : sphericalHarmonics = List.unmodifiable(sphericalHarmonics) {
    if (sphericalHarmonics.length != 9) {
      throw ArgumentError.value(
        sphericalHarmonics.length,
        'sphericalHarmonics.length',
        'Expected 9 RGB spherical-harmonic coefficients.',
      );
    }
  }

  final List<ColorRgba> sphericalHarmonics;
}

class RenderScene {
  RenderScene({
    List<MeshInstance> meshes = const [],
    this.ambientLight = const AmbientLight(),
    DirectionalLight? directionalLight,
    this.environment,
    this.background = ColorRgba.black,
    this.time = 0,
    this.shadowDistance = 100,
  }) : meshes = List.unmodifiable(meshes),
       directionalLight = directionalLight ?? DirectionalLight() {
    if (!shadowDistance.isFinite || shadowDistance <= 0) {
      throw ArgumentError.value(shadowDistance, 'shadowDistance');
    }
  }

  final List<MeshInstance> meshes;
  final AmbientLight ambientLight;
  final DirectionalLight directionalLight;
  final IrradianceEnvironment? environment;
  final ColorRgba background;
  final double time;
  final double shadowDistance;
}
