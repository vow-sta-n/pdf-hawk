import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdfhawk/data/models/writer_document_model.dart';

/// Portable .hawk images are referenced by ordinal, never by a cache filename.
/// Working files are scoped to a single open editor.
class WriterArchive {
  final WriterDocumentModel document;
  final Directory? _workspace;
  WriterArchive._(this.document, this._workspace);

  static void _mapImages(
    Map<String, dynamic> json,
    String Function(String) convert,
  ) {
    final ops = jsonDecode(json['quillDeltaJson'] as String) as List;
    for (final op in ops) {
      final value = op['insert'];
      if (value is Map && value['image'] is String) {
        value['image'] = convert(value['image'] as String);
      }
    }
    json['quillDeltaJson'] = jsonEncode(ops);
    for (final element in json['overlays'] as List? ?? []) {
      if (element['type'] == 'image') {
        element['imagePath'] = convert(element['imagePath'] as String);
      }
    }
  }

  static Future<Map<String, dynamic>> pack(Map<String, dynamic> snapshot) =>
      Isolate.run(() {
        if (snapshot['quillDeltaJson'] == null) return snapshot;
        final assets = <String>[];
        final paths = <String, String>{};
        _mapImages(
          snapshot,
          (path) => paths.putIfAbsent(path, () {
            final bytes = File(path).readAsBytesSync();
            if (img.findDecoderForData(bytes)?.startDecode(bytes) == null) {
              throw const FormatException('A draft image cannot be read.');
            }
            assets.add(base64Encode(bytes));
            return 'hawk-image:${assets.length - 1}';
          }),
        );
        if (assets.isNotEmpty) snapshot['images'] = assets;
        return snapshot;
      });

  static Future<WriterArchive> open(
    Map<String, dynamic> snapshot, {
    Directory? cache,
  }) async {
    final assets = snapshot['images'] as List? ?? [];
    if (assets.isEmpty) {
      return WriterArchive._(WriterDocumentModel.fromJson(snapshot), null);
    }
    final parent = cache ?? await getTemporaryDirectory();
    final workspace = await parent.createTemp('hawk-editor-');
    try {
      return await Isolate.run(() {
        final paths = <String>[];
        for (final encoded in assets) {
          final bytes = base64Decode(encoded as String);
          if (img.findDecoderForData(bytes)?.startDecode(bytes) == null) {
            throw const FormatException('Damaged embedded draft image');
          }
          final file = File('${workspace.path}/image-${paths.length}');
          file.writeAsBytesSync(bytes);
          paths.add(file.path);
        }
        _mapImages(snapshot, (ref) {
          if (!ref.startsWith('hawk-image:')) {
            throw const FormatException('Invalid embedded image reference');
          }
          return paths[int.parse(ref.substring('hawk-image:'.length))];
        });
        return WriterArchive._(
          WriterDocumentModel.fromJson(snapshot),
          workspace,
        );
      });
    } catch (_) {
      await workspace.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> close() async {
    try {
      await _workspace?.delete(recursive: true);
    } on FileSystemException {
      // Android can evict cache entries while the editor is open.
    }
  }
}
