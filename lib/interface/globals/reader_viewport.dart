import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Shared single/spread navigation. A fixed extent lets Flutter jump to a
/// distant row without building every page between here and the destination.
class ReaderViewport extends StatefulWidget {
  final int pages, selected;
  final bool spread, locked;
  final Axis axis;
  final double pageAspect, horizontalInset, verticalInset, gap;
  final EdgeInsets padding;
  final IndexedWidgetBuilder pageBuilder;
  final ValueChanged<int> onChanged;

  const ReaderViewport({
    super.key,
    required this.pages,
    required this.selected,
    required this.spread,
    required this.axis,
    required this.locked,
    required this.pageAspect,
    required this.horizontalInset,
    required this.verticalInset,
    required this.gap,
    required this.padding,
    required this.pageBuilder,
    required this.onChanged,
  });

  @override
  State<ReaderViewport> createState() => _ReaderViewportState();
}

class _ReaderViewportState extends State<ReaderViewport> {
  ScrollController? _scroll;
  int get _columns => widget.spread ? 2 : 1;
  int get _rows => (widget.pages + _columns - 1) ~/ _columns;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  Widget _row(BuildContext context, int row) {
    if (!widget.spread) return widget.pageBuilder(context, row);
    final first = row * 2;
    return Row(
      children: [
        Expanded(child: widget.pageBuilder(context, first)),
        SizedBox(width: widget.gap),
        if (first + 1 < widget.pages)
          Expanded(child: widget.pageBuilder(context, first + 1))
        else
          const Spacer(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final physics = widget.locked
        ? const NeverScrollableScrollPhysics()
        : const BouncingScrollPhysics();
    final initial = widget.selected ~/ _columns;
    if (widget.axis == Axis.horizontal) {
      _scroll ??= PageController(initialPage: initial, keepPage: false);
      return Padding(
        padding: EdgeInsets.only(top: widget.padding.top),
        child: PageView.builder(
          controller: _scroll as PageController,
          physics: physics,
          itemCount: _rows,
          itemBuilder: _row,
          onPageChanged: (row) => widget.onChanged(row * _columns),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final width =
            (box.maxWidth - (widget.spread ? widget.gap : 0)) / _columns;
        final height =
            math.max(1.0, width - 2 * widget.horizontalInset) /
                widget.pageAspect +
            2 * widget.verticalInset;
        _scroll ??= ScrollController(
          initialScrollOffset: initial * height,
          keepScrollOffset: false,
        );
        return NotificationListener<ScrollUpdateNotification>(
          onNotification: (event) {
            if (event.depth == 0) {
              final row = (event.metrics.pixels / height).round().clamp(
                0,
                _rows - 1,
              );
              if (row != widget.selected ~/ _columns) {
                widget.onChanged(row * _columns);
              }
            }
            return false;
          },
          child: ListView.builder(
            controller: _scroll,
            physics: physics,
            padding: widget.padding,
            itemCount: _rows,
            itemExtent: height,
            itemBuilder: _row,
          ),
        );
      },
    );
  }
}
