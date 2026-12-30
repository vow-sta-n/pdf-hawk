/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:io';
import 'dart:isolate';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdfhawk/logic/services/storage_service.dart';

/// Keep the encoding of the source and publish a batch only when every page
/// is available. Cleanup touches only the copies created during this import.
class ScanImages {
  static Future<String> _extension(File source) => Isolate.run(() async {
    final bytes = await source.readAsBytes();
    final decoder = img.findDecoderForData(bytes);
    if (decoder == null || decoder.startDecode(bytes) == null) {
      throw const FormatException('Unreadable or unsupported image');
    }
    return decoder.format.name;
  });

  static Future<File> copy(File source, Directory destination) async {
    final ext = await _extension(source);
    return StorageService.importFile(
      source,
      destination,
      'Scan_${DateTime.now().microsecondsSinceEpoch}.$ext',
    );
  }

  static Future<List<String>> importBatch(
    List<Future<File?> Function()> sources,
  ) async {
    final parent = await getApplicationDocumentsDirectory();
    final dir = await Directory('${parent.path}/scans').create(recursive: true);
    final copies = <File>[];
    try {
      for (final load in sources) {
        final file = await load();
        if (file == null || !await file.exists()) {
          throw const FormatException('Missing image');
        }
        copies.add(await copy(file, dir));
      }
      return [for (final file in copies) file.path];
    } catch (_) {
      for (final file in copies) {
        try {
          await file.delete();
        } on FileSystemException {
          /* already removed */
        }
      }
      throw FormatException(
        'Could not import image ${copies.length + 1} of ${sources.length}. Retry or remove it from the selection.',
      );
    }
  }

  static Future<List<String>> importPaths(List<String?> paths) => importBatch([
    for (final path in paths) () async => path == null ? null : File(path),
  ]);
}
