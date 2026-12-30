/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

// ignore_for_file: implementation_imports

import 'dart:io';
import 'dart:isolate';
import 'package:pdfhawk/logic/services/pdf_save_service.dart';
import 'package:pdfhawk/data/models/pdf_text.dart';
import 'package:pdfhawk/logic/services/pdf_text_reader.dart';
export 'package:pdfhawk/data/models/pdf_text.dart';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:flutter/material.dart';
import 'package:pdfhawk/data/class/editor_overlay_item.dart';
import 'package:pdfhawk/data/res/enum.dart';
import 'package:pdfhawk/data/models/shape_outline.dart';
import 'package:pdfhawk/interface/globals/pdf_page_renderer.dart';
import 'package:pdfhawk/logic/services/storage_service.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:saf/src/storage_access_framework/api.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf_pdf;

/// Models for PDF drawing paths
class DrawingPath {
  List<Offset> points;
  Color color;
  double strokeWidth;
  final bool isHighlighter;
  final bool isTextHighlight;

  DrawingPath({
    required this.points,
    required this.color,
    required this.strokeWidth,
    required this.isHighlighter,
    this.isTextHighlight = false,
  });

  factory DrawingPath.highlight(Rect bounds, {required bool vertical}) =>
      DrawingPath(
        points: vertical
            ? [bounds.topCenter, bounds.bottomCenter]
            : [bounds.centerLeft, bounds.centerRight],
        color: const Color(0x80ffeb3b),
        strokeWidth: vertical ? bounds.width : bounds.height,
        isHighlighter: true,
        isTextHighlight: true,
      );

  Rect getBounds({double padding = 8.0}) {
    if (points.isEmpty) return Rect.zero;
    double minX = points.first.dx, maxX = points.first.dx;
    double minY = points.first.dy, maxY = points.first.dy;
    for (final p in points) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    return Rect.fromLTRB(
      minX - padding,
      minY - padding,
      maxX + padding,
      maxY + padding,
    );
  }

  bool hitTest(Offset tapPos, {double threshold = 20.0}) {
    if (points.isEmpty) return false;
    final bounds = getBounds(padding: threshold);
    if (!bounds.contains(tapPos)) return false;

    for (int i = 0; i < points.length; i++) {
      if ((points[i] - tapPos).distance <= threshold) return true;
      if (i > 0) {
        final d = _distToSegment(tapPos, points[i - 1], points[i]);
        if (d <= threshold) return true;
      }
    }
    return false;
  }

  static double _distToSegment(Offset p, Offset v, Offset w) {
    final l2 = (v - w).distanceSquared;
    if (l2 == 0) return (p - v).distance;
    final t =
        (((p.dx - v.dx) * (w.dx - v.dx) + (p.dy - v.dy) * (w.dy - v.dy)) / l2)
            .clamp(0.0, 1.0);
    final projection = Offset(
      v.dx + t * (w.dx - v.dx),
      v.dy + t * (w.dy - v.dy),
    );
    return (p - projection).distance;
  }

  void translate(Offset delta) {
    points = points.map((p) => p + delta).toList();
  }

  void scaleFromBounds(Rect oldBounds, Rect newBounds) {
    if (oldBounds.width == 0 || oldBounds.height == 0) return;
    points = points.map((p) {
      final normalizedX = (p.dx - oldBounds.left) / oldBounds.width;
      final normalizedY = (p.dy - oldBounds.top) / oldBounds.height;
      return Offset(
        newBounds.left + normalizedX * newBounds.width,
        newBounds.top + normalizedY * newBounds.height,
      );
    }).toList();
  }

  DrawingPath clone() => DrawingPath(
    points: List.from(points),
    color: color,
    strokeWidth: strokeWidth,
    isHighlighter: isHighlighter,
    isTextHighlight: isTextHighlight,
  );

  Map<String, dynamic> toJson() => {
    'points': points.map((p) => {'x': p.dx, 'y': p.dy}).toList(),
    'color': color.toARGB32(),
    'strokeWidth': strokeWidth,
    'isHighlighter': isHighlighter,
    'isTextHighlight': isTextHighlight,
  };

  factory DrawingPath.fromJson(Map<String, dynamic> json) {
    final pts = (json['points'] as List)
        .map(
          (p) => Offset((p['x'] as num).toDouble(), (p['y'] as num).toDouble()),
        )
        .toList();
    return DrawingPath(
      points: pts,
      color: Color(json['color'] as int),
      strokeWidth: (json['strokeWidth'] as num).toDouble(),
      isHighlighter: json['isHighlighter'] as bool,
      isTextHighlight: json['isTextHighlight'] as bool? ?? false,
    );
  }
}

