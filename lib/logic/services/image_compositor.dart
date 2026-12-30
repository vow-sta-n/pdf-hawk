/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfhawk/data/class/editor_overlay_item.dart';
import 'package:pdfhawk/data/res/enum.dart';
import 'package:pdfhawk/interface/painters/shape_painter.dart';
import 'package:pdfhawk/logic/helpers/pdf_helper.dart';

class ImageCompositor {
  static Future<ui.Image> _decode(String path) async {
    final codec = await ui.instantiateImageCodec(
      await File(path).readAsBytes(),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<File> bake(
    String imagePath,
    List<DrawingPath> strokes,
    List<EditorOverlayItem> overlays,
  ) async {
    final baseUiImage = await _decode(imagePath);
    ui.Picture? picture;
    ui.Image? bakedUiImage;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final imgWidth = baseUiImage.width.toDouble();
      final imgHeight = baseUiImage.height.toDouble();

      canvas.drawImage(baseUiImage, Offset.zero, Paint());

      // 1. Render Overlays (Images, Shapes, Text)
      for (final item in overlays) {
        canvas.save();
        final cx = item.position.dx * imgWidth;
        final cy = item.position.dy * imgHeight;
        final itemW = item.width * imgWidth;
        final itemH = item.height * imgHeight;

        canvas.translate(cx, cy);
        canvas.rotate(item.rotation * (pi / 180));

        final rect = Rect.fromCenter(
          center: Offset.zero,
          width: itemW,
          height: itemH,
        );

        switch (item.type) {
          case ElementType.image:
            if (item.imagePath != null && File(item.imagePath!).existsSync()) {
              try {
                final ovImage = await _decode(item.imagePath!);
                try {
                  final ovPaint = Paint()
                    ..color = Color.fromRGBO(
                      255,
                      255,
                      255,
                      item.opacity.clamp(0.0, 1.0),
                    );
                  canvas.drawImageRect(
                    ovImage,
                    Rect.fromLTWH(
                      0,
                      0,
                      ovImage.width.toDouble(),
                      ovImage.height.toDouble(),
                    ),
                    rect,
                    ovPaint,
                  );
                } finally {
                  ovImage.dispose();
                }
              } catch (e) {
                throw StateError("Unable to apply image overlay: $e");
              }
            }
            break;

          case ElementType.shape:
            final painter = ShapePainter(
              shapeType: item.shapeType,
              fillColor: item.fillColor,
              borderColor: item.strokeColor,
              borderWidth: item.strokeWidth * (imgWidth / 360.0),
              isFilled: item.isFilled,
            );
            canvas.save();
            canvas.translate(-itemW / 2, -itemH / 2);
            painter.paint(canvas, Size(itemW, itemH));
            canvas.restore();
            break;

          case ElementType.text:
            if (item.backgroundColor != null) {
              final bgPaint = Paint()..color = item.backgroundColor!;
              canvas.drawRRect(
                RRect.fromRectAndRadius(rect, Radius.circular(itemW * 0.08)),
                bgPaint,
              );
            }
            final textSpan = TextSpan(
              text: item.text,
              style: TextStyle(
                color: item.textColor,
                fontSize: item.fontSize * (imgWidth / 360.0),
                fontWeight: item.isBold ? FontWeight.bold : FontWeight.normal,
                fontStyle: item.isItalic ? FontStyle.italic : FontStyle.normal,
              ),
            );
            final textPainter = TextPainter(
              text: textSpan,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
            );
            try {
              textPainter.layout(maxWidth: itemW * 1.5);
              textPainter.paint(
                canvas,
                Offset(-textPainter.width / 2, -textPainter.height / 2),
              );
            } finally {
              textPainter.dispose();
            }
            break;
        }

        canvas.restore();
      }

      // 2. Render Drawing Strokes
      for (final stroke in strokes) {
        if (stroke.points.isEmpty) continue;
        final strokePaint = Paint()
          ..color = stroke.isHighlighter
              ? stroke.color.withValues(alpha: 0.4)
              : stroke.color
          ..strokeWidth = stroke.strokeWidth * (imgWidth / 360.0)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        final path = Path();
        final first = stroke.points.first;
        path.moveTo(first.dx * imgWidth, first.dy * imgHeight);
        for (int i = 1; i < stroke.points.length; i++) {
          final pt = stroke.points[i];
          path.lineTo(pt.dx * imgWidth, pt.dy * imgHeight);
        }
        canvas.drawPath(path, strokePaint);
      }

      picture = recorder.endRecording();
      bakedUiImage = await picture.toImage(
        baseUiImage.width,
        baseUiImage.height,
      );
      final byteData = await bakedUiImage.toByteData(
        format: ui.ImageByteFormat.png,
      );

      final tempDir = await getTemporaryDirectory();
      final bakedFilePath =
          "${tempDir.path}/annotated_${DateTime.now().millisecondsSinceEpoch}.png";
      final bakedFile = File(bakedFilePath);
      await bakedFile.writeAsBytes(byteData!.buffer.asUint8List());

      return bakedFile;
    } finally {
      picture?.dispose();
      bakedUiImage?.dispose();
      baseUiImage.dispose();
    }
  }
}
