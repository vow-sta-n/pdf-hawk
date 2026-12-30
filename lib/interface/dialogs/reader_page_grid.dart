/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdfhawk/data/res/utils.dart';
import 'package:pdfhawk/interface/globals/pdf_page_renderer.dart';
import 'package:pdfhawk/logic/helpers/pdf_helper.dart';

class ReaderPageGrid extends StatefulWidget {
  final PdfEditSession document;
  final int selected;
  final int version;
  const ReaderPageGrid({
    super.key,
    required this.document,
    required this.selected,
    required this.version,
  });
  @override
  State<ReaderPageGrid> createState() => _ReaderPageGridState();
}

class _ReaderPageGridState extends State<ReaderPageGrid> {
  final searchController = TextEditingController();
  String searchQuery = '';
  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pageCount = widget.document.pages.length;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final query = searchQuery.trim().toLowerCase();
    final matchingIndices = List.generate(pageCount, (i) => i).where((index) {
      if (query.isEmpty) return true;
      final pageNumStr = "${index + 1}";
      final pageLabel = "page ${index + 1}";
      return pageNumStr == query ||
          pageNumStr.contains(query) ||
          pageLabel.contains(query);
    }).toList();

    return AlertDialog(
      backgroundColor: theme.colorScheme.surface,
      contentPadding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 16.h),
      titlePadding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      shape: RoundedRectangleBorder(borderRadius: allradius(16.r)),
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            "Go To Page",
            style: GoogleFonts.outfit(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.bold,
              fontSize: 18.sp,
            ),
          ),
          InkWell(
            borderRadius: allradius(12.r),
            onTap: () => Navigator.of(context).pop(),
            child: Padding(
              padding: EdgeInsets.all(4.r),
              child: Icon(
                Icons.close_rounded,
                size: 20.r,
                color: isDark ? Colors.white60 : Colors.black54,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: getWidth(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Realtime Search Bar
            TextField(
              controller: searchController,
              style: GoogleFonts.instrumentSans(
                fontSize: 14.sp,
                color: theme.colorScheme.onSurface,
              ),
              onChanged: (value) {
                setState(() {
                  searchQuery = value;
                });
              },
              decoration: InputDecoration(
                hintText: "Search page number...",
                hintStyle: GoogleFonts.instrumentSans(
                  fontSize: 13.sp,
                  color: isDark ? Colors.white38 : Colors.black38,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 20.r,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
                suffixIcon: searchQuery.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          Icons.clear_rounded,
                          size: 18.r,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                        onPressed: () {
                          searchController.clear();
                          setState(() {
                            searchQuery = "";
                          });
                        },
                      )
                    : null,
                contentPadding: EdgeInsets.symmetric(
                  vertical: 10.h,
                  horizontal: 12.w,
                ),
                filled: true,
                fillColor: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.grey.shade100,
                border: OutlineInputBorder(
                  borderRadius: allradius(12.r),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 12.h),

            // Filtered Pages Grid
            Flexible(
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: getHeight(context) * 0.55,
                ),
                child: matchingIndices.isEmpty
                    ? Padding(
                        padding: EdgeInsets.symmetric(vertical: 24.h),
                        child: Center(
                          child: Text(
                            "No page matching '$searchQuery'",
                            style: GoogleFonts.instrumentSans(
                              color: isDark ? Colors.white60 : Colors.black54,
                              fontSize: 13.sp,
                            ),
                          ),
                        ),
                      )
                    : SizedBox(
                        height: getHeight(context) * 0.55,
                        child: GridView.builder(
                          itemCount: matchingIndices.length,
                          gridDelegate:
                              SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 95.w,
                                mainAxisExtent: 118.h + 18.r,
                                crossAxisSpacing: 10.w,
                                mainAxisSpacing: 10.h,
                              ),
                          itemBuilder: (context, position) {
                            final index = matchingIndices[position];
                            final pageModel = widget.document.pages[index];
                            final isSelected = index == widget.selected;
                            return InkWell(
                              onTap: () {
                                Navigator.of(context).pop(index);
                              },
                              borderRadius: allradius(10.r),
                              child: Container(
                                width: 75.w,
                                padding: EdgeInsets.all(6.r),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? theme.colorScheme.primary.withValues(
                                          alpha: 0.15,
                                        )
                                      : (isDark
                                            ? Colors.white.withValues(
                                                alpha: 0.05,
                                              )
                                            : Colors.grey.shade100),
                                  borderRadius: allradius(10.r),
                                  border: Border.all(
                                    color: isSelected
                                        ? theme.colorScheme.primary
                                        : (isDark
                                              ? Colors.white12
                                              : Colors.black12),
                                    width: isSelected ? 2 : 1,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      height: 90.h,
                                      width: double.infinity,
                                      decoration: BoxDecoration(
                                        borderRadius: allradius(6.r),
                                        color: Colors.white10,
                                      ),
                                      child: ClipRRect(
                                        borderRadius: allradius(6.r),
                                        child: _buildThumbnailImage(pageModel),
                                      ),
                                    ),
                                    SizedBox(height: 6.h),
                                    Text(
                                      "Page ${index + 1}",
                                      style: GoogleFonts.outfit(
                                        fontSize: 11.sp,
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                        color: isSelected
                                            ? theme.colorScheme.primary
                                            : (isDark
                                                  ? Colors.white70
                                                  : Colors.black87),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThumbnailImage(PdfPageModel page) {
    if (page.newImageFilePath != null) {
      return Image.file(
        File(page.newImageFilePath!),
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) =>
            const Icon(Icons.broken_image_rounded),
      );
    } else if (page.cachedImagePath != null &&
        File(page.cachedImagePath!).existsSync()) {
      return Image.file(
        File(page.cachedImagePath!),
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) =>
            const Icon(Icons.picture_as_pdf_rounded),
      );
    } else if (page.originalPageIndex != null) {
      return PdfPageImageWidget(
        key: ValueKey(
          "${page.sourcePdfFile?.path ?? widget.document.originalFile.path}_${page.originalPageIndex}_thumb_${widget.version}",
        ),
        pdfFile: page.sourcePdfFile ?? widget.document.originalFile,
        pageNumber: page.originalPageIndex!,
        fit: BoxFit.contain,
        scale: 0.5,
        version: widget.version,
      );
    } else {
      return Container(
        color: Colors.white,
        child: Center(
          child: Text(
            "Blank A4",
            style: GoogleFonts.instrumentSans(
              color: Colors.black54,
              fontWeight: FontWeight.bold,
              fontSize: 10.sp,
            ),
          ),
        ),
      );
    }
  }
}
