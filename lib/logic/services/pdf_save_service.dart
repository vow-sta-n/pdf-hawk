import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

class PdfSaveService {
  // Android content URIs and picker results can be temporary local copies.
  // A directory grant alone doesn't identify the document to replace.
  static Future<bool> canOverwrite(
    File source, {
    String? safDirectoryUri,
  }) async {
    if (safDirectoryUri != null) return false;
    try {
      final cache = await (await getTemporaryDirectory())
          .resolveSymbolicLinks();
      final path = await source.resolveSymbolicLinks();
      return !p.isWithin(cache, path) &&
          !await FileSystemEntity.isLink(source.path);
    } catch (_) {
      return false;
    }
  }

  static void validate(Uint8List bytes, int pageCount) {
    final document = PdfDocument(inputBytes: bytes);
    try {
      if (pageCount < 1 || document.pages.count != pageCount) {
        throw const FormatException('Unexpected PDF page count');
      }
      for (var i = 0; i < pageCount; i++) {
        final size = document.pages[i].size;
        if (!size.isFinite || size.isEmpty) {
          throw FormatException('Invalid dimensions on page ${i + 1}');
        }
      }
    } finally {
      document.dispose();
    }
  }

  // The reader works from a private snapshot. A conflicting save can still
  // export that version, including its annotations, to a different file.
  static Future<File> snapshot(File source) async {
    final dir = await (await getTemporaryDirectory()).createTemp(
      'hawk-reader-',
    );
    try {
      return await source.copy(p.join(dir.path, p.basename(source.path)));
    } catch (_) {
      await dir.delete(recursive: true);
      rethrow;
    }
  }

  static Future<void> checkRevision(File source, File opened) =>
      Isolate.run(() => _compare(source, opened));

  static void _compare(File source, File opened) {
    const conflict = FormatException(
      'The original PDF changed. Use Save As to keep your edits.',
    );
    if (!source.existsSync() ||
        FileSystemEntity.isLinkSync(source.path) ||
        FileSystemEntity.identicalSync(source.path, opened.path)) {
      throw conflict;
    }
    final current = source.openSync();
    try {
      final baseline = opened.openSync();
      try {
        if (current.lengthSync() != baseline.lengthSync()) throw conflict;
        final a = Uint8List(65536), b = Uint8List(65536);
        while (true) {
          final count = current.readIntoSync(a);
          if (count != baseline.readIntoSync(b)) throw conflict;
          if (count == 0) break;
          for (var i = 0; i < count; i++) {
            if (a[i] != b[i]) throw conflict;
          }
        }
      } finally {
        baseline.closeSync();
      }
    } finally {
      current.closeSync();
    }
  }

  static Future<void> overwrite(
    File source,
    Uint8List bytes,
    int pageCount, {
    required File openedCopy,
  }) async {
    if (!await canOverwrite(source)) {
      throw const FileSystemException('Use Save As for this document');
    }
    // Keep the replacement on the same filesystem. Never delete the original
    // or fall back to truncating it if the filesystem rejects the rename.
    final staging = await source.parent.createTemp('.pdfhawk-');
    try {
      final candidate = File(p.join(staging.path, 'replacement.pdf'));
      await candidate.writeAsBytes(bytes, flush: true);
      await _validateFile(openedCopy, candidate, bytes.length, pageCount);
      await Isolate.run(() {
        _compare(source, openedCopy);
        candidate.renameSync(source.path);
      });
    } finally {
      try {
        await staging.delete(recursive: true);
      } on FileSystemException {
        // The save already committed.
      }
    }
  }

  // Compare the source and the actual staged bytes. Page geometry alone
  // cannot tell us whether a replacement discarded interactive content.
  static void checkStructure(PdfDocument original, Uint8List data) {
    final replacement = PdfDocument(inputBytes: data);
    try {
      if (replacement.form.fields.count < original.form.fields.count ||
          replacement.bookmarks.count < original.bookmarks.count) {
        throw const FormatException('PDF fields or bookmarks would be lost');
      }
      for (var i = 0; i < original.pages.count; i++) {
        final count = original.pages[i].annotations.count;
        if (count > 0 &&
            (i >= replacement.pages.count ||
                replacement.pages[i].annotations.count < count)) {
          throw FormatException('Annotations would be lost on page ${i + 1}');
        }
      }
    } finally {
      replacement.dispose();
    }
  }

  static Future<void> _validateFile(
    File source,
    File candidate,
    int length,
    int pageCount,
  ) => Isolate.run(() async {
    final stagedBytes = await candidate.readAsBytes();
    if (stagedBytes.length != length) {
      throw const FileSystemException('Incomplete PDF write');
    }
    validate(stagedBytes, pageCount);
    final original = PdfDocument(inputBytes: await source.readAsBytes());
    try {
      checkStructure(original, stagedBytes);
    } finally {
      original.dispose();
    }
  });

  /// Returns false on cancellation. Mobile pickers write the bytes themselves
  /// and may return a provider URI rather than a writable filesystem path.
  static Future<bool> saveAs(
    String name,
    Uint8List bytes,
    int pageCount,
  ) async {
    await Isolate.run(() => validate(bytes, pageCount));
    if (Platform.isAndroid) return saveAndroid(name, bytes);
    final path = await FilePicker.platform.saveFile(
      fileName: p.basename(name),
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      bytes: bytes,
    );
    if (path == null || path.isEmpty) return false;
    if (!Platform.isAndroid && !Platform.isIOS) {
      final file = await File(path).create(exclusive: true);
      try {
        await file.writeAsBytes(bytes, flush: true);
      } catch (_) {
        await file.delete();
        rethrow;
      }
    }
    return true;
  }

  static const _documents = MethodChannel('com.novaturients.pdfhawk/documents');

  static Future<bool> saveAndroid(String name, Uint8List bytes) async {
    final dir = await (await getTemporaryDirectory()).createTemp(
      'hawk-export-',
    );
    try {
      final file = await File(
        p.join(dir.path, 'export.pdf'),
      ).writeAsBytes(bytes, flush: true);
      final result = await _documents.invokeMethod<bool>('savePdf', {
        'name': p.basename(name),
        'path': file.path,
        'length': bytes.length,
      });
      if (result == null) {
        throw const FormatException('PDF write was not confirmed.');
      }
      return result;
    } finally {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        /* cache cleanup */
      }
    }
  }
}
