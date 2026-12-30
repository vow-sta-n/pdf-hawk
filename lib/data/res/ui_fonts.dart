import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

const uiFontFamilies = [
  'Alata',
  'BIZUDPGothic',
  'InstrumentSans',
  'Inter',
  'JetBrainsMono',
  'Lato',
  'Outfit',
];

/// Use the bundled variants even on a fresh install with no font cache.
void configureUiFonts() {
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    for (final family in uiFontFamilies) {
      final license = await rootBundle.loadString(
        'assets/fonts/ui/$family-OFL.txt',
      );
      yield LicenseEntryWithLineBreaks([family], license);
    }
  });
}
