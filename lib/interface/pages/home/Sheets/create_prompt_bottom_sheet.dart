/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:io';
import 'package:pdfhawk/logic/services/docx_import.dart';
import 'package:community_material_icon/community_material_icon.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:gap/gap.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdfhawk/logic/services/writer_recovery.dart';
import 'package:path/path.dart' as p;
import 'package:pdfhawk/data/class/p_d_f_hawk_icons_icons.dart';
import 'package:pdfhawk/logic/services/writer_archive.dart';
import 'package:pdfhawk/data/res/theme.dart';
import 'package:pdfhawk/data/res/utils.dart';
import 'package:pdfhawk/interface/pages/PDFTools/ScanAndCreate/camera_page.dart';
import 'package:pdfhawk/interface/pages/PDFTools/ScanAndCreate/create_from_images_page.dart';
import 'package:pdfhawk/interface/pages/PDFTools/ScanAndCreate/pdf_writer_page.dart';
import 'package:pdfhawk/interface/globals/bubble_button.dart';
import 'package:pdfhawk/interface/globals/glass_grid_tile_button.dart';
import 'package:pdfhawk/logic/services/hawk_crypto_service.dart';

class CreatePromptBottomSheet extends StatefulWidget {
  final ThemeData theme;
  final bool isDark;

  const CreatePromptBottomSheet({
    super.key,
    required this.theme,
    required this.isDark,
  });

  @override
  State<CreatePromptBottomSheet> createState() =>
      _CreatePromptBottomSheetState();
}

class _CreatePromptBottomSheetState extends State<CreatePromptBottomSheet> {
  bool _isLoading = true;
  List<File> _savedHawkFiles = [];
  List<String> _drafts = [];

  @override
  void initState() {
    super.initState();
    _loadSavedData();
  }

