// Run with flutter test benchmark/large_documents.dart -r expanded
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:image/image.dart' as img;
import 'package:pdfhawk/logic/helpers/image_to_pdf_helper.dart';
import 'package:pdfhawk/logic/services/image_preview.dart';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfhawk/logic/helpers/pdf_helper.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

// Build a deterministic fixture without holding the scan in the Dart heap.
File fixture(Directory dir, {required bool scan}) {
  final file = File('${dir.path}/$scan.pdf');
  final out = file.openSync(mode: FileMode.write);
  final offsets = <int>[];
  void obj(String body) {
    offsets.add(out.positionSync());
    out.writeStringSync('${offsets.length} 0 obj\n$body\nendobj\n');
  }

  out.writeStringSync('%PDF-1.5\n');
  obj('<< /Type /Catalog /Pages 2 0 R >>');
  final pages = List.generate(500, (i) => '${4 + i * 2} 0 R').join(' ');
  obj('<< /Type /Pages /Count 500 /Kids [$pages] >>');
  obj('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  for (var i = 0; i < 500; i++) {
    final image = scan && i == 499;
    final xobj = image ? '/XObject << /Scan 1004 0 R >>' : '';
    obj(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
      '/Resources << /Font << /F1 3 0 R >> $xobj >> /Contents ${5 + i * 2} 0 R >>',
    );
    final stream =
        '${image ? "q 600 0 0 600 0 0 cm /Scan Do Q " : ""}'
        'BT /F1 12 Tf 50 750 Td (Page ${i + 1}) Tj ET';
    obj('<< /Length ${stream.length} >>\nstream\n$stream\nendstream');
  }
  if (scan) {
    offsets.add(out.positionSync());
    out.writeStringSync(
      '1004 0 obj\n<< /Type /XObject /Subtype /Image '
      '/Width 6000 /Height 6000 /ColorSpace /DeviceRGB /BitsPerComponent 8 '
      '/Length 108000000 >>\nstream\n',
    );
    final block = Uint8List(1080000);
    for (var i = 0; i < 100; i++) {
      out.writeFromSync(block);
    }
    out.writeStringSync('\nendstream\nendobj\n');
  }
  final start = out.positionSync();
  out.writeStringSync('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    out.writeStringSync("${offset.toString().padLeft(10, '0')} 00000 n \n");
  }
  out.writeStringSync(
    'trailer\n<< /Root 1 0 R /Size ${offsets.length + 1} >>\nstartxref\n$start\n%%EOF\n',
  );
  out.closeSync();
  return file;
}

Future<void> measure(String label, Future<void> Function() action) async {
  final clock = Stopwatch()..start();
  var last = 0, gap = 0;
  void tick() {
    final now = clock.elapsedMilliseconds;
    if (now - last > gap) gap = now - last;
    last = now;
  }

  final timer = Timer.periodic(const Duration(milliseconds: 10), (_) => tick());
  try {
    await action();
  } finally {
    tick();
    timer.cancel();
    // ignore: avoid_print
    print(
      '$label elapsed=${clock.elapsedMilliseconds}ms maxTickGap=${gap}ms peakRSS=${ProcessInfo.maxRss ~/ 1048576}MiB',
    );
  }
}

void main() {
  test('large documents', () async {
    final dir = await Directory.systemTemp.createTemp('hawk-bench-');
    addTearDown(() async {
      PdfHelper.clearTextLinesCache();
      await dir.delete(recursive: true);
    });
    final source = fixture(dir, scan: false);
    final session = PdfEditSession(
      originalFile: source,
      pages: List.generate(
        500,
        (i) => PdfPageModel(
          originalPageIndex: i + 1,
          drawings: [],
          width: 612,
          height: 792,
        ),
      ),
    );
    await measure('500-page export', () async {
      final bytes = await PdfHelper.compileSessionBytes(session: session);
      final doc = PdfDocument(inputBytes: bytes);
      expect(doc.pages.count, 500);
      doc.dispose();
    });
    final big = fixture(dir, scan: true);
    await measure('103 MiB text selection', () async {
      for (var i = 1; i <= 5; i++) {
        final lines = await PdfHelper.extractPageTextLines(
          pdfFile: big,
          pageNumber: i,
        );
        expect(lines.first.text, contains('Page $i'));
      }
    });
    PdfHelper.clearTextLinesCache();
    final jpeg = File('${dir.path}/scan.jpg');
    await Isolate.run(() {
      final scan = img.Image(width: 4000, height: 3000);
      jpeg.writeAsBytesSync(img.encodeJpg(scan));
    });
    await measure('12 MP scan preview and export', () async {
      final preview = await ImagePreview.load(jpeg.path);
      try {
        expect(preview.texture.width, 2048);
        expect(preview.texture.height, 1536);
      } finally {
        preview.dispose();
      }
      final bytes = await ImageToPdfHelper.compileImagesToPdfBytes([jpeg.path]);
      final doc = PdfDocument(inputBytes: bytes);
      expect(doc.pages[0].size.width, 4000);
      expect(doc.pages[0].size.height, 3000);
      doc.dispose();
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
