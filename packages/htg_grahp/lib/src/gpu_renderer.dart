import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:gpux/gpux.dart';
import 'package:vector_math/vector_math_64.dart';

import 'camera.dart';
import 'geometry.dart';
import 'scene.dart';
import 'texture.dart';

class GpuRenderer {
  GpuRenderer._(this.device, {required this.sampleCount}) {
    if (sampleCount != 1 && sampleCount != 4) {
      throw ArgumentError.value(sampleCount, 'sampleCount', 'Use 1 or 4.');
    }
    _uniformLayout = device.createBindGroupLayout([
      GpuBindGroupLayoutEntry.buffer(
        binding: 0,
        visibility: GpuShaderStage.vertex | GpuShaderStage.fragment,
        minBindingSize: _uniformBytes,
      ),
      const GpuBindGroupLayoutEntry.sampler(
        binding: 1,
        visibility: GpuShaderStage.fragment,
      ),
      const GpuBindGroupLayoutEntry.texture(
        binding: 2,
        visibility: GpuShaderStage.fragment,
        viewDimension: GpuTextureViewDimension.d2,
      ),
      const GpuBindGroupLayoutEntry.texture(
        binding: 3,
        visibility: GpuShaderStage.fragment,
        sampleType: GpuTextureSampleType.depth,
        viewDimension: GpuTextureViewDimension.d2Array,
      ),
      const GpuBindGroupLayoutEntry.sampler(
        binding: 4,
        visibility: GpuShaderStage.fragment,
        type: GpuSamplerBindingType.comparison,
      ),
    ], label: 'scene resources');
    _refractionLayout = device.createBindGroupLayout([
      const GpuBindGroupLayoutEntry.sampler(
        binding: 0,
        visibility: GpuShaderStage.fragment,
      ),
      const GpuBindGroupLayoutEntry.texture(
        binding: 1,
        visibility: GpuShaderStage.fragment,
        viewDimension: GpuTextureViewDimension.d2,
      ),
    ], label: 'refraction scene color');
    _sampler = device.createSampler(
      magFilter: GpuFilterMode.linear,
      minFilter: GpuFilterMode.linear,
      mipmapFilter: GpuMipmapFilterMode.linear,
      addressModeU: GpuAddressMode.repeat,
      addressModeV: GpuAddressMode.repeat,
      label: 'material sampler',
    );
    _shadowSampler = device.createSampler(
      compare: GpuCompareFunction.less,
      magFilter: GpuFilterMode.linear,
      minFilter: GpuFilterMode.linear,
      mipmapFilter: GpuMipmapFilterMode.nearest,
      label: 'shadow comparison sampler',
    );
    _refractionSampler = device.createSampler(
      magFilter: GpuFilterMode.linear,
      minFilter: GpuFilterMode.linear,
      addressModeU: GpuAddressMode.clampToEdge,
      addressModeV: GpuAddressMode.clampToEdge,
      label: 'water refraction sampler',
    );
    _shadowMap = device.createTexture(
      width: _shadowMapSize,
      height: _shadowMapSize,
      depthOrArrayLayers: _shadowCascadeCount,
      format: GpuTextureFormat.depth32Float,
      usage: GpuTextureUsage.renderAttachment | GpuTextureUsage.textureBinding,
      label: 'directional shadow map',
    );
    _shadowMapView = _shadowMap.createView(
      dimension: GpuTextureViewDimension.d2Array,
      baseArrayLayer: 0,
      arrayLayerCount: _shadowCascadeCount,
      label: 'directional shadow map array view',
    );
    _shadowCascadeViews = List.generate(
      _shadowCascadeCount,
      (index) => _shadowMap.createView(
        dimension: GpuTextureViewDimension.d2,
        baseArrayLayer: index,
        arrayLayerCount: 1,
        label: 'directional shadow cascade $index',
      ),
      growable: false,
    );
    _shadowUniformLayout = device.createBindGroupLayout([
      const GpuBindGroupLayoutEntry.buffer(
        binding: 0,
        visibility: GpuShaderStage.vertex,
        minBindingSize: 64,
      ),
    ], label: 'shadow pass uniforms');
    _shadowModelLayout = device.createBindGroupLayout([
      const GpuBindGroupLayoutEntry.buffer(
        binding: 0,
        visibility: GpuShaderStage.vertex,
        minBindingSize: 64,
      ),
    ], label: 'shadow model uniforms');
    _shadowPassBuffers = List.generate(
      _shadowCascadeCount,
      (index) => device.createBuffer(
        size: 64,
        usage: GpuBufferUsage.uniform | GpuBufferUsage.copyDst,
        label: 'shadow pass $index uniforms',
      ),
      growable: false,
    );
    _shadowPassBindGroups = List.generate(
      _shadowCascadeCount,
      (index) => device.createBindGroup(
        layout: _shadowUniformLayout,
        entries: [
          GpuBindGroupEntry.buffer(
            binding: 0,
            buffer: _shadowPassBuffers[index],
          ),
        ],
        label: 'shadow pass $index bind group',
      ),
      growable: false,
    );
    final shadowLayout = device.createPipelineLayout([
      _shadowUniformLayout,
      _shadowModelLayout,
    ], label: 'shadow pipeline layout');
    final shadowShader = device.createShaderModule(
      _shadowShader,
      label: 'shadow shader',
    );
    _shadowPipeline = device.createRenderPipeline(
      GpuRenderPipelineDescriptor(
        label: 'htg_grahp shadow pipeline',
        layout: shadowLayout,
        vertexModule: shadowShader,
        vertexEntryPoint: 'shadowVertexMain',
        vertexBuffers: const [
          GpuVertexBufferLayout(
            arrayStride: 32,
            attributes: [
              GpuVertexAttribute(
                format: GpuVertexFormat.float32x3,
                offset: 0,
                shaderLocation: 0,
              ),
            ],
          ),
        ],
        cullMode: GpuCullMode.back,
        depthStencil: const GpuDepthStencilState(
          format: GpuTextureFormat.depth32Float,
          depthWriteEnabled: true,
          depthCompare: GpuCompareFunction.less,
          depthBias: 1,
          depthBiasSlopeScale: 1,
        ),
      ),
    );
    _whiteTexture = _uploadTexture(
      Texture2D.rgba8(
        width: 1,
        height: 1,
        pixels: Uint8List.fromList([255, 255, 255, 255]),
        name: 'default white',
      ),
    );
    _fallbackRefractionBindGroup = _createRefractionBindGroup(
      _whiteTexture.view,
      label: 'fallback refraction scene',
    );
  }

