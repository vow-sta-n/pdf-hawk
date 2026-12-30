// Regression coverage for the post-fix review, using only synthetic files.
import 'package:pdfhawk/logic/services/scan_images.dart';
import 'package:pdfhawk/logic/services/reader_session.dart';
import 'package:pdfhawk/interface/globals/pdf_selectable_text_layer.dart';
import 'package:pdfhawk/data/class/editor_overlay_item.dart';
import 'dart:io';
import 'dart:convert';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:pdfhawk/data/models/writer_element.dart';
import 'package:pdfhawk/interface/painters/shape_painter.dart';
import 'package:pdfhawk/interface/pages/PDFTools/ScanAndCreate/pdf_writer_page.dart';
import 'package:pdfhawk/data/models/writer_document_model.dart';
import 'package:pdfhawk/interface/pages/PDFTools/ScanAndCreate/create_from_images_page.dart';
import 'package:pdfhawk/interface/pages/FileViewers/image_to_pdf_preview_page.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:pdfhawk/logic/services/hawk_crypto_service.dart';
import 'package:pdfhawk/logic/services/storage_service.dart';
import 'package:pdfhawk/data/models/folder_model.dart';
import 'package:pdfhawk/data/res/enum.dart';
import 'package:pdfhawk/interface/globals/bubble_button.dart';
import 'package:pdfhawk/interface/pages/home/folder_documents_page.dart';
import 'package:pdfhawk/logic/helpers/pdf_helper.dart';
import 'package:pdfhawk/logic/services/pdf_save_service.dart';
import 'package:pdfhawk/logic/services/folder_storage_service.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

class _Import extends FilePicker {
  final File selected;
  _Import(this.selected);
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => FilePickerResult([
    PlatformFile(
      name: 'notes.txt',
      path: selected.path,
      size: selected.lengthSync(),
    ),
  ]);
}

Uint8List makePdf(List<String> labels) {
  final doc = PdfDocument();
  try {
    doc.pageSettings.size = const Size(400, 600);
    doc.pageSettings.margins.all = 0;
    for (final label in labels) {
      doc.pages.add().graphics.drawString(
        label,
        PdfStandardFont(PdfFontFamily.helvetica, 14),
        bounds: const Rect.fromLTWH(20, 20, 350, 35),
      );
    }
    return Uint8List.fromList(doc.saveSync());
  } finally {
    doc.dispose();
  }
}

String readContent(List<int> bytes) {
  final doc = PdfDocument(inputBytes: bytes);
  try {
    return PdfTextExtractor(doc).extractText();
  } finally {
    doc.dispose();
  }
}

