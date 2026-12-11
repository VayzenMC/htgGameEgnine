import 'dart:typed_data';

import 'package:image/image.dart' as img;

class Texture2D {
  Texture2D.rgba8({
    required this.width,
    required this.height,
    required Uint8List pixels,
    this.name = '',
  }) : _pixels = Uint8List.fromList(pixels) {
    if (width <= 0 || height <= 0) {
      throw ArgumentError('Texture dimensions must be positive.');
    }
    if (_pixels.length != width * height * 4) {
      throw ArgumentError.value(
        pixels.length,
        'pixels.length',
        'Expected ${width * height * 4} RGBA bytes.',
      );
    }
  }

  factory Texture2D.decode(Uint8List encoded, {String name = ''}) {
    final image = img.decodeImage(encoded);
    if (image == null) {
      throw const FormatException('Unsupported or invalid image data.');
    }
    return Texture2D.rgba8(
      width: image.width,
      height: image.height,
      pixels: image.getBytes(order: img.ChannelOrder.rgba),
      name: name,
    );
  }

  final int width;
  final int height;
  final String name;
  final Uint8List _pixels;

  Uint8List get rgba8 => Uint8List.fromList(_pixels);
}