  static const _shadowMapSize = 2048;
  static const _shadowCascadeCount = 2;
  static const _uniformBytes = 544;
  static const _shadowShader = '''
struct ShadowPassUniforms {
  lightViewProjection: mat4x4<f32>,
}

struct ShadowModelUniforms {
  model: mat4x4<f32>,
}

@group(0) @binding(0) var<uniform> passUniforms: ShadowPassUniforms;
@group(1) @binding(0) var<uniform> modelUniforms: ShadowModelUniforms;

struct VertexInput {
  @location(0) position: vec3<f32>,
}

@vertex
fn shadowVertexMain(input: VertexInput) -> @builtin(position) vec4<f32> {
  return passUniforms.lightViewProjection * modelUniforms.model
    * vec4<f32>(input.position, 1.0);
}
''';
  static const _shader = '''
struct SceneUniforms {
  model: mat4x4<f32>,
  viewProjection: mat4x4<f32>,
  lightViewProjectionNear: mat4x4<f32>,
  lightViewProjectionFar: mat4x4<f32>,
  baseColor: vec4<f32>,
  ambientColor: vec4<f32>,
  lightDirection: vec4<f32>,
  lightColor: vec4<f32>,
  materialParams: vec4<f32>,
  waterParams: vec4<f32>,
  waterDetail: vec4<f32>,
  shadowParams: vec4<f32>,
  shadowDepthRanges: vec4<f32>,
  irradiance: array<vec4<f32>, 9>,
}

@group(0) @binding(0) var<uniform> uniforms: SceneUniforms;
@group(0) @binding(1) var materialSampler: sampler;
@group(0) @binding(2) var baseColorTexture: texture_2d<f32>;
@group(0) @binding(3) var shadowMap: texture_depth_2d_array;
@group(0) @binding(4) var shadowSampler: sampler_comparison;
@group(1) @binding(0) var refractionSampler: sampler;
@group(1) @binding(1) var refractionScene: texture_2d<f32>;

struct VertexInput {
  @location(0) position: vec3<f32>,
  @location(1) normal: vec3<f32>,
  @location(2) uv: vec2<f32>,
}

struct VertexOutput {
  @builtin(position) clipPosition: vec4<f32>,
  @location(0) normal: vec3<f32>,
  @location(1) uv: vec2<f32>,
  @location(2) viewDepth: f32,
  @location(3) worldPosition: vec3<f32>,
}

@vertex
fn vertexMain(input: VertexInput) -> VertexOutput {
  var output: VertexOutput;
  let worldPosition = uniforms.model * vec4<f32>(input.position, 1.0);
  output.clipPosition = uniforms.viewProjection * worldPosition;
  output.normal = normalize((uniforms.model * vec4<f32>(input.normal, 0.0)).xyz);
  output.uv = input.uv;
  output.viewDepth = output.clipPosition.w;
  output.worldPosition = worldPosition.xyz;
  return output;
}

fn irradiance(normal: vec3<f32>) -> vec3<f32> {
  let x = normal.x;
  let y = normal.y;
  let z = normal.z;
  return uniforms.irradiance[0].rgb * 0.282095
    + uniforms.irradiance[1].rgb * (0.488603 * y)
    + uniforms.irradiance[2].rgb * (0.488603 * z)
    + uniforms.irradiance[3].rgb * (0.488603 * x)
    + uniforms.irradiance[4].rgb * (1.092548 * x * y)
    + uniforms.irradiance[5].rgb * (1.092548 * y * z)
    + uniforms.irradiance[6].rgb * (0.315392 * (3.0 * z * z - 1.0))
    + uniforms.irradiance[7].rgb * (1.092548 * x * z)
    + uniforms.irradiance[8].rgb * (0.546274 * (x * x - y * y));
}

fn sampleShadowCascade(
  worldPosition: vec3<f32>,
  normal: vec3<f32>,
  diffuse: f32,
  lightViewProj: mat4x4<f32>,
  cascadeIndex: i32,
  texelWorldSize: f32,
  depthRange: f32,
) -> vec2<f32> {
  let normalOffset = texelWorldSize * (1.25 - 0.9 * diffuse);
  let biasedWorld = worldPosition + normal * normalOffset;
  let shadowPos = lightViewProj * vec4<f32>(biasedWorld, 1.0);
  if (shadowPos.w <= 0.0) {
    return vec2<f32>(1.0, 0.0);
  }
  let projected = shadowPos.xyz / shadowPos.w;
  let uv = vec2<f32>(projected.x * 0.5 + 0.5, 0.5 - projected.y * 0.5);
  if (
    projected.z <= 0.0
    || projected.z >= 1.0
    || uv.x <= 0.0
    || uv.x >= 1.0
    || uv.y <= 0.0
    || uv.y >= 1.0
  ) {
    return vec2<f32>(1.0, 0.0);
  }

  let texel = 1.0 / vec2<f32>(textureDimensions(shadowMap));
  let bias = min(0.0004, texelWorldSize * 0.25 / max(depthRange, 0.1));
  let compareDepth = projected.z - bias;
  var visibility = 0.0;
  for (var y = -1; y <= 1; y += 1) {
    for (var x = -1; x <= 1; x += 1) {
      let offset = vec2<f32>(f32(x), f32(y)) * texel;
      visibility += textureSampleCompareLevel(
        shadowMap,
        shadowSampler,
        uv + offset,
        cascadeIndex,
        compareDepth,
      );
    }
  }
  return vec2<f32>(visibility / 9.0, 1.0);
}

fn shadowVisibility(
  worldPosition: vec3<f32>,
  normal: vec3<f32>,
  diffuse: f32,
  viewDepth: f32,
) -> f32 {
  let nearEnd = uniforms.shadowParams.x;
  let farEnd = uniforms.shadowParams.y;
  if (diffuse <= 0.0 || viewDepth > farEnd) {
    return 1.0;
  }
  let blendStart = nearEnd * 0.85;
  var vis = 1.0;
  if (viewDepth <= blendStart) {
    let nearSample = sampleShadowCascade(
      worldPosition,
      normal,
      diffuse,
      uniforms.lightViewProjectionNear,
      0,
      uniforms.shadowParams.z,
      uniforms.shadowDepthRanges.x,
    );
    if (nearSample.y > 0.5) {
      vis = nearSample.x;
    } else {
      let farSample = sampleShadowCascade(
        worldPosition,
        normal,
        diffuse,
        uniforms.lightViewProjectionFar,
        1,
        uniforms.shadowParams.w,
        uniforms.shadowDepthRanges.y,
      );
      vis = farSample.x;
    }
  } else if (viewDepth >= nearEnd) {
    let farSample = sampleShadowCascade(
      worldPosition,
      normal,
      diffuse,
      uniforms.lightViewProjectionFar,
      1,
      uniforms.shadowParams.w,
      uniforms.shadowDepthRanges.y,
    );
    vis = farSample.x;
  } else {
    let nearSample = sampleShadowCascade(
      worldPosition,
      normal,
      diffuse,
      uniforms.lightViewProjectionNear,
      0,
      uniforms.shadowParams.z,
      uniforms.shadowDepthRanges.x,
    );
    let farSample = sampleShadowCascade(
      worldPosition,
      normal,
      diffuse,
      uniforms.lightViewProjectionFar,
      1,
      uniforms.shadowParams.w,
      uniforms.shadowDepthRanges.y,
    );
    if (nearSample.y < 0.5) {
      vis = farSample.x;
    } else {
      let blend = smoothstep(blendStart, nearEnd, viewDepth);
      vis = mix(nearSample.x, farSample.x, blend);
    }
  }
  let fadeStart = farEnd * 0.9;
  if (viewDepth > fadeStart) {
    vis = mix(vis, 1.0, smoothstep(fadeStart, farEnd, viewDepth));
  }
  return vis;
}

@fragment
fn fragmentMain(input: VertexOutput) -> @location(0) vec4<f32> {
  let normal = normalize(input.normal);
  let toLight = normalize(-uniforms.lightDirection.xyz);
  let diffuse = max(dot(normal, toLight), 0.0);
  let indirect = max(irradiance(normal), vec3<f32>(0.0));
  let visibility = select(
    1.0,
    shadowVisibility(input.worldPosition, normal, diffuse, input.viewDepth),
    uniforms.materialParams.z > 0.5,
  );
  let direct = uniforms.lightColor.rgb * diffuse * visibility;
  let textureColor = textureSample(baseColorTexture, materialSampler, input.uv);
  let color = uniforms.baseColor * textureColor;
  if (
    uniforms.waterDetail.y > 0.5
    && color.a < uniforms.waterDetail.z
  ) {
    discard;
  }
  if (uniforms.materialParams.w > 0.5) {
    let time = uniforms.lightDirection.w;
    let x = input.worldPosition.x;
    let z = input.worldPosition.z;
    let scale = uniforms.waterParams.z;
    let speed = uniforms.waterParams.w;
    let waveA = sin(x * 0.8 * scale + time * 1.4 * speed)
      * cos(z * 0.65 * scale - time * speed);
    let waveB = sin((x + z) * 1.5 * scale - time * 1.8 * speed);
    let slopeX =
      0.8 * scale * cos(x * 0.8 * scale + time * 1.4 * speed)
      * cos(z * 0.65 * scale - time * speed)
      + 1.5 * scale * cos((x + z) * 1.5 * scale - time * 1.8 * speed);
    let slopeZ =
      -0.65 * scale * sin(x * 0.8 * scale + time * 1.4 * speed)
      * sin(z * 0.65 * scale - time * speed)
      + 1.5 * scale * cos((x + z) * 1.5 * scale - time * 1.8 * speed);
    let waveHeight = uniforms.waterDetail.x;
    let waterNormal = normalize(vec3<f32>(
      -slopeX * waveHeight * 0.3,
      1.0,
      -slopeZ * waveHeight * 0.3,
    ));
    let waveSignal = 0.6 * waveA + 0.4 * waveB;
    let wave = clamp(0.5 + waveSignal * 0.5, 0.0, 1.0);
    let deepColor = vec3<f32>(0.015, 0.12, 0.24);
    let shallowColor = vec3<f32>(0.025, 0.38, 0.52);
    let crest = smoothstep(0.35, 0.8, waveSignal);
    let materialTint = mix(vec3<f32>(1.0), color.rgb, 0.18);
    let waterColor = (
      mix(deepColor, shallowColor, wave)
      + vec3<f32>(0.12, 0.3, 0.34) * crest * waveHeight
    ) * materialTint;
    let lightGlint = pow(max(dot(waterNormal, toLight), 0.0), 4.0);
    let fresnel = pow(1.0 - abs(waterNormal.y), 3.0);
    let textureSize = vec2<f32>(textureDimensions(refractionScene));
    let screenUv = input.clipPosition.xy / textureSize;
    let refractionOffset =
      waterNormal.xz * uniforms.waterParams.y / textureSize;
    let refracted = textureSample(
      refractionScene,
      refractionSampler,
      clamp(screenUv + refractionOffset, vec2<f32>(0.001), vec2<f32>(0.999)),
    );
    let waterTint = waterColor;
    let shadedWater =
      mix(refracted.rgb, waterTint, 0.22)
      + vec3<f32>(0.35, 0.75, 0.9)
        * (lightGlint * 0.55 + fresnel * 0.35 + crest * 0.25);
    return vec4<f32>(
      shadedWater,
      uniforms.waterParams.x * color.a,
    );
  }
  let diffuseWeight = (1.0 - uniforms.materialParams.y);
  let illumination = uniforms.ambientColor.rgb + indirect + direct * diffuseWeight;
  return vec4<f32>(color.rgb * illumination, color.a);
}
''';

