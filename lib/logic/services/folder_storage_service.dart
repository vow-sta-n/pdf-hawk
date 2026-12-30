/*
 * PDF Hawk - Modern PDF Reader, Writer, Editor & Scanner
 * Copyright (C) 2026 Van Stan / Novaturients
 *
 * This software is licensed under the PolyForm Noncommercial License 1.0.0.
 * You may obtain a copy of the License at https://polyformproject.org/licenses/noncommercial/1.0.0
 */

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:pdfhawk/data/models/folder_model.dart';
import 'package:permission_handler/permission_handler.dart';

class FolderStorageService {
  /// Internal system and database file extensions that should never be shown in document lists
  static const Set<String> _ignoredExtensions = {
    'hive',
    'lock',
    'db',
    'sqlite',
    'sqlite3',
    'tmp',
    'temp',
    'dat',
    'bak',
    'bin',
    'properties',
    'class',
    'dex',
    'apk',
    'aab',
    'so',
  };

  /// Normalizes path from file picker / URI
  static String normalizePath(String rawPath) {
    String clean = rawPath.trim();
    if (clean.startsWith('file://')) {
      try {
        clean = Uri.parse(clean).toFilePath();
      } catch (_) {
        clean = clean.replaceFirst('file://', '');
      }
    }
    try {
      clean = Uri.decodeFull(clean);
    } catch (_) {}
    return clean;
  }

  /// Checks if a file is a valid user-facing document and not an internal database or hidden system file
  static bool isUserVisibleDocument(String filePath) {
    final base = p.basename(filePath);
    if (base.startsWith('.')) return false;
    final ext = p.extension(filePath).toLowerCase().replaceAll('.', '');
    if (_ignoredExtensions.contains(ext)) return false;
    return true;
  }

  /// Only call from a user action that explains device-wide access.
  static Future<bool> ensureStoragePermission() =>
      _documentAccess(request: true);

  static Future<bool> isStoragePermissionGranted() =>
      _documentAccess(request: false);

  static Future<bool> _documentAccess({required bool request}) async {
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      // permission_handler reports restricted when all-files access is not
      // supported (Android 10 and earlier). Denial is not a legacy fallback.
      final status = await Permission.manageExternalStorage.status;
      final permission = status.isRestricted
          ? Permission.storage
          : Permission.manageExternalStorage;
      final current = status.isRestricted ? await permission.status : status;
      if (current.isGranted || !request) return current.isGranted;
      return (await permission.request()).isGranted;
    } catch (e) {
      debugPrint('Could not check document access: $e');
      return false;
    }
  }

  /// Scans and returns all user-facing document files in the given folder
  /// Uses direct directory listing and subfolder recursive scanning.
  static Future<List<File>> getFolderFiles(
    FolderModel folder, {
    bool recursive = true,
  }) async {
    final files = <File>[];
    var dir = Directory(folder.normalizedPath);
    if (!await dir.exists()) dir = Directory(folder.path);
    final pending = [dir];
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      try {
        await for (final entity in current.list(followLinks: false)) {
          if (entity is File && isUserVisibleDocument(entity.path)) {
            files.add(entity);
          } else if (recursive &&
              entity is Directory &&
              !p.basename(entity.path).startsWith('.')) {
            pending.add(entity);
          }
        }
      } on FileSystemException catch (e) {
        debugPrint('Cannot list folder: $e');
      }
    }
    return files;
  }

  static Future<int> getFolderFileCount(FolderModel folder) async =>
      (await getFolderFiles(folder)).length;
}
