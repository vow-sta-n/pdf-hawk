import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfhawk/logic/services/writer_archive.dart';

/// Only recovery records owned by this editor can be cleared. User-selected
/// files are never passed to the recovery store, regardless of their names.
class WriterRecovery {
  static const _channel = MethodChannel('com.novaturients.pdfhawk/recovery');
  final String id;
  Future<void> _pending = Future.value();

  WriterRecovery([String? existing])
    : id = existing ?? DateTime.now().microsecondsSinceEpoch.toString();

  static Future<List<String>> list() async {
    final ids = await _channel.invokeListMethod<String>('list') ?? [];
    return ids.toList()..sort((a, b) => b.compareTo(a));
  }

  Future<Map<String, dynamic>> read() async {
    final data = await _channel.invokeMethod<Uint8List>('read', {'id': id});
    if (data == null) throw const FormatException('Recovery draft unavailable');
    return _decode(data);
  }

  // Keep platform state and the pending write queue out of worker messages.
  static Future<Map<String, dynamic>> _decode(Uint8List bytes) =>
      Isolate.run(() => jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);

  static Future<Uint8List> _encode(Map<String, dynamic> value) =>
      Isolate.run(() => utf8.encode(jsonEncode(value)));

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((Object _) {});
    return next;
  }

  Future<void> write(Map<String, dynamic> snapshot, {bool verify = false}) =>
      _enqueue(() async {
        final packed = await WriterArchive.pack(snapshot);
        final bytes = await _encode(packed);
        await _channel.invokeMethod<void>('write', {'id': id, 'bytes': bytes});
        if (verify) {
          final saved = await _channel.invokeMethod<Uint8List>('read', {
            'id': id,
          });
          if (!listEquals(bytes, saved)) {
            throw const FormatException('Could not verify recovery data');
          }
        }
      });

  Future<void> clear() =>
      _enqueue(() => _channel.invokeMethod<void>('delete', {'id': id}));

  Future<void> get idle => _pending;

  // Migrate the previous dual-write store only after a durable protected save.
  static Future<void> migrateLegacy() async {
    final box = Hive.box('pdfhawk_box');
    final legacy = File(
      '${(await getApplicationDocumentsDirectory()).path}/auto_save_writer.json',
    );
    final data = box.get('ongoing_writer_session');
    // A crash may leave different versions in the two old locations.
    // Remove each only after its replacement is readable.
    String? migrated;
    Future<void> protect(String text) async {
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (jsonEncode(json) == migrated) return;
      final recovery = WriterRecovery();
      await recovery.write(json, verify: true);
      migrated = jsonEncode(json);
    }

    if (data != null) {
      await protect(data is String ? data : jsonEncode(data));
      await box.delete('ongoing_writer_session');
    }
    if (await legacy.exists()) {
      await protect(await legacy.readAsString());
      await legacy.delete();
    }
  }
}
