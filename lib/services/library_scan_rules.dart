/// Rules that decide which folders a device-wide music scan must skip.
///
/// Pure Dart (no dart:io) so the rules can be unit-tested on any platform.
library;

/// Folder names that hold system, cache or application data rather than a
/// user's music. Matched case-insensitively against every path segment.
const Set<String> excludedFolderNames = {
  r'$recycle.bin',
  'system volume information',
  'windows',
  'program files',
  'program files (x86)',
  'programdata',
  'recovery',
  'perflogs',
  'msocache',
  'config.msi',
  'documents and settings',
  'onedrivetemp',
  'node_modules',
  'lost+found',
  'proc',
  'sys',
  'dev',
  'vendor',
};

/// Absolute Android paths that are app-private data, never music. Only the
/// exact folder and its children are skipped.
const List<String> excludedAbsolutePrefixes = [
  '/storage/emulated/0/Android',
  '/storage/emulated/0/.',
];

/// True when [path] should not be descended into during a device-wide scan.
///
/// Hidden folders (names starting with a dot) are skipped too, so `.git`,
/// `.cache`, and similar never slow the scan down.
bool isExcludedScanPath(String path) {
  final normalized = path.replaceAll('\\', '/');
  for (final prefix in excludedAbsolutePrefixes) {
    if (normalized == prefix || normalized.startsWith('$prefix/')) {
      return true;
    }
  }
  final segments = normalized
      .split('/')
      .where((s) => s.isNotEmpty && !s.endsWith(':'))
      .map((s) => s.toLowerCase());
  for (final name in segments) {
    if (excludedFolderNames.contains(name)) return true;
    if (name.startsWith('.')) return true;
  }
  return false;
}