/// Model for a PDF page in our edit session
class PdfPageModel {
  /// Unique ID for key matching in reorderable UI grids
  final String id;

  /// Index in the original PDF file (1-based), null if it is a new blank or image page
  int? originalPageIndex;

  /// Original PDF File if this page comes from a specific PDF document
  File? sourcePdfFile;

  /// Cached image file path of the page's original content (for rendering in UI if modified)
  String? cachedImagePath;

  /// If this page was added from an image
  String? newImageFilePath;

  /// User annotations/markings drawn on this page
  List<DrawingPath> drawings;

  /// User image & shape overlays placed on this page
  List<EditorOverlayItem> overlays;

  /// Dimensions of the page in PDF points (72 points/inch, e.g. 595 x 842 for A4)
  double width;
  double height;

  PdfPageModel({
    String? id,
    this.originalPageIndex,
    this.sourcePdfFile,
    this.cachedImagePath,
    this.newImageFilePath,
    required this.drawings,
    List<EditorOverlayItem>? overlays,
    required this.width,
    required this.height,
  }) : id = id ?? UniqueKey().toString(),
       overlays = overlays ?? [];
}

/// Managing session for editing a PDF file
class PdfEditSession {
  final File originalFile;
  final List<PdfPageModel> pages;

  PdfEditSession({required this.originalFile, required this.pages});
}

class PdfHelper {
  static final _reader = PdfTextReader();
  static void clearTextLinesCache() => _reader.clear();

  static Future<List<PdfTextLineModel>> extractPageTextLines({
    required File pdfFile,
    required int pageNumber,
  }) => _reader.read(pdfFile.path, pageNumber);

  /// Extracts plain text from a specific page (1-based) or the entire document
  static Future<String> extractTextContent({
    required File pdfFile,
    int? pageNumber,
  }) => Isolate.run(() async {
    if (!pdfFile.existsSync()) return "";

    try {
      final bytes = await pdfFile.readAsBytes();
      final document = sf_pdf.PdfDocument(inputBytes: bytes);
      try {
        final extractor = sf_pdf.PdfTextExtractor(document);

        String extractedText = "";
        if (pageNumber != null) {
          final pageIndex = pageNumber - 1;
          if (pageIndex >= 0 && pageIndex < document.pages.count) {
            extractedText = extractor.extractText(
              startPageIndex: pageIndex,
              endPageIndex: pageIndex,
            );
          }
        } else {
          extractedText = extractor.extractText();
        }

        return extractedText.trim();
      } finally {
        document.dispose();
      }
    } catch (e) {
      debugPrint("Error extracting text content from PDF: $e");
      return "";
    }
  });

  /// Create lightweight placeholders. Only mounted pages acquire a native
  /// page handle, and metadata reads serialize with rendering and close.
  static Future<PdfEditSession> startEditSession(File pdfFile) =>
      PdfPageImageRenderer.withDocument(pdfFile.path, (document) async {
        return PdfEditSession(
          originalFile: pdfFile,
          pages: List.generate(
            document.pagesCount,
            (index) => PdfPageModel(
              originalPageIndex: index + 1,
              sourcePdfFile: pdfFile,
              drawings: [],
              width: 0,
              height: 0,
            ),
          ),
        );
      });

  static Future<void> resolvePageSize(
    PdfPageModel model, {
    File? fallbackPdfFile,
  }) async {
    if (model.width > 0 && model.height > 0) return;
    final file = model.sourcePdfFile ?? fallbackPdfFile;
    if (file == null) throw const FormatException('Missing page source');
    final size = await PdfPageImageRenderer.withDocument(file.path, (
      document,
    ) async {
      final page = await document.getPage(model.originalPageIndex!);
      try {
        // Android PdfRenderer reports dimensions in the displayed rotation.
        return Size(page.width.toDouble(), page.height.toDouble());
      } finally {
        await page.close();
      }
    });
    if (size.isEmpty || !size.isFinite) {
      throw const FormatException('Invalid page size');
    }
    model.width = size.width;
    model.height = size.height;
  }

