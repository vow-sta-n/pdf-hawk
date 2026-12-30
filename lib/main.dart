/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'package:flutter/material.dart';
import 'package:pdfhawk/data/res/ui_fonts.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdfhawk/data/res/enum.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:pdfhawk/data/gen/setting.dart';
import 'package:pdfhawk/interface/pages/home/home_page.dart';
import 'package:pdfhawk/data/res/theme.dart';
import 'package:pdfhawk/data/res/variables.dart';
import 'package:pdfhawk/logic/services/intent_service.dart';
import 'dart:async';
import 'dart:io';
import 'package:gap/gap.dart';
import 'package:pdfhawk/interface/pages/FileViewers/pdf_reader_page.dart';
import 'package:pdfhawk/interface/pages/home/widgets/recent_files.dart';
import 'package:pdfhawk/logic/helpers/document_viewer_helper.dart';
import 'package:pdfhawk/onboarding_page.dart';
import 'package:pdfhawk/data/res/utils.dart';

Future<void> updateThemeMode(ThemeMode mode) async {
  themeNotifier.value = mode;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('theme_mode', mode.toString());
}

void updatePrimaryColor(AppPrimaryColor colorMode, {Color? customColor}) {
  appPrimaryClr = colorMode;
  appPrimaryClrNotifier.value = colorMode;
  if (customColor != null) {
    customPrimaryColor = customColor;
  }
  kprimary = resolveAppPrimaryColor(appPrimaryClr, isDark: false);
  primaryColorNotifier.value = kprimary;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureUiFonts();
  IntentService.initialize();
  await Hive.initFlutter();
  Hive.registerAdapter(SettingBoxAdapter());
  final configBox = await Hive.openBox<SettingBox>('configs');
  await Hive.openBox('pdfhawk_box');

  final prefs = await SharedPreferences.getInstance();
  final customColorVal = prefs.getInt('custom_primary_color_value');
  if (customColorVal != null) {
    customPrimaryColor = Color(customColorVal);
  }

  if (configBox.isNotEmpty) {
    final setting = configBox.getAt(0);
    if (setting != null) {
      final int colorIdx = setting.kcolor.clamp(
        0,
        AppPrimaryColor.values.length - 1,
      );
      appPrimaryClr = AppPrimaryColor.values[colorIdx];
      appPrimaryClrNotifier.value = appPrimaryClr;
      kprimary = resolveAppPrimaryColor(appPrimaryClr, isDark: false);
      primaryColorNotifier.value = kprimary;
    }
  }

  final themeStr = prefs.getString('theme_mode');
  if (themeStr != null) {
    themeNotifier.value = ThemeMode.values.firstWhere(
      (e) => e.toString() == themeStr,
      orElse: () => ThemeMode.system,
    );
  }

  final bool hasCompletedOnboarding =
      prefs.getBool('has_completed_onboarding') ?? false;

  runApp(MyApp(hasCompletedOnboarding: hasCompletedOnboarding));
}

