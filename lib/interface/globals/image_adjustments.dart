/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdfhawk/data/res/theme.dart';
import 'package:pdfhawk/data/res/utils.dart';
import 'package:pdfhawk/interface/painters/knob_painter.dart';
import 'package:pdfhawk/interface/painters/slider_painter.dart';

class RotationKnob extends StatelessWidget {
  final double angle;
  final ValueChanged<double> onChanged;
  final bool overlay;
  const RotationKnob({
    super.key,
    required this.angle,
    required this.onChanged,
    this.overlay = false,
  });

  @override
  Widget build(BuildContext context) {
    const knobSize = 210.0;

    return GestureDetector(
      onPanStart: (details) => _onKnobPan(details.localPosition, knobSize),
      onPanUpdate: (details) => _onKnobPan(details.localPosition, knobSize),
      onTapDown: (details) => _onKnobPan(details.localPosition, knobSize),
      child: SizedBox(
        width: knobSize,
        height: knobSize,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: const Size(knobSize, knobSize),
              painter: AngleKnobPainter(
                angleInDegrees: angle,
                activeColor: yellow,
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _showAngleInputDialog(context),
              onDoubleTap: () {
                onChanged(0);
                plainToast(
                  msg: overlay
                      ? 'Overlay rotation reset to 0°'
                      : 'Rotation reset to 0°',
                );
              },
              child: Container(
                width: 78.r,
                height: 78.r,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withValues(alpha: 0.45),
                  border: Border.all(color: Colors.white12, width: 1),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "${angle.round()}",
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: 18.sp,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          "°",
                          style: TextStyle(
                            color: yellow,
                            fontSize: 14.sp,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      "TAP TO EDIT",
                      style: GoogleFonts.lato(
                        color: Colors.white54,
                        fontSize: 7.sp,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAngleInputDialog(BuildContext context) async {
    var text = "${angle.round()}";
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF222228),
        shape: RoundedRectangleBorder(borderRadius: allradius(16.r)),
        title: Text(
          overlay
              ? "Enter Overlay Angle (0° - 360°)"
              : "Enter Angle (0° - 360°)",
          style: GoogleFonts.outfit(
            color: Colors.white,
            fontSize: 16.sp,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: TextFormField(
          initialValue: text,
          onChanged: (value) => text = value,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: GoogleFonts.outfit(color: Colors.white, fontSize: 18.sp),
          decoration: const InputDecoration(
            hintText: "0 - 360",
            suffixText: "°",
            suffixStyle: TextStyle(color: yellow, fontWeight: FontWeight.bold),
            hintStyle: TextStyle(color: Colors.white30),
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: Colors.white24),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: yellow, width: 2),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              "Cancel",
              style: TextStyle(color: Colors.white60, fontSize: 13.sp),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: yellow,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: allradius(8.r)),
            ),
            onPressed: () {
              final val = double.tryParse(text);
              if (val != null && val.isFinite) {
                final normalized = ((val % 360.0) + 360.0) % 360.0;
                Navigator.pop(ctx, normalized);
              } else {
                Navigator.pop(ctx);
              }
            },
            child: const Text("Apply"),
          ),
        ],
      ),
    );

    if (result != null && context.mounted) onChanged(result);
  }

  void _onKnobPan(Offset localPosition, double size) {
    final delta = localPosition - Offset(size / 2, size / 2);
    if (delta.distance < size * 0.18) return;
    onChanged((delta.direction * 180 / pi + 90) % 360);
  }
}

class AdjustmentSlider extends StatelessWidget {
  final String label;
  final IconData icon;
  final double value;
  final ValueChanged<double> onChanged;

  const AdjustmentSlider(
    this.label,
    this.icon,
    this.value,
    this.onChanged, {
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final isZero = value.round() == 0;
    final isPos = value > 0;
    final dynamicColor = isZero
        ? Colors.white70
        : isPos
        ? yellow
        : Colors.amberAccent;

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 16.r, color: dynamicColor),
          SizedBox(width: 8.w),
          SizedBox(
            width: 78.w,
            child: Text(
              label,
              style: GoogleFonts.lato(
                color: isZero ? Colors.white70 : Colors.white,
                fontSize: 11.sp,
                fontWeight: isZero ? FontWeight.normal : FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onDoubleTap: () {
                onChanged(0.0);
              },
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3.5,
                  trackShape: const CenteredSliderTrackShape(
                    positiveColor: yellow,
                    negativeColor: Colors.amberAccent,
                    inactiveColor: Colors.white24,
                  ),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5.5,
                    elevation: 1.0,
                    pressedElevation: 3.0,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 12.0,
                  ),
                  thumbColor: dynamicColor,
                  overlayColor: dynamicColor.withValues(alpha: 0.2),
                ),
                child: Slider(
                  value: value,
                  min: -50.0,
                  max: 50.0,
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
          GestureDetector(
            onTap: () {
              if (!isZero) onChanged(0.0);
            },
            child: SizedBox(
              width: 34.w,
              child: Text(
                isZero
                    ? "0"
                    : isPos
                    ? "+${value.round()}"
                    : "${value.round()}",
                textAlign: TextAlign.end,
                style: GoogleFonts.outfit(
                  color: dynamicColor,
                  fontSize: 11.sp,
                  fontWeight: isZero ? FontWeight.normal : FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