  // Page settings are fixed once a section contains a page. A separate
  // section keeps mixed sizes and rotations at their original scale.
  static sf_pdf.PdfPage _addPage(
    sf_pdf.PdfDocument target,
    Size size, {
    sf_pdf.PdfPageRotateAngle rotation = sf_pdf.PdfPageRotateAngle.rotateAngle0,
  }) {
    final sections = target.sections!;
    if (sections.count > 0) {
      final last = sections[sections.count - 1];
      if (last.pageSettings.size == size &&
          last.pageSettings.rotate == rotation) {
        return last.pages.add();
      }
    }
    final section = sections.add();
    section.pageSettings = sf_pdf.PdfPageSettings(
      size,
      size.width > size.height
          ? sf_pdf.PdfPageOrientation.landscape
          : sf_pdf.PdfPageOrientation.portrait,
    )..rotate = rotation;
    section.pageSettings.margins.all = 0;
    return section.pages.add();
  }

  static sf_pdf.PdfPage _copyPage(
    sf_pdf.PdfDocument target,
    sf_pdf.PdfPage source,
  ) {
    final page = _addPage(target, source.size, rotation: source.rotation);
    page.graphics.drawPdfTemplate(
      source.createTemplate(),
      Offset.zero,
      source.size,
    );
    return page;
  }

  /// Compiles an Edit Session into raw PDF bytes in memory natively
  static Future<Uint8List> compileSessionBytes({
    required PdfEditSession session,
  }) => Isolate.run(() => _compile(session));

  static Future<Uint8List> _compile(PdfEditSession session) async {
    // Reader annotations must stay on the original pages. Drawing templates
    // into a new document loses form fields, links and the bookmark tree.
    final source = session.originalFile;
    if (session.pages.isNotEmpty &&
        session.pages.indexed.every((entry) {
          final (index, page) = entry;
          return page.originalPageIndex == index + 1 &&
              (page.sourcePdfFile ?? source).path == source.path &&
              page.newImageFilePath == null;
        })) {
      final originalBytes = await source.readAsBytes();
      final doc = sf_pdf.PdfDocument(inputBytes: originalBytes);
      try {
        if (doc.pages.count == session.pages.length) {
          for (final (index, model) in session.pages.indexed) {
            if (model.drawings.isEmpty && model.overlays.isEmpty) continue;
            final page = doc.pages[index];
            _paintAnnotations(page, model);
          }
          final data = Uint8List.fromList(doc.saveSync());
          PdfSaveService.checkStructure(doc, data);
          return data;
        }
      } finally {
        doc.dispose();
      }
    }
    final targetDoc = sf_pdf.PdfDocument();
    final Map<String, sf_pdf.PdfDocument> openedSourceDocs = {};

    try {
      for (final pageModel in session.pages) {
        // A preview is never a committed edit, even after cache eviction.
        final imagePath = pageModel.newImageFilePath;
        if (imagePath != null) {
          final imgBytes = await File(imagePath).readAsBytes();
          final bitmap = sf_pdf.PdfBitmap(imgBytes);
          final newPage = _addPage(
            targetDoc,
            Size(
              pageModel.width > 0 ? pageModel.width : bitmap.width.toDouble(),
              pageModel.height > 0
                  ? pageModel.height
                  : bitmap.height.toDouble(),
            ),
          );
          newPage.graphics.drawImage(
            bitmap,
            Rect.fromLTWH(
              0,
              0,
              newPage.getClientSize().width,
              newPage.getClientSize().height,
            ),
          );
          _drawDrawingsOnPdfPage(
            newPage,
            pageModel.drawings,
            modelWidth: pageModel.width,
            modelHeight: pageModel.height,
          );
          _drawOverlaysOnPdfPage(newPage, pageModel.overlays);
        } else if (pageModel.originalPageIndex != null) {
          // 3. Untouched original PDF page: Native stream import without rasterization!
          final sourceFile = pageModel.sourcePdfFile ?? session.originalFile;
          sf_pdf.PdfDocument? sourceDoc = openedSourceDocs.remove(
            sourceFile.path,
          );
          if (sourceDoc == null) {
            if (openedSourceDocs.length >= 2) {
              openedSourceDocs.remove(openedSourceDocs.keys.first)!.dispose();
            }
            final sourceBytes = await sourceFile.readAsBytes();
            sourceDoc = sf_pdf.PdfDocument(inputBytes: sourceBytes);
          }
          openedSourceDocs[sourceFile.path] = sourceDoc;

          final pageIndex = pageModel.originalPageIndex! - 1;
          if (pageIndex >= 0 && pageIndex < sourceDoc.pages.count) {
            final newPage = _copyPage(targetDoc, sourceDoc.pages[pageIndex]);

            _paintAnnotations(newPage, pageModel);
          } else {
            throw RangeError('Source page ${pageIndex + 1} is unavailable');
          }
        } else {
          // 4. Blank page
          final newPage = _addPage(
            targetDoc,
            Size(
              pageModel.width > 0 ? pageModel.width : 595.0,
              pageModel.height > 0 ? pageModel.height : 842.0,
            ),
          );
          _drawDrawingsOnPdfPage(
            newPage,
            pageModel.drawings,
            modelWidth: pageModel.width,
            modelHeight: pageModel.height,
          );
          _drawOverlaysOnPdfPage(newPage, pageModel.overlays);
        }
      }

      return Uint8List.fromList(targetDoc.saveSync());
    } finally {
      for (final doc in openedSourceDocs.values) {
        doc.dispose();
      }
      targetDoc.dispose();
    }
  }

