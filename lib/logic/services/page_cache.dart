import 'dart:typed_data';
import 'dart:math' as math;

/// A count alone cannot bound memory when page resolutions differ.
class PageCache {
  final int byteLimit;
  final int entryLimit;
  final _entries = <String, Uint8List>{};
  int _bytes = 0;
  int get bytes => _bytes;
  PageCache({required this.byteLimit, required this.entryLimit});

  bool contains(String key) => _entries.containsKey(key);

  Uint8List? operator [](String key) {
    final value = _entries.remove(key);
    if (value != null) _entries[key] = value;
    return value;
  }

  void _remove(String key) {
    _bytes -= _entries.remove(key)?.lengthInBytes ?? 0;
  }

  void operator []=(String key, Uint8List value) {
    _remove(key);
    if (value.lengthInBytes > byteLimit || entryLimit < 1) return;
    while (_entries.length >= entryLimit ||
        _bytes + value.lengthInBytes > byteLimit) {
      _remove(_entries.keys.first);
    }
    _entries[key] = value;
    _bytes += value.lengthInBytes;
  }

  void clear() {
    _entries.clear();
    _bytes = 0;
  }

  // Bound one decoded RGBA bitmap to ~32 MiB, including poster-sized pages.
  static double scale(double width, double height, double requested) {
    if (width <= 0 || height <= 0) {
      throw ArgumentError('Invalid PDF dimensions');
    }
    return math.min(
      requested,
      math.min(
        8192 / math.max(width, height),
        math.sqrt(8 * 1024 * 1024 / (width * height)),
      ),
    );
  }
}
