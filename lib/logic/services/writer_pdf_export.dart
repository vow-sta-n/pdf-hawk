/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_quill/quill_delta.dart';
import 'package:pdf/pdf.dart' as pdf_types;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfhawk/data/models/writer_document_model.dart';
import 'package:pdfhawk/data/models/writer_layout.dart';
import 'package:pdfhawk/data/models/writer_element.dart';
import 'package:pdfhawk/data/res/enum.dart';

class WriterPdfExport {
  final WriterDocumentModel _document;
  late final _defaultInk =
      Color(
            int.parse(_document.pageColorHex ?? 'ffffffff', radix: 16),
          ).computeLuminance() <
          0.5
      ? pdf_types.PdfColor.fromInt(0xfff9fafb)
      : pdf_types.PdfColor.fromInt(0xff111827);
  final List<pw.Font> _fallbacks;
  late final pw.Context _context;
  WriterPdfExport._(this._document, this._fallbacks);

  static Future<Uint8List> compile(WriterDocumentModel document) async {
    final latin = await rootBundle.load('assets/fonts/ui/Inter-Regular.ttf');
    final japanese = await rootBundle.load(
      'assets/fonts/ui/BIZUDPGothic-Regular.ttf',
    );
    return Isolate.run(
      () => WriterPdfExport._(document, [
        pw.Font.ttf(latin),
        pw.Font.ttf(japanese),
      ])._build(),
    );
  }

  void _checkGlyphs(String text) {
    for (final rune in text.runes.toSet()) {
      if (rune <= 255) continue;
      if (!_fallbacks.any((font) {
        final pdfFont = font.getFont(_context) as pdf_types.PdfTtfFont;
        return (pdfFont.font.charToGlyphIndexMap[rune] ?? 0) != 0;
      })) {
        throw FormatException(
          'No PDF font for U+${rune.toRadixString(16).toUpperCase()}',
        );
      }
    }
  }

  pw.MemoryImage _image(String? path) {
    if (path == null || !File(path).existsSync()) {
      throw const FormatException(
        'A document image is missing. Replace it before exporting.',
      );
    }
    try {
      final bytes = File(path).readAsBytesSync();
      if (img.decodeImage(bytes) == null) throw const FormatException();
      return pw.MemoryImage(bytes);
    } catch (_) {
      throw FormatException(
        'Cannot read image ${File(path).uri.pathSegments.last}. Replace it before exporting.',
      );
    }
  }

