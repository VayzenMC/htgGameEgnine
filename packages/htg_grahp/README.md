# htg_grahp

`htg_grahp` — Flutter’ga bog‘liq bo‘lmagan, sof Dart 3D grafik kutubxonasi.
U geometriya, material, tekstura, kamera, yoritish, model yuklash va GPU’da
chizishni ta’minlaydi. Bu game engine emas: obyektlar ro‘yxati, frame loop,
input asosidagi xatti-harakat, fizika va ilova holatini siz boshqarasiz.

## Talablar va o‘rnatish

Loyiha ichida `packages/htg_grahp` papkasi bo‘lsa, `pubspec.yaml`ga qo‘shing:

```yaml
dependencies:
  htg_grahp:
    path: packages/htg_grahp
```

So‘ng `dart pub get` bajaring. Kutubxona Flutter talab qilmaydi.

Windows’da kutubxona oynani o‘zi ochishi uchun Rust toolchain va Direct3D 12
qo‘llaydigan GPU kerak. Oyna WebGPU orqali chizadi. CPU model/tekstura
fayllarini o‘qish va render buyruqlarini tayyorlashda ishlatiladi; geometriya
renderi GPU’da bajariladi.

## Birinchi oyna

Quyidagi misol bitta kub yaratadi va har frame GPU’da chizadi:

```dart
import 'package:htg_grahp/htg_grahp.dart';

Future<void> main() async {
  final cube = GraphicsObject.cube(color: const ColorRgba(0.2, 0.6, 0.9));
  final objects = <MeshInstance>[
    cube,
  ];
  final camera = PerspectiveCamera();
  final window = await openGraphicsWindow(
    title: 'Birinchi 3D oyna',
    width: 900,
    height: 600,
  );

  try {
    while (window.pumpEvents()) {
      await window.renderObjects(
        objects: objects,
        camera: camera,
        ambientLight: const AmbientLight(intensity: 0.25),
        directionalLight: DirectionalLight(intensity: 1.1),
      );
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  } finally {
    await window.close();
  }
}
```

`pumpEvents()` oynaning native eventlarini qayta ishlaydi va oyna ochiq
bo‘lsa `true` qaytaradi. `while` — ilovaning frame loopi; uni kutubxona
avtomatik boshqarmaydi.

## Obyektlar va sahna

`objects` — joriy render chaqirig‘ida chiziladigan `MeshInstance`lar
to‘plami. Bu doimiy registr yoki scene graph emas. Ilova ro‘yxatni o‘zi
saqlaydi, kerak bo‘lsa unga obyekt qo‘shadi yoki olib tashlaydi, so‘ng har
frame `renderObjects`ga beradi. `final List<...>` ro‘yxat o‘zgaruvchisini
qayta tayinlashga yo‘l qo‘ymaydi, lekin ro‘yxatning o‘zini o‘zgartirish
mumkin. Kamera va global yoritish ro‘yxatga kiritilmaydi.

```dart
import 'package:htg_grahp/htg_grahp.dart';
import 'package:vector_math/vector_math_64.dart';

final objects = <MeshInstance>[
  GraphicsObject.cube(
    size: 1.5,
    color: const ColorRgba(0.9, 0.3, 0.2),
    position: Vector3(-1, 0.75, 0),
  ),
  GraphicsObject.sphere(
    radius: 0.6,
    color: const ColorRgba(0.2, 0.8, 0.4),
    position: Vector3(1, 0.6, 0),
  ),
  GraphicsObject.pyramid(height: 1.5, position: Vector3(0, 1, 0)),
  GraphicsObject.plane(
    width: 20,
    depth: 20,
    color: const ColorRgba(0.12, 0.14, 0.17),
  ),
  GraphicsObject.grid(width: 20, depth: 20, divisions: 20),
];

// Keyinroq, masalan input shart bajarilganda:
objects.add(GraphicsObject.cube(position: Vector3(0, 2, 0)));
```

`GraphicsObject.cube`, `.sphere`, `.pyramid`, `.plane` va `.grid`
geometriyani, materialni va transform’ni bitta chaqiruvda yaratadi. Plane
gorizontal XZ tekisligida yotadi. Grid chiziqlari renderer uchburchak meshlar
ko‘rinishida chizadi va plane bilan z-fighting bo‘lmasligi uchun sirtdan
biroz ko‘tarilgan. Rang, tekstura, pozitsiya, aylanish, masshtab va
ko‘rinish holatini sozlash mumkin. `Vector3` va `Quaternion` uchun
`package:vector_math/vector_math_64.dart` ishlatiladi.

## Shader preset

Har bir `MeshInstance` va `GraphicsObject` `shaderPreset` parametrini oladi.
Parametr ixtiyoriy; berilmasa `ShaderPreset.standard` ishlatiladi.
`ShaderPreset.water` yuzaga vaqt bo‘yicha o‘zgaradigan stilize suv ranglari va
to‘lqin yorqinligini beradi. Opaque sahna alohida texture’da chiziladi, suv
esa alpha blending bilan orqa tasvirni to‘lqin normaliga qarab siljitib
ko‘rsatadi. Suv animatsiyasi uchun `renderObjects(time: ...)`ga oshib boradigan
vaqtni sekundlarda uzating. Bu screen-space refraksiya bo‘lib, fizik suyuqlik
simulyatsiyasi emas.

