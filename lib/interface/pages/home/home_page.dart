/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'package:community_material_icon/community_material_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:gap/gap.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdfhawk/data/class/p_d_f_hawk_icons_icons.dart';
import 'package:pdfhawk/data/res/theme.dart';
import 'package:pdfhawk/interface/pages/home/widgets/recent_files.dart';
import 'package:pdfhawk/interface/pages/home/Sheets/settings_page.dart';
import 'package:pdfhawk/interface/pages/home/Sheets/create_prompt_bottom_sheet.dart';
import 'package:pdfhawk/interface/pages/home/Sheets/edit_tools_bottom_sheet.dart';
import 'package:pdfhawk/interface/globals/glass_grid_tile_button.dart';
import 'package:pdfhawk/data/res/utils.dart';
import 'package:pdfhawk/logic/services/writer_recovery.dart';
import 'package:pdfhawk/interface/pages/home/widgets/quick_access_view.dart';
import 'package:pdfhawk/interface/pages/home/widgets/all_documents_card.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAutoSavedWriterSession();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: isDark ? Colors.black : white, //Colors.grey.shade100,
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scrollController,
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Gap(30.h),
              header(isDark),
              Gap(30.h),
              pdfToolsMenu(theme, isDark),
              Gap(10),
              AllDocumentsCard(),
              Gap(30.h),
              // Folders Section (Header + Horizontal List)
              QuickAccessView(),
              Gap(30.h),
              RecentFilesView(isEmbedded: true),
              Gap(16.h),
            ],
          ),
        ),
      ),
    );
  }

  Widget header(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              Text(
                'My',
                style: GoogleFonts.outfit(
                  height: 1,
                  fontSize: 37.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Gap(8),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Documents',
                style: GoogleFonts.outfit(
                  height: 1,
                  fontSize: 37.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
              InkWell(
                onTap: () {
                  bottomSheet(
                    context,
                    SettingsPage(ctx: context, onUpdateCompare: (hj, cls) {}),
                  );
                },
                borderRadius: allradius(25),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(shape: BoxShape.circle),
                  child: Center(
                    child: Icon(
                      CommunityMaterialIcons.cog,
                      color: isDark ? Colors.white70 : Colors.black54,
                      size: 25.sp,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  GridView pdfToolsMenu(ThemeData theme, bool isDark) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 15.w,
      mainAxisSpacing: 15.h,
      childAspectRatio: 1.4,
      children: [
        GlassGridTileButton(
          icon: PDFHawkIcons.scan,
          title: "Scan/Create",
          description: "Documents, ID cards...",
          onTap: () => bottomSheet(
            context,
            CreatePromptBottomSheet(theme: theme, isDark: isDark),
          ),
          theme: theme,
          isDark: isDark,
        ),

        GlassGridTileButton(
          icon: CommunityMaterialIcons.file_edit_outline,
          title: "Edit",
          description: "Split, Merge, Convert & more",
          onTap: () => bottomSheet(
            context,
            EditToolsBottomSheet(theme: theme, isDark: isDark),
          ),
          theme: theme,
          isDark: isDark,
        ),
      ],
    );
  }

  Future<void> _checkAutoSavedWriterSession() async {
    try {
      await WriterRecovery.migrateLegacy();
    } catch (_) {
      if (mounted) plainToast(msg: 'Your previous draft could not be migrated. It was kept for recovery.');
    }
  }
}