  final GpuDevice device;
  final int sampleCount;
  final _meshBuffers = HashMap<MeshGeometry, _MeshBuffers>.identity();
  final _objectBuffers = HashMap<MeshInstance, GpuBuffer>.identity();
  final _shadowBuffers = HashMap<MeshInstance, GpuBuffer>.identity();
  final _bindGroups = HashMap<MeshInstance, GpuBindGroup>.identity();
  final _shadowBindGroups = HashMap<MeshInstance, GpuBindGroup>.identity();
  final _geometryBounds = HashMap<MeshGeometry, (Vector3, Vector3)>.identity();
  final _textures = HashMap<Texture2D, _GpuTextureResource>.identity();
  final _pipelines =
      <
        (GpuTextureFormat, GpuTextureFormat?, int, bool, bool),
        _PipelineBundle
      >{};
  late final GpuBindGroupLayout _uniformLayout;
  late final GpuBindGroupLayout _refractionLayout;
  late final GpuBindGroupLayout _shadowUniformLayout;
  late final GpuBindGroupLayout _shadowModelLayout;
  late final GpuSampler _sampler;
  late final GpuSampler _shadowSampler;
  late final GpuSampler _refractionSampler;
  late final GpuTexture _shadowMap;
  late final GpuTextureView _shadowMapView;
  late final List<GpuTextureView> _shadowCascadeViews;
  late final List<GpuBuffer> _shadowPassBuffers;
  late final List<GpuBindGroup> _shadowPassBindGroups;
  late final GpuRenderPipeline _shadowPipeline;
  late final _GpuTextureResource _whiteTexture;
  final _sceneUniformScratch = Float32List(
    _uniformBytes ~/ Float32List.bytesPerElement,
  );
  late final _sceneUniformBytes = _sceneUniformScratch.buffer.asUint8List();
  final _shadowPassScratch = Float32List(16);
  late final _shadowPassBytes = _shadowPassScratch.buffer.asUint8List();
  final _shadowModelScratch = Float32List(16);
  late final _shadowModelBytes = _shadowModelScratch.buffer.asUint8List();
  GpuTexture? _refractionTexture;
  GpuTextureView? _refractionView;
  GpuTexture? _refractionDepthTexture;
  GpuTextureView? _refractionDepthView;
  GpuBindGroup? _refractionBindGroup;
  GpuBindGroup? _fallbackRefractionBindGroup;
  int? _refractionWidth;
  int? _refractionHeight;
  GpuTextureFormat? _refractionFormat;
  GpuTexture? _multisampleColorTexture;
  GpuTexture? _multisampleDepthTexture;
  GpuTextureView? _multisampleColorView;
  GpuTextureView? _multisampleDepthView;
  int? _multisampleWidth;
  int? _multisampleHeight;
  GpuTextureFormat? _multisampleColorFormat;
  GpuTextureFormat? _multisampleDepthFormat;
  bool _disposed = false;

