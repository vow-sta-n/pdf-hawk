import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfhawk/data/models/writer_layout.dart';
import 'package:pdfhawk/data/models/writer_element.dart';
import 'package:pdfhawk/data/res/enum.dart';
import 'package:pdfhawk/interface/globals/pdf_page_view_item.dart';
import 'package:pdfhawk/interface/globals/resize_drag_wrapper.dart';
import 'package:pdfhawk/interface/pages/PDFTools/ScanAndCreate/pdf_writer_page.dart';
import 'package:pdfhawk/logic/helpers/pdf_helper.dart';
import 'package:pdfhawk/logic/services/reader_session.dart';

void main() {
  Widget app(Widget home) => ScreenUtilInit(
    designSize: const Size(400, 800),
    builder: (_, _) => MaterialApp(
      localizationsDelegates: const [FlutterQuillLocalizations.delegate],
      home: home,
    ),
  );
  testWidgets(
    'pen input uses the displayed landscape page and its undo stack',
    (tester) async {
      final pages = [
        PdfPageModel(drawings: [], width: 300, height: 500),
        PdfPageModel(drawings: [], width: 600, height: 400),
      ];
      final reader = ReaderSession(
        PdfEditSession(originalFile: File('unused'), pages: pages),
      );
      var points = <Offset>[];
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Row(
              children: [
                for (final (index, page) in pages.indexed)
                  Expanded(
                    child: StatefulBuilder(
                      builder: (context, update) {
                        void change(List<Offset> next) =>
                            update(() => points = next);
                        return PdfPageViewItem(
                          pageModel: page,
                          pageIndex: index,
                          currentPageIndex: 1,
                          activeTool: EditorTool.pen,
                          selectedColor: Colors.red,
                          strokeWidth: 2,
                          currentPoints: points,
                          onDrawingStarted: change,
                          onDrawingUpdated: change,
                          onDrawingEnded: () => change([]),
                          onAddDrawings: (paths) =>
                              reader.addDrawings(page, paths),
                          onLongPressAnnotation: () {},
                          onZoomChanged: (_) {},
                          buildPageBackground: (_) => ColoredBox(
                            key: ValueKey(index),
                            color: Colors.white,
                          ),
                          selectedAnnotation: null,
                          onSelectAnnotation: (_, _) {},
                          onAnnotationMoved: () {},
                          onDeleteAnnotation: (_, _) {},
                          onUpdateAnnotationColor: (_, _) {},
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      final portrait = tester.getRect(find.byKey(const ValueKey(0)));
      final landscape = tester.getRect(find.byKey(const ValueKey(1)));
      expect(portrait.size.aspectRatio, closeTo(0.6, 0.001));
      expect(landscape.size.aspectRatio, closeTo(1.5, 0.001));
      final pen = await tester.startGesture(
        landscape.centerLeft + const Offset(10, 0),
      );
      await pen.moveBy(const Offset(45, 0));
      await tester.pump();
      await pen.moveTo(landscape.center);
      await pen.up();
      await tester.pump();
      final last = pages.last.drawings.single.points.last;
      expect(last.dx, closeTo(300, 0.01));
      expect(last.dy, closeTo(200, 0.01));
      expect(reader.undo(pages.last), isTrue);
      expect(pages.last.drawings, isEmpty);
      expect(pages.first.drawings, isEmpty);
    },
  );

  testWidgets('Writer positions an overlay relative to the scaled paper', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final overlay = WriterElement(
      id: 'shape',
      type: ElementType.shape,
      shapeType: ShapeType.rectangle,
      x: 45,
      y: 80,
      width: 100,
      height: 50,
    );
    await tester.pumpWidget(app(PdfWriterPage(initialElements: [overlay])));
    await tester.pump(const Duration(milliseconds: 20));
    final paper = tester.getRect(find.byType(QuillEditor));
    final frame = tester.getRect(find.byType(ResizeDragWrapper));
    final scale = paper.width / WriterLayout(null, null).width;
    expect(frame.left - paper.left, closeTo(45 * scale, 0.01));
    expect(frame.top - paper.top, closeTo(80 * scale, 0.01));
    expect(frame.width, closeTo(100 * scale, 0.01));
    expect(frame.height, closeTo(50 * scale, 0.01));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('a continuous drag crosses the fitted sheet boundary', (
    tester,
  ) async {
    final layout = WriterLayout(400, 300);
    var box = const Rect.fromLTWH(40, 240, 150, 60);
    await tester.pumpWidget(
      app(
        Scaffold(
          body: StatefulBuilder(
            builder: (_, update) => Stack(
              children: [
                ResizeDragWrapper(
                  x: box.left,
                  y: box.top,
                  width: box.width,
                  height: box.height,
                  isSelected: true,
                  onTap: () {},
                  onDoubleTap: () {},
                  onLongPress: () {},
                  onRectChanged: (rect) => update(() => box = layout.fit(rect)),
                  child: const ColoredBox(color: Colors.teal),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final drag = await tester.startGesture(box.center);
    for (var i = 0; i < 12; i++) {
      await drag.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await drag.up();
    expect(layout.pageOf(box.top), 1);
    expect(box.size, const Size(150, 60));
  });
}