  Future<Uint8List> _build() async {
    final pdf = pw.Document();
    _context = pw.Context(document: pdf.document);
    final layout = WriterLayout(_document.pageWidth, _document.pageHeight);
    final pdfPageFormat = pdf_types.PdfPageFormat(layout.width, layout.height);
    final layers = <int, List<WriterElement>>{};
    for (final element in _document.overlays) {
      (layers[layout.pageOf(element.y)] ??= []).add(element);
    }

    final double marginTopPdf = _document.marginTop ?? 36.0;
    final double marginBottomPdf = _document.marginBottom ?? 36.0;
    final double marginLeftPdf = _document.marginLeft ?? 36.0;
    final double marginRightPdf = _document.marginRight ?? 36.0;

    final pdfPageTheme = pw.PageTheme(
      pageFormat: pdfPageFormat,
      margin: pw.EdgeInsets.only(
        left: marginLeftPdf,
        right: marginRightPdf,
        top: marginTopPdf,
        bottom: marginBottomPdf,
      ),
      buildForeground: (context) {
        final elements = layers[context.pageNumber - 1];
        if (elements == null) return pw.SizedBox();
        return pw.FullPage(
          ignoreMargins: true,
          child: pw.Stack(
            children: [
              for (final el in elements) _positionedOverlay(el, layout),
            ],
          ),
        );
      },
      buildBackground: (pw.Context context) {
        if (_document.pageColorHex != null) {
          return pw.FullPage(
            ignoreMargins: true,
            child: pw.Container(
              color: pdf_types.PdfColor.fromInt(
                int.parse(_document.pageColorHex!, radix: 16),
              ),
            ),
          );
        }
        return pw.SizedBox();
      },
    );

    final List<pw.Widget> multiPageContent =
        _compileQuillDeltaToMultiPageWidgets(_document.quillDeltaJson);

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pdfPageTheme,
        maxPages: WriterLayout.maxPages,
        header: (pw.Context context) {
          return pw.SizedBox(height: 4);
        },
        footer: (pw.Context context) {
          return pw.Container(
            alignment: pw.Alignment.centerRight,
            margin: const pw.EdgeInsets.only(top: 8),
            child: pw.Text(
              "Page ${context.pageNumber} of ${context.pagesCount}",
              style: const pw.TextStyle(
                fontSize: 9,
                color: pdf_types.PdfColors.grey600,
              ),
            ),
          );
        },
        build: (pw.Context context) => multiPageContent,
      ),
    );

    // Preserve overlay-only sheets past the end of the text.
    for (final page in layers.keys) {
      while (pdf.document.pdfPageList.pages.length <= page) {
        pdf.addPage(
          pw.Page(pageTheme: pdfPageTheme, build: (_) => pw.SizedBox()),
        );
      }
    }
    return pdf.save();
  }

  List<pw.Widget> _compileQuillDeltaToMultiPageWidgets(String deltaJson) {
    final List<pw.Widget> widgets = [];
    final list = jsonDecode(deltaJson) as List;
    final delta = Delta.fromJson(list);
    final lines = _splitDeltaIntoLines(delta);

    int orderedListCounter = 1;

    for (int lineIndex = 0; lineIndex < lines.length; lineIndex++) {
      final line = lines[lineIndex];
      bool isEmbed = false;
      pw.Widget? embedWidget;

      for (var op in line.ops) {
        if (op.data is Map) {
          final dataMap = op.data as Map;
          if (dataMap.containsKey('image')) {
            final imagePath = dataMap['image'] as String;
            final pdfImage = _image(imagePath);
            isEmbed = true;
            embedWidget = pw.Center(
              child: pw.Container(
                margin: const pw.EdgeInsets.symmetric(vertical: 8),
                child: pw.Image(
                  pdfImage,
                  width: 260,
                  height: 200,
                  fit: pw.BoxFit.contain,
                ),
              ),
            );
          } else if (dataMap.containsKey('shape')) {
            try {
              final value = dataMap['shape'] as String;
              final shapeData = jsonDecode(value) as Map<String, dynamic>;
              final shapeStr = shapeData['shapeType'] as String? ?? 'rectangle';
              final fillColorVal = shapeData['fillColor'] as int?;
              final borderColorVal = shapeData['borderColor'] as int?;
              final borderWidth = (shapeData['borderWidth'] as num? ?? 1.0)
                  .toDouble();
              final w = (shapeData['width'] as num? ?? 100.0).toDouble();
              final h = (shapeData['height'] as num? ?? 60.0).toDouble();

              final fillColor = fillColorVal != null
                  ? pdf_types.PdfColor.fromInt(fillColorVal)
                  : null;
              final borderColor = borderColorVal != null
                  ? pdf_types.PdfColor.fromInt(borderColorVal)
                  : pdf_types.PdfColors.black;

              isEmbed = true;

              pw.Widget shapePdfWidget;
              if (shapeStr == 'circle') {
                shapePdfWidget = pw.Container(
                  width: w,
                  height: h,
                  decoration: pw.BoxDecoration(
                    shape: pw.BoxShape.circle,
                    color: fillColor,
                    border: pw.Border.all(
                      color: borderColor,
                      width: borderWidth,
                    ),
                  ),
                );
              } else if (shapeStr == 'oval') {
                shapePdfWidget = pw.Container(
                  width: w,
                  height: h,
                  decoration: pw.BoxDecoration(
                    borderRadius: pw.BorderRadius.all(
                      pw.Radius.elliptical(w / 2, h / 2),
                    ),
                    color: fillColor,
                    border: pw.Border.all(
                      color: borderColor,
                      width: borderWidth,
                    ),
                  ),
                );
              } else {
                shapePdfWidget = pw.Container(
                  width: w,
                  height: h,
                  decoration: pw.BoxDecoration(
                    color: fillColor,
                    border: pw.Border.all(
                      color: borderColor,
                      width: borderWidth,
                    ),
                  ),
                );
              }

              embedWidget = pw.Center(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 8),
                  child: shapePdfWidget,
                ),
              );
            } catch (e) {
              throw FormatException("Invalid shape in document: $e");
            }
          } else {
            throw const FormatException('Unsupported embedded content');
          }
          if (isEmbed) break;
        }
      }

      if (isEmbed && embedWidget != null) {
        widgets.add(embedWidget);
        orderedListCounter = 1;
        continue;
      }

      final lineAttr = line.attributes;
      final header = lineAttr?['header'];
      final listAttr = lineAttr?['list'];
      final blockquote = lineAttr?['blockquote'] == true;
      final codeBlock = lineAttr?['code-block'] == true;
      final alignAttr = lineAttr?['align'] as String?;

      pw.TextAlign textAlign = pw.TextAlign.left;
      if (alignAttr == 'center') {
        textAlign = pw.TextAlign.center;
      } else if (alignAttr == 'right') {
        textAlign = pw.TextAlign.right;
      } else if (alignAttr == 'justify') {
        textAlign = pw.TextAlign.justify;
      }

      double baseFontSize = 11.0;
      pw.Font baseFont = pw.Font.helvetica();
      bool isHeaderBold = false;

      if (header == 1) {
        baseFontSize = 20.0;
        baseFont = pw.Font.helveticaBold();
        isHeaderBold = true;
      } else if (header == 2) {
        baseFontSize = 16.0;
        baseFont = pw.Font.helveticaBold();
        isHeaderBold = true;
      } else if (header == 3) {
        baseFontSize = 13.0;
        baseFont = pw.Font.helveticaBold();
        isHeaderBold = true;
      }

      final children = <pw.InlineSpan>[];

      for (var op in line.ops) {
        if (op.data is! String) continue;
        final text = op.data as String;
        if (text == '\n') continue;

        final attr = op.attributes;
        final bold = attr?['bold'] == true || isHeaderBold;
        final italic = attr?['italic'] == true;
        final underline = attr?['underline'] == true;
        final strike = attr?['strike'] == true;
        final colorHex = attr?['color'] as String?;
        final backgroundHex = attr?['background'] as String?;
        final fontName = attr?['font'] as String?;

        pw.Font currentFont;
        final fontNameLower = fontName?.toLowerCase();
        if (codeBlock ||
            (fontNameLower != null &&
                (fontNameLower.contains('courier') ||
                    fontNameLower.contains('mono') ||
                    fontNameLower.contains('consolas')))) {
          if (bold && italic) {
            currentFont = pw.Font.courierBoldOblique();
          } else if (bold) {
            currentFont = pw.Font.courierBold();
          } else if (italic) {
            currentFont = pw.Font.courierOblique();
          } else {
            currentFont = pw.Font.courier();
          }
        } else if (fontNameLower != null &&
            (fontNameLower.contains('times') ||
                fontNameLower.contains('serif') ||
                fontNameLower.contains('georgia') ||
                fontNameLower.contains('playfair') ||
                fontNameLower.contains('lora'))) {
          if (bold && italic) {
            currentFont = pw.Font.timesBoldItalic();
          } else if (bold) {
            currentFont = pw.Font.timesBold();
          } else if (italic) {
            currentFont = pw.Font.timesItalic();
          } else {
            currentFont = pw.Font.times();
          }
        } else {
          if (bold && italic) {
            currentFont = pw.Font.helveticaBoldOblique();
          } else if (bold) {
            currentFont = pw.Font.helveticaBold();
          } else if (italic) {
            currentFont = pw.Font.helveticaOblique();
          } else {
            currentFont = isHeaderBold ? pw.Font.helveticaBold() : baseFont;
          }
        }

        pdf_types.PdfColor textColor = _defaultInk;
        if (colorHex != null) {
          try {
            textColor = pdf_types.PdfColor.fromHex(colorHex);
          } catch (_) {}
        }

        pw.BoxDecoration? bg;
        if (backgroundHex != null) {
          try {
            bg = pw.BoxDecoration(
              color: pdf_types.PdfColor.fromHex(backgroundHex),
            );
          } catch (_) {}
        }

        double currentFontSize = baseFontSize;
        if (attr != null && attr.containsKey('size')) {
          final sizeVal = attr['size'];
          if (sizeVal is num) {
            currentFontSize = sizeVal.toDouble();
          } else if (sizeVal is String) {
            final parsedNum = double.tryParse(sizeVal);
            if (parsedNum != null) {
              currentFontSize = parsedNum;
            } else if (sizeVal == 'small') {
              currentFontSize = 8.5;
            } else if (sizeVal == 'large') {
              currentFontSize = 16.0;
            } else if (sizeVal == 'huge') {
              currentFontSize = 22.0;
            }
          }
        }

        _checkGlyphs(text);
        final spanStyle = pw.TextStyle(
          fontFallback: _fallbacks,
          font: currentFont,
          fontSize: currentFontSize,
          fontStyle: italic ? pw.FontStyle.italic : pw.FontStyle.normal,
          decoration: pw.TextDecoration.combine([
            if (underline) pw.TextDecoration.underline,
            if (strike) pw.TextDecoration.lineThrough,
          ]),
          color: textColor,
          background: bg,
        );

        children.add(pw.TextSpan(text: text, style: spanStyle));
      }

      if (children.isEmpty) {
        // Empty newline line
        widgets.add(pw.SizedBox(height: baseFontSize * 1.2));
        orderedListCounter = 1;
        continue;
      }

      // An inline marker lets a list item span pages with its paragraph.
      final isList = listAttr == 'bullet' || listAttr == 'ordered';
      if (isList) {
        final ordered = listAttr == 'ordered';
        if (!ordered) orderedListCounter = 1;
        children.insert(
          0,
          pw.TextSpan(
            text: ordered ? '${orderedListCounter++}.   ' : '\u2022   ',
            style: pw.TextStyle(
              fontSize: baseFontSize,
              fontFallback: _fallbacks,
            ),
          ),
        );
      } else {
        orderedListCounter = 1;
      }
      pw.Widget lineWidget = pw.RichText(
        overflow: pw.TextOverflow.span,
        textAlign: textAlign,
        text: pw.TextSpan(children: children),
      );

      if (blockquote) {
        lineWidget = pw.Container(
          margin: const pw.EdgeInsets.symmetric(vertical: 4),
          padding: const pw.EdgeInsets.only(
            left: 12,
            top: 4,
            bottom: 4,
            right: 8,
          ),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              left: pw.BorderSide(
                color: pdf_types.PdfColors.blueGrey400,
                width: 3,
              ),
            ),
            color: pdf_types.PdfColor(0.96, 0.96, 0.98),
          ),
          child: lineWidget,
        );
      } else if (codeBlock) {
        lineWidget = pw.Container(
          width: double.infinity,
          margin: const pw.EdgeInsets.symmetric(vertical: 3),
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: const pw.BoxDecoration(
            color: pdf_types.PdfColor(0.94, 0.94, 0.96),
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
          ),
          child: lineWidget,
        );
      }

      double spaceBefore = 0.0;
      double spaceAfter = header != null ? 6.0 : 3.0;
      final spaceBeforeVal = lineAttr?['spaceBefore'] as num?;
      final spaceAfterVal = lineAttr?['spaceAfter'] as num?;
      if (spaceBeforeVal != null) spaceBefore = spaceBeforeVal.toDouble();
      if (spaceAfterVal != null) spaceAfter = spaceAfterVal.toDouble();

      widgets.add(
        pw.Padding(
          padding: pw.EdgeInsets.only(
            left: isList ? 12 : 0,
            top: spaceBefore,
            bottom: spaceAfter,
          ),
          child: lineWidget,
        ),
      );
    }
    if (widgets.isEmpty) {
      widgets.add(pw.Text(""));
    }

    return widgets;
  }

  List<_DeltaLine> _splitDeltaIntoLines(Delta delta) {
    final List<_DeltaLine> lines = [];
    List<Operation> currentOps = [];

    for (var op in delta.toList()) {
      if (op.data is String) {
        final text = op.data as String;
        if (text.contains('\n')) {
          final parts = text.split('\n');
          for (int i = 0; i < parts.length; i++) {
            if (parts[i].isNotEmpty) {
              currentOps.add(Operation.insert(parts[i], op.attributes));
            }
            if (i < parts.length - 1) {
              lines.add(
                _DeltaLine(
                  ops: List.from(currentOps),
                  attributes: op.attributes,
                ),
              );
              currentOps.clear();
            }
          }
        } else {
          currentOps.add(op);
        }
      } else {
        // A line may contain text either side of an image or multiple embeds.
        if (currentOps.isNotEmpty) {
          lines.add(_DeltaLine(ops: List.of(currentOps), attributes: null));
          currentOps.clear();
        }
        lines.add(_DeltaLine(ops: [op], attributes: op.attributes));
      }
    }

    if (currentOps.isNotEmpty) {
      lines.add(_DeltaLine(ops: List.from(currentOps), attributes: null));
    }

    return lines;
  }

  pw.Widget _positionedOverlay(WriterElement el, WriterLayout layout) {
    final rect = layout.onPage(el);
    return pw.Positioned(
      left: rect.left,
      top: rect.top,
      child: pw.SizedBox(
        width: rect.width,
        height: rect.height,
        child: _buildPdfElementWidget(el, rect.width, rect.height),
      ),
    );
  }

  pw.Widget _buildPdfElementWidget(
    WriterElement el,
    double width,
    double height,
  ) {
    if (el.type == ElementType.image) {
      final img = _image(el.imagePath);
      final crop = WriterLayout.imageRect(el, width, height);
      final imageWidget = pw.Stack(
        overflow: pw.Overflow.clip,
        children: [
          pw.Positioned(
            left: crop.left,
            top: crop.top,
            child: pw.SizedBox(
              width: crop.width,
              height: crop.height,
              child: pw.Image(img, fit: pw.BoxFit.cover),
            ),
          ),
        ],
      );
      if (el.rotation != 0) {
        return pw.Transform.rotate(
          angle: -el.rotation * 3.141592653589793 / 180,
          child: imageWidget,
        );
      }
      return imageWidget;
    } else if (el.type == ElementType.shape && el.shapeType != null) {
      final fillColor = el.fillColorValue != null
          ? pdf_types.PdfColor.fromInt(el.fillColorValue!)
          : const pdf_types.PdfColor(0, 0, 0, 0);
      final borderColor = el.borderColorValue != null
          ? pdf_types.PdfColor.fromInt(el.borderColorValue!)
          : pdf_types.PdfColors.black;

      final circle = el.shapeType == ShapeType.circle;
      final side = width < height ? width : height;
      final w = circle ? side : width, h = circle ? side : height;
      return pw.Center(
        child: pw.Container(
          width: w,
          height: h,
          decoration: pw.BoxDecoration(
            color: fillColor,
            borderRadius: el.shapeType == ShapeType.rectangle
                ? null
                : pw.BorderRadius.all(pw.Radius.elliptical(w / 2, h / 2)),
            border: el.borderWidth > 0
                ? pw.Border.all(color: borderColor, width: el.borderWidth)
                : null,
          ),
        ),
      );
    }
    return pw.SizedBox();
  }

  // --- DIALOGS ---
}

class _DeltaLine {
  final List<Operation> ops;
  final Map<String, dynamic>? attributes;
  _DeltaLine({required this.ops, this.attributes});
}