  factory GpuRenderer.forDevice(GpuDevice device, {int sampleCount = 4}) =>
      GpuRenderer._(device, sampleCount: sampleCount);

  static Future<GpuRenderer> create({
    GpuPowerPreference powerPreference = GpuPowerPreference.highPerformance,
    int sampleCount = 4,
  }) async {
    final gpu = Gpu();
    final adapter = await gpu.requestAdapter(
      GpuRequestAdapterOptions(powerPreference: powerPreference),
    );
    final device = await adapter.requestDevice();
    return GpuRenderer._(device, sampleCount: sampleCount);
  }

  Future<void> render({
    required RenderScene scene,
    required PerspectiveCamera camera,
    required GpuTextureView colorTarget,
    required GpuTextureFormat colorFormat,
    required int width,
    required int height,
    GpuTextureView? depthTarget,
    GpuTextureFormat depthFormat = GpuTextureFormat.depth24Plus,
    ColorRgba? clearColor,
  }) async {
    _ensureUsable();
    if (width <= 0 || height <= 0) {
      throw ArgumentError('Render target dimensions must be positive.');
    }

    if (sampleCount > 1) {
      _ensureMultisampleTargets(width, height, colorFormat, depthFormat);
    }
    final renderDepthFormat = sampleCount > 1
        ? depthFormat
        : depthTarget == null
        ? null
        : depthFormat;
    final viewProjection = camera.projectionMatrix(width / height)
      ..multiply(camera.viewMatrix());
    final shadowCascades = _computeShadowCascades(
      scene,
      camera,
      width / height,
    );
    final pass = device.createCommandEncoder(label: 'htg_grahp frame');
    _renderShadowMap(pass, shadowCascades);

    final visibleMeshes = scene.meshes.where((mesh) => mesh.visible).toList();
    final opaqueMeshes = visibleMeshes
        .where(
          (mesh) =>
              mesh.shaderPreset != ShaderPreset.water &&
              mesh.material.alphaMode != MaterialAlphaMode.blend,
        )
        .toList();
    final blendedMeshes =
        visibleMeshes
            .where(
              (mesh) =>
                  mesh.shaderPreset != ShaderPreset.water &&
                  mesh.material.alphaMode == MaterialAlphaMode.blend,
            )
            .toList()
          ..sort((a, b) {
            final aDistance = (a.transform.position - camera.position).length2;
            final bDistance = (b.transform.position - camera.position).length2;
            return bDistance.compareTo(aDistance);
          });
    final waterMeshes = visibleMeshes
        .where((mesh) => mesh.shaderPreset == ShaderPreset.water)
        .toList();
    if (waterMeshes.isNotEmpty) {
      _ensureRefractionTargets(width, height, colorFormat);
      _renderRefractionSource(
        pass,
        scene,
        viewProjection,
        shadowCascades,
        colorFormat,
        width,
        height,
        opaqueMeshes,
      );
    }

    final multisampled = sampleCount > 1;
    final renderColorTarget = multisampled
        ? _multisampleColorView!
        : colorTarget;
    final renderDepthTarget = multisampled
        ? _multisampleDepthView
        : depthTarget;
    final renderPass = pass.beginRenderPass(
      colorAttachments: [
        GpuColorAttachment(
          view: renderColorTarget,
          resolveTarget: multisampled ? colorTarget : null,
          loadOp: GpuLoadOp.clear,
          storeOp: multisampled ? GpuStoreOp.discard : GpuStoreOp.store,
          clearValue: _gpuColor(clearColor ?? scene.background),
        ),
      ],
      depthStencilAttachment: renderDepthTarget == null
          ? null
          : GpuDepthStencilAttachment(
              view: renderDepthTarget,
              depthLoadOp: GpuLoadOp.clear,
              depthStoreOp: GpuStoreOp.store,
              depthClearValue: 1,
            ),
      label: 'htg_grahp scene pass',
    );

    final refractionBindings =
        _refractionBindGroup ?? _fallbackRefractionBindGroup!;
    renderPass.setViewport(0, 0, width.toDouble(), height.toDouble());
    _drawMeshes(
      renderPass,
      scene,
      viewProjection,
      shadowCascades,
      opaqueMeshes,
      colorFormat,
      renderDepthFormat,
      sampleCount,
      refractionBindings,
    );
    if (blendedMeshes.isNotEmpty) {
      _drawMeshes(
        renderPass,
        scene,
        viewProjection,
        shadowCascades,
        blendedMeshes,
        colorFormat,
        renderDepthFormat,
        sampleCount,
        refractionBindings,
        transparent: true,
      );
    }
    if (waterMeshes.isNotEmpty) {
      _drawMeshes(
        renderPass,
        scene,
        viewProjection,
        shadowCascades,
        waterMeshes,
        colorFormat,
        renderDepthFormat,
        sampleCount,
        refractionBindings,
        transparent: true,
      );
    }
    renderPass.end();
    device.queue.submit([pass.finish()]);
  }

