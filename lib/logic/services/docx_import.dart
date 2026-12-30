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
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_quill/quill_delta.dart';

class DocxImport {
  static Future<String> read(File file) => Isolate.run(() => _parse(file));

  static String _parse(File sourceFile) {
    final delta = Delta();
    double? pageWidth;
    double? pageHeight;
    double? marginTop;
    double? marginBottom;
    double? marginLeft;
    double? marginRight;

    try {
      final bytes = sourceFile.readAsBytesSync();
      final archive = ZipDecoder().decodeBytes(bytes);
      final docFile = archive.findFile('word/document.xml');
      if (docFile == null) return "[]";

      final xmlContent = utf8.decode(docFile.content as List<int>);

      // Extract page size and margins
      final pgSzRegExp = RegExp(r'<w:pgSz\b[^>]*>');
      final pgMarRegExp = RegExp(r'<w:pgMar\b[^>]*>');

      final wRegExp = RegExp(r'w:w="([^"]*)"');
      final hRegExp = RegExp(r'w:h="([^"]*)"');
      final topRegExp = RegExp(r'w:top="([^"]*)"');
      final bottomRegExp = RegExp(r'w:bottom="([^"]*)"');
      final leftRegExp = RegExp(r'w:left="([^"]*)"');
      final rightRegExp = RegExp(r'w:right="([^"]*)"');

      final pgSzMatch = pgSzRegExp.firstMatch(xmlContent);
      if (pgSzMatch != null) {
        final tag = pgSzMatch.group(0) ?? '';
        final wMatch = wRegExp.firstMatch(tag);
        final hMatch = hRegExp.firstMatch(tag);
        if (wMatch != null) {
          final val = double.tryParse(wMatch.group(1) ?? '');
          if (val != null) pageWidth = val / 20.0;
        }
        if (hMatch != null) {
          final val = double.tryParse(hMatch.group(1) ?? '');
          if (val != null) pageHeight = val / 20.0;
        }
      }

      final pgMarMatch = pgMarRegExp.firstMatch(xmlContent);
      if (pgMarMatch != null) {
        final tag = pgMarMatch.group(0) ?? '';
        final topM = topRegExp.firstMatch(tag);
        final bottomM = bottomRegExp.firstMatch(tag);
        final leftM = leftRegExp.firstMatch(tag);
        final rightM = rightRegExp.firstMatch(tag);

        if (topM != null) {
          final val = double.tryParse(topM.group(1) ?? '');
          if (val != null) marginTop = val / 20.0;
        }
        if (bottomM != null) {
          final val = double.tryParse(bottomM.group(1) ?? '');
          if (val != null) marginBottom = val / 20.0;
        }
        if (leftM != null) {
          final val = double.tryParse(leftM.group(1) ?? '');
          if (val != null) marginLeft = val / 20.0;
        }
        if (rightM != null) {
          final val = double.tryParse(rightM.group(1) ?? '');
          if (val != null) marginRight = val / 20.0;
        }
      }

      final pRegExp = RegExp(r'<w:p\b[^>]*>(.*?)</w:p>', dotAll: true);
      final rRegExp = RegExp(r'<w:r\b[^>]*>(.*?)</w:r>', dotAll: true);
      final rPrRegExp = RegExp(r'<w:rPr\b[^>]*>(.*?)</w:rPr>', dotAll: true);
      final tRegExp = RegExp(r'<w:t\b[^>]*>(.*?)</w:t>', dotAll: true);
      final pPrRegExp = RegExp(r'<w:pPr\b[^>]*>(.*?)</w:pPr>', dotAll: true);
      final pStyleRegExp = RegExp(r'<w:pStyle\b[^>]*w:val="([^"]*)"');
      final colorRegExp = RegExp(r'<w:color\b[^>]*w:val="([^"]*)"');
      final spacingRegExp = RegExp(r'<w:spacing\b[^>]*/?>');
      final beforeRegExp = RegExp(r'w:before="([^"]*)"');
      final afterRegExp = RegExp(r'w:after="([^"]*)"');
      final szRegExp = RegExp(r'<w:sz\b[^>]*w:val="([^"]*)"');
      final rFontsRegExp = RegExp(
        r'<w:rFonts\b[^>]*w:(?:ascii|hAnsi)="([^"]*)"',
      );

      for (final pMatch in pRegExp.allMatches(xmlContent)) {
        final pBody = pMatch.group(1) ?? '';

        // Check paragraph properties for headers and spacing
        int? headerLevel;
        double? spaceBefore;
        double? spaceAfter;
        final pPrMatch = pPrRegExp.firstMatch(pBody);
        if (pPrMatch != null) {
          final pPrBody = pPrMatch.group(1) ?? '';
          final styleMatch = pStyleRegExp.firstMatch(pPrBody);
          if (styleMatch != null) {
            final styleVal = styleMatch.group(1)?.toLowerCase() ?? '';
            if (styleVal.contains('heading1') ||
                styleVal == 'heading 1' ||
                styleVal == 'h1') {
              headerLevel = 1;
            } else if (styleVal.contains('heading2') ||
                styleVal == 'heading 2' ||
                styleVal == 'h2') {
              headerLevel = 2;
            } else if (styleVal.contains('heading3') ||
                styleVal == 'heading 3' ||
                styleVal == 'h3') {
              headerLevel = 3;
            }
          }
          final spacingMatch = spacingRegExp.firstMatch(pPrBody);
          if (spacingMatch != null) {
            final spacingTag = spacingMatch.group(0) ?? '';
            final beforeMatch = beforeRegExp.firstMatch(spacingTag);
            if (beforeMatch != null) {
              final beforeVal = double.tryParse(beforeMatch.group(1) ?? '');
              if (beforeVal != null) {
                spaceBefore = beforeVal / 20.0;
              }
            }
            final afterMatch = afterRegExp.firstMatch(spacingTag);
            if (afterMatch != null) {
              final afterVal = double.tryParse(afterMatch.group(1) ?? '');
              if (afterVal != null) {
                spaceAfter = afterVal / 20.0;
              }
            }
          }
        }

        bool hasContent = false;
        for (final rMatch in rRegExp.allMatches(pBody)) {
          final rBody = rMatch.group(1) ?? '';

          // Parse run properties
          final attrs = <String, dynamic>{};
          final rPrMatch = rPrRegExp.firstMatch(rBody);
          if (rPrMatch != null) {
            final rPrBody = rPrMatch.group(1) ?? '';

            if (rPrBody.contains('<w:b/>') ||
                rPrBody.contains('<w:b ') ||
                rPrBody.contains('<w:bCs/>') ||
                rPrBody.contains('<w:bCs ')) {
              attrs['bold'] = true;
            }
            if (rPrBody.contains('<w:i/>') ||
                rPrBody.contains('<w:i ') ||
                rPrBody.contains('<w:iCs/>') ||
                rPrBody.contains('<w:iCs ')) {
              attrs['italic'] = true;
            }
            if (rPrBody.contains('<w:u ') || rPrBody.contains('<w:u/>')) {
              attrs['underline'] = true;
            }
            if (rPrBody.contains('<w:strike') ||
                rPrBody.contains('<w:dstrike')) {
              attrs['strike'] = true;
            }
            final colorMatch = colorRegExp.firstMatch(rPrBody);
            if (colorMatch != null) {
              final colorVal = colorMatch.group(1);
              if (colorVal != null && colorVal.length == 6) {
                attrs['color'] = '#$colorVal';
              }
            }
            final fontMatch = rFontsRegExp.firstMatch(rPrBody);
            if (fontMatch != null) {
              final fontVal = fontMatch.group(1);
              if (fontVal != null && fontVal.isNotEmpty) {
                attrs['font'] = fontVal;
              }
            }
            final szMatch = szRegExp.firstMatch(rPrBody);
            if (szMatch != null) {
              final szVal = double.tryParse(szMatch.group(1) ?? '');
              if (szVal != null) {
                attrs['size'] = (szVal / 2.0).toString();
              }
            }
          }

          // Extract text inside the run
          final tBuffer = StringBuffer();
          for (final tMatch in tRegExp.allMatches(rBody)) {
            var txt = tMatch.group(1) ?? '';
            txt = txt
                .replaceAll('&amp;', '&')
                .replaceAll('&lt;', '<')
                .replaceAll('&gt;', '>')
                .replaceAll('&quot;', '"')
                .replaceAll('&apos;', "'");
            tBuffer.write(txt);
          }
          final rText = tBuffer.toString();
          if (rText.isNotEmpty) {
            delta.insert(rText, attrs.isNotEmpty ? attrs : null);
            hasContent = true;
          }
        }

        // Fallback for raw text without runs
        if (!hasContent) {
          final tBuffer = StringBuffer();
          for (final tMatch in tRegExp.allMatches(pBody)) {
            var txt = tMatch.group(1) ?? '';
            txt = txt
                .replaceAll('&amp;', '&')
                .replaceAll('&lt;', '<')
                .replaceAll('&gt;', '>')
                .replaceAll('&quot;', '"')
                .replaceAll('&apos;', "'");
            tBuffer.write(txt);
          }
          final pText = tBuffer.toString().trim();
          if (pText.isNotEmpty) {
            delta.insert(pText);
            hasContent = true;
          }
        }

        if (hasContent ||
            headerLevel != null ||
            spaceBefore != null ||
            spaceAfter != null) {
          final lineAttrs = <String, dynamic>{};
          if (headerLevel != null) {
            lineAttrs['header'] = headerLevel;
          }
          if (spaceBefore != null) {
            lineAttrs['spaceBefore'] = spaceBefore;
          }
          if (spaceAfter != null) {
            lineAttrs['spaceAfter'] = spaceAfter;
          }
          delta.insert('\n', lineAttrs.isNotEmpty ? lineAttrs : null);
        }
      }
    } catch (e) {
      debugPrint("Error parsing docx to delta: $e");
    }

    if (delta.isEmpty) {
      delta.insert("\n");
    }

    final resultMap = {
      'deltaJson': jsonEncode(delta.toJson()),
      'pageWidth': pageWidth,
      'pageHeight': pageHeight,
      'marginTop': marginTop,
      'marginBottom': marginBottom,
      'marginLeft': marginLeft,
      'marginRight': marginRight,
    };

    return jsonEncode(resultMap);
  }
}
