import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfhawk/logic/helpers/pdf_helper.dart';
import 'package:pdfhawk/logic/services/pdf_save_service.dart';
import 'package:pdfhawk/logic/services/storage_service.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

class _CancelledPicker extends FilePicker {
  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async => null;
}

Uint8List sample(String label, Size size, {bool rotate = false}) {
  final doc = PdfDocument();
  try {
    doc.pageSettings.orientation = size.width > size.height
        ? PdfPageOrientation.landscape
        : PdfPageOrientation.portrait;
    doc.pageSettings.size = size;
    doc.pageSettings.margins.all = 0;
    if (rotate) doc.pageSettings.rotate = PdfPageRotateAngle.rotateAngle90;
    doc.pages.add().graphics.drawString(
      label,
      PdfStandardFont(PdfFontFamily.helvetica, 12),
      bounds: const Rect.fromLTWH(4, 6, 120, 20),
    );
    return Uint8List.fromList(doc.saveSync());
  } finally {
    doc.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory cache;
  late File portrait;
  late File landscape;
  const small = Size(245, 560);
  const wide = Size(792, 612);
  const provider = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('hawk_integrity_');
    cache = await Directory(p.join(root.path, 'cache')).create();
    messenger.setMockMethodCallHandler(
      provider,
      (call) async =>
          call.method == 'getTemporaryDirectory' ? cache.path : root.path,
    );
    portrait = await File(
      p.join(root.path, 'receipt.pdf'),
    ).writeAsBytes(sample('Receipt', small));
    landscape = await File(
      p.join(root.path, 'wide.pdf'),
    ).writeAsBytes(sample('Landscape', wide));
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(provider, null);
    await root.delete(recursive: true);
  });

  test(
    'merge and split preserve dimensions, rotation, order and text',
    () async {
      final rotated = await File(
        p.join(root.path, 'rotated.pdf'),
      ).writeAsBytes(sample('Rotated', small, rotate: true));
      final merged = await PdfHelper.mergePdfs(
        pdfFiles: [landscape, portrait, rotated],
      );
      final split = await PdfHelper.splitPdf(
        pdfFile: merged,
        ranges: [
          [1, 2],
          [3, 3],
        ],
      );
      expect(split, hasLength(2));
      void verify(File file, List<int> indices) {
        final doc = PdfDocument(inputBytes: file.readAsBytesSync());
        try {
          expect(doc.pages.count, indices.length);
          for (var i = 0; i < indices.length; i++) {
            final index = indices[i];
            expect(doc.pages[i].size, index == 0 ? wide : small);
            expect(
              doc.pages[i].rotation,
              index == 2
                  ? PdfPageRotateAngle.rotateAngle90
                  : PdfPageRotateAngle.rotateAngle0,
            );
            expect(
              PdfTextExtractor(
                doc,
              ).extractText(startPageIndex: i, endPageIndex: i),
              contains(['Landscape', 'Receipt', 'Rotated'][index]),
            );
          }
        } finally {
          doc.dispose();
        }
      }

      verify(merged, [0, 1, 2]);
      verify(split.first, [0, 1]);
      verify(split.last, [2]);
    },
  );

  test(
    'missing merge input fails before reading or exporting any PDF',
    () async {
      await portrait.writeAsBytes([1, 2]);
      await landscape.delete();
      await expectLater(
        PdfHelper.mergePdfs(pdfFiles: [portrait, landscape]),
        throwsA(
          isA<FileSystemException>().having(
            (e) => e.path,
            'path',
            landscape.path,
          ),
        ),
      );
      expect(root.listSync(), hasLength(2));
    },
  );

  test('invalid later split range leaves no partial output', () async {
    await expectLater(
      PdfHelper.splitPdf(
        pdfFile: portrait,
        ranges: [
          [1, 1],
          [1, 2],
        ],
      ),
      throwsArgumentError,
    );
    expect(root.listSync(), hasLength(3));
  });

  test(
    'cached intents, picker copies and directory grants require Save As',
    () async {
      for (final folder in ['opened_pdfs', 'file_picker']) {
        final dir = await Directory(p.join(cache.path, folder)).create();
        final copy = await portrait.copy(p.join(dir.path, 'copy.pdf'));
        expect(await PdfSaveService.canOverwrite(copy), isFalse);
        await expectLater(
          PdfSaveService.overwrite(
            copy,
            await landscape.readAsBytes(),
            1,
            openedCopy: await PdfSaveService.snapshot(copy),
          ),
          throwsA(isA<FileSystemException>()),
        );
        expect(await copy.readAsBytes(), await portrait.readAsBytes());
      }
      expect(
        await PdfSaveService.canOverwrite(portrait, safDirectoryUri: 'tree'),
        isFalse,
      );
    },
  );

  test('failed validation leaves original intact and cleans staging', () async {
    final before = await portrait.readAsBytes();
    for (final invalid in [Uint8List(0), await landscape.readAsBytes()]) {
      await expectLater(
        PdfSaveService.overwrite(
          portrait,
          invalid,
          2,
          openedCopy: await PdfSaveService.snapshot(portrait),
        ),
        throwsA(anything),
      );
      expect(await portrait.readAsBytes(), before);
      expect(root.listSync(), hasLength(3));
    }
  });

  test('successful replacement reopens with the intended pages', () async {
    final bytes = await landscape.readAsBytes();
    await PdfSaveService.overwrite(
      portrait,
      bytes,
      1,
      openedCopy: await PdfSaveService.snapshot(portrait),
    );
    expect(await portrait.readAsBytes(), bytes);
    PdfSaveService.validate(await portrait.readAsBytes(), 1);
    expect(root.listSync(), hasLength(3));
  });

  test(
    'reordered session saves at source size and reopens in the new order',
    () async {
      final session = PdfEditSession(
        originalFile: portrait,
        pages: [
          for (final file in [landscape, portrait])
            PdfPageModel(
              sourcePdfFile: file,
              originalPageIndex: 1,
              drawings: [],
              width: small.width,
              height: small.height,
            ),
        ],
      );
      final bytes = await PdfHelper.compileSessionBytes(session: session);
      await PdfSaveService.overwrite(
        portrait,
        bytes,
        2,
        openedCopy: await PdfSaveService.snapshot(portrait),
      );
      final reopened = PdfDocument(inputBytes: await portrait.readAsBytes());
      try {
        expect(reopened.pages[0].size, wide);
        expect(reopened.pages[1].size, small);
        expect(PdfTextExtractor(reopened).extractText(), contains('Landscape'));
      } finally {
        reopened.dispose();
      }
    },
  );

  test('cancelled Save As writes nothing', () async {
    FilePicker.platform = _CancelledPicker();
    final before = await portrait.readAsBytes();
    expect(
      await PdfSaveService.saveAs(
        'receipt.pdf',
        await landscape.readAsBytes(),
        1,
      ),
      isFalse,
    );
    expect(await portrait.readAsBytes(), before);
    expect(root.listSync(), hasLength(3));
  });

  test(
    'simultaneous exports never clobber existing or competing files',
    () async {
      final before = await portrait.readAsBytes();
      final copies = await Future.wait([
        for (var i = 0; i < 3; i++)
          StorageService.saveExportedFile(
            fileName: 'receipt.pdf',
            customDirectoryPath: root.path,
            bytes: [i],
          ),
      ]);
      expect(copies.map((f) => f.path).toSet(), hasLength(3));
      expect(await portrait.readAsBytes(), before);
      for (var i = 0; i < 3; i++) {
        expect(await copies[i].readAsBytes(), [i]);
      }
    },
  );
}