  void _renderRefractionSource(
    GpuCommandEncoder encoder,
    RenderScene scene,
    Matrix4 viewProjection,
    _ShadowCascades shadowCascades,
    GpuTextureFormat colorFormat,
    int width,
    int height,
    List<MeshInstance> opaqueMeshes,
  ) {
    final sourcePass = encoder.beginRenderPass(
      colorAttachments: [
        GpuColorAttachment(
          view: _refractionView!,
          loadOp: GpuLoadOp.clear,
          storeOp: GpuStoreOp.store,
          clearValue: _gpuColor(scene.background),
        ),
      ],
      depthStencilAttachment: GpuDepthStencilAttachment(
        view: _refractionDepthView!,
        depthLoadOp: GpuLoadOp.clear,
        depthStoreOp: GpuStoreOp.store,
        depthClearValue: 1,
      ),
      label: 'htg_grahp refraction source pass',
    );
    sourcePass.setViewport(0, 0, width.toDouble(), height.toDouble());
    _drawMeshes(
      sourcePass,
      scene,
      viewProjection,
      shadowCascades,
      opaqueMeshes,
      colorFormat,
      GpuTextureFormat.depth32Float,
      1,
      _fallbackRefractionBindGroup!,
    );
    sourcePass.end();
  }

  void _drawMeshes(
    GpuRenderPassEncoder renderPass,
    RenderScene scene,
    Matrix4 viewProjection,
    _ShadowCascades shadowCascades,
    Iterable<MeshInstance> meshes,
    GpuTextureFormat colorFormat,
    GpuTextureFormat? depthFormat,
    int sampleCount,
    GpuBindGroup refractionBindings, {
    bool transparent = false,
  }) {
    renderPass.setBindGroup(1, refractionBindings);
    for (final mesh in meshes) {
      renderPass.setPipeline(
        _pipeline(
          colorFormat,
          depthFormat,
          sampleCount,
          transparent: transparent,
          doubleSided: mesh.material.doubleSided,
        ).renderPipeline,
      );
      final geometryBuffers = _geometryBuffers(mesh.geometry);
      final uniforms = _uniformBuffer(mesh);
      _writeSceneUniforms(
        scene,
        viewProjection,
        shadowCascades,
        mesh,
      );
      device.queue.writeBuffer(uniforms, _sceneUniformBytes);
      final bindings = _bindGroups.putIfAbsent(
        mesh,
        () => device.createBindGroup(
          layout: _uniformLayout,
          entries: [
            GpuBindGroupEntry.buffer(binding: 0, buffer: uniforms),
            GpuBindGroupEntry.sampler(binding: 1, sampler: _sampler),
            GpuBindGroupEntry.textureView(
              binding: 2,
              view:
                  (mesh.material.baseColorTexture == null
                          ? _whiteTexture
                          : _uploadTexture(mesh.material.baseColorTexture!))
                      .view,
            ),
            GpuBindGroupEntry.textureView(binding: 3, view: _shadowMapView),
            GpuBindGroupEntry.sampler(binding: 4, sampler: _shadowSampler),
          ],
          label: '${mesh.name} scene uniforms',
        ),
      );

      renderPass
        ..setBindGroup(0, bindings)
        ..setVertexBuffer(0, geometryBuffers.vertices)
        ..setIndexBuffer(geometryBuffers.indices, geometryBuffers.indexFormat)
        ..drawIndexed(indexCount: geometryBuffers.indexCount);
    }
  }

  void _renderShadowMap(
    GpuCommandEncoder encoder,
    _ShadowCascades shadowCascades,
  ) {
    for (final mesh in shadowCascades.allCasters) {
      final uniformBuffer = _shadowBuffers.putIfAbsent(
        mesh,
        () => device.createBuffer(
          size: 64,
          usage: GpuBufferUsage.uniform | GpuBufferUsage.copyDst,
          label: '${mesh.name} shadow model uniforms',
        ),
      );
      final storage = mesh.transform.matrix.storage;
      for (var i = 0; i < 16; i++) {
        _shadowModelScratch[i] = storage[i];
      }
      device.queue.writeBuffer(uniformBuffer, _shadowModelBytes);
      _shadowBindGroups.putIfAbsent(
        mesh,
        () => device.createBindGroup(
          layout: _shadowModelLayout,
          entries: [
            GpuBindGroupEntry.buffer(binding: 0, buffer: uniformBuffer),
          ],
          label: '${mesh.name} shadow bind group',
        ),
      );
    }

    for (var cascadeIndex = 0; cascadeIndex < _shadowCascadeCount; cascadeIndex++) {
      final cascade = shadowCascades.cascades[cascadeIndex];
      final passStorage = cascade.lightViewProjection.storage;
      for (var i = 0; i < 16; i++) {
        _shadowPassScratch[i] = passStorage[i];
      }
      device.queue.writeBuffer(
        _shadowPassBuffers[cascadeIndex],
        _shadowPassBytes,
      );

      final shadowPass = encoder.beginRenderPass(
        colorAttachments: const [],
        depthStencilAttachment: GpuDepthStencilAttachment(
          view: _shadowCascadeViews[cascadeIndex],
          depthLoadOp: GpuLoadOp.clear,
          depthStoreOp: GpuStoreOp.store,
          depthClearValue: 1,
        ),
        label: 'htg_grahp shadow pass $cascadeIndex',
      );
      shadowPass
        ..setPipeline(_shadowPipeline)
        ..setViewport(0, 0, _shadowMapSize.toDouble(), _shadowMapSize.toDouble())
        ..setBindGroup(0, _shadowPassBindGroups[cascadeIndex]);
      for (final mesh in cascade.casters) {
        final geometryBuffers = _geometryBuffers(mesh.geometry);
        final bindings = _shadowBindGroups[mesh]!;
        shadowPass
          ..setBindGroup(1, bindings)
          ..setVertexBuffer(0, geometryBuffers.vertices)
          ..setIndexBuffer(geometryBuffers.indices, geometryBuffers.indexFormat)
          ..drawIndexed(indexCount: geometryBuffers.indexCount);
      }
      shadowPass.end();
    }
  }