  // Annotation points are in displayed page coordinates. Undo the PDF's
  // clockwise /Rotate before writing into its unrotated content stream.
  static void _paintAnnotations(sf_pdf.PdfPage page, PdfPageModel model) {
    if (model.drawings.isEmpty && model.overlays.isEmpty) return;
    final size = page.getClientSize();
    final turns = page.rotation.index;
    final visible = turns.isOdd ? size.flipped : size;
    final graphics = page.graphics;
    graphics.save();
    try {
      if (turns != 0) {
        graphics.translateTransform(
          turns == 1 ? 0 : size.width,
          turns == 3 ? 0 : size.height,
        );
        graphics.rotateTransform(-90.0 * turns);
      }
      _drawDrawingsOnPdfPage(
        page,
        model.drawings,
        displaySize: visible,
        modelWidth: model.width,
        modelHeight: model.height,
      );
      _drawOverlaysOnPdfPage(page, model.overlays, displaySize: visible);
    } finally {
      graphics.restore();
    }
  }

  /// Draws freehand pen and highlighter drawings onto a PDF page with correct transparency and coordinate scaling
  static void _drawDrawingsOnPdfPage(
    sf_pdf.PdfPage newPage,
    List<DrawingPath> drawings, {
    Size? displaySize,
    double? modelWidth,
    double? modelHeight,
  }) {
    if (drawings.isEmpty) return;

    final clientW = (displaySize ?? newPage.getClientSize()).width;
    final clientH = (displaySize ?? newPage.getClientSize()).height;
    final scaleX = (modelWidth != null && modelWidth > 0)
        ? clientW / modelWidth
        : 1.0;
    final scaleY = (modelHeight != null && modelHeight > 0)
        ? clientH / modelHeight
        : 1.0;
    final avgScale = (scaleX + scaleY) / 2.0;

    for (final drawing in drawings) {
      if (drawing.points.isEmpty) continue;

      final penColor = sf_pdf.PdfColor(
        (drawing.color.r * 255).round().clamp(0, 255),
        (drawing.color.g * 255).round().clamp(0, 255),
        (drawing.color.b * 255).round().clamp(0, 255),
      );

      final pen = sf_pdf.PdfPen(
        penColor,
        width: drawing.strokeWidth * avgScale,
      );
      pen.lineCap = drawing.isTextHighlight
          ? sf_pdf.PdfLineCap.flat
          : sf_pdf.PdfLineCap.round;
      pen.lineJoin = sf_pdf.PdfLineJoin.round;

      newPage.graphics.save();

      if (drawing.isHighlighter) {
        // Highlighters are semi-transparent (40% opacity matching the canvas preview)
        newPage.graphics.setTransparency(0.4);
      }

      if (drawing.points.length == 1) {
        final brush = sf_pdf.PdfSolidBrush(penColor);
        final pt = Offset(
          drawing.points.first.dx * scaleX,
          drawing.points.first.dy * scaleY,
        );
        final radius = ((drawing.strokeWidth * avgScale) / 2).clamp(1.5, 50.0);
        newPage.graphics.drawEllipse(
          Rect.fromCircle(center: pt, radius: radius),
          brush: brush,
        );
      } else {
        final path = sf_pdf.PdfPath();
        for (int i = 0; i < drawing.points.length - 1; i++) {
          path.addLine(
            Offset(
              drawing.points[i].dx * scaleX,
              drawing.points[i].dy * scaleY,
            ),
            Offset(
              drawing.points[i + 1].dx * scaleX,
              drawing.points[i + 1].dy * scaleY,
            ),
          );
        }
        newPage.graphics.drawPath(path, pen: pen);
      }

      newPage.graphics.restore();
    }
  }

