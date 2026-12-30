import 'dart:ui';

/// Model representing a word inside an extracted PDF text line
class PdfTextWordModel {
  final String text;
  final Rect bounds;

  const PdfTextWordModel({required this.text, required this.bounds});
}

/// Model representing an extracted line of text from a PDF page with its geometric bounding box
class PdfTextLineModel {
  final String text;
  final Rect bounds;
  final double fontSize;
  final int pageNumber;
  final List<PdfTextWordModel> words;
  final int quarterTurns;

  const PdfTextLineModel({
    required this.text,
    required this.bounds,
    this.fontSize = 12.0,
    required this.pageNumber,
    this.words = const [],
    this.quarterTurns = 0,
  });
}

/// Convert between PDF text coordinates and the clockwise-rotated viewport.
/// Passing Size.zero rotates around the origin for relative line measurements.
Rect turnBounds(Rect box, int turns, [Size page = Size.zero]) => switch (turns %
    4) {
  1 => Rect.fromLTWH(page.height - box.bottom, box.left, box.height, box.width),
  2 => Rect.fromLTWH(
    page.width - box.right,
    page.height - box.bottom,
    box.width,
    box.height,
  ),
  3 => Rect.fromLTWH(box.top, page.width - box.right, box.height, box.width),
  _ => box,
};