  _ShadowCascades _computeShadowCascades(
    RenderScene scene,
    PerspectiveCamera camera,
    double aspectRatio,
  ) {
    final shadowFar = math.min(camera.far, scene.shadowDistance).toDouble();
    final farDistance = math.max(camera.near + 0.1, shadowFar).toDouble();
    final nearEnd = math
        .min(
          farDistance,
          math.max(camera.near + 0.05, math.min(20.0, farDistance * 0.25)),
        )
        .toDouble();
    final farStart = math.max(camera.near, nearEnd * 0.85).toDouble();

    final forward = (camera.target - camera.position)..normalize();
    final right = forward.cross(camera.up)..normalize();
    final correctedUp = right.cross(forward)..normalize();
    final tangent = math.tan(camera.verticalFieldOfView * math.pi / 360);

    final lightDirection = Vector3.copy(scene.directionalLight.direction)
      ..normalize();
    final lightUp = lightDirection.y.abs() > 0.99
        ? Vector3(0, 0, 1)
        : Vector3(0, 1, 0);
    // Use a world-origin-locked light view so shadow texel snapping remains
    // invariant under camera translation and rotation.
    final lightView = makeViewMatrix(-lightDirection, Vector3.zero(), lightUp);

    final casterBounds = <_ShadowCasterBounds>[];
    final lightModel = Matrix4.zero();
    for (final mesh in scene.meshes) {
      if (!mesh.visible ||
          !mesh.castsShadow ||
          mesh.shaderPreset == ShaderPreset.water ||
          mesh.material.alphaMode == MaterialAlphaMode.blend) {
        continue;
      }
      final (localMinimum, localMaximum) = _localGeometryBounds(mesh.geometry);
      lightModel.setFrom(lightView);
      lightModel.multiply(mesh.transform.matrix);
      final m = lightModel.storage;

      var minX = m[12];
      var maxX = m[12];
      var minY = m[13];
      var maxY = m[13];
      var minZ = m[14];
      var maxZ = m[14];
      for (var column = 0; column < 3; column++) {
        final minCoord = column == 0
            ? localMinimum.x
            : column == 1
            ? localMinimum.y
            : localMinimum.z;
        final maxCoord = column == 0
            ? localMaximum.x
            : column == 1
            ? localMaximum.y
            : localMaximum.z;
        final base = column * 4;

        final ax = m[base] * minCoord;
        final bx = m[base] * maxCoord;
        minX += ax < bx ? ax : bx;
        maxX += ax > bx ? ax : bx;

        final ay = m[base + 1] * minCoord;
        final by = m[base + 1] * maxCoord;
        minY += ay < by ? ay : by;
        maxY += ay > by ? ay : by;

        final az = m[base + 2] * minCoord;
        final bz = m[base + 2] * maxCoord;
        minZ += az < bz ? az : bz;
        maxZ += az > bz ? az : bz;
      }
      casterBounds.add(
        _ShadowCasterBounds(mesh, minX, maxX, minY, maxY, minZ, maxZ),
      );
    }

    _ShadowCascade buildCascade(double sliceNear, double sliceFar) {
      final corners = <Vector3>[];
      final frustumCenter = Vector3.zero();
      for (final distance in [sliceNear, sliceFar]) {
        final planeCenter = camera.position + forward * distance;
        final halfHeight = tangent * distance;
        final halfWidth = halfHeight * aspectRatio;
        for (final horizontal in [-1.0, 1.0]) {
          for (final vertical in [-1.0, 1.0]) {
            final corner =
                planeCenter +
                right * (halfWidth * horizontal) +
                correctedUp * (halfHeight * vertical);
            corners.add(corner);
            frustumCenter.add(corner);
          }
        }
      }
      frustumCenter.scale(1 / corners.length);

      var radius = 0.0;
      for (final corner in corners) {
        radius = math.max(radius, (corner - frustumCenter).length);
      }
      radius = math.max(radius, 0.5);

      final lightCenter = lightView.transform3(frustumCenter);
      final texelWorldSize = (radius * 2.0) / _shadowMapSize;
      final snappedX = (lightCenter.x / texelWorldSize).round() * texelWorldSize;
      final snappedY = (lightCenter.y / texelWorldSize).round() * texelWorldSize;
      final orthoLeft = snappedX - radius;
      final orthoRight = snappedX + radius;
      final orthoBottom = snappedY - radius;
      final orthoTop = snappedY + radius;

      var receiverMinZ = double.infinity;
      var receiverMaxZ = double.negativeInfinity;
      for (final corner in corners) {
        final lightPos = lightView.transform3(corner);
        receiverMinZ = math.min(receiverMinZ, lightPos.z);
        receiverMaxZ = math.max(receiverMaxZ, lightPos.z);
      }

      var maxCasterZ = receiverMaxZ;
      final maxCasterLimit = receiverMaxZ + scene.shadowDistance * 2;
      final depthPadding = math.max(2.0, radius * 0.1);
      final cascadeCasters = <MeshInstance>[];
      for (final caster in casterBounds) {
        if (caster.maxX < orthoLeft ||
            caster.minX > orthoRight ||
            caster.maxY < orthoBottom ||
            caster.minY > orthoTop ||
            caster.maxZ < receiverMinZ - depthPadding) {
          continue;
        }
        maxCasterZ = math.max(
          maxCasterZ,
          math.min(caster.maxZ, maxCasterLimit),
        );
        cascadeCasters.add(caster.mesh);
      }

      final near = -maxCasterZ - depthPadding;
      final far = math.max(near + 1.0, -receiverMinZ + depthPadding);
      final depthRange = far - near;
      final projection = Matrix4.zero()
        ..setEntry(0, 0, 2 / (orthoRight - orthoLeft))
        ..setEntry(0, 3, -(orthoRight + orthoLeft) / (orthoRight - orthoLeft))
        ..setEntry(1, 1, 2 / (orthoTop - orthoBottom))
        ..setEntry(1, 3, -(orthoTop + orthoBottom) / (orthoTop - orthoBottom))
        ..setEntry(2, 2, 1 / (near - far))
        ..setEntry(2, 3, near / (near - far))
        ..setEntry(3, 3, 1);
      return _ShadowCascade(
        lightViewProjection: projection..multiply(lightView),
        texelWorldSize: texelWorldSize,
        depthRange: depthRange,
        casters: cascadeCasters,
      );
    }

    final nearCascade = buildCascade(camera.near, nearEnd);
    final farCascade = buildCascade(farStart, farDistance);
    final allCasters = HashSet<MeshInstance>.identity()
      ..addAll(nearCascade.casters)
      ..addAll(farCascade.casters);

    return _ShadowCascades(
      cascades: [nearCascade, farCascade],
      allCasters: allCasters,
      nearEnd: nearEnd,
      farEnd: farDistance,
    );
  }

  (Vector3, Vector3) _localGeometryBounds(MeshGeometry geometry) {
    return _geometryBounds.putIfAbsent(geometry, () {
      final minimum = Vector3.all(double.infinity);
      final maximum = Vector3.all(double.negativeInfinity);
      for (final vertex in geometry.vertices) {
        final position = vertex.position;
        minimum
          ..x = math.min(minimum.x, position.x).toDouble()
          ..y = math.min(minimum.y, position.y).toDouble()
          ..z = math.min(minimum.z, position.z).toDouble();
        maximum
          ..x = math.max(maximum.x, position.x).toDouble()
          ..y = math.max(maximum.y, position.y).toDouble()
          ..z = math.max(maximum.z, position.z).toDouble();
      }
      return (minimum, maximum);
    });
  }