  static void _drawOverlaysOnPdfPage(
    sf_pdf.PdfPage newPage,
    List<EditorOverlayItem> overlays, {
    Size? displaySize,
  }) {
    if (overlays.isEmpty) return;
    final pageW = (displaySize ?? newPage.getClientSize()).width;
    final pageH = (displaySize ?? newPage.getClientSize()).height;

    for (final overlay in overlays) {
      final rect = overlay.bounds(Size(pageW, pageH));
      if (rect.isEmpty) continue;
      newPage.graphics.save();
      if (overlay.opacity < 1.0) {
        newPage.graphics.setTransparency(overlay.opacity.clamp(0.0, 1.0));
      }

      if (overlay.type == ElementType.image) {
        final bytes = overlay.imagePath == null
            ? overlay.imageBytes
            : File(overlay.imagePath!).readAsBytesSync();
        if (bytes == null || bytes.isEmpty) {
          throw const FormatException('The inserted image is missing');
        }
        final bitmap = sf_pdf.PdfBitmap(bytes);
        final fitted = applyBoxFit(
          BoxFit.contain,
          Size(bitmap.width.toDouble(), bitmap.height.toDouble()),
          rect.size,
        );
        newPage.graphics.drawImage(
          bitmap,
          Alignment.center.inscribe(fitted.destination, rect),
        );
      } else if (overlay.type == ElementType.shape) {
        final g = newPage.graphics;
        final path = sf_pdf.PdfPath();
        Offset point(double x, double y) => rect.topLeft + Offset(x, y);
        late Offset current;
        ShapeOutline(
          moveTo: (x, y) {
            path.startFigure();
            current = point(x, y);
          },
          lineTo: (x, y) {
            final next = point(x, y);
            path.addLine(current, next);
            current = next;
          },
          cubicTo: (x1, y1, x2, y2, x3, y3) {
            final next = point(x3, y3);
            path.addBezier(current, point(x1, y1), point(x2, y2), next);
            current = next;
          },
          close: path.closeFigure,
        ).trace(overlay.shapeType, rect.size);

        sf_pdf.PdfColor rgb(Color color) => sf_pdf.PdfColor(
          (color.r * 255).round(),
          (color.g * 255).round(),
          (color.b * 255).round(),
        );
        if (overlay.isFilled &&
            overlay.fillColor.a > 0 &&
            ShapeOutline.canFill(overlay.shapeType)) {
          g.save();
          g.setTransparency(
            (overlay.opacity * overlay.fillColor.a).clamp(0.0, 1.0),
          );
          g.drawPath(path, brush: sf_pdf.PdfSolidBrush(rgb(overlay.fillColor)));
          g.restore();
        }
        if (overlay.strokeWidth > 0 && overlay.strokeColor.a > 0) {
          final pen =
              sf_pdf.PdfPen(
                  rgb(overlay.strokeColor),
                  width: overlay.strokeWidth,
                )
                ..lineCap = sf_pdf.PdfLineCap.round
                ..lineJoin = sf_pdf.PdfLineJoin.round;
          g.setTransparency(
            (overlay.opacity * overlay.strokeColor.a).clamp(0.0, 1.0),
          );
          g.drawPath(path, pen: pen);
        }
      } else if (overlay.type == ElementType.text && overlay.text.isNotEmpty) {
        final textPdfColor = sf_pdf.PdfColor(
          (overlay.textColor.r * 255).round().clamp(0, 255),
          (overlay.textColor.g * 255).round().clamp(0, 255),
          (overlay.textColor.b * 255).round().clamp(0, 255),
        );
        final fontStyle = overlay.isBold
            ? sf_pdf.PdfFontStyle.bold
            : overlay.isItalic
            ? sf_pdf.PdfFontStyle.italic
            : sf_pdf.PdfFontStyle.regular;
        final font = sf_pdf.PdfStandardFont(
          sf_pdf.PdfFontFamily.helvetica,
          overlay.fontSize > 0 ? overlay.fontSize : 14.0,
          style: fontStyle,
        );
        final brush = sf_pdf.PdfSolidBrush(textPdfColor);

        if (overlay.backgroundColor != null &&
            overlay.backgroundColor != Colors.transparent) {
          final bgPdfColor = sf_pdf.PdfColor(
            (overlay.backgroundColor!.r * 255).round().clamp(0, 255),
            (overlay.backgroundColor!.g * 255).round().clamp(0, 255),
            (overlay.backgroundColor!.b * 255).round().clamp(0, 255),
          );
          newPage.graphics.drawRectangle(
            brush: sf_pdf.PdfSolidBrush(bgPdfColor),
            bounds: rect,
          );
        }

        newPage.graphics.drawString(
          overlay.text,
          font,
          brush: brush,
          bounds: rect,
          format: sf_pdf.PdfStringFormat(
            alignment: sf_pdf.PdfTextAlignment.center,
            lineAlignment: sf_pdf.PdfVerticalAlignment.middle,
          ),
        );
      }
      newPage.graphics.restore();
    }
  }

