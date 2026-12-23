import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../models/song.dart';
import '../services/custom_decoder_service.dart';
import '../services/library_scan_rules.dart';

/// Native platforms can access the local file system library.
const bool kSupportsLocalLibrary = true;

const MethodChannel _storageChannel = MethodChannel('megaudio/storage');

bool folderExists(String folderPath) {
  try {
    return Directory(folderPath).existsSync();
  } catch (_) {
    return false;
  }
}

/// Lists every supported audio file on the device.
///
/// * Android: MediaStore (audio collection) returns indexed music anywhere on
///   shared storage, including SD cards. [legacyFolder] is walked as well so
///   files copied before a rescan and formats MediaStore may not index (DSF)
///   still show up.
/// * Windows: walks all local drives, skipping system folders.
/// * Other desktop: walks the user's home folder.
Future<List<String>> listAllDeviceAudioFiles({String? legacyFolder}) async {
  final results = <String>{};
  if (Platform.isAndroid) {
    try {
      final raw =
          await _storageChannel.invokeMethod<List<dynamic>>('scanAudioFiles');
      for (final item in raw ?? const []) {
        if (item is String && CustomDecoderService.isSupportedAudioFile(item)) {
          results.add(item);
        }
      }
    } catch (_) {
      // MediaStore unavailable: the legacy folder below still gives results.
    }
  } else if (Platform.isWindows) {
    for (final root in _windowsDriveRoots()) {
      results.addAll(await _walkAudioFiles(root, skipSystemDirs: true));
    }
  } else {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      results.addAll(await _walkAudioFiles(home, skipSystemDirs: true));
    }
  }

  if (legacyFolder != null && folderExists(legacyFolder)) {
    results.addAll(await listAudioFiles(legacyFolder));
  }
  final sorted = results.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return sorted;
}

/// Drive roots on Windows, e.g. `C:\`. Falls back to `SystemDrive`.
List<String> _windowsDriveRoots() {
  final roots = <String>[];
  try {
    for (final entity in Directory('\\').listSync(followLinks: false)) {
      final path = entity.path;
      if (entity is Directory && path.length >= 2 && path[1] == ':') {
        roots.add(path.endsWith('\\') ? path : '$path\\');
      }
    }
  } catch (_) {}
  if (roots.isEmpty) {
    final systemDrive = Platform.environment['SystemDrive'];
    if (systemDrive != null && systemDrive.isNotEmpty) {
      roots.add('$systemDrive\\');
    }
  }
  roots.sort();
  return roots;
}

/// Recursively scans [folderPath] (including all subfolders) for supported
/// audio files, sorted by path. The folder may legally be empty or contain
/// unrelated files — anything unreadable is skipped, never thrown.
Future<List<String>> listAudioFiles(String folderPath) =>
    _walkAudioFiles(folderPath, skipSystemDirs: false);

Future<List<String>> _walkAudioFiles(
  String folderPath, {
  required bool skipSystemDirs,
}) async {
  final results = <String>[];
  final stack = <Directory>[Directory(folderPath)];
  int guard = 0;
  // Device-wide walks visit far more folders than one music folder; the cap
  // only stops a pathological symlink loop or runaway mount.
  final maxDirs = skipSystemDirs ? 150000 : 10000;

  while (stack.isNotEmpty && guard++ < maxDirs) {
    final dir = stack.removeLast();
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      continue; // unreadable directory (permissions, locked, ...) — skip it
    }
    for (final e in entries) {
      try {
        if (e is Directory) {
          if (skipSystemDirs && isExcludedScanPath(e.path)) continue;
          stack.add(e);
        } else if (e is File &&
            CustomDecoderService.isSupportedAudioFile(e.path)) {
          results.add(e.path);
        }
      } catch (_) {
        continue;
      }
    }
  }

  results.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return results;
}

Future<Song?> inspectAudioFile(String path) async {
  try {
    return await CustomDecoderService.inspectFile(path);
  } catch (_) {
    return null;
  }
}

/// Reads embedded artwork bytes and persists them into the app temp dir.
Future<String?> extractCoverArtFile(String path) async {
  try {
    final pic = await CustomDecoderService.readCoverArt(path);
    if (pic == null || pic.bytes.isEmpty) return null;
    return await _saveTempCover(pic.bytes, pic.mime, path);
  } catch (_) {
    return null;
  }
}

Future<String> _saveTempCover(
    Uint8List data, String mime, String sourcePath) async {
  final dir = await getTemporaryDirectory();
  final String ext;
  if (mime.contains('png')) {
    ext = 'png';
  } else if (mime.contains('webp')) {
    ext = 'webp';
  } else if (mime.contains('gif')) {
    ext = 'gif';
  } else {
    ext = 'jpg';
  }
  final file = File(
      '${dir.path}${Platform.pathSeparator}cover_${sourcePath.hashCode}.$ext');
  await file.writeAsBytes(data, flush: true);
  return file.path;
}

/// Reads a file into bytes; null when unreadable (also used by the widget
/// bridge to sample artwork brightness).
Future<Uint8List?> readFileBytes(String path) async {
  try {
    return await File(path).readAsBytes();
  } catch (_) {
    return null;
  }
}

/// Decodes an image file into a widget; returns null when unreadable.
/// [cacheWidth] downscales the decode (memory saver for list thumbnails).
Widget? localCoverImage(String path,
    {BoxFit fit = BoxFit.cover, int? cacheWidth}) {
  try {
    if (!File(path).existsSync()) return null;
    return Image.file(File(path), fit: fit, cacheWidth: cacheWidth);
  } catch (_) {
    return null;
  }
}