  void _ensureMultisampleTargets(
    int width,
    int height,
    GpuTextureFormat colorFormat,
    GpuTextureFormat depthFormat,
  ) {
    if (_multisampleWidth == width &&
        _multisampleHeight == height &&
        _multisampleColorFormat == colorFormat &&
        _multisampleDepthFormat == depthFormat) {
      return;
    }
    _destroyMultisampleTargets();
    _multisampleColorTexture = device.createTexture(
      width: width,
      height: height,
      sampleCount: sampleCount,
      format: colorFormat,
      usage: GpuTextureUsage.renderAttachment,
      label: 'multisampled color target',
    );
    _multisampleColorView = _multisampleColorTexture!.createView();
    _multisampleDepthTexture = device.createTexture(
      width: width,
      height: height,
      sampleCount: sampleCount,
      format: depthFormat,
      usage: GpuTextureUsage.renderAttachment,
      label: 'multisampled depth target',
    );
    _multisampleDepthView = _multisampleDepthTexture!.createView();
    _multisampleWidth = width;
    _multisampleHeight = height;
    _multisampleColorFormat = colorFormat;
    _multisampleDepthFormat = depthFormat;
  }

  void _ensureRefractionTargets(
    int width,
    int height,
    GpuTextureFormat colorFormat,
  ) {
    if (_refractionWidth == width &&
        _refractionHeight == height &&
        _refractionFormat == colorFormat) {
      return;
    }

    _refractionTexture?.destroy();
    _refractionDepthTexture?.destroy();
    _refractionTexture = device.createTexture(
      width: width,
      height: height,
      format: colorFormat,
      usage: GpuTextureUsage.renderAttachment | GpuTextureUsage.textureBinding,
      label: 'water refraction scene color',
    );
    _refractionView = _refractionTexture!.createView();
    _refractionDepthTexture = device.createTexture(
      width: width,
      height: height,
      format: GpuTextureFormat.depth32Float,
      usage: GpuTextureUsage.renderAttachment,
      label: 'water refraction scene depth',
    );
    _refractionDepthView = _refractionDepthTexture!.createView();
    _refractionBindGroup = _createRefractionBindGroup(
      _refractionView!,
      label: 'water refraction scene',
    );
    _refractionWidth = width;
    _refractionHeight = height;
    _refractionFormat = colorFormat;
  }

  GpuBindGroup _createRefractionBindGroup(
    GpuTextureView view, {
    required String label,
  }) {
    return device.createBindGroup(
      layout: _refractionLayout,
      entries: [
        GpuBindGroupEntry.sampler(binding: 0, sampler: _refractionSampler),
        GpuBindGroupEntry.textureView(binding: 1, view: view),
      ],
      label: label,
    );
  }

  void _destroyMultisampleTargets() {
    _multisampleColorTexture?.destroy();
    _multisampleDepthTexture?.destroy();
    _multisampleColorTexture = null;
    _multisampleDepthTexture = null;
    _multisampleColorView = null;
    _multisampleDepthView = null;
    _multisampleWidth = null;
    _multisampleHeight = null;
    _multisampleColorFormat = null;
    _multisampleDepthFormat = null;
  }

  _MeshBuffers _geometryBuffers(MeshGeometry geometry) {
    return _meshBuffers.putIfAbsent(geometry, () {
      final vertexData = _alignedBufferBytes(geometry.interleavedVertexData);
      final vertexBuffer = device.createBuffer(
        size: vertexData.length,
        usage: GpuBufferUsage.vertex | GpuBufferUsage.copyDst,
        label: '${geometry.name} vertices',
      );
      device.queue.writeBuffer(vertexBuffer, vertexData);

      final indexData = geometry.indexData;
      final indexBytes = _alignedBufferBytes(indexData);
      final indexBuffer = device.createBuffer(
        size: indexBytes.length,
        usage: GpuBufferUsage.index | GpuBufferUsage.copyDst,
        label: '${geometry.name} indices',
      );
      device.queue.writeBuffer(indexBuffer, indexBytes);
      return _MeshBuffers(
        vertexBuffer,
        indexBuffer,
        geometry.indices.length,
        indexData is Uint32List ? GpuIndexFormat.uint32 : GpuIndexFormat.uint16,
      );
    });
  }

  Uint8List _alignedBufferBytes(TypedData data) {
    final source = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final alignedLength = (source.length + 3) & ~3;
    if (alignedLength == source.length) return source;

    // Queue.writeBuffer requires its copy size to be a multiple of four bytes.
    final aligned = Uint8List(alignedLength)
      ..setRange(0, source.length, source);
    return aligned;
  }

  GpuBuffer _uniformBuffer(MeshInstance mesh) {
    return _objectBuffers.putIfAbsent(
      mesh,
      () => device.createBuffer(
        size: _uniformBytes,
        usage: GpuBufferUsage.uniform | GpuBufferUsage.copyDst,
        label: '${mesh.name} uniforms',
      ),
    );
  }

  _PipelineBundle _pipeline(
    GpuTextureFormat colorFormat,
    GpuTextureFormat? depthFormat,
    int sampleCount, {
    bool transparent = false,
    bool doubleSided = false,
  }) {
    return _pipelines.putIfAbsent(
      (colorFormat, depthFormat, sampleCount, transparent, doubleSided),
      () {
        final shader = device.createShaderModule(
          _shader,
          label: 'scene shader',
        );
        final layout = device.createPipelineLayout([
          _uniformLayout,
          _refractionLayout,
        ], label: 'scene pipeline layout');
        final renderPipeline = device.createRenderPipeline(
          GpuRenderPipelineDescriptor(
            label: 'htg_grahp mesh pipeline',
            layout: layout,
            vertexModule: shader,
            vertexEntryPoint: 'vertexMain',
            vertexBuffers: const [
              GpuVertexBufferLayout(
                arrayStride: 32,
                attributes: [
                  GpuVertexAttribute(
                    format: GpuVertexFormat.float32x3,
                    offset: 0,
                    shaderLocation: 0,
                  ),
                  GpuVertexAttribute(
                    format: GpuVertexFormat.float32x3,
                    offset: 12,
                    shaderLocation: 1,
                  ),
                  GpuVertexAttribute(
                    format: GpuVertexFormat.float32x2,
                    offset: 24,
                    shaderLocation: 2,
                  ),
                ],
              ),
            ],
            fragmentModule: shader,
            fragmentEntryPoint: 'fragmentMain',
            colorTargets: [
              GpuColorTargetState(
                format: colorFormat,
                blend: transparent
                    ? const GpuBlendState(
                        color: GpuBlendComponent(
                          srcFactor: GpuBlendFactor.srcAlpha,
                          dstFactor: GpuBlendFactor.oneMinusSrcAlpha,
                        ),
                        alpha: GpuBlendComponent(
                          srcFactor: GpuBlendFactor.one,
                          dstFactor: GpuBlendFactor.oneMinusSrcAlpha,
                        ),
                      )
                    : null,
              ),
            ],
            cullMode: doubleSided ? GpuCullMode.none : GpuCullMode.back,
            depthStencil: depthFormat != null
                ? GpuDepthStencilState(
                    format: depthFormat,
                    depthWriteEnabled: !transparent,
                    depthCompare: GpuCompareFunction.less,
                  )
                : null,
            multisampleCount: sampleCount,
          ),
        );
        return _PipelineBundle(renderPipeline);
      },
    );
  }

