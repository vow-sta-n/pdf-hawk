import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:pdfhawk/logic/services/folder_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final requested = <int>[];
  final allFiles = Permission.manageExternalStorage.value;
  final legacy = Permission.storage.value;
  late PermissionStatus status;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    requested.clear();
    status = PermissionStatus.denied;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'checkPermissionStatus') {
        return call.arguments == allFiles
            ? status.index
            : PermissionStatus.denied.index;
      }
      if (call.method == 'requestPermissions') {
        final group = (call.arguments as List).single as int;
        requested.add(group);
        return {group: PermissionStatus.denied.index};
      }
      throw UnsupportedError(call.method);
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('checking access never prompts', () async {
    expect(await FolderStorageService.isStoragePermissionGranted(), isFalse);
    expect(requested, isEmpty);
  });

  test('denying all-files does not trigger legacy or media requests', () async {
    expect(await FolderStorageService.ensureStoragePermission(), isFalse);
    expect(requested, [allFiles]);
  });

  test('unsupported all-files access selects legacy storage only', () async {
    status = PermissionStatus.restricted;
    expect(await FolderStorageService.ensureStoragePermission(), isFalse);
    expect(requested, [legacy]);
  });

  test('granted access is reused without another prompt', () async {
    status = PermissionStatus.granted;
    expect(await FolderStorageService.ensureStoragePermission(), isTrue);
    expect(requested, isEmpty);
  });
}