class MyApp extends StatelessWidget {
  final bool hasCompletedOnboarding;
  const MyApp({super.key, this.hasCompletedOnboarding = false});

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (context, child) {
        return ValueListenableBuilder<ThemeMode>(
          valueListenable: themeNotifier,
          builder: (context, currentThemeMode, _) {
            return ValueListenableBuilder<AppPrimaryColor>(
              valueListenable: appPrimaryClrNotifier,
              builder: (context, currentMode, _) {
                return ValueListenableBuilder<Color>(
                  valueListenable: primaryColorNotifier,
                  builder: (context, currentPrimaryColor, _) {
                    final bool isMonochromatic =
                        (currentMode == AppPrimaryColor.monotone);
                    final lightPrimary = resolveAppPrimaryColor(
                      currentMode,
                      isDark: false,
                      customClr: customPrimaryColor,
                    );
                    final darkPrimary = resolveAppPrimaryColor(
                      currentMode,
                      isDark: true,
                      customClr: customPrimaryColor,
                    );

                    return MaterialApp(
                      title: 'PDF Hawk',
                      debugShowCheckedModeBanner: false,
                      theme: ThemeData(
                        useMaterial3: true,
                        brightness: Brightness.light,
                        primaryColor: lightPrimary,
                        colorScheme: ColorScheme.fromSeed(
                          seedColor: isMonochromatic
                              ? const Color(0xFF1E1E1E)
                              : lightPrimary,
                          brightness: Brightness.light,
                          primary: lightPrimary,
                          onPrimary: Colors.white,
                          surface: Colors.white,
                          onSurface: Colors.black87,
                        ),
                        scaffoldBackgroundColor: Colors.white,
                        appBarTheme: const AppBarTheme(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                          elevation: 0,
                          iconTheme: IconThemeData(color: Colors.black),
                        ),
                        popupMenuTheme: PopupMenuThemeData(
                          color: Colors.white,
                          surfaceTintColor: Colors.transparent,
                          elevation: 8,
                          shadowColor: Colors.black.withValues(alpha: 0.12),
                          shape: RoundedRectangleBorder(
                            borderRadius: allradius(16.r),
                            side: BorderSide(
                              color: Colors.black.withValues(alpha: 0.08),
                              width: 1,
                            ),
                          ),
                          textStyle: GoogleFonts.instrumentSans(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w500,
                            color: Colors.black87,
                          ),
                          iconColor: Colors.black87,
                        ),
                        textTheme: GoogleFonts.instrumentSansTextTheme(
                          ThemeData.light().textTheme,
                        ),
                      ),
                      darkTheme: ThemeData(
                        useMaterial3: true,
                        brightness: Brightness.dark,
                        primaryColor: darkPrimary,
                        colorScheme: ColorScheme.fromSeed(
                          seedColor: isMonochromatic
                              ? const Color(0xFFE0E0E0)
                              : currentPrimaryColor,
                          brightness: Brightness.dark,
                          primary: darkPrimary,
                          onPrimary: Colors.black,
                          surface: Colors.black,
                          onSurface: Colors.white,
                        ),
                        scaffoldBackgroundColor: Colors.black,
                        appBarTheme: const AppBarTheme(
                          backgroundColor: Colors.black,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          iconTheme: IconThemeData(color: Colors.white),
                        ),
                        popupMenuTheme: PopupMenuThemeData(
                          color: const Color(0xFF1E1E1E),
                          surfaceTintColor: Colors.transparent,
                          elevation: 8,
                          shadowColor: Colors.black.withValues(alpha: 0.6),
                          shape: RoundedRectangleBorder(
                            borderRadius: allradius(16.r),
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.12),
                              width: 1,
                            ),
                          ),
                          textStyle: GoogleFonts.instrumentSans(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w500,
                            color: Colors.white,
                          ),
                          iconColor: Colors.white,
                        ),
                        textTheme: GoogleFonts.instrumentSansTextTheme(
                          ThemeData.dark().textTheme,
                        ),
                      ),
                      themeMode: currentThemeMode,
                      localizationsDelegates: const [
                        GlobalMaterialLocalizations.delegate,
                        GlobalWidgetsLocalizations.delegate,
                        GlobalCupertinoLocalizations.delegate,
                        FlutterQuillLocalizations.delegate,
                      ],
                      supportedLocales: const [Locale('en', '')],
                      home: AppEntryWrapper(
                        hasCompletedOnboarding: hasCompletedOnboarding,
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

/// App entry wrapper that checks for incoming external PDF intents and renders
/// [PDFReaderPage] directly instead of mounting [HomePage] first.
class AppEntryWrapper extends StatefulWidget {
  final bool hasCompletedOnboarding;
  const AppEntryWrapper({super.key, required this.hasCompletedOnboarding});

  @override
  State<AppEntryWrapper> createState() => _AppEntryWrapperState();
}

class _AppEntryWrapperState extends State<AppEntryWrapper> {
  bool _isLoading = true;
  Widget? _resolvedHome;
  StreamSubscription<String>? _intentSubscription;
  String? _lastHandledPdfPath;
  DateTime? _lastHandledPdfTime;

  @override
  void initState() {
    super.initState();
    _initAppEntry();
  }

  @override
  void dispose() {
    _intentSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initAppEntry() async {
    // 1. Listen for warm-start PDF intents (when app is already running/backgrounded)
    _intentSubscription = IntentService.onPdfReceived.listen((path) {
      if (mounted) {
        _handleIncomingPdf(path);
      }
    });

    // 2. Check for cold-start PDF intent (external PDF tapped from WhatsApp, Files, etc.)
    try {
      final initialPath = await IntentService.getInitialPdf();
      if (initialPath != null && initialPath.isNotEmpty) {
        final file = File(initialPath);
        if (file.existsSync()) {
          unawaited(addRecentFile(file.path));
          if (mounted) {
            setState(() {
              _resolvedHome = PDFReaderPage(pdfFile: file);
              _isLoading = false;
            });
            return;
          }
        }
      }
    } catch (e) {
      debugPrint("Error checking initial PDF intent: $e");
    }

    if (mounted) {
      setState(() {
        _resolvedHome = widget.hasCompletedOnboarding
            ? const HomePage()
            : const OnboardingPage();
        _isLoading = false;
      });
    }
  }

  void _handleIncomingPdf(String path) {
    if (path.isEmpty) return;
    // setState(() {
    //   _isLoading = true;
    // });
    final now = DateTime.now();
    if (_lastHandledPdfPath == path &&
        _lastHandledPdfTime != null &&
        now.difference(_lastHandledPdfTime!) <
            const Duration(milliseconds: 1500)) {
      return;
    }
    _lastHandledPdfPath = path;
    _lastHandledPdfTime = now;

    final file = File(path);
    if (!file.existsSync()) return;

    DocumentViewerHelper.openDocument(context, file);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: royalblue,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset('assets/src/logo_mono.png'),
              Gap(24.h),
              SizedBox(
                width: 26.r,
                height: 26.r,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return _resolvedHome ??
        (widget.hasCompletedOnboarding
            ? const HomePage()
            : const OnboardingPage());
  }
}
