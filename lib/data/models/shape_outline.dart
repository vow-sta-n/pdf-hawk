/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:math';
import 'dart:ui';
import 'package:pdfhawk/data/res/enum.dart';

/// One vector outline for the Flutter canvas and PDF content streams.
class ShapeOutline {
  final void Function(double, double) moveTo, lineTo;
  final void Function(double, double, double, double, double, double) cubicTo;
  final void Function() close;
  const ShapeOutline({
    required this.moveTo,
    required this.lineTo,
    required this.cubicTo,
    required this.close,
  });

  static bool canFill(ShapeType type) =>
      type != ShapeType.cross &&
      type != ShapeType.checkmark &&
      type != ShapeType.line;

  void trace(ShapeType type, Size size) {
    final w = size.width, h = size.height;
    switch (type) {
      case ShapeType.rectangle:
        moveTo(0, 0);
        lineTo(w, 0);
        lineTo(w, h);
        lineTo(0, h);
        close();
      case ShapeType.circle:
        final x = w / 2, y = h / 2, r = size.shortestSide / 2;
        const k = 0.5522847498307936;
        final d = k * r;
        moveTo(x, y - r);
        cubicTo(x + d, y - r, x + r, y - d, x + r, y);
        cubicTo(x + r, y + d, x + d, y + r, x, y + r);
        cubicTo(x - d, y + r, x - r, y + d, x - r, y);
        cubicTo(x - r, y - d, x - d, y - r, x, y - r);
        close();
      case ShapeType.roundedRectangle:
      case ShapeType.oval:
        final radius = min(w, h) * 0.15;
        final rx = type == ShapeType.roundedRectangle ? radius : w / 2;
        final ry = type == ShapeType.roundedRectangle ? radius : h / 2;
        // Cubic approximation of a quarter ellipse.
        const k = 0.5522847498307936;
        final dx = k * rx, dy = k * ry;
        moveTo(rx, 0);
        if (w > 2 * rx) lineTo(w - rx, 0);
        cubicTo(w - rx + dx, 0, w, ry - dy, w, ry);
        if (h > 2 * ry) lineTo(w, h - ry);
        cubicTo(w, h - ry + dy, w - rx + dx, h, w - rx, h);
        if (w > 2 * rx) lineTo(rx, h);
        cubicTo(rx - dx, h, 0, h - ry + dy, 0, h - ry);
        if (h > 2 * ry) lineTo(0, ry);
        cubicTo(0, ry - dy, rx - dx, 0, rx, 0);
        close();
      case ShapeType.triangle:
        moveTo(w / 2, 0);
        lineTo(w, h);
        lineTo(0, h);
        close();
      case ShapeType.star:
        _createStarPath(size);
      case ShapeType.heart:
        _createHeartPath(size);
      case ShapeType.arrow:
        _createArrowPath(size);
      case ShapeType.line:
        moveTo(0, h / 2);
        lineTo(w, h / 2);
      case ShapeType.checkmark:
        moveTo(w * 0.15, h * 0.55);
        lineTo(w * 0.42, h * 0.85);
        lineTo(w * 0.85, h * 0.15);
      case ShapeType.cross:
        moveTo(w * 0.2, h * 0.2);
        lineTo(w * 0.8, h * 0.8);
        moveTo(w * 0.8, h * 0.2);
        lineTo(w * 0.2, h * 0.8);
    }
  }

  void _createStarPath(Size size, {int points = 5}) {
    final halfWidth = size.width / 2;
    final halfHeight = size.height / 2;
    final outerRadius = min(halfWidth, halfHeight);
    final innerRadius = outerRadius * 0.42;

    final step = pi / points;
    var angle = -pi / 2;

    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? outerRadius : innerRadius;
      final x = halfWidth + r * cos(angle);
      final y = halfHeight + r * sin(angle);
      if (i == 0) {
        moveTo(x, y);
      } else {
        lineTo(x, y);
      }
      angle += step;
    }
    close();
  }

  void _createHeartPath(Size size) {
    final w = size.width;
    final h = size.height;

    moveTo(w * 0.5, h * 0.82);
    cubicTo(w * 0.2, h * 0.6, 0, h * 0.38, 0, h * 0.22);
    cubicTo(0, h * 0.08, w * 0.18, 0, w * 0.35, 0);
    cubicTo(w * 0.45, 0, w * 0.5, h * 0.08, w * 0.5, h * 0.12);
    cubicTo(w * 0.5, h * 0.08, w * 0.55, 0, w * 0.65, 0);
    cubicTo(w * 0.82, 0, w, h * 0.08, w, h * 0.22);
    cubicTo(w, h * 0.38, w * 0.8, h * 0.6, w * 0.5, h * 0.82);
    close();
  }

  void _createArrowPath(Size size) {
    final w = size.width;
    final h = size.height;
    final shaftHeight = h * 0.28;
    final headWidth = w * 0.35;

    moveTo(0, (h - shaftHeight) / 2);
    lineTo(w - headWidth, (h - shaftHeight) / 2);
    lineTo(w - headWidth, h * 0.1);
    lineTo(w, h * 0.5);
    lineTo(w - headWidth, h * 0.9);
    lineTo(w - headWidth, (h + shaftHeight) / 2);
    lineTo(0, (h + shaftHeight) / 2);
    close();
  }
}
