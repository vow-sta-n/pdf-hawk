import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_filters/flutter_image_filters.dart';

/// Keep a single bounded preview shared by the canvas, filters and eyedropper.
/// The compositor always opens the original file for full resolution export.
class ImagePreview {
  final ui.Size original;
  final TextureSource texture;
  Future<ByteData?>? _pixels;
  ImagePreview._(this.original, this.texture);

  static Future<ImagePreview> load(String path) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final w = descriptor.width, h = descriptor.height;
        final scale = min(1.0, 2048 / max(w, h));
        final codec = await descriptor.instantiateCodec(
          targetWidth: max(1, (w * scale).round()),
          targetHeight: max(1, (h * scale).round()),
        );
        try {
          final image = (await codec.getNextFrame()).image;
          return ImagePreview._(
            ui.Size(w.toDouble(), h.toDouble()),
            TextureSource.fromImage(image),
          );
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  Future<ui.Color?> sample(ui.Offset point, ui.Size size) async {
    if (size.isEmpty) return null;
    final pixels = await (_pixels ??= texture.image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    ));
    if (pixels == null) return null;
    final x = ((point.dx / size.width).clamp(0, 1) * (texture.width - 1))
        .round();
    final y = ((point.dy / size.height).clamp(0, 1) * (texture.height - 1))
        .round();
    final offset = (y * texture.width + x) * 4;
    return ui.Color.fromARGB(
      255,
      pixels.getUint8(offset),
      pixels.getUint8(offset + 1),
      pixels.getUint8(offset + 2),
    );
  }

  void dispose() => texture.image.dispose();
}
