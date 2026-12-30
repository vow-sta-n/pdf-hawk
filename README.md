# PDF Hawk

PDF Hawk is a Flutter app for reading, editing, creating and scanning documents on Android. PDF processing runs on the device.

[Google Play](https://play.google.com/store/apps/details?id=com.novaturients.pdfhawk) | [Privacy policy](https://novaturients.in/community/pdfhawk/policy) | [Novaturients](https://www.novaturients.in) | [Dependency guide](docs/dependencies.md)

## What you can do

- Read PDFs in single-page or two-page views, scroll horizontally or vertically, and jump using thumbnails. Text selection requires a text layer. A scanned image alone does not provide selectable text.
- Highlight, draw, add shapes and images, reorder pages, insert blank pages, merge, split and compress PDFs.
- Scan pages with the camera, edit images and combine photos into a PDF.
- Write rich text, save editable `.hawk` drafts and export to PDF. DOCX import and document previews simplify formatting. Check the result before sharing.

## Files and permissions

You can skip permissions during setup and open individual PDFs through Android. To scan across shared folders, enable **Device-wide browsing** in Settings. This requests all-files access (`MANAGE_EXTERNAL_STORAGE`) on Android 11 and later, or storage permission on earlier Android versions. Automatic scans only check existing access. Camera access is for scanning, and gallery access is for choosing photos.

By default PDF Hawk tries `Documents/PDFHawk` and falls back to app-specific storage. Drafts use the `HawkDocuments` subfolder. You can change the PDF and draft destinations in Settings. For a file opened as a temporary copy from another app, use **Save As** to keep your changes. Android can clear cached copies.

New `.hawk` saves embed images and keep existing files by adding a number to duplicate names. Writer keeps separate recovery drafts on Android under **Scan/Create**. These use Android Keystore and are local to this installation. Saving an editable copy or discarding the session removes its recovery record. Exporting a PDF keeps it. A portable `.hawk` file uses the existing document format and is not password-protected.

Image edits create separate copies. Reader sharing includes current annotations. Merged, split or reordered copies can lose interactive features such as links, forms and bookmarks. Keep the source files.

The app bundles its UI fonts for offline use. Files you share, links you open and cloud-backed file pickers can involve other apps or services.

## Run on Android

Use Flutter **3.44.2** with Dart **3.12.2** to match [CI](.github/workflows/flutter.yml). The [package constraints](pubspec.yaml) require Flutter 3.44.0 or newer and Dart `^3.12.1`. Install JDK 17 and Android SDK Platform 36. With the pinned Flutter SDK the [Android build](android/app/build.gradle.kts) targets API 36 and requires a device or emulator running API 24 or later.

```sh
git clone https://github.com/vow-sta-n/pdf-hawk.git
cd pdf-hawk
flutter doctor -v
flutter pub get --enforce-lockfile
flutter devices
flutter run
```

Debug builds work without release keys.

## Check a change

```sh
flutter analyze --no-pub
flutter test --no-pub
```

For reader, image or PDF performance work, run the [large-document benchmark](benchmark/large_documents.dart) separately.

```sh
flutter test --no-pub -r expanded benchmark/large_documents.dart
```

Compare runs on the same machine. The heartbeat gap measures delays on the test isolate and peak RSS covers the test process. Measure frame timing and memory on an Android device before drawing conclusions about the app.

## Build a signed release

Copy [android/key.properties.example](android/key.properties.example) to `android/key.properties`. Set `storeFile` relative to `android/app`, along with `storePassword`, `keyAlias` and `keyPassword`. Keep the properties file and keystore private. The release build checks for missing settings and the keystore before packaging.

```sh
flutter build appbundle --release
```

## License

Copyright 2026 Van Stan / Novaturients. See the [PolyForm Noncommercial License 1.0.0](LICENSE). Third-party code and [bundled fonts](assets/fonts/ui/) have their own license notices.
