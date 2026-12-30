import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:pdfhawk/data/models/pdf_text.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf_pdf;

// A single worker owns the parser. Only requested text crosses isolates;
// no document bytes are copied back to the UI.
class PdfTextReader {
  final _cache = <(String, int), List<PdfTextLineModel>>{};
  final _pending = <(String, int), Completer<List<PdfTextLineModel>>>{};
  ReceivePort? _responses;
  SendPort? _requests;
  Isolate? _worker;
  Timer? _idle;

  Future<List<PdfTextLineModel>> read(String path, int page) {
    final key = (path, page);
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return Future.value(cached);
    }
    final existing = _pending[key];
    if (existing != null) return existing.future;
    _idle?.cancel();
    final result = Completer<List<PdfTextLineModel>>();
    _pending[key] = result;
    if (_responses == null) {
      _start();
    } else {
      _requests?.send(key);
    }
    return result.future;
  }

  Future<void> _start() async {
    final port = ReceivePort();
    _responses = port;
    port.listen((message) {
      if (port != _responses) return;
      if (message is SendPort) {
        _requests = message;
        for (final key in _pending.keys) {
          message.send(key);
        }
      } else if (message is ((String, int), List<PdfTextLineModel>)) {
        final (key, lines) = message;
        if (lines.isNotEmpty) {
          if (_cache.length >= 24) _cache.remove(_cache.keys.first);
          _cache[key] = lines;
        }
        _pending.remove(key)?.complete(lines);
        if (_pending.isEmpty) _idle = Timer(const Duration(seconds: 15), _stop);
      } else {
        _stop();
      }
    });
    try {
      final worker = await Isolate.spawn(
        _serve,
        port.sendPort,
        onExit: port.sendPort,
        onError: port.sendPort,
        debugName: 'PDF text',
      );
      if (port != _responses) {
        worker.kill(priority: Isolate.immediate);
      } else {
        _worker = worker;
      }
    } catch (e) {
      if (port == _responses) _stop();
    }
  }

  void clear() {
    _cache.clear();
    _stop();
  }

  void _stop() {
    _idle?.cancel();
    if (_requests == null || _pending.isNotEmpty) {
      _worker?.kill(priority: Isolate.immediate);
    } else {
      _requests!.send(null);
    }
    _worker = null;
    _requests = null;
    _responses?.close();
    _responses = null;
    for (final c in _pending.values) {
      c.complete([]);
    }
    _pending.clear();
  }

  static Future<void> _serve(SendPort responses) async {
    final inbox = ReceivePort();
    responses.send(inbox.sendPort);
    sf_pdf.PdfDocument? doc;
    String? currentPath;
    try {
      await for (final request in inbox) {
        if (request == null) break;
        final (path, page) = request as (String, int);
        var lines = <PdfTextLineModel>[];
        try {
          if (doc == null || path != currentPath) {
            doc?.dispose();
            doc = null;
            doc = sf_pdf.PdfDocument(
              inputBytes: await File(path).readAsBytes(),
            );
            currentPath = path;
          }
          lines = _lines(doc, page);
        } catch (e) {
          debugPrint('Could not extract page $page: $e');
        }
        responses.send((request, lines));
      }
    } finally {
      doc?.dispose();
      inbox.close();
    }
  }

  static List<PdfTextLineModel> _lines(
    sf_pdf.PdfDocument document,
    int pageNumber,
  ) {
    final pageIndex = pageNumber - 1;
    if (pageIndex < 0 || pageIndex >= document.pages.count) {
      return [];
    }

    final page = document.pages[pageIndex];
    final turns = page.rotation.index;
    final size = page.size;
    final extractor = sf_pdf.PdfTextExtractor(document);
    final textLines = extractor.extractTextLines(
      startPageIndex: pageIndex,
      endPageIndex: pageIndex,
    );

    final List<PdfTextLineModel> result = [];
    for (final line in textLines) {
      final words = <PdfTextWordModel>[];
      if (line.wordCollection.isNotEmpty) {
        for (final w in line.wordCollection) {
          words.add(
            PdfTextWordModel(
              text: w.text,
              bounds: turnBounds(w.bounds, turns, size),
            ),
          );
        }
      }

      result.add(
        PdfTextLineModel(
          text: line.text,
          bounds: turnBounds(line.bounds, turns, size),
          quarterTurns: turns,
          fontSize: line.fontSize > 0
              ? line.fontSize
              : (line.bounds.height > 0 ? line.bounds.height * 0.8 : 12.0),
          pageNumber: pageNumber,
          words: words,
        ),
      );
    }

    return result;
  }
}