class _Routes extends NavigatorObserver {
  final pages = <MaterialPageRoute>[];
  @override
  void didPush(Route route, Route? previousRoute) {
    if (route is MaterialPageRoute) pages.add(route);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const provider = MethodChannel('plugins.flutter.io/path_provider');
  const toast = MethodChannel('PonnamKarthik/fluttertoast');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp, cache;
  late File source;
  late PdfPageModel page;
  late PdfEditSession session;
  late FolderModel folder;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('hawk-review-');
    cache = Directory('${temp.path}/cache')..createSync();
    folder = FolderModel(id: '1', name: 'Example', path: temp.path);
    messenger.setMockMethodCallHandler(
      provider,
      (call) async =>
          call.method == 'getTemporaryDirectory' ? cache.path : temp.path,
    );
    messenger.setMockMethodCallHandler(toast, (_) async => true);
    source = File('${temp.path}/report.pdf')
      ..writeAsBytesSync(makePdf(['Original']));
    page = PdfPageModel(
      originalPageIndex: 1,
      sourcePdfFile: source,
      width: 400,
      height: 600,
      drawings: [],
    );
    session = PdfEditSession(originalFile: source, pages: [page]);
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(provider, null);
    messenger.setMockMethodCallHandler(toast, null);
    temp.deleteSync(recursive: true);
  });
  void mark() {
    page.drawings.add(
      DrawingPath(
        points: [const Offset(12, 42), const Offset(65, 43)],
        color: Colors.red,
        strokeWidth: 2,
        isHighlighter: false,
      ),
    );
  }

  test('concurrent imports reserve distinct names', () async {
    final copies = await Future.wait([
      for (var i = 0; i < 3; i++)
        StorageService.importFile(source, temp, 'report.pdf'),
    ]);
    expect(copies.map((f) => f.path).toSet(), hasLength(3));
    for (final copy in copies) {
      expect(copy.path, isNot(source.path));
      expect(copy.readAsBytesSync(), source.readAsBytesSync());
    }
  });

  test('same-size conflicts leave the original revision exportable', () async {
    final copy = await PdfSaveService.snapshot(source);
    final opened = PdfEditSession(
      originalFile: copy,
      pages: [
        PdfPageModel(
          originalPageIndex: 1,
          sourcePdfFile: copy,
          width: 400,
          height: 600,
          drawings: [],
        ),
      ],
    );
    mark();
    opened.pages.first.drawings.addAll(page.drawings);
    final modified = source.readAsBytesSync();
    modified[7] = modified[7] == 55 ? 54 : 55;
    source.writeAsBytesSync(modified);
    await expectLater(
      PdfSaveService.checkRevision(source, copy),
      throwsFormatException,
    );
    final bytes = await PdfHelper.compileSessionBytes(session: opened);
    expect(readContent(bytes), contains('Original'));
    await expectLater(
      PdfSaveService.overwrite(source, bytes, 1, openedCopy: copy),
      throwsFormatException,
    );
    expect(source.readAsBytesSync(), modified);
  });

  test(
    'Android save requires provider confirmation and cleans up every outcome',
    () async {
      const channel = MethodChannel('com.novaturients.pdfhawk/documents');
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final bytes = source.readAsBytesSync();
      Object? response;
      late File staged;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'savePdf');
        expect(call.arguments['length'], bytes.length);
        expect(call.arguments['name'], 'report.pdf');
        staged = File(call.arguments['path']);
        expect(staged.readAsBytesSync(), bytes);
        final result = response;
        if (result is PlatformException) throw result;
        return result;
      });
      Future<bool> save() => PdfSaveService.saveAndroid('report.pdf', bytes);
      for (final result in [false, true]) {
        response = result;
        expect(await save(), result);
        expect(staged.parent.existsSync(), isFalse);
      }
      response = null;
      await expectLater(save(), throwsFormatException);
      expect(staged.parent.existsSync(), isFalse);
      response = PlatformException(code: 'save');
      await expectLater(save(), throwsA(isA<PlatformException>()));
      expect(staged.parent.existsSync(), isFalse);
    },
  );

  test(
    'scan import and save retain transparent PNG and WebP encodings',
    () async {
      final png = File('${cache.path}/picture.jpg')
        ..writeAsBytesSync(
          img.encodePng(img.Image(width: 3, height: 2, numChannels: 4)),
        );
      final webp = File('${cache.path}/image.bin')
        ..writeAsBytesSync(
          base64Decode(
            'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA',
          ),
        );
      final paths = await ScanImages.importPaths([png.path, webp.path]);
      expect(paths, hasLength(2));
      expect(paths.first, endsWith('.png'));
      expect(paths.last, endsWith('.webp'));
      for (var i = 0; i < paths.length; i++) {
        final copy = await ScanImages.copy(File(paths[i]), temp);
        expect(copy.path, endsWith(i == 0 ? '.png' : '.webp'));
        expect(copy.readAsBytesSync(), [png, webp][i].readAsBytesSync());
      }
    },
  );

  test('a missing or invalid image rejects the entire batch', () async {
    final file = File('${cache.path}/page.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 2, height: 2)));
    for (final path in [null, source.path]) {
      await expectLater(
        ScanImages.importPaths([file.path, path]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'image number',
            contains('2 of 2'),
          ),
        ),
      );
      expect(Directory('${temp.path}/scans').listSync(), isEmpty);
      expect(file.existsSync(), isTrue);
    }
  });

  test('highlights follow separate lines and undo as one change', () {
    PdfTextCharModel glyph(int line, int i, double x) => PdfTextCharModel(
      char: 'a',
      bounds: Rect.fromLTWH(x, line * 16, 6, 10),
      lineIndex: line,
      charIndexInLine: i,
      globalIndex: i,
    );
    final lines = selectedLineBounds([
      glyph(0, 0, 50),
      glyph(0, 1, 56),
      glyph(1, 2, 0),
    ]);
    expect(lines, [
      const Rect.fromLTWH(50, 0, 12, 10),
      const Rect.fromLTWH(0, 16, 6, 10),
    ]);
    final paths = [
      for (final line in lines) DrawingPath.highlight(line, vertical: false),
    ];
    final reader = ReaderSession(session);
    reader.addDrawings(page, paths);
    expect(page.drawings.first.points, [
      const Offset(50, 5),
      const Offset(62, 5),
    ]);
    expect(page.drawings.last.strokeWidth, 10);
    expect(reader.undo(page), isTrue);
    expect(page.drawings, isEmpty);
    expect(reader.redo(page), isTrue);
    expect(page.drawings, paths);
    final vertical = DrawingPath.highlight(lines.last, vertical: true);
    expect(vertical.points, [const Offset(3, 16), const Offset(3, 26)]);
    expect(vertical.strokeWidth, 6);
  });

  test('scaled preview and PDF keep shape strokes inside every edge', () {
    for (final size in [const Size(400, 600), const Size(600, 400)]) {
      for (final x in [0.0, 1.0]) {
        for (final y in [0.0, 1.0]) {
          final item = EditorOverlayItem(
            type: ElementType.shape,
            position: Offset(x, y),
            strokeWidth: 4,
          );
          final box = item.bounds(size);
          final preview = item.bounds(size * 2, scale: 2);
          expect(
            preview,
            Rect.fromPoints(box.topLeft * 2, box.bottomRight * 2),
          );
          expect(box.inflate(2).intersect(Offset.zero & size), box.inflate(2));
          expect(box.width, closeTo(size.width * .35, .001));
        }
      }
    }
  });

  testWidgets('folder import retains an existing file with the same name', (
    tester,
  ) async {
    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    messenger.setMockMethodCallHandler(permissions, (_) async => 1);
    addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));
    await tester.binding.setSurfaceSize(const Size(400, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final old = File('${temp.path}/notes.txt')..writeAsStringSync('Keep me');
    final picked = File('${cache.path}/notes.txt')
      ..writeAsStringSync('New content');
    FilePicker.platform = _Import(picked);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(900, 850),
        builder: (_, _) => MaterialApp(
          home: FolderDocumentsPage(folder: folder, initialFiles: [old]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = tester
        .widgetList<BubbleButton>(find.byType(BubbleButton))
        .singleWhere((b) => b.icon == Icons.add);
    await tester.runAsync(() async {
      await button.onTap();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump(const Duration(milliseconds: 100));
    expect(old.readAsStringSync(), 'Keep me');
    expect(
      File('${temp.path}/notes (1).txt').readAsStringSync(),
      'New content',
    );
  });
  test(
    'overwrite preserves pages added externally since the session opened',
    () async {
      expect(await PdfSaveService.canOverwrite(source), isTrue);
      final opened = await PdfSaveService.snapshot(source);
      mark();
      source.writeAsBytesSync(makePdf(['Original', 'Added later']));
      try {
        final data = await PdfHelper.compileSessionBytes(session: session);
        await PdfSaveService.overwrite(
          source,
          data,
          session.pages.length,
          openedCopy: opened,
        );
      } on FormatException {
        /* Refusing a stale save is acceptable. */
      }
      expect(readContent(source.readAsBytesSync()), contains('Added later'));
    },
  );
  test('overwrite detects an external replacement after compilation', () async {
    expect(await PdfSaveService.canOverwrite(source), isTrue);
    final opened = await PdfSaveService.snapshot(source);
    mark();
    final data = await PdfHelper.compileSessionBytes(session: session);
    source.writeAsBytesSync(makePdf(['New version']));
    try {
      await PdfSaveService.overwrite(
        source,
        data,
        session.pages.length,
        openedCopy: opened,
      );
    } on FormatException {
      /* Refusing a stale save is acceptable. */
    }
    expect(readContent(source.readAsBytesSync()), contains('New version'));
  });
  test('a cached page preview alone must not replace searchable text', () async {
    // State after opening the rearranger image editor and backing out without Save.
    final preview = File('${cache.path}/page.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 60)));
    page.cachedImagePath = preview.path;
    expect(page.newImageFilePath, isNull);
    final bytes = await PdfHelper.compileSessionBytes(session: session);
    expect(readContent(bytes), contains('Original'));
  });
  test('recursive listing returns both root and nested documents', () async {
    File('${cache.path}/nested.pdf').writeAsBytesSync(makePdf(['Nested']));
    final files = await FolderStorageService.getFolderFiles(
      folder,
      recursive: true,
    );
    expect(
      files.map((f) => f.uri.pathSegments.last),
      unorderedEquals(['report.pdf', 'nested.pdf']),
    );
  });
  test(
    'compression only returns a result when it reduces the file size',
    () async {
      final compressed = await PdfHelper.compressPdfOrImageFile(
        inputFile: source,
      );
      if (compressed != null) {
        expect(compressed.lengthSync(), lessThan(source.lengthSync()));
      }
    },
  );

  test(
    'different saved drafts remain visible after changing folders',
    () async {
      Hive.init(temp.path);
      final box = await Hive.openBox('pdfhawk_box');
      try {
        Map<String, dynamic> draft(String text) => WriterDocumentModel(
          quillDeltaJson: jsonEncode([
            {'insert': '$text\n'},
          ]),
          overlays: [],
        ).toJson();
        final first = await HawkCryptoService.saveHawkFile(
          'Notes',
          draft('One'),
        );
        await StorageService.setCustomHawkSaveDirectory(cache.path);
        final second = await HawkCryptoService.saveHawkFile(
          'Notes',
          draft('Two'),
        );
        expect(first.path, isNot(second.path));
        final saved = await HawkCryptoService.getSavedHawkFiles();
        expect(
          saved.map((f) => f.path),
          unorderedEquals([first.path, second.path]),
        );
      } finally {
        await box.close();
      }
    },
  );

  testWidgets('a page removed in Preview stays removed when Preview reopens', (
    tester,
  ) async {
    const gallery = MethodChannel('com.fluttercandies/photo_manager');
    messenger.setMockMethodCallHandler(gallery, (_) async => 2);
    addTearDown(() => messenger.setMockMethodCallHandler(gallery, null));
    final images = [
      for (final name in ['one', 'two'])
        (File('${temp.path}/$name.png')..writeAsBytesSync(
              img.encodePng(img.Image(width: 30, height: 40)),
            ))
            .path,
    ];
    final routes = _Routes();
    await tester.binding.setSurfaceSize(const Size(420, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(850, 850),
        builder: (_, _) => MaterialApp(
          navigatorObservers: [routes],
          home: ImageToPdfPage(initialImagePaths: images),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final ctx = tester.element(find.byType(ImageToPdfPage));
    Future<List<String>> preview() async {
      final button = tester.widget<InkWell>(
        find
            .ancestor(of: find.text('Preview'), matching: find.byType(InkWell))
            .first,
      );
      // Inspect the actual route arguments, then simulate Preview returning with
      // one page left. No platform PDF surface or gallery is needed.
      final result = await tester.runAsync(() async {
        final before = routes.pages.length;
        button.onTap!();
        for (int t = 0; t < 100 && routes.pages.length == before; t++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final preview = routes.pages.last.builder(ctx) as ImageToPdfPreviewPage;
        final paths = List<String>.of(preview.orderedImagePaths);
        Navigator.of(ctx).pop<List<String>>([images.first]);
        return paths;
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      return result!;
    }

    expect(await preview(), images);
    expect(await preview(), [images.first]);
  });

  testWidgets('Writer previews the chosen shape fill before PDF export', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final shape = WriterElement(
      id: 'red',
      type: ElementType.shape,
      shapeType: ShapeType.rectangle,
      fillColorValue: 0xffff0000,
      borderColorValue: 0xff00ff00,
      borderWidth: 3,
    );
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(400, 800),
        builder: (_, _) => MaterialApp(
          localizationsDelegates: const [FlutterQuillLocalizations.delegate],
          home: PdfWriterPage(initialElements: [shape]),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 20));
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<ShapePainter>()
        .single;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 20));
    expect(painter.fillColor, const Color(0xffff0000));
    expect(painter.isFilled, isTrue);
  });
}
