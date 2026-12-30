/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:gap/gap.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdfhawk/data/res/utils.dart';

class MarginGuidePainter extends CustomPainter {
  final bool isDark;
  final Color? guideColor;

  MarginGuidePainter({required this.isDark, this.guideColor});

  @override
  void paint(Canvas canvas, Size size) {
    final color =
        guideColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.18)
            : const Color(0xFF6366F1).withValues(alpha: 0.22));

    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    // 1. Subtle dashed border around printable margin area
    const dashWidth = 4.0;
    const dashSpace = 4.0;

    // Top border
    double startX = 0;
    while (startX < size.width) {
      canvas.drawLine(
        Offset(startX, 0),
        Offset(
          startX + dashWidth > size.width ? size.width : startX + dashWidth,
          0,
        ),
        paint,
      );
      startX += dashWidth + dashSpace;
    }

    // Bottom border
    startX = 0;
    while (startX < size.width) {
      canvas.drawLine(
        Offset(startX, size.height),
        Offset(
          startX + dashWidth > size.width ? size.width : startX + dashWidth,
          size.height,
        ),
        paint,
      );
      startX += dashWidth + dashSpace;
    }

    // Left border
    double startY = 0;
    while (startY < size.height) {
      canvas.drawLine(
        Offset(0, startY),
        Offset(
          0,
          startY + dashWidth > size.height ? size.height : startY + dashWidth,
        ),
        paint,
      );
      startY += dashWidth + dashSpace;
    }

    // Right border
    startY = 0;
    while (startY < size.height) {
      canvas.drawLine(
        Offset(size.width, startY),
        Offset(
          size.width,
          startY + dashWidth > size.height ? size.height : startY + dashWidth,
        ),
        paint,
      );
      startY += dashWidth + dashSpace;
    }

    // 2. Solid L-shaped corner crop marks (8px length)
    final cornerPaint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.45)
          : const Color(0xFF6366F1).withValues(alpha: 0.55)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    const cornerLength = 8.0;

    // Top-Left corner
    canvas.drawLine(
      const Offset(0, 0),
      const Offset(cornerLength, 0),
      cornerPaint,
    );
    canvas.drawLine(
      const Offset(0, 0),
      const Offset(0, cornerLength),
      cornerPaint,
    );

    // Top-Right corner
    canvas.drawLine(
      Offset(size.width, 0),
      Offset(size.width - cornerLength, 0),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(size.width, 0),
      Offset(size.width, cornerLength),
      cornerPaint,
    );

    // Bottom-Left corner
    canvas.drawLine(
      Offset(0, size.height),
      Offset(cornerLength, size.height),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(0, size.height),
      Offset(0, size.height - cornerLength),
      cornerPaint,
    );

    // Bottom-Right corner
    canvas.drawLine(
      Offset(size.width, size.height),
      Offset(size.width - cornerLength, size.height),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(size.width, size.height),
      Offset(size.width, size.height - cornerLength),
      cornerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant MarginGuidePainter oldDelegate) {
    return oldDelegate.isDark != isDark || oldDelegate.guideColor != guideColor;
  }
}

enum MarginUnit { pt, inch, cm }

double _ptToUnit(double pt, MarginUnit unit) {
  switch (unit) {
    case MarginUnit.pt:
      return pt;
    case MarginUnit.inch:
      return pt / 72.0;
    case MarginUnit.cm:
      return (pt / 72.0) * 2.54;
  }
}

double _unitToPt(double val, MarginUnit unit) {
  switch (unit) {
    case MarginUnit.pt:
      return val;
    case MarginUnit.inch:
      return val * 72.0;
    case MarginUnit.cm:
      return (val / 2.54) * 72.0;
  }
}

double _getUnitStep(MarginUnit unit) {
  switch (unit) {
    case MarginUnit.pt:
      return 1.0;
    case MarginUnit.inch:
      return 0.1;
    case MarginUnit.cm:
      return 0.25;
  }
}

class MarginBoxAdjuster extends StatefulWidget {
  final String label;
  final IconData icon;
  final double valuePt;
  final MarginUnit unit;
  final bool isDark;
  final ThemeData theme;
  final ValueChanged<double> onPtChanged;

