/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'package:pdfhawk/data/models/shape_outline.dart';
import 'package:flutter/material.dart';
import 'package:pdfhawk/data/res/enum.dart';

class ShapePainter extends CustomPainter {
  final ShapeType shapeType;
  final Color fillColor;
  final Color borderColor;
  final double borderWidth;
  final bool isFilled;

  ShapePainter({
    required this.shapeType,
    required this.fillColor,
    required this.borderColor,
    required this.borderWidth,
    this.isFilled = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paintFill = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;

    final paintBorder = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    ShapeOutline(
      moveTo: path.moveTo,
      lineTo: path.lineTo,
      cubicTo: path.cubicTo,
      close: path.close,
    ).trace(shapeType, size);
    if (isFilled && fillColor.a > 0 && ShapeOutline.canFill(shapeType)) {
      canvas.drawPath(path, paintFill);
    }
    if (borderWidth > 0) canvas.drawPath(path, paintBorder);
  }

  @override
  bool shouldRepaint(covariant ShapePainter oldDelegate) {
    return oldDelegate.shapeType != shapeType ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.isFilled != isFilled;
  }
}
