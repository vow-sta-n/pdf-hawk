import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfhawk/interface/globals/reader_viewport.dart';

void main() {
  testWidgets('distant jumps are lazy and an odd final spread has one page', (
    tester,
  ) async {
    final built = <int>[];
    Widget viewport(Axis axis, bool spread, int selected) => MaterialApp(
      home: Scaffold(
        body: ReaderViewport(
          key: ValueKey((axis, spread, selected)),
          pages: 501,
          selected: selected,
          spread: spread,
          axis: axis,
          locked: false,
          pageAspect: 0.75,
          horizontalInset: 4,
          verticalInset: 2,
          gap: 10,
          padding: const EdgeInsets.only(top: 60, bottom: 140),
          pageBuilder: (_, index) {
            built.add(index);
            return Text('Page $index');
          },
          onChanged: (_) {},
        ),
      ),
    );
    for (final axis in Axis.values) {
      for (final spread in [false, true]) {
        built.clear();
        await tester.pumpWidget(viewport(axis, spread, 500));
        await tester.pumpAndSettle();
        expect(find.text('Page 500'), findsOneWidget);
        expect(built, isNot(contains(501)));
        expect(built.length, lessThan(15));
      }
    }
  });
}
