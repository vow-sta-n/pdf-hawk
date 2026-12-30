import 'dart:convert';
import 'dart:io';
import 'package:pdfhawk/logic/services/pdf_text_reader.dart';
import 'package:pdfhawk/interface/globals/pdf_page_renderer.dart';
import 'package:pdfhawk/data/models/writer_layout.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:pdfhawk/data/class/editor_overlay_item.dart';
import 'package:pdfhawk/data/models/writer_element.dart';
import 'package:pdfhawk/data/res/enum.dart';
import 'package:pdfhawk/logic/services/reader_session.dart';
import 'package:pdfhawk/logic/services/image_save_service.dart';
import 'package:pdfhawk/logic/services/writer_archive.dart';
import 'package:pdfhawk/logic/services/writer_recovery.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfhawk/data/models/writer_document_model.dart';
import 'package:pdfhawk/logic/helpers/pdf_helper.dart';
import 'package:pdfhawk/logic/services/hawk_crypto_service.dart';
import 'package:pdfhawk/logic/services/pdf_save_service.dart';
import 'package:pdfhawk/logic/services/writer_pdf_export.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const provider = MethodChannel('plugins.flutter.io/path_provider');
  const recovery = MethodChannel('com.novaturients.pdfhawk/recovery');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp;
  late File file;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('hawk-regression-');
    file = File('${temp.path}/form.pdf');
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(provider, null);
    messenger.setMockMethodCallHandler(recovery, null);
    temp.deleteSync(recursive: true);
  });

  PdfPageModel model() => PdfPageModel(
    originalPageIndex: 1,
    sourcePdfFile: file,
    drawings: [],
    width: 595,
    height: 842,
  );
  DrawingPath stroke() => DrawingPath(
    points: [const Offset(20, 20), const Offset(60, 30)],
    color: Colors.black,
    strokeWidth: 2,
    isHighlighter: false,
  );

  test(
    'a validated edit preserves fields, link annotations and bookmarks',
    () async {
      final d = PdfDocument();
      try {
        final p = d.pages.add();
        p.graphics.drawString(
          'Test Body',
          PdfStandardFont(PdfFontFamily.helvetica, 14),
        );
        d.form.fields.add(
          PdfTextBoxField(
            p,
            'Address',
            const Rect.fromLTWH(10, 80, 150, 25),
            text: 'Main Street',
          ),
        );
        p.annotations.add(
          PdfUriAnnotation(
            bounds: const Rect.fromLTWH(100, 120, 50, 30),
            uri: 'https://example.org',
          ),
        );
        d.bookmarks.add('Chapter 1').destination = PdfDestination(p);
        await file.writeAsBytes(d.saveSync());
      } finally {
        d.dispose();
      }

      List<int> counts(List<int> bytes) {
        final doc = PdfDocument(inputBytes: bytes);
        try {
          return [
            doc.form.fields.count,
            doc.pages[0].annotations.count,
            doc.bookmarks.count,
          ];
        } finally {
          doc.dispose();
        }
      }

      final original = await file.readAsBytes();
      final before = counts(original);
      expect(before, [1, 1, 1]);
      final page = model()..drawings.add(stroke());
      final data = await PdfHelper.compileSessionBytes(
        session: PdfEditSession(originalFile: file, pages: [page]),
      );
      PdfSaveService.validate(data, 1);
      expect(counts(data), before);
      final cache = Directory('${temp.path}/cache')..createSync();
      messenger.setMockMethodCallHandler(provider, (call) async => cache.path);
      final empty = PdfDocument();
      empty.pages.add();
      final lost = Uint8List.fromList(empty.saveSync());
      empty.dispose();
      await expectLater(
        PdfSaveService.overwrite(
          file,
          lost,
          1,
          openedCopy: await PdfSaveService.snapshot(file),
        ),
        throwsFormatException,
      );
      expect(await file.readAsBytes(), original);
      await PdfSaveService.overwrite(
        file,
        data,
        1,
        openedCopy: await PdfSaveService.snapshot(file),
      );
      expect(counts(await file.readAsBytes()), before);
      final saved = PdfDocument(inputBytes: data);
      try {
        expect((saved.form.fields[0] as PdfTextBoxField).text, 'Main Street');
        expect(
          (saved.pages[0].annotations[0] as PdfUriAnnotation).uri,
          'https://example.org',
        );
        expect(saved.bookmarks[0].destination!.page, saved.pages[0]);
      } finally {
        saved.dispose();
      }
    },
  );

  test(
    'new drafts with duplicate titles do not replace earlier drafts',
    () async {
      final a = await HawkCryptoService.saveHawkFile('Notes', {
        'text': 'A',
      }, folderPath: temp.path);
      try {
        await HawkCryptoService.saveHawkFile('Notes', {
          'text': 'B',
        }, folderPath: temp.path);
      } on PathExistsException {
        // Refusing to overwrite is also acceptable.
      }
      expect((await HawkCryptoService.readHawkFile(a))['text'], 'A');
    },
  );

  WriterDocumentModel draft(List<Map<String, Object>> ops) =>
      WriterDocumentModel(
        quillDeltaJson: jsonEncode([
          {'insert': 'Start\n'},
          ...ops,
          {'insert': 'End\n'},
        ]),
        overlays: [],
      );
  Future<String> exportText(WriterDocumentModel document) async {
    final data = await WriterPdfExport.compile(document);
    final doc = PdfDocument(inputBytes: data);
    try {
      return PdfTextExtractor(doc).extractText().replaceAll(RegExp(r'\s+'), '');
    } finally {
      doc.dispose();
    }
  }

  test('Japanese and Russian text survive export', () async {
    final text = await exportText(
      draft([
        {'insert': '\u65e5\u672c\u8a9e \u041f\u0440\u0438\u0432\u0435\u0442\n'},
      ]),
    );
    expect(
      text,
      contains('\u65e5\u672c\u8a9e\u041f\u0440\u0438\u0432\u0435\u0442'),
    );
  });

  for (final missing in [true, false]) {
    final condition = missing ? 'missing' : 'corrupt';
    test('a $condition inline image prevents silent partial export', () async {
      final path = File('${temp.path}/picture.png');
      if (!missing) await path.writeAsString('incomplete');
      final document = draft([
        {
          'insert': {'image': path.path},
        },
        {'insert': '\n'},
      ]);
      await expectLater(
        WriterPdfExport.compile(document),
        throwsA(isA<Exception>()),
      );
    });
  }

  test(
    'Share sends the current annotated PDF and leaves the source intact',
    () async {
      final d = PdfDocument();
      d.pages.add();
      final original = d.saveSync();
      d.dispose();
      await file.writeAsBytes(original);
      final page = model();
      final session = ReaderSession(
        PdfEditSession(originalFile: file, pages: [page]),
      );
      expect((await session.prepareShare()).files!.single.path, file.path);
      page.overlays.add(
        EditorOverlayItem(
          type: ElementType.text,
          text: 'Review',
          textColor: Colors.black,
        ),
      );
      for (var i = 0; i < 2; i++) {
        final share = await session.prepareShare();
        expect(share.fileNameOverrides, ['edited_form.pdf']);
        final output = PdfDocument(
          inputBytes: await share.files!.single.readAsBytes(),
        );
        try {
          expect(PdfTextExtractor(output).extractText(), contains('Review'));
        } finally {
          output.dispose();
        }
      }
      page.overlays.add(
        EditorOverlayItem(
          type: ElementType.image,
          imagePath: '${temp.path}/missing.png',
        ),
      );
      await expectLater(session.prepareShare(), throwsA(isA<Exception>()));
      expect(await file.readAsBytes(), original);
    },
  );

  test(
    'simultaneous draft titles that sanitize identically stay distinct',
    () async {
      final files = await Future.wait([
        for (final name in ['A:B', 'A?B', 'A_B'])
          HawkCryptoService.saveHawkFile(name, {
            'title': name,
          }, folderPath: temp.path),
      ]);
      expect(files.map((f) => f.path).toSet(), hasLength(3));
      expect(
        await Future.wait(
          files.map(
            (f) async => (await HawkCryptoService.readHawkFile(f))['title'],
          ),
        ),
        ['A:B', 'A?B', 'A_B'],
      );
    },
  );

  test('draft images survive cache deletion with all page settings', () async {
    final picture = File('${temp.path}/picker.png');
    final bytes = img.encodePng(img.Image(width: 4, height: 6, numChannels: 4));
    await picture.writeAsBytes(bytes);
    final doc = WriterDocumentModel(
      quillDeltaJson: jsonEncode([
        {
          'insert': {'image': picture.path},
        },
        {'insert': '\n'},
      ]),
      pageWidth: 400,
      pageHeight: 700,
      pageColorHex: 'ffffeedd',
      marginTop: 21,
      marginBottom: 25,
      marginLeft: 17,
      marginRight: 18,
      overlays: [
        WriterElement(
          id: '1',
          type: ElementType.image,
          imagePath: picture.path,
        ),
      ],
    );
    final source = await HawkCryptoService.saveHawkFile(
      'AutoSaved_Notes',
      doc.toJson(),
      folderPath: temp.path,
    );
    final initial = await source.readAsBytes();
    await picture.delete();
    final data = await HawkCryptoService.readHawkFile(source);
    expect(data['images'], hasLength(1));
    final archive = await WriterArchive.open(data, cache: temp);
    final restored = archive.document;
    final inline =
        jsonDecode(restored.quillDeltaJson)[0]['insert']['image'] as String;
    expect(await File(inline).readAsBytes(), bytes);
    expect(restored.overlays.single.imagePath, inline);
    for (final key in [
      'pageWidth',
      'pageHeight',
      'marginTop',
      'marginBottom',
      'marginLeft',
      'marginRight',
      'pageColorHex',
    ]) {
      expect(restored.toJson()[key], doc.toJson()[key]);
    }
    final output = await WriterPdfExport.compile(restored);
    expect(output, isNotEmpty);
    await archive.close();
    expect(File(inline).existsSync(), isFalse);
    expect(await source.readAsBytes(), initial);
  });

  test(
    'recovery writes and clear are ordered and scoped to the editor',
    () async {
      final records = <String, Uint8List>{};
      messenger.setMockMethodCallHandler(recovery, (call) async {
        if (call.method == 'list') return records.keys.toList();
        final id = call.arguments['id'] as String;
        if (call.method == 'read') return records[id];
        if (call.method == 'write') {
          records[id] = call.arguments['bytes'] as Uint8List;
        }
        if (call.method == 'delete') records.remove(id);
        return null;
      });
      final a = WriterRecovery('123');
      final b = WriterRecovery('456');
      await b.write(
        draft([
          {'insert': 'other'},
        ]).toJson(),
      );
      await Future.wait([
        a.write(
          draft([
            {'insert': 'first'},
          ]).toJson(),
        ),
        a.clear(),
      ]);
      expect(await WriterRecovery.list(), ['456']);
      expect((await b.read())['quillDeltaJson'], contains('other'));
    },
  );

  test(
    'save image creates verified copies and leaves original alone on failure',
    () async {
      final original = await File(
        '${temp.path}/original.jpg',
      ).writeAsBytes([1, 2, 3]);
      final png = img.encodePng(img.Image(width: 3, height: 5, numChannels: 4));
      final rendered = await File('${temp.path}/preview.jpg').writeAsBytes(png);
      final saved = await ImageSaveService.saveCopy(
        original,
        rendered,
        directory: temp,
      );
      expect(saved.path, endsWith('.png'));
      expect(await saved.readAsBytes(), png);
      expect(img.decodePng(await saved.readAsBytes())!.getPixel(0, 0).a, 0);
      await expectLater(
        ImageSaveService.saveCopy(
          original,
          rendered,
          directory: Directory(original.path),
        ),
        throwsA(isA<FileSystemException>()),
      );
      await rendered.writeAsBytes([9, 8, 7]);
      await expectLater(
        ImageSaveService.saveCopy(original, rendered, directory: temp),
        throwsFormatException,
      );
      expect(await original.readAsBytes(), [1, 2, 3]);
    },
  );

  test('unsupported glyphs stop export before writing a partial PDF', () async {
    await expectLater(
      WriterPdfExport.compile(
        draft([
          {'insert': '\u{10FFFF}'},
        ]),
      ),
      throwsFormatException,
    );
  });

  test(
    'migration keeps both legacy versions until protected writes verify',
    () async {
      Hive.init(temp.path);
      final box = await Hive.openBox('pdfhawk_box');
      try {
        final first = draft([
          {'insert': 'first'},
        ]).toJson();
        final second = draft([
          {'insert': 'second'},
        ]).toJson();
        await box.put('ongoing_writer_session', first);
        final legacy = File('${temp.path}/auto_save_writer.json');
        await legacy.writeAsString(jsonEncode(second));
        messenger.setMockMethodCallHandler(provider, (_) async => temp.path);
        final records = <String, Uint8List>{};
        var fail = true;
        messenger.setMockMethodCallHandler(recovery, (call) async {
          final id = call.arguments['id'] as String;
          if (call.method == 'read') return fail ? Uint8List(0) : records[id];
          if (call.method == 'write') {
            records[id] = call.arguments['bytes'] as Uint8List;
          }
          return null;
        });
        await expectLater(
          WriterRecovery.migrateLegacy(),
          throwsFormatException,
        );
        expect(box.containsKey('ongoing_writer_session'), isTrue);
        expect(legacy.existsSync(), isTrue);
        fail = false;
        records.clear();
        await WriterRecovery.migrateLegacy();
        expect(box.containsKey('ongoing_writer_session'), isFalse);
        expect(legacy.existsSync(), isFalse);
        expect(records, hasLength(2));
        expect(
          records.values.map(
            (bytes) => jsonDecode(utf8.decode(bytes))['quillDeltaJson'],
          ),
          unorderedEquals([first['quillDeltaJson'], second['quillDeltaJson']]),
        );
      } finally {
        await box.close();
      }
    },
  );
  test('undo removes the most recently added object regardless of type', () {
    final page = model();
    final reader = ReaderSession(
      PdfEditSession(originalFile: file, pages: [page]),
    );
    reader.add(page, stroke());
    reader.add(page, EditorOverlayItem(type: ElementType.shape));
    reader.undo(page);
    expect([page.drawings.length, page.overlays.length], [1, 0]);
  });

  test('a long paragraph flows across pages without truncation', () async {
    final text = await exportText(
      draft([
        {'insert': 'word ' * 1800 + '\n'},
      ]),
    );
    expect('word'.allMatches(text).length, 1800);
    expect(text, contains('End'));
  });

  test('history restores layer order and keeps redo separate per page', () {
    final a = model(), b = model();
    final reader = ReaderSession(
      PdfEditSession(originalFile: file, pages: [a, b]),
    );
    final first = EditorOverlayItem(type: ElementType.shape);
    final second = EditorOverlayItem(type: ElementType.image);
    final path = stroke();
    reader.add(a, first);
    reader.add(a, second);
    reader.remove(a, first);
    reader.undo(a);
    expect(a.overlays, [first, second]);
    reader.add(b, path);
    expect(reader.redo(a), isTrue);
    expect(a.overlays, [second]);
    reader.beginTransform(b);
    path.translate(const Offset(4, 5));
    path.translate(const Offset(2, 3));
    reader.endTransform(b);
    reader.undo(b);
    expect(path.points.first, const Offset(20, 20));
    reader.redo(b);
    expect(path.points.first, const Offset(26, 28));
    reader.clear(b);
    reader.undo(b);
    expect(b.drawings, [path]);
    reader.add(b, stroke());
    expect(reader.redo(b), isFalse);
    expect(b.drawings, hasLength(2));
  });

  test('page sizes are loaded on demand and cached per source page', () async {
    const channel = MethodChannel('io.scer.pdf_renderer');
    final opened = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'open.document.file') {
        return {'id': 'doc', 'pagesCount': 501};
      }
      if (call.method == 'open.page') {
        final number = call.arguments['page'] as int;
        opened.add(number);
        return {
          'id': number.toString(),
          'width': number == 1 ? 300 : 600,
          'height': number == 1 ? 500 : 400,
        };
      }
      return null;
    });
    try {
      final session = await PdfHelper.startEditSession(file);
      expect(opened, isEmpty);
      final first = session.pages.first, second = session.pages[1];
      await PdfHelper.resolvePageSize(first);
      await PdfHelper.resolvePageSize(second);
      await PdfHelper.resolvePageSize(first);
      expect(
        [first.width, first.height, second.width, second.height],
        [300, 500, 600, 400],
      );
      expect(opened, [1, 2]);
    } finally {
      await PdfPageImageRenderer.closeDocument(file.path);
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test(
    'text selection uses the displayed coordinates of each rotated page',
    () async {
      final doc = PdfDocument();
      for (final angle in PdfPageRotateAngle.values) {
        final section = doc.sections!.add();
        section.pageSettings = PdfPageSettings(const Size(300, 500))
          ..rotate = angle;
        section.pageSettings.margins.all = 0;
        section.pages.add().graphics.drawString(
          'Marker',
          PdfStandardFont(PdfFontFamily.helvetica, 15),
          bounds: const Rect.fromLTWH(30, 85, 140, 30),
        );
      }
      await file.writeAsBytes(doc.saveSync());
      doc.dispose();
      final reader = PdfTextReader();
      addTearDown(reader.clear);
      const centers = [
        Offset(53, 95),
        Offset(405, 53),
        Offset(247, 405),
        Offset(95, 247),
      ];
      for (final (index, center) in centers.indexed) {
        final line = (await reader.read(file.path, index + 1)).single;
        expect(line.quarterTurns, index);
        expect(line.words.single.text, 'Marker');
        final box = line.words.single.bounds;
        expect(box.contains(center), isTrue);
        expect(line.bounds.contains(center), isTrue);
        expect(box.height > box.width, index.isOdd);
      }
    },
  );

  test(
    'a floating image on a later sheet keeps its own page and offsets',
    () async {
      final image = File('${temp.path}/picture.png');
      await image.writeAsBytes(img.encodePng(img.Image(width: 32, height: 22)));
      final picture = WriterElement(
        id: 'pic',
        type: ElementType.image,
        imagePath: image.path,
        x: 145,
        y: 670,
        width: 70,
        height: 50,
      );
      final layout = WriterLayout(400, 600);
      expect(layout.pageOf(picture.y), 1);
      expect(layout.onPage(picture), const Rect.fromLTWH(145, 70, 70, 50));
      final bytes = await WriterPdfExport.compile(
        WriterDocumentModel(
          pageWidth: 400,
          pageHeight: 600,
          marginLeft: 55,
          marginTop: 60,
          quillDeltaJson: draft([]).quillDeltaJson,
          overlays: [picture],
        ),
      );
      final pdf = PdfDocument(inputBytes: bytes);
      try {
        expect(pdf.pages.count, 2);
        expect(pdf.pages[1].size, const Size(400, 600));
        expect(
          PdfTextExtractor(pdf).extractText(startPageIndex: 0, endPageIndex: 0),
          contains('End'),
        );
      } finally {
        pdf.dispose();
      }
    },
  );
  for (final style in [
    {'list': 'ordered'},
    {'blockquote': true},
    {'code-block': true},
  ]) {
    test('a long ${style.keys.single} paragraph keeps every word', () async {
      final text = await exportText(
        draft([
          {'insert': 'word ' * 1800},
          {'insert': '\n', 'attributes': style},
        ]),
      );
      expect('word'.allMatches(text).length, 1800);
      expect(text, contains('End'));
    });
  }
}
