import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfhawk/logic/services/storage_service.dart';

class ImageSaveService {
  // Edited pages can contain private document content. Keep the durable
  // copy in app storage and never write back through a picker or source path.
  static Future<File> saveCopy(
    File original,
    File rendered, {
    Directory? directory,
  }) async {
    final target =
        directory ??
        Directory(
          p.join(
            (await getApplicationDocumentsDirectory()).path,
            'edited_images',
          ),
        );
    return Isolate.run(() async {
      final bytes = await rendered.readAsBytes();
      final String ext;
      try {
        final decoder = img.findDecoderForData(bytes);
        if ((decoder is! img.PngDecoder && decoder is! img.JpegDecoder) ||
            decoder?.decode(bytes) == null) {
          throw const FormatException();
        }
        ext = decoder is img.PngDecoder ? 'png' : 'jpg';
      } catch (_) {
        throw const FormatException('Invalid edited image');
      }
      final file = await StorageService.saveExportedFile(
        customDirectoryPath: target.path,
        fileName: '${p.basenameWithoutExtension(original.path)}_edited.$ext',
        bytes: bytes,
      );
      try {
        if (!listEquals(bytes, await file.readAsBytes())) {
          throw const FileSystemException('Incomplete image write');
        }
        return file;
      } catch (_) {
        await file.delete();
        rethrow;
      }
    });
  }
}