  /// Merges multiple PDF files natively into a single PDF without rasterization
  static Future<File> mergePdfs({
    required List<File> pdfFiles,
    String? safDirectoryUri,
    String? outputName,
  }) async {
    final inputs = List<File>.unmodifiable(pdfFiles);
    if (inputs.length < 2) throw ArgumentError('Select at least two PDFs.');
    for (final file in inputs) {
      if (!await file.exists()) {
        throw FileSystemException('Missing merge input', file.path);
      }
    }

    final docBytes = await Isolate.run(() async {
      final targetDoc = sf_pdf.PdfDocument();
      try {
        for (final file in inputs) {
          final sourceDoc = sf_pdf.PdfDocument(
            inputBytes: await file.readAsBytes(),
          );
          try {
            if (sourceDoc.pages.count == 0) {
              throw FormatException('Empty PDF: ${file.path}');
            }
            for (int i = 0; i < sourceDoc.pages.count; i++) {
              _copyPage(targetDoc, sourceDoc.pages[i]);
            }
          } finally {
            sourceDoc.dispose();
          }
        }

        return Uint8List.fromList(targetDoc.saveSync());
      } finally {
        targetDoc.dispose();
      }
    });
    // Save locally to PDFHawk storage folder
    final name =
        outputName ?? 'merged_${DateTime.now().millisecondsSinceEpoch}.pdf';
    final localOutputFile = await StorageService.saveExportedFile(
      fileName: name,
      bytes: docBytes,
    );

    // Save to SAF directory
    if (safDirectoryUri != null) {
      try {
        final treeUri = Uri.parse(
          makeUriString(path: safDirectoryUri, isTreeUri: true),
        );
        await createFileAsBytes(
          treeUri,
          mimeType: 'application/pdf',
          displayName: name,
          content: docBytes,
        );
      } catch (e) {
        debugPrint("Failed to write merged PDF to SAF: $e");
      }
    }

    return localOutputFile;
  }

  /// Splits a PDF file into multiple PDF files natively without rasterization
  static Future<List<File>> splitPdf({
    required File pdfFile,
    required List<List<int>> ranges,
    String? safDirectoryUri,
    String? baseFileName,
  }) async {
    final folder = await StorageService.getEffectivePdfSaveDirectory(
      ensureExists: false,
    );
    final outputFiles = await Isolate.run(() async {
      final fileBytes = await pdfFile.readAsBytes();
      final sourceDoc = sf_pdf.PdfDocument(inputBytes: fileBytes);
      final List<File> outputFiles = [];
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fallbackBaseName = p.basenameWithoutExtension(pdfFile.path);
      final baseName = (baseFileName != null && baseFileName.trim().isNotEmpty)
          ? baseFileName.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          : fallbackBaseName;

      try {
        if (ranges.isEmpty) throw ArgumentError('Select pages to split.');
        for (final range in ranges) {
          if (range.length != 2 ||
              range.first < 1 ||
              range.last > sourceDoc.pages.count ||
              range.first > range.last) {
            throw ArgumentError('Invalid PDF page range: $range');
          }
        }
        for (int partIdx = 0; partIdx < ranges.length; partIdx++) {
          final range = ranges[partIdx];
          final targetDoc = sf_pdf.PdfDocument();
          final Uint8List docBytes;
          try {
            for (int i = range.first - 1; i < range.last; i++) {
              _copyPage(targetDoc, sourceDoc.pages[i]);
            }
            docBytes = Uint8List.fromList(targetDoc.saveSync());
          } finally {
            targetDoc.dispose();
          }

          final name = "${baseName}_Part_${partIdx + 1}_$timestamp.pdf";
          final localOutputFile = await StorageService.saveExportedFile(
            customDirectoryPath: folder.path,
            fileName: name,
            bytes: docBytes,
          );

          outputFiles.add(localOutputFile);
        }
      } finally {
        sourceDoc.dispose();
      }

      return outputFiles;
    });
    if (safDirectoryUri != null) {
      for (final file in outputFiles) {
        try {
          final treeUri = Uri.parse(
            makeUriString(path: safDirectoryUri, isTreeUri: true),
          );
          await createFileAsBytes(
            treeUri,
            mimeType: 'application/pdf',
            displayName: p.basename(file.path),
            content: await file.readAsBytes(),
          );
        } catch (e) {
          debugPrint('Failed to write split PDF to SAF: $e');
        }
      }
    }
    // Add split files to Hive recent files list
    try {
      final box = Hive.box('pdfhawk_box');
      List<String> recentList = List<String>.from(
        box.get('recent_files') ?? [],
      );
      for (final f in outputFiles) {
        recentList.remove(f.path);
        recentList.insert(0, f.path);
      }
      if (recentList.length > 50) {
        recentList = recentList.sublist(0, 50);
      }
      await box.put('recent_files', recentList);
    } catch (_) {}

    return outputFiles;
  }