  void _writeSceneUniforms(
    RenderScene scene,
    Matrix4 viewProjection,
    _ShadowCascades shadowCascades,
    MeshInstance mesh,
  ) {
    final data = _sceneUniformScratch;
    var cursor = 0;
    void writeMatrix(Matrix4 matrix) {
      for (final value in matrix.storage) {
        data[cursor++] = value;
      }
    }

    void writeColor(ColorRgba color, [double intensity = 1]) {
      data[cursor++] = color.red * intensity;
      data[cursor++] = color.green * intensity;
      data[cursor++] = color.blue * intensity;
      data[cursor++] = color.alpha;
    }

    final nearCascade = shadowCascades.cascades[0];
    final farCascade = shadowCascades.cascades[1];
    writeMatrix(mesh.transform.matrix);
    writeMatrix(viewProjection);
    writeMatrix(nearCascade.lightViewProjection);
    writeMatrix(farCascade.lightViewProjection);
    writeColor(mesh.material.color);
    writeColor(scene.ambientLight.color, scene.ambientLight.intensity);
    data[cursor++] = scene.directionalLight.direction.x;
    data[cursor++] = scene.directionalLight.direction.y;
    data[cursor++] = scene.directionalLight.direction.z;
    data[cursor++] = scene.time;
    writeColor(scene.directionalLight.color, scene.directionalLight.intensity);
    data[cursor++] = mesh.material.roughness;
    data[cursor++] = mesh.material.metallic;
    data[cursor++] = mesh.receivesShadow ? 1 : 0;
    data[cursor++] = mesh.shaderPreset == ShaderPreset.water ? 1 : 0;
    data[cursor++] = mesh.shaderParameters.waterOpacity;
    data[cursor++] = mesh.shaderParameters.refractionStrength;
    data[cursor++] = mesh.shaderParameters.waveScale;
    data[cursor++] = mesh.shaderParameters.waveSpeed;
    data[cursor++] = mesh.shaderParameters.waveHeight;
    data[cursor++] = mesh.material.alphaMode == MaterialAlphaMode.mask ? 1 : 0;
    data[cursor++] = mesh.material.alphaCutoff;
    data[cursor++] = 0;
    data[cursor++] = shadowCascades.nearEnd;
    data[cursor++] = shadowCascades.farEnd;
    data[cursor++] = nearCascade.texelWorldSize;
    data[cursor++] = farCascade.texelWorldSize;
    data[cursor++] = nearCascade.depthRange;
    data[cursor++] = farCascade.depthRange;
    data[cursor++] = 0;
    data[cursor++] = 0;
    final coefficients = scene.environment?.sphericalHarmonics;
    for (var i = 0; i < 9; i++) {
      writeColor(coefficients == null ? ColorRgba.black : coefficients[i]);
    }
  }

  _GpuTextureResource _uploadTexture(Texture2D texture) {
    return _textures.putIfAbsent(texture, () {
      final gpuTexture = device.createTexture(
        width: texture.width,
        height: texture.height,
        format: GpuTextureFormat.rgba8UnormSrgb,
        usage: GpuTextureUsage.textureBinding | GpuTextureUsage.copyDst,
        label: texture.name,
      );
      device.queue.writeTexture(
        texture: gpuTexture,
        data: texture.rgba8,
        bytesPerRow: texture.width * 4,
        width: texture.width,
        height: texture.height,
      );
      return _GpuTextureResource(gpuTexture, gpuTexture.createView());
    });
  }

  GpuColor _gpuColor(ColorRgba color) =>
      GpuColor(color.red, color.green, color.blue, color.alpha);

  void _ensureUsable() {
    if (_disposed) {
      throw StateError('GpuRenderer has been disposed.');
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await device.queue.onSubmittedWorkDone();
    for (final buffers in _meshBuffers.values) {
      buffers.vertices.destroy();
      buffers.indices.destroy();
    }
    for (final buffer in _objectBuffers.values) {
      buffer.destroy();
    }
    for (final buffer in _shadowBuffers.values) {
      buffer.destroy();
    }
    for (final buffer in _shadowPassBuffers) {
      buffer.destroy();
    }
    for (final texture in _textures.values) {
      texture.texture.destroy();
    }
    _destroyMultisampleTargets();
    _refractionTexture?.destroy();
    _refractionDepthTexture?.destroy();
    _shadowMap.destroy();
    _meshBuffers.clear();
    _objectBuffers.clear();
    _shadowBuffers.clear();
    _geometryBounds.clear();
    _bindGroups.clear();
    _shadowBindGroups.clear();
    _textures.clear();
    _pipelines.clear();
    device.destroy();
  }
}

class _MeshBuffers {
  const _MeshBuffers(
    this.vertices,
    this.indices,
    this.indexCount,
    this.indexFormat,
  );

  final GpuBuffer vertices;
  final GpuBuffer indices;
  final int indexCount;
  final GpuIndexFormat indexFormat;
}

class _PipelineBundle {
  const _PipelineBundle(this.renderPipeline);

  final GpuRenderPipeline renderPipeline;
}

class _GpuTextureResource {
  const _GpuTextureResource(this.texture, this.view);

  final GpuTexture texture;
  final GpuTextureView view;
}

class _ShadowCasterBounds {
  const _ShadowCasterBounds(
    this.mesh,
    this.minX,
    this.maxX,
    this.minY,
    this.maxY,
    this.minZ,
    this.maxZ,
  );

  final MeshInstance mesh;
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
  final double minZ;
  final double maxZ;
}

class _ShadowCascade {
  const _ShadowCascade({
    required this.lightViewProjection,
    required this.texelWorldSize,
    required this.depthRange,
    required this.casters,
  });

  final Matrix4 lightViewProjection;
  final double texelWorldSize;
  final double depthRange;
  final List<MeshInstance> casters;
}

class _ShadowCascades {
  const _ShadowCascades({
    required this.cascades,
    required this.allCasters,
    required this.nearEnd,
    required this.farEnd,
  });

  final List<_ShadowCascade> cascades;
  final Set<MeshInstance> allCasters;
  final double nearEnd;
  final double farEnd;
}
