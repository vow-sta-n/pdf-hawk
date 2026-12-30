import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdfhawk/data/res/ui_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all UI fonts and notices load without runtime fetching', () async {
    configureUiFonts();
    expect(GoogleFonts.config.allowRuntimeFetching, isFalse);
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final paths = manifest.listAssets();
    for (final family in uiFontFamilies) {
      final prefix = 'assets/fonts/ui/$family-';
      expect(paths, contains('${prefix}Regular.ttf'));
      final notice = await rootBundle.loadString('${prefix}OFL.txt');
      expect(notice.toUpperCase(), contains('SIL OPEN FONT LICENSE'));
    }

    GoogleFonts.instrumentSansTextTheme(ThemeData.light().textTheme);
    GoogleFonts.instrumentSansTextTheme(ThemeData.dark().textTheme);
    GoogleFonts.alata(fontWeight: FontWeight.w800);
    GoogleFonts.jetBrainsMono();
    GoogleFonts.jetBrainsMono(fontWeight: FontWeight.bold);
    for (final weight in FontWeight.values.skip(3)) {
      GoogleFonts.instrumentSans(fontWeight: weight);
      GoogleFonts.inter(fontWeight: weight);
      GoogleFonts.outfit(fontWeight: weight);
      GoogleFonts.lato(fontWeight: weight);
    }
    GoogleFonts.inter(fontStyle: FontStyle.italic);
    GoogleFonts.outfit(fontStyle: FontStyle.italic);
    GoogleFonts.outfit(
      fontStyle: FontStyle.italic,
      fontWeight: FontWeight.bold,
    );
    await GoogleFonts.pendingFonts();
  });
}