  /// Compresses a PDF or Image file according to the desired quality percentage (1-100).
  /// Returns null without creating a copy if compression saves no space.
  static Future<File?> compressPdfOrImageFile({
    required File inputFile,
    int quality = 60,
    String? safDirectoryUri,
  }) async {
    final originalSize = await inputFile.length();

    final path = inputFile.path.toLowerCase();
    final isPdf = path.endsWith('.pdf');
    final isImage =
        path.endsWith('.jpg') ||
        path.endsWith('.jpeg') ||
        path.endsWith('.png') ||
        path.endsWith('.webp');

    if (!isPdf && !isImage) throw const FormatException('Unsupported format');

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final baseName = p.basenameWithoutExtension(inputFile.path);

    if (isPdf) {
      final compressedBytes = await Isolate.run(() async {
        final document = sf_pdf.PdfDocument(
          inputBytes: await inputFile.readAsBytes(),
        );
        try {
          document.fileStructure.incrementalUpdate = false;
          document.compressionLevel = sf_pdf.PdfCompressionLevel.best;
          return Uint8List.fromList(document.saveSync());
        } finally {
          document.dispose();
        }
      });

      if (compressedBytes.length >= originalSize) return null;
      final outName = "compressed_${baseName}_$timestamp.pdf";
      final outputFile = await StorageService.saveExportedFile(
        fileName: outName,
        bytes: compressedBytes,
      );

      if (safDirectoryUri != null) {
        try {
          final treeUri = Uri.parse(
            makeUriString(path: safDirectoryUri, isTreeUri: true),
          );
          await createFileAsBytes(
            treeUri,
            mimeType: 'application/pdf',
            displayName: outName,
            content: compressedBytes,
          );
        } catch (e) {
          debugPrint("Failed to save compressed PDF to SAF: $e");
        }
      }

      try {
        final box = Hive.box('pdfhawk_box');
        List<String> recentList = List<String>.from(
          box.get('recent_files') ?? [],
        );
        recentList.remove(outputFile.path);
        recentList.insert(0, outputFile.path);
        if (recentList.length > 50) recentList = recentList.sublist(0, 50);
        await box.put('recent_files', recentList);
      } catch (_) {}

      return outputFile;
    } else {
      final compressedBytes = await Isolate.run(() async {
        final decoded = img.decodeImage(await inputFile.readAsBytes());
        return decoded == null
            ? null
            : img.encodeJpg(decoded, quality: quality);
      });
      if (compressedBytes == null) {
        throw const FormatException('Unreadable image');
      }
      if (compressedBytes.length >= originalSize) return null;
      final ext = path.endsWith('.png') || path.endsWith('.webp')
          ? 'jpg'
          : path.split('.').last;
      final outName = "compressed_${baseName}_$timestamp.$ext";

      final outputFile = await StorageService.saveExportedFile(
        fileName: outName,
        bytes: compressedBytes,
      );

      return outputFile;
    }
  }
}
