# HTG Game Engine

Bu Game Engine `htg_grahp` sof Dart GPU grafik kutubxonasidan foydalanadi.
Sahna, kamera, frame loop va Jolt Physics integratsiyasi root loyihada,
rendering esa alohida grafik kutubxonasida turadi.

## Tuzilishi

- `bin/main.dart` — GetIt’dan `GameMap` singletonini oladi, oynani ochadi va
  `run()`ni ishga tushiradi.
- `lib/core/free_camera.dart` — qayta ishlatiladigan Freecam boshqaruvchisi.
- `lib/core/game_object.dart` — standart primitive yoki model meshlarini,
  transform va ixtiyoriy fizik parametrlarni bir obyektga birlashtiradi.
- `lib/core/game_scene.dart` — obyektlarni bitta `RenderScene`ga yig‘adi.
- `lib/core/physics/physics_runner.dart` — Jolt world va fixed-step fizik
  siklini boshqaradi.
- `lib/maps/physics_map.dart` — `GameObject`, `GameScene` va `PhysicsRunner`
  yordamida pol va sakraydigan sharni ko‘rsatadi.
- `lib/maps/game_map.dart` — grafik demo map.
- `lib/core/physics/jolt_physics_binding.dart` — Jolt Physics’ni Game Engine
  qatlamida ishga tushiradi.
- `packages/htg_grahp` — sof Dart GPU grafik kutubxonasi.
- `packages/just_jolt` — Jolt build hook’iga native DLL cache qo‘shilgan
  lokal fork.

Jolt native kutubxonasi root ilovaning `just_jolt` hook sozlamasi bilan yig‘iladi.
`hooks` va `code_assets` override’lari `wgpu` build hook’ini hooks 2 bilan
moslashtiradi; `htg_grahp` manbasi o‘zgarmaydi.
## Ishga tushurish uchun
-rust compiliyator
-dart/flutter compiliyator
## Ishga tushirish

```powershell
dart run
```

`dart run` grafik demo map’ni ishga tushiradi. Sichqoncha bilan yerga
nishonlab **F** ni bosing: bitta dinamik cube spawn nuqtasidan yuqorida paydo
bo‘lib, pol collider’iga tushadi. Yana cube chiqarish uchun F tugmasini
qo‘yib, qayta bosing.

Freecam: WASD bilan harakatlanish, sichqonchaning o‘ng tugmasini bosib
ushlab turib qarash, E/Space bilan yuqoriga, Q/Ctrl bilan pastga, Shift
bilan tezlash va Esc bilan chiqish.

Takroran tez ishga tushirish uchun native kutubxonalar bilan CLI bundle’ni
bir marta yig‘ing va keyingi safar tayyor executable’ni oching:

```powershell
dart build cli --target=bin/main.dart --output=build\build   
```
paydo bo'ladigna fayl joylashuvi 
```
./build/build/bundle/bin/main.exe
```

**Muhim eslatma asosiy loyha papkasidagi assets papkasini build/build/bundle/bin papkasiga tashlash kere agarda build qilsangizs **

Bundle Jolt va wgpu DLL’larini o‘z ichiga oladi; executable’ni ishga
tushirishda build hook qayta ishlamaydi. `dart run` hook’larni chaqiradi,
ammo lokal `just_jolt` build hook’i Jolt manbalari, sozlamalari va DLL
hash’ini tekshiradi: mos cache bo‘lsa, C++ qayta kompilyatsiya qilinmaydi.
Ilk build’da yoki native manba/sozlama o‘zgarganda yig‘ish bajariladi.
Kesh `.dart_tool` ichida `dart run`, test va CLI bundle build’lari orasida
ulashiladi. Shuning uchun Dart kodidagi o‘zgarishlar Jolt DLL’ni qayta
yig‘maydi; native manba yoki build sozlamalari o‘zgarsa bir marta qayta
yig‘iladi. Kod o‘zgargandan keyin CLI bundle’ni qayta yig‘ing.

