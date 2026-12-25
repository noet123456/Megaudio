import 'package:flutter_test/flutter_test.dart';
import 'package:megaudio/services/library_scan_rules.dart';

void main() {
  group('isExcludedScanPath', () {
    test('skips Windows system folders', () {
      expect(isExcludedScanPath(r'C:\Windows\System32'), isTrue);
      expect(isExcludedScanPath(r'C:\Program Files (x86)\App'), isTrue);
      expect(isExcludedScanPath(r'D:\$RECYCLE.BIN\S-1-5'), isTrue);
    });

    test('skips hidden folders anywhere in the path', () {
      expect(isExcludedScanPath(r'D:\Projects\.git\objects'), isTrue);
      expect(isExcludedScanPath('/storage/emulated/0/.thumbnails'), isTrue);
    });

    test('skips Android app-private storage', () {
      expect(isExcludedScanPath('/storage/emulated/0/Android'), isTrue);
      expect(isExcludedScanPath('/storage/emulated/0/Android/data/x'), isTrue);
    });

    test('keeps ordinary music folders, including names that look similar', () {
      expect(isExcludedScanPath(r'E:\Music\Artist\Album'), isFalse);
      expect(isExcludedScanPath(r'E:\Music\Windows Live Hits'), isFalse);
      expect(isExcludedScanPath('/storage/emulated/0/Music/Megaudio'), isFalse);
      expect(isExcludedScanPath('/storage/emulated/0/Music/Android Dreams'),
          isFalse);
    });

    test('keeps the drive/user root itself out of the exclusion list', () {
      expect(isExcludedScanPath(r'C:\'), isFalse);
      expect(isExcludedScanPath(r'C:\Users\admin\Music'), isFalse);
    });
  });
}
