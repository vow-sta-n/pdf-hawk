/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:isolate';
import 'dart:ui';
import 'package:share_plus/share_plus.dart';
import 'package:path/path.dart' as p;
import 'package:pdfhawk/logic/services/pdf_save_service.dart';
import 'package:pdfhawk/data/class/editor_overlay_item.dart';
import 'package:pdfhawk/logic/helpers/pdf_helper.dart';

/// A page owns its redo stack even when two pages share one viewport.
class ReaderSession {
  final PdfEditSession document;
  ReaderSession(this.document);

  final _undo = <PdfPageModel, List<_Change>>{};
  final _redo = <PdfPageModel, List<_Change>>{};
  final _gestures = <PdfPageModel, void Function()>{};

  bool get hasEdits => document.pages.any(
    (page) => page.drawings.isNotEmpty || page.overlays.isNotEmpty,
  );

  // Save As clears the dirty flag, but leaves annotations on this session.
  // Share the visible content without ever replacing the original.
  Future<ShareParams> prepareShare() async {
    final original = document.originalFile;
    if (!hasEdits) {
      if (!await original.exists()) {
        throw const FormatException('PDF not found');
      }
      return ShareParams(files: [XFile(original.path)]);
    }
    final count = document.pages.length;
    final bytes = await PdfHelper.compileSessionBytes(session: document);
    await Isolate.run(() => PdfSaveService.validate(bytes, count));
    return ShareParams(
      files: [XFile.fromData(bytes, mimeType: 'application/pdf')],
      fileNameOverrides: ['edited_${p.basename(original.path)}'],
    );
  }

  void _record(PdfPageModel page, _Change edit) {
    (_undo[page] ??= []).add(edit);
    _redo.remove(page);
  }

  void addDrawings(PdfPageModel page, List<DrawingPath> paths) {
    if (paths.isEmpty) return;
    final group = List<DrawingPath>.unmodifiable(paths);
    final index = page.drawings.length;
    void insert() => page.drawings.insertAll(index, group);
    insert();
    _record(
      page,
      _Change(
        () => page.drawings.removeRange(index, index + group.length),
        insert,
      ),
    );
  }

  void add(PdfPageModel page, Object annotation) {
    if (annotation is DrawingPath) {
      _insert(page, page.drawings, annotation);
    } else {
      _insert(page, page.overlays, annotation as EditorOverlayItem);
    }
  }

  void _insert<T>(PdfPageModel page, List<T> layer, T item) {
    layer.add(item);
    _record(page, _Change(() => layer.removeLast(), () => layer.add(item)));
  }

  bool remove(PdfPageModel page, Object? item) {
    if (item is DrawingPath) return _delete(page, page.drawings, item);
    if (item is EditorOverlayItem) return _delete(page, page.overlays, item);
    return false;
  }

  bool _delete<T>(PdfPageModel page, List<T> layer, T item) {
    final index = layer.indexOf(item);
    if (index < 0) return false;
    layer.removeAt(index);
    _record(
      page,
      _Change(() => layer.insert(index, item), () => layer.removeAt(index)),
    );
    return true;
  }

  bool undo(PdfPageModel page) {
    final changes = _undo[page];
    if (changes == null || changes.isEmpty) return false;
    final edit = changes.removeLast();
    edit.undo();
    (_redo[page] ??= []).add(edit);
    return true;
  }

  bool redo(PdfPageModel page) {
    final changes = _redo[page];
    if (changes == null || changes.isEmpty) return false;
    final edit = changes.removeLast();
    edit.redo();
    (_undo[page] ??= []).add(edit);
    return true;
  }

  void clear(PdfPageModel page) {
    if (page.drawings.isEmpty && page.overlays.isEmpty) return;
    final drawings = List.of(page.drawings);
    final overlays = List.of(page.overlays);
    void erase() {
      page.drawings.clear();
      page.overlays.clear();
    }

    erase();
    _record(
      page,
      _Change(() {
        page.drawings.addAll(drawings);
        page.overlays.addAll(overlays);
      }, erase),
    );
  }

  void recolor(PdfPageModel page, DrawingPath path, Color color) {
    final old = path.color;
    if (old == color || !page.drawings.contains(path)) return;
    path.color = color;
    _record(page, _Change(() => path.color = old, () => path.color = color));
  }

  void replaceImage(PdfPageModel page, EditorOverlayItem item, String path) {
    final old = item.imagePath;
    if (old == path || !page.overlays.contains(item)) return;
    item.imagePath = path;
    _record(
      page,
      _Change(() => item.imagePath = old, () => item.imagePath = path),
    );
  }

  // Move and resize replace the point list or normalized overlay rectangle.
  // Keep just the changed geometry once, at the end of the gesture.
  void beginTransform(PdfPageModel page) {
    final points = {for (final d in page.drawings) d: d.points};
    final geometry = {
      for (final o in page.overlays) o: (o.position, o.width, o.height),
    };
    _gestures[page] = () {
      for (final entry in points.entries) {
        final item = entry.key;
        final before = entry.value;
        final after = item.points;
        if (!identical(before, after)) {
          _record(
            page,
            _Change(() => item.points = before, () => item.points = after),
          );
        }
      }
      for (final entry in geometry.entries) {
        final item = entry.key;
        final before = entry.value;
        final after = (item.position, item.width, item.height);
        void apply((Offset, double, double) value) {
          item.position = value.$1;
          item.width = value.$2;
          item.height = value.$3;
        }

        if (before != after) {
          _record(page, _Change(() => apply(before), () => apply(after)));
        }
      }
    };
  }

  void endTransform(PdfPageModel page) => _gestures.remove(page)?.call();
}

class _Change {
  final void Function() undo, redo;
  const _Change(this.undo, this.redo);
}