### Faqat Dart kodini tekshirish

```powershell
dart analyze
```

Bu Dart kodini tahlil qiladi, lekin executable yaratmaydi. Ishlaydigan engine
native assetsiz yig‘ilmaydi: `htg_grahp` GPU rendering uchun `wgpu_native`ni,
`GameMap` va `PhysicsMap` esa Jolt’ni (`just_jolt`) ishlatadi. Shu sabab
`dart build cli` ikkala native build hook’ni ham bajaradi. `dart compile exe`
bu loyiha uchun o‘rinbosar emas — Dart SDK build hook bor dependency’larda bu
buyruqni qo‘llamaydi.

Jolt’siz, lekin GPU rendering bilan ishlaydigan alohida build kerak bo‘lsa,
Jolt ishlatmaydigan entrypoint va build sozlamasi kerak bo‘ladi; `wgpu_native`
baribir zarur bo‘lib qoladi.

## GameObject va sahna

`GameObject` bitta yoki ko‘p meshni nom, transform va ixtiyoriy fizika
parametrlari bilan ifodalaydi. Standart cube, sphere, pyramid, plane va model
uchun factory’lar bor. `GameScene` obyektlar meshlarini renderer uchun bitta
`RenderScene`ga yig‘adi.

Quyidagi namuna oynasi, kamera va `deltaSeconds` frame loop’dan keladigan
`run()` funksiyasi ichida ishlatiladi:

```dart
import 'package:htg/htg.dart';
import 'package:htg_grahp/htg_grahp.dart';
import 'package:vector_math/vector_math_64.dart';

final floor = GameObject.plane(
  width: 20,
  depth: 20,
  physics: PhysicsBodyOptions.box(
    halfExtents: Vector3(10, 0.5, 10),
    positionOffset: Vector3(0, -0.5, 0),
    motionType: PhysicsMotionType.static,
  ),
);
final ball = GameObject.sphere(
  radius: 0.5,
  position: Vector3(0, 5, 0),
  physics: PhysicsBodyOptions.sphere(radius: 0.5, restitution: 0.55),
);
final scene = GameScene(objects: [floor, ball]);
final physics = PhysicsRunner();

physics
  ..add(floor)
  ..add(ball);

try {
  while (window.pumpEvents()) {
    physics.step(deltaSeconds);
    await window.render(
      scene: scene.renderScene(),
      camera: camera,
    );
  }
} finally {
  physics.dispose();
}
```

`PhysicsRunner` Jolt’ni birinchi fizik obyekt qo‘shilganda ishga tushiradi.
`step(deltaSeconds)` vaqtni fixed timestep bo‘yicha hisoblaydi va fizik
transformlarni tegishli `GameObject` meshlariga qaytaradi. Physics’siz obyektlar
`GameScene`da render qilinaveradi; ularni runner’ga qo‘shish shart emas.
Kublar kabi dinamik obyektlarda `friction`, `restitution` va
`angularDamping` qiymatlarini sozlab, sirpanish va aylanishni boshqarish
mumkin.
Tayyor collider sozlamalari `PhysicsBodyOptions.cube(size: ...)`,
`PhysicsBodyOptions.sphere(radius: ...)`, `PhysicsBodyOptions.pyramid()` va
`PhysicsBodyOptions.mesh()` orqali olinadi. Mesh collider statik obyektlarda
uchburchak meshni, dinamik yoki kinematic obyektlarda esa mesh geometriyasidan
qurilgan convex hull’ni ishlatadi. Fizika hamon opt-in: obyektni simulyatsiyaga
kiritish uchun `PhysicsRunner.add(object)` chaqiriladi.

Native Jolt build’i uchun Windows’da MSVC C++ Build Tools kerak. Binding,
gravity va map integratsiyasi testlari:

```powershell
dart test test/jolt_physics_test.dart
```
