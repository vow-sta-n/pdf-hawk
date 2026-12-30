/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:async';
import 'package:pdfhawk/logic/services/page_cache.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pdfx/pdfx.dart' as pdfx;

/// Token to cancel pending out-of-view render requests
class PdfPageRenderCancelToken {
  bool isCancelled = false;
  void cancel() {
    isCancelled = true;
  }
}

class _RenderTask {
  final String key;
  final String pdfPath;
  final int pageNumber;
  final double scale;
  final Completer<Uint8List?> completer;
  final PdfPageRenderCancelToken? cancelToken;

  _RenderTask({
    required this.key,
    required this.pdfPath,
    required this.pageNumber,
    required this.scale,
    required this.completer,
    this.cancelToken,
  });

  bool get isCancelled => cancelToken?.isCancelled ?? false;
}

/// High-performance on-demand PDF page rendering engine with prioritized LIFO queue,
/// out-of-view cancellation, and expanded LRU memory caching.
class PdfPageImageRenderer {
  static final _lruCache = PageCache(
    byteLimit: 24 * 1024 * 1024,
    entryLimit: 180,
  );
  static final _openDocuments = <String, pdfx.PdfDocument>{};
  static Future<void> _nativeIdle = Future.value();
  static int _generation = 0;

  // Android PdfRenderer permits a single active page per document. Serialize
  // metadata, rendering and close so eviction cannot race a native operation.
  static Future<T> _serial<T>(Future<T> Function() action) {
    final result = _nativeIdle.then((_) => action());
    _nativeIdle = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  // Pending prioritized render tasks (LIFO priority for on-screen visible items)
  static final List<_RenderTask> _pendingQueue = [];
  static bool _isProcessingQueue = false;

  static String _getCacheKey(String path, int page, double scale) =>
      "${path}_${page}_${scale.toStringAsFixed(2)}";

  static Future<T> withDocument<T>(
    String path,
    Future<T> Function(pdfx.PdfDocument) action,
  ) => _serial(() async {
    var doc = _openDocuments.remove(path);
    if (doc == null) {
      if (_openDocuments.length >= 3) {
        await _openDocuments.remove(_openDocuments.keys.first)!.close();
      }
      doc = await pdfx.PdfDocument.openFile(path);
    }
    _openDocuments[path] = doc;
    return action(doc);
  });

  static Future<void> closeDocument(String filePath) {
    _pendingQueue.removeWhere((task) {
      if (task.pdfPath != filePath) return false;
      task.completer.complete(null);
      return true;
    });
    return _serial(() async {
      await _openDocuments.remove(filePath)?.close();
    });
  }

  static void trimMemory() => _lruCache.clear();

  static void clearMemoryCache() {
    _generation++;
    _lruCache.clear();
    for (final task in _pendingQueue) {
      task.completer.complete(null);
    }
    _pendingQueue.clear();
  }

  /// Checks if a page is already cached in memory
  static bool hasCachedImage(String pdfPath, int pageNumber, double scale) {
    final key = _getCacheKey(pdfPath, pageNumber, scale);
    return _lruCache.contains(key);
  }

  /// Returns cached bytes immediately if available
  static Uint8List? getCachedImage(
    String pdfPath,
    int pageNumber,
    double scale,
  ) {
    final key = _getCacheKey(pdfPath, pageNumber, scale);
    return _lruCache[key];
  }

  /// Renders a single PDF page to Uint8List bytes on demand with prioritized queue and cancellation
  static Future<Uint8List?> renderPageBytes({
    required String pdfPath,
    required int pageNumber,
    double scale = 0.35,
    PdfPageRenderCancelToken? cancelToken,
  }) {
    final key = _getCacheKey(pdfPath, pageNumber, scale);

    final hit = _lruCache[key];
    if (hit != null) return Future.value(hit);

    if (cancelToken?.isCancelled ?? false) {
      return Future.value(null);
    }

    final completer = Completer<Uint8List?>();
    final task = _RenderTask(
      key: key,
      pdfPath: pdfPath,
      pageNumber: pageNumber,
      scale: scale,
      completer: completer,
      cancelToken: cancelToken,
    );

    // Enqueue task for execution (LIFO for visible viewport priority)
    _pendingQueue.add(task);
    _processQueue();

    return completer.future;
  }

  static Future<void> _processQueue() async {
    if (_isProcessingQueue) return;
    _isProcessingQueue = true;
    try {
      while (_pendingQueue.isNotEmpty) {
        final task = _pendingQueue.removeLast();
        final generation = _generation;
        bool discarded() => task.isCancelled || generation != _generation;
        Uint8List? bytes;
        try {
          if (discarded()) continue;
          bytes = _lruCache[task.key];
          if (bytes != null) continue;
          bytes = await withDocument<Uint8List?>(task.pdfPath, (doc) async {
            if (discarded() ||
                task.pageNumber < 1 ||
                task.pageNumber > doc.pagesCount) {
              return null;
            }
            final page = await doc.getPage(task.pageNumber);
            try {
              if (discarded()) return null;
              final scale = PageCache.scale(
                page.width,
                page.height,
                task.scale,
              );
              final rendered = await page.render(
                width: page.width * scale,
                height: page.height * scale,
                format: pdfx.PdfPageImageFormat.jpeg,
                quality: 85,
                backgroundColor: '#FFFFFF',
              );
              return rendered?.bytes;
            } finally {
              await page.close();
            }
          });
          if (bytes != null && !discarded()) _lruCache[task.key] = bytes;
        } catch (e) {
          debugPrint('Error rendering page ${task.pageNumber}: $e');
        } finally {
          task.completer.complete(discarded() ? null : bytes);
        }
      }
    } finally {
      _isProcessingQueue = false;
    }
  }
}

/// Widget that lazily renders and displays a PDF page on-demand with cancellation of out-of-view requests
class PdfPageImageWidget extends StatefulWidget {
  final File pdfFile;
  final int pageNumber;
  final BoxFit fit;
  final double scale;
  final double? width;
  final double? height;
  final int version;