  Future<void> _loadSavedData() async {
    try {
      final files = await HawkCryptoService.getSavedHawkFiles();
      var drafts = <String>[];
      try {
        drafts = await WriterRecovery.list();
      } catch (_) {
        if (mounted) plainToast(msg: 'Recovery drafts are unavailable.');
      }

      if (mounted) {
        setState(() {
          _savedHawkFiles = files;
          _drafts = drafts;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error loading saved Hawk documents: $e");
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _openHawkFile(File file) =>
      _openWriter(HawkCryptoService.readHawkFile(file));

  Future<void> _openWriter(
    Future<Map<String, dynamic>> data, {
    String? recoveryId,
  }) async {
    try {
      final archive = await WriterArchive.open(await data);
      if (!mounted) {
        await archive.close();
        return;
      }
      final navigator = Navigator.of(context);
      navigator.pop();
      navigator.push(
        MaterialPageRoute(
          builder: (_) =>
              PdfWriterPage(archive: archive, recoveryId: recoveryId),
        ),
      );
    } catch (e) {
      if (mounted) plainToast(msg: 'Could not open this draft: $e');
    }
  }

  Future<void> _pickExternalFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['docx', 'hawk'],
      );

      if (result != null && result.files.single.path != null) {
        final filePath = result.files.single.path!;
        final file = File(filePath);
        final ext = p.extension(filePath).toLowerCase();

        if (ext == '.hawk') {
          await _openHawkFile(file);
        } else if (ext == '.docx') {
          final deltaJson = await DocxImport.read(file);
          if (!mounted) return;
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => PdfWriterPage(initialDeltaJson: deltaJson),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Error opening file: $e"),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _deleteHawkFile(File file) async {
    await HawkCryptoService.deleteHawkFile(file);
    await _loadSavedData();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final theme = widget.theme;

    return Material(
      color: isDark ? const Color(0xFF161616) : Colors.white,
      borderRadius: BorderRadius.only(
        topLeft: Radius.circular(10.r),
        topRight: Radius.circular(10.r),
      ),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        padding: EdgeInsets.symmetric(vertical: 14.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                BubbleButton(
                  icon: Icons.arrow_back_ios_new_rounded,
                  onTap: () => Navigator.pop(context),
                ),
              ],
            ),
            Gap(10.h),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Create a PDF",
                    style: GoogleFonts.outfit(
                      fontSize: 37.sp,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  Gap(2.h),
                  Text(
                    "Select how you would like to start creating or resume your document",
                    style: GoogleFonts.instrumentSans(
                      fontSize: 14.sp,
                      color: isDark
                          ? Colors.grey.shade400
                          : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            Gap(16.h),

            // Top Action Buttons: Start Blank, Open & Create from Images
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: GlassGridTileButton(
                          icon: PDFHawkIcons.scan,
                          title: "Scan",
                          description: "Scan from camera and images",
                          space: 10,
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const CameraPage(),
                              ),
                            );
                          },
                          theme: theme,
                          isDark: isDark,
                        ),
                      ),
                      Gap(12.w),
                      Expanded(
                        child: GlassGridTileButton(
                          icon: PDFHawkIcons.add_document,
                          title: "Image to PDF",
                          description: "Select photos or PDFs",
                          space: 10,
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const ImageToPdfPage(),
                              ),
                            );
                          },
                          theme: theme,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
                  Gap(10.h),
                  Row(
                    children: [
                      Expanded(
                        child: GlassGridTileButton(
                          icon: Icons.edit,
                          title: "Start Blank",
                          description: "Empty document",
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const PdfWriterPage(),
                              ),
                            );
                          },
                          theme: theme,
                          space: 10,
                          isDark: isDark,
                        ),
                      ),
                      Gap(12.w),
                      Expanded(
                        child: GlassGridTileButton(
                          icon: PDFHawkIcons.folder_open,
                          title: "Open",
                          description: "DOCX or .hawk file",
                          onTap: _pickExternalFile,
                          space: 10,
                          theme: theme,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Gap(12.h),

            // Saved & Ongoing Documents Header
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "Saved & Drafts",
                    style: GoogleFonts.outfit(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.1,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  if (_savedHawkFiles.isNotEmpty)
                    Text(
                      "${_savedHawkFiles.length} Saved",
                      style: GoogleFonts.instrumentSans(
                        fontSize: 11.sp,
                        color: isDark
                            ? Colors.grey.shade500
                            : Colors.grey.shade600,
                      ),
                    ),
                ],
              ),
            ),
            Gap(8.h),

            // Flexible list of Ongoing draft & Saved .hawk files
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : (_drafts.isEmpty && _savedHawkFiles.isEmpty)
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.description_outlined,
                            size: 36.r,
                            color: isDark ? Colors.white30 : Colors.black26,
                          ),
                          Gap(8.h),
                          Text(
                            "No saved .hawk documents yet",
                            style: GoogleFonts.instrumentSans(
                              fontSize: 13.sp,
                              color: isDark
                                  ? Colors.grey.shade500
                                  : Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      children: [
                        // One recovery record per editing session.
                        for (final id in _drafts) ...[
                          Container(
                            margin: EdgeInsets.only(bottom: 8.h),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.1,
                              ),
                              borderRadius: allradius(14.r),
                              border: Border.all(
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.3,
                                ),
                                width: 1.2,
                              ),
                            ),
                            child: Material(
                              color: Colors.transparent,
                              borderRadius: allradius(14.r),
                              child: ListTile(
                                dense: true,
                                leading: Container(
                                  padding: EdgeInsets.all(8.r),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.edit_note_rounded,
                                    color: Colors.white,
                                    size: 18.r,
                                  ),
                                ),
                                title: Row(
                                  children: [
                                    Text(
                                      "Recovery draft",
                                      style: GoogleFonts.outfit(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.bold,
                                        color: isDark
                                            ? Colors.white
                                            : Colors.black87,
                                      ),
                                    ),
                                  ],
                                ),
                                subtitle: Text(
                                  DateTime.fromMicrosecondsSinceEpoch(
                                    int.parse(id),
                                  ).toString().split('.').first,
                                  style: GoogleFonts.instrumentSans(
                                    fontSize: 11.sp,
                                    color: isDark
                                        ? Colors.grey.shade400
                                        : Colors.grey.shade700,
                                  ),
                                ),
                                trailing: Icon(
                                  Icons.arrow_forward_ios_rounded,
                                  size: 14.r,
                                  color: theme.colorScheme.primary,
                                ),
                                onTap: () => _openWriter(
                                  WriterRecovery(id).read(),
                                  recoveryId: id,
                                ),
                              ),
                            ),
                          ),
                        ],

                        // Saved .hawk files
                        ..._savedHawkFiles.map((file) {
                          final name = p.basename(file.path);
                          final bytes = file.lengthSync();
                          final sizeStr =
                              "${(bytes / 1024).toStringAsFixed(1)} KB";

                          return Container(
                            margin: EdgeInsets.only(bottom: 8.h),

                            child: ListTile(
                              dense: true,
                              leading: Icon(
                                CommunityMaterialIcons.lock_check_outline,
                                color: theme.colorScheme.primary,
                                size: 34.r,
                              ),
                              title: Text(
                                name.replaceAll('.hawk', ''),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? Colors.white : Colors.black87,
                                ),
                              ),
                              subtitle: Text(
                                "Editable draft • $sizeStr\n${p.dirname(file.path)}",
                                style: GoogleFonts.instrumentSans(
                                  fontSize: 11.sp,
                                  color: grey,
                                ),
                              ),
                              trailing: PopupMenuButton<String>(
                                icon: Icon(
                                  Icons.more_vert_rounded,
                                  size: 20.r,
                                  color: isDark
                                      ? Colors.grey.shade400
                                      : Colors.grey.shade600,
                                ),
                                onSelected: (action) {
                                  if (action == 'open') {
                                    _openHawkFile(file);
                                  } else if (action == 'delete') {
                                    _deleteHawkFile(file);
                                  }
                                },
                                itemBuilder: (context) => [
                                  const PopupMenuItem(
                                    value: 'open',
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.open_in_new_rounded,
                                          size: 18,
                                        ),
                                        Gap(8),
                                        Text("Open"),
                                      ],
                                    ),
                                  ),
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.delete_outline_rounded,
                                          size: 18,
                                          color: Colors.red,
                                        ),
                                        Gap(8),
                                        Text(
                                          "Delete",
                                          style: TextStyle(color: Colors.red),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              contentPadding: EdgeInsets.all(0),
                              onTap: () => _openHawkFile(file),
                            ),
                          );
                        }),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
