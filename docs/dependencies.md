# Maintaining PDF Hawk dependencies

[pubspec.yaml](../pubspec.yaml) declares the SDK and direct package constraints. Commit [pubspec.lock](../pubspec.lock) with any resolution changes. Use `flutter pub get --enforce-lockfile` for a checkout or CI build so a stale lockfile fails visibly.

## Which package does what?

| Area | Packages and responsibilities |
| --- | --- |
| PDF | `pdfx` renders pages and thumbnails. `syncfusion_flutter_pdf` reads text and modifies existing documents. `pdf` generates new documents from writing and images. |
| Writing and import | `flutter_quill` edits rich text. `archive` reads packaged Office content. |
| Capture and editing | `camera` captures stills, `photo_manager` loads gallery images, and `image` and `flutter_image_filters` process pixels and previews. |
| Files and settings | `file_picker` and `saf` handle file selection and Android storage. `path_provider` locates app directories. `permission_handler` checks access. `hive_flutter` and `shared_preferences` persist local state. |
| Typography | `google_fonts` selects bundled typefaces. The emoji picker uses system glyphs. |

The [PDF helper](../lib/logic/helpers/pdf_helper.dart) imports the internal `saf/src/storage_access_framework/api.dart` for optional directory writes. Check that import and exercise merge and split exports when upgrading `saf`. Internal APIs can change even in a minor release.

## Upgrade one area at a time

1. Start with a passing [baseline](../README.md#check-a-change). Run `flutter pub outdated` and inspect release notes, platform requirements and license changes for the packages involved. Review Syncfusion's package terms when changing the PDF stack.
2. Preview a targeted update, for example `flutter pub upgrade --dry-run pdfx`. Use `flutter pub upgrade pdfx` for an in-range update. For a major migration, change the constraint deliberately and adapt its callers and tests together.
3. Review the manifest and lockfile diff, including native implementations and transitive changes. Declare packages imported by application code directly. Keep build generators and test tools in `dev_dependencies`. Avoid transitive overrides. Document the upstream issue and removal condition if a temporary override becomes necessary.
4. Run `flutter pub get --enforce-lockfile`, analysis and tests again. For a Flutter upgrade, align the [CI pin](../.github/workflows/flutter.yml), SDK constraints, Android toolchain and [setup guide](../README.md#run-on-android). Recheck the minimum and target API levels inherited from Flutter.
5. Exercise affected Android features before release. For PDF changes, open, annotate, save and reopen a mixed-size document. For storage or camera changes, test skipping setup, opening an individual file, granting and denying device-wide access, scanning a page and choosing a photo. Check both sides of the Android 11 storage change and inspect the merged manifest for added permissions.

## Keep fonts offline

[Startup configuration](../lib/data/res/ui_fonts.dart) disables runtime font fetching and registers the bundled licenses. When adding a font or updating `google_fonts`, check the selected variants against the locked package's font descriptors. Verify each file's byte count and SHA-256 against its descriptor and use the package's asset name, such as `Inter-SemiBold.ttf`.

Place the files in [assets/fonts/ui](../assets/fonts/ui/) with each family's `<Family>-OFL.txt` from the corresponding [Google Fonts family directory](https://github.com/google/fonts/tree/main/ofl). Update `uiFontFamilies` and [the offline test](../test/offline_fonts_test.dart) for new families or weights. Run `flutter test --no-pub test/offline_fonts_test.dart` and try a fresh install in airplane mode.