  const MarginBoxAdjuster({
    super.key,
    required this.label,
    required this.icon,
    required this.valuePt,
    required this.unit,
    required this.isDark,
    required this.theme,
    required this.onPtChanged,
  });

  @override
  State<MarginBoxAdjuster> createState() => MarginBoxAdjusterState();
}

class MarginBoxAdjusterState extends State<MarginBoxAdjuster> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: _formatValue(widget.valuePt, widget.unit),
    );
  }

  @override
  void didUpdateWidget(covariant MarginBoxAdjuster oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.valuePt != widget.valuePt || oldWidget.unit != widget.unit) {
      final formatted = _formatValue(widget.valuePt, widget.unit);
      if (_controller.text != formatted) {
        _controller.text = formatted;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _formatValue(double pt, MarginUnit unit) {
    final val = _ptToUnit(pt, unit);
    switch (unit) {
      case MarginUnit.pt:
        return val % 1 == 0 ? val.toInt().toString() : val.toStringAsFixed(1);
      case MarginUnit.inch:
      case MarginUnit.cm:
        return val.toStringAsFixed(2);
    }
  }

  void _step(int direction) {
    final step = _getUnitStep(widget.unit);
    final currentUnitVal = _ptToUnit(widget.valuePt, widget.unit);
    final newUnitVal = (currentUnitVal + (direction * step)).clamp(
      _ptToUnit(5.0, widget.unit),
      _ptToUnit(150.0, widget.unit),
    );
    final newPt = _unitToPt(newUnitVal, widget.unit);
    widget.onPtChanged(newPt);
  }

  void _onSubmitted(String text) {
    final parsed = double.tryParse(text.trim());
    if (parsed != null && parsed >= 0) {
      final newPt = _unitToPt(parsed, widget.unit).clamp(5.0, 150.0);
      widget.onPtChanged(newPt);
    } else {
      _controller.text = _formatValue(widget.valuePt, widget.unit);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.theme.colorScheme.primary;
    final bg = widget.isDark ? const Color(0xFF2C2C2E) : Colors.grey.shade100;
    final border = widget.isDark ? Colors.white12 : Colors.grey.shade300;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: allradius(10.r),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(widget.icon, size: 12.sp, color: primary),
              Gap(3.w),
              Expanded(
                child: Text(
                  widget.label,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 9.5.sp,
                    fontWeight: FontWeight.w600,
                    color: widget.isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
              ),
            ],
          ),
          Gap(4.h),
          Row(
            children: [
              // Value input text box
              Expanded(
                child: Container(
                  height: 28.h,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.isDark
                        ? const Color(0xFF1E1E1E)
                        : Colors.white,
                    borderRadius: allradius(6.r),
                    border: Border.all(color: border),
                  ),
                  child: TextField(
                    controller: _controller,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 10.5.sp,
                      fontWeight: FontWeight.bold,
                      color: widget.isDark ? Colors.white : Colors.black87,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      suffixText: widget.unit.name,
                      suffixStyle: TextStyle(
                        fontSize: 8.sp,
                        color: Colors.grey,
                      ),
                    ),
                    onChanged: _onSubmitted,
                    onSubmitted: _onSubmitted,
                  ),
                ),
              ),
              Gap(3.w),
              // Arrow column (Up and Down arrows for +/- 1 adjustments)
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () => _step(1),
                    borderRadius: allradius(4.r),
                    child: Container(
                      padding: EdgeInsets.all(2.r),
                      decoration: BoxDecoration(
                        color: widget.isDark
                            ? Colors.white12
                            : Colors.grey.shade200,
                        borderRadius: allradius(4.r),
                      ),
                      child: Icon(
                        Icons.keyboard_arrow_up_rounded,
                        size: 11.sp,
                        color: primary,
                      ),
                    ),
                  ),
                  Gap(2.h),
                  InkWell(
                    onTap: () => _step(-1),
                    borderRadius: allradius(4.r),
                    child: Container(
                      padding: EdgeInsets.all(2.r),
                      decoration: BoxDecoration(
                        color: widget.isDark
                            ? Colors.white12
                            : Colors.grey.shade200,
                        borderRadius: allradius(4.r),
                      ),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 11.sp,
                        color: primary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