```dart
final water = GraphicsObject.plane(
  width: 20,
  depth: 20,
  color: const ColorRgba(0.7, 0.9, 1),
  shaderPreset: ShaderPreset.water,
  shaderParameters: const ShaderParameters(
    waterOpacity: 0.45,
    refractionStrength: 12,
    waveScale: 0.8,
    waveSpeed: 1,
    waveHeight: 1.4,
  ),
);

await window.renderObjects(
  objects: [water],
  camera: camera,
  time: elapsedSeconds,
);
```

GLB yoki ASCII FBX modelini yuklashda presetni loader’ga bering. Bu modeldagi
barcha meshlar uchun ishlaydi:

```dart
final meshes = await ModelLoader.load(
  'assets/model.glb',
  shaderPreset: ShaderPreset.water,
  shaderParameters: const ShaderParameters(waterOpacity: 0.35),
);
```

`ShaderParameters` ixtiyoriy. Parametrlari: `waterOpacity` (`0..1`),
`refractionStrength` (ekrandagi siljish kuchi, pixel), `waveScale` va
`waveSpeed`, `waveHeight` (to‘lqin relyefi va yaltirash kuchi). Standart
obyekt va yuklangan model uchun parametr berilmasa
`ShaderPreset.standard` qoladi.

## Raycast

`raycast` nurni meshlar bilan kesishadi va eng yaqin urilish nuqtasini
world-space `Vector3` sifatida qaytaradi. Urilish topilmasa `null` qaytadi.
Yo‘nalish ichkarida normallashtiriladi; `maxDistance` boshlang‘ich nuqtadan
hisoblanadigan world birliklarida beriladi.

```dart
final hitPoint = raycast(
  origin: camera.position,
  direction: camera.target - camera.position,
  objects: objects,
  maxDistance: 100,
);
if (hitPoint != null) {
  print('Tekkan nuqta: $hitPoint');
}
```

## Kamera va global yoritish

`PerspectiveCamera` pozitsiya, qarash nuqtasi (`target`), `up`, ko‘rish
burchagi (`verticalFieldOfView`) hamda `near`/`far` clipping masofalarini
qabul qiladi.

`renderObjects`ga berilgan yorug‘liklar shu frame’dagi barcha obyektlarga
ta’sir qiladigan scene-wide sozlamalardir:

- `AmbientLight` — sahnaga bir xil umumiy yorug‘lik qo‘shadi.
- `DirectionalLight` — yo‘nalish, rang va intensivlikka ega asosiy chiroq.
- `IrradianceEnvironment` — 9 ta spherical-harmonic RGB koeffitsiyenti orqali
  muhitdan keladigan bilvosita yorug‘likni beradi.

Fon va boshqa sahna parametrlarini to‘liq boshqarish uchun `RenderScene`
yaratib, `window.render(scene: ..., camera: ...)` chaqiring. Bu yoritish
path tracing emas; shader’dagi real-time ambient, directional va SH
irradiance hisobidir.

Sahnadagi ko‘rinadigan mesh’lar odatda soya tashlaydi (`castsShadow`) va
soya qabul qiladi (`receivesShadow`). Buni obyekt yaratilganda alohida
o‘chirib-yoqish mumkin. `DirectionalLight` uchun renderer 2048×2048 shadow
map va 3×3 PCF namunalashdan foydalanadi; bu qirrani yumshatadi, lekin
ray-traced soft shadow emas. `GraphicsObject.grid` plane’ga sun’iy chiziq
soyalari tushmasligi uchun sukut bo‘yicha soya tashlamaydi.

Oyna sukut bo‘yicha 4× MSAA ishlatadi. Tezlikni ustun qo‘yish yoki mos
kelmaydigan GPU’da 1 sample ishlatish uchun `openGraphicsWindow(sampleCount: 1)`
deb chaqiring. Ruxsat etilgan qiymatlar `1` va `4`.

## Siklga yangi input sharti qo‘shish

`window.pumpEvents()` klaviatura tugmalarini qaytarmaydi; u oynaning native
eventlarini qayta ishlaydi. Windows oynasida tugma holatini
`window.isKeyDown(virtualKey)` bilan so‘rashingiz mumkin. Bu kutubxona API’si
oyna fokusda bo‘lmasa `false` qaytaradi. `win32`ni tugma kodlarini (`VK_F`,
`VK_ESCAPE` kabi) olish uchun ilovangizga dependency qiling:

```yaml
dependencies:
  win32: ^6.4.0
```

Masalan, **F tugmasi bosib turilgan vaqtida** kubni yuqoriga siljitish:

```dart
import 'package:win32/win32.dart' as win32;

// Bu loop birinchi misoldagi while siklining o‘rniga yoziladi.
final stopwatch = Stopwatch()..start();
var previousFrame = stopwatch.elapsed;
while (window.pumpEvents()) {
  final now = stopwatch.elapsed;
  final dt = ((now - previousFrame).inMicroseconds / 1000000.0)
      .clamp(0, 0.1)
      .toDouble();
  previousFrame = now;

  if (window.isKeyDown(win32.VK_ESCAPE)) break;
  if (window.isKeyDown(win32.VK_F)) {
    cube.transform.position.y += 2 * dt;
  }

  await window.renderObjects(objects: [cube], camera: camera);
}
```

`dt` frame’lar orasidagi sekundni bildiradi, shu sababli harakat frame
rate’ga bog‘liq bo‘lmaydi.
F tugmasi bosilganida amalni **bir marta** bajarish uchun yuqoridagi takroriy
harakat shartini quyidagi usul bilan almashtiring:

```dart
// while siklidan oldin:
var wasFDown = false;

// while sikli ichida:
final isFDown = window.isKeyDown(win32.VK_F);
if (isFDown && !wasFDown) {
  cube.transform.position.y += 0.5;
}
wasFDown = isFDown;
```

`isKeyDown` Win32 virtual-key kodlarini qabul qiladi. Shu sababli bu input
polling API’si Windows oynasida ishlaydi; boshqa platformada host input
kutubxonasidan foydalaning.

## Tashqi model yuklash

Fayl yo‘lidan mesh’larni kutubxonaning o‘zidagi loader bilan o‘qing:

```dart
final meshes = await ModelLoader.load('assets/model.glb');
ModelLoader.frameCamera(camera, meshes, aspectRatio: 900 / 600);
```

`ModelLoader.load` hozir `.glb` va ASCII `.fbx`ni qo‘llaydi. Baytlar bilan
ishlash yoki GLB animatsiyalariga kirish uchun `GltfLoader.loadGlb(bytes)`
ishlatiladi; u `GltfAsset3D` qaytarib, `meshes` va `animations`ni beradi.
FBX loader hozir ASCII mesh geometriyasini o‘qiydi.

Repository’dagi tayyor demo’ni ishga tushirish:

```powershell
dart run
```

Demo boshqaruvi: WASD bilan uchish, sichqonchaning o‘ng tugmasini bosib
ushlab turib qarash, E/Space bilan yuqoriga, Q/Ctrl bilan pastga, Shift
bilan tezroq yurish, Esc bilan chiqish.

## Material va tekstura

`GraphicsMaterial` rang, `baseColorTexture`, `roughness` va `metallic`
qiymatlarini saqlaydi. Oson yo‘l — teksturani primitive yaratilganda
`texture:` orqali berish:

```dart
import 'dart:io';

final bytes = await File('assets/albedo.png').readAsBytes();
final texture = Texture2D.decode(bytes, name: 'albedo');
final cube = GraphicsObject.cube(texture: texture);
```

RGBA baytlardan tekstura yaratish uchun `Texture2D.rgba8(...)` ishlatiladi.

## Animatsiya va 3D matn

`TransformAnimation` keyframe’lar orasida pozitsiya, aylanish va masshtabni
linear yoki step interpolatsiya bilan hisoblaydi. GLB yuklagich qo‘llab-
quvvatlanadigan node animatsiyalarini `GltfAsset3D.animations`da qaytaradi.
Animatsiya vaqtini ilova hisoblaydi va kerakli transform’ni mesh’ga qo‘llaydi.

`Text3D.geometry(...)` matnni bitta mesh geometriyasiga birlashtiradi.
Kutubxona `Font3D` interfeysini beradi, ammo font faylini o‘zi o‘qimaydi:
harf glyph geometriyasi, advance va line height’ni ilova taqdim etishi kerak.

## Hozirgi cheklovlar

- Oynani kutubxona orqali ochish hozircha Windows + Direct3D 12’da mavjud.
- Boshqa platformada host WebGPU qurilmasi va render target’ni yaratib,
  `GpuRenderer`ga beradi.
- GLB’da meshlar, ichki joylashtirilgan teksturalar va linear/step
  translation/rotation/scale animatsiyalari qo‘llanadi. Materiallarning
  `OPAQUE`, alpha-cutoff’li `MASK`, alpha-blended `BLEND` va `doubleSided`
  sozlamalari ham ishlatiladi. Skeletal/morph, cubic-spline va tashqi
  teksturalar qo‘llanmaydi.
- FBX faqat ASCII mesh geometriyasini o‘qiydi; binary FBX, material,
  hierarchy va animatsiya qo‘llanmaydi.
- UI widget/layout tizimi hamda font faylidan 3D matn yaratish mavjud emas.
- Kutubxona tugma holatini o‘qiydi, lekin input harakatlari, game loop,
  fizika yoki obyektlar hayot siklini boshqarmaydi; bularni host Dart ilovasi
  belgilaydi.