  const PdfPageImageWidget({
    super.key,
    required this.pdfFile,
    required this.pageNumber,
    this.fit = BoxFit.contain,
    this.scale = 0.35,
    this.width,
    this.height,
    this.version = 0,
  });

  @override
  State<PdfPageImageWidget> createState() => _PdfPageImageWidgetState();
}

class _PdfPageImageWidgetState extends State<PdfPageImageWidget> {
  Uint8List? _imageBytes;
  bool _hasError = false;
  PdfPageRenderCancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _loadPageImage();
  }

  @override
  void didUpdateWidget(covariant PdfPageImageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pdfFile.path != widget.pdfFile.path ||
        oldWidget.pageNumber != widget.pageNumber ||
        oldWidget.scale != widget.scale ||
        oldWidget.version != widget.version) {
      _cancelToken?.cancel();
      _imageBytes = null;
      _loadPageImage();
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _loadPageImage() async {
    // 1. Fast synchronous check from LRU cache
    final cached = PdfPageImageRenderer.getCachedImage(
      widget.pdfFile.path,
      widget.pageNumber,
      widget.scale,
    );

    if (cached != null) {
      if (mounted) {
        setState(() {
          _imageBytes = cached;
          _hasError = false;
        });
      }
      return;
    }

    // 2. Asynchronously request render with cancellation token
    final token = PdfPageRenderCancelToken();
    _cancelToken = token;

    final bytes = await PdfPageImageRenderer.renderPageBytes(
      pdfPath: widget.pdfFile.path,
      pageNumber: widget.pageNumber,
      scale: widget.scale,
      cancelToken: token,
    );

    if (!mounted || token.isCancelled) return;

    if (bytes != null) {
      setState(() {
        _imageBytes = bytes;
        _hasError = false;
      });
    } else if (_imageBytes == null) {
      setState(() {
        _hasError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_imageBytes != null) {
      return Image.memory(
        _imageBytes!,
        fit: widget.fit,
        width: widget.width,
        height: widget.height,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stackTrace) => _buildErrorWidget(),
      );
    }

    if (_hasError) {
      return _buildErrorWidget();
    }

    return _buildLoadingPlaceholder();
  }

  Widget _buildLoadingPlaceholder() {
    return Container(
      width: widget.width,
      height: widget.height,
      color: Colors.white,
      child: Center(
        child: SizedBox(
          width: 18.r,
          height: 18.r,
          child: const CircularProgressIndicator(
            strokeWidth: 2.0,
            color: Colors.black26,
          ),
        ),
      ),
    );
  }

  Widget _buildErrorWidget() {
    return Container(
      width: widget.width,
      height: widget.height,
      color: Colors.white,
      child: const Center(
        child: Icon(Icons.picture_as_pdf_rounded, color: Colors.grey, size: 28),
      ),
    );
  }
}
