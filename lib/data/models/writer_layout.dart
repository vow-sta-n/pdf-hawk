/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:ui';
import 'package:pdf/pdf.dart';
import 'package:pdfhawk/data/models/writer_element.dart';

/// Coordinates are PDF points from the top left of a continuous stack of
/// sheets. Both the editor and PDF foreground use the same page boundaries.
class WriterLayout {
  final double width;
  final double height;

  WriterLayout(double? pageWidth, double? pageHeight)
    : width = pageWidth ?? PdfPageFormat.a4.width,
      height = pageHeight ?? PdfPageFormat.a4.height {
    if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
      throw const FormatException('Invalid page size');
    }
  }

  static const maxPages = 2000;
  int pageOf(double y) => (y / height).floor().clamp(0, maxPages - 1);

  Rect fit(Rect rect) {
    final w = rect.width.clamp(0.0, width);
    final h = rect.height.clamp(0.0, height);
    final origin = pageOf(rect.top) * height;
    return Rect.fromLTWH(
      rect.left.clamp(0.0, width - w),
      origin + (rect.top - origin).clamp(0.0, height - h),
      w,
      h,
    );
  }

  Rect bounds(WriterElement el) =>
      fit(Rect.fromLTWH(el.x, el.y, el.width, el.height));

  Rect onPage(WriterElement el) =>
      bounds(el).translate(0, -pageOf(el.y) * height);

  /// A crop magnifies the requested portion inside the fixed overlay box.
  static Rect imageRect(WriterElement el, double width, double height) {
    final w = width / (1 - el.cropLeft - el.cropRight).clamp(0.01, 1.0);
    final h = height / (1 - el.cropTop - el.cropBottom).clamp(0.01, 1.0);
    return Rect.fromLTWH(-el.cropLeft * w, -el.cropTop * h, w, h);
  }
}
