import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfhawk/data/models/writer_document_model.dart';
import 'package:pdfhawk/logic/helpers/image_to_pdf_helper.dart';
import 'package:pdfhawk/logic/helpers/pdf_helper.dart';
import 'package:pdfhawk/logic/services/docx_import.dart';
import 'package:pdfhawk/logic/services/image_compositor.dart';
import 'package:pdfhawk/logic/services/image_edit_history.dart';
import 'package:pdfhawk/logic/services/image_preview.dart';
import 'package:pdfhawk/logic/services/page_cache.dart';
import 'package:pdfhawk/logic/services/pdf_text_reader.dart';
import 'package:pdfhawk/logic/services/reader_session.dart';
import 'package:pdfhawk/logic/services/writer_pdf_export.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('editor-test-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => root.path,
        );
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });
  File file(String name) => File('${root.path}/$name');
  DrawingPath stroke() => DrawingPath(
    points: [Offset.zero, const Offset(1, 1)],
    color: const Color(0xff000000),
    strokeWidth: 1,
    isHighlighter: false,
  );

  test(
    'page cache limits bytes, promotes hits, and rejects oversized images',
    () {
      final lru = PageCache(byteLimit: 10, entryLimit: 2);
      lru['a'] = Uint8List(4);
      lru['b'] = Uint8List(4);
      expect(lru['a'], isNotNull);
      lru['c'] = Uint8List(6);
      expect(lru['b'], isNull);
      expect(lru.bytes, 10);
      lru['d'] = Uint8List(11);
      expect(lru['d'], isNull);
      lru.clear();
      expect(lru.bytes, 0);
      final scale = PageCache.scale(3000, 2000, 4);
      expect(3000 * 2000 * scale * scale, lessThanOrEqualTo(8388608.01));
      expect(PageCache.scale(600, 800, 2), 2);
    },
  );

  test('undo is per page and editing after undo discards stale redo', () {
    final pages = List.generate(
      2,
      (_) => PdfPageModel(drawings: [], width: 100, height: 100),
    );
    final state = ReaderSession(
      PdfEditSession(originalFile: file('source'), pages: pages),
    );
    state.add(pages.last, stroke());
    expect(state.undo(pages.last), isTrue);
    expect(state.hasEdits, isFalse);
    expect(state.redo(pages.first), isFalse);
    expect(state.redo(pages.last), isTrue);
    state.undo(pages.last);
    state.add(pages.last, stroke());
    expect(state.redo(pages.last), isFalse);
    state.clear(pages.last);
    expect(state.hasEdits, isFalse);
  });

  test(
    'editor snapshots isolate strokes and only delete owned intermediates',
    () async {
      final src = await file('original').create();
      final first = await file('first').create();
      final last = await file('last').create();
      final h = ImageEditHistory(src.path);
      h.strokes.add(stroke());
      h.checkpoint();
      h.strokes.first.points.clear();
      h.move(redo: false);
      expect(h.strokes.first.points, hasLength(2));
      h.commit(first.path);
      h.commit(last.path);
      expect(h.canUndo(true), isFalse);
      h.move(redo: false);
      expect(h.current, first.path);
      h.move(redo: true);
      h.retainOutput();
      await h.dispose();
      expect(src.existsSync(), isTrue);
      expect(last.existsSync(), isTrue);
      expect(first.existsSync(), isFalse);
    },
  );

  test(
    'preview is bounded but image compositing and PDF export keep full dimensions',
    () async {
      final image = img.Image(width: 3000, height: 300);
      img.fill(image, color: img.ColorRgb8(255, 0, 0));
      final source = await file('scan.png').writeAsBytes(img.encodePng(image));
      final preview = await ImagePreview.load(source.path);
      try {
        expect(preview.texture.width, 2048);
        expect(preview.original, const Size(3000, 300));
        expect(
          await preview.sample(Offset.zero, preview.original),
          const Color(0xffff0000),
        );
      } finally {
        preview.dispose();
      }
      final baked = await ImageCompositor.bake(source.path, [stroke()], []);
      final pdf = PdfDocument(
        inputBytes: await ImageToPdfHelper.compileImagesToPdfBytes([
          baked.path,
        ]),
      );
      try {
        expect(pdf.pages[0].size, const Size(3000, 300));
      } finally {
        pdf.dispose();
      }
    },
  );

  test(
    'DOCX import and writer export keep text and page settings across isolates',
    () async {
      final xml = utf8.encode(
        '<w:document><w:p><w:r><w:t>Sample writer</w:t></w:r></w:p>'
        '<w:pgSz w:w="9000" w:h="12000"/><w:pgMar w:top="720"/></w:document>',
      );
      final archive = Archive()
        ..addFile(ArchiveFile('word/document.xml', xml.length, xml));
      final source = await file(
        'writer.docx',
      ).writeAsBytes(ZipEncoder().encode(archive)!);
      final parsed = jsonDecode(await DocxImport.read(source));
      expect(parsed['marginTop'], 36);
      final model = WriterDocumentModel(
        quillDeltaJson: parsed['deltaJson'],
        overlays: [],
        pageWidth: parsed['pageWidth'],
        pageHeight: parsed['pageHeight'],
        pageColorHex: 'ffffffff',
      );
      final bytes = await WriterPdfExport.compile(model);
      final doc = PdfDocument(inputBytes: bytes);
      try {
        expect(doc.pages[0].size, const Size(450, 600));
        expect(
          PdfTextExtractor(doc).extractText().replaceAll(RegExp(r'\s+'), ' '),
          contains('Sample writer'),
        );
      } finally {
        doc.dispose();
      }
    },
  );

  test('compressed documents reopen with their text intact', () async {
    final doc = PdfDocument()..compressionLevel = PdfCompressionLevel.none;
    doc.pages.add().graphics.drawString(
      'Compressed',
      PdfStandardFont(PdfFontFamily.helvetica, 12),
    );
    // Incremental edits retain earlier revisions until a full rewrite.
    final source = await file('original.pdf').writeAsBytes(doc.saveSync());
    doc.dispose();
    for (var i = 0; i < 4; i++) {
      final revision = PdfDocument(inputBytes: await source.readAsBytes());
      revision.documentInformation.title = 'Revision $i';
      await source.writeAsBytes(revision.saveSync());
      revision.dispose();
    }
    final output = await PdfHelper.compressPdfOrImageFile(inputFile: source);
    expect(output, isNotNull);
    expect(await output!.length(), lessThan(await source.length()));
    expect(
      await PdfHelper.extractTextContent(pdfFile: output),
      contains('Compressed'),
    );
  });

  test(
    'text worker coalesces requests, releases pending callers and restarts',
    () async {
      final doc = PdfDocument();
      doc.pages.add().graphics.drawString(
        'Worker',
        PdfStandardFont(PdfFontFamily.helvetica, 12),
      );
      final source = await file('read.pdf').writeAsBytes(doc.saveSync());
      doc.dispose();
      final reader = PdfTextReader();
      addTearDown(reader.clear);
      final first = reader.read(source.path, 1);
      expect(identical(first, reader.read(source.path, 1)), isTrue);
      reader.clear();
      expect(await first, isEmpty);
      expect(
        (await reader.read(source.path, 1)).first.text,
        contains('Worker'),
      );
    },
  );
}
