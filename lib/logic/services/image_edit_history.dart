import 'dart:async';
import 'dart:io';

import 'package:pdfhawk/logic/helpers/pdf_helper.dart';

/// Paths belong to this history only when created by this editing session.
/// The original input and the final output belong to the caller.
class ImageEditHistory {
  String current;
  final List<String> _undo = [], _redo = [];
  final _owned = <String>{};
  final strokes = <DrawingPath>[];
  final _past = <List<DrawingPath>>[], _future = <List<DrawingPath>>[];
  ImageEditHistory(this.current);

  bool canUndo(bool drawingOnly) =>
      _past.isNotEmpty || (!drawingOnly && _undo.isNotEmpty);
  bool canRedo(bool drawingOnly) =>
      _future.isNotEmpty || (!drawingOnly && _redo.isNotEmpty);

  void checkpoint() {
    if (_past.length == 32) _past.removeAt(0);
    _past.add(strokes.map((stroke) => stroke.clone()).toList());
    _future.clear();
    _discardRedo();
  }

  void _discardRedo() {
    for (final path in _redo) {
      _release(path);
    }
    _redo.clear();
  }

  void commit(String path) {
    if (path == current) return;
    _discardRedo();
    _undo.add(current);
    if (_undo.length > 12) _release(_undo.removeAt(0));
    current = path;
    _owned.add(path);
    strokes.clear();
    _past.clear();
    _future.clear();
  }

  void move({required bool redo}) {
    final source = redo ? _future : _past;
    if (source.isNotEmpty) {
      (redo ? _past : _future).add(List.of(strokes));
      strokes
        ..clear()
        ..addAll(source.removeLast());
      return;
    }
    final files = redo ? _redo : _undo;
    if (files.isEmpty) return;
    (redo ? _undo : _redo).add(current);
    current = files.removeLast();
  }

  void retainOutput() => _owned.remove(current);

  void _release(String path) {
    if (_owned.remove(path)) unawaited(_delete(path));
  }

  static Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // The OS may already have evicted a cache file.
    }
  }

  Future<void> dispose() async {
    final files = _owned.toList();
    _owned.clear();
    await Future.wait(files.map(_delete));
  }
}
