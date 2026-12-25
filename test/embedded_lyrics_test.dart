import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:megaudio/models/song.dart';
import 'package:megaudio/services/custom_decoder_service.dart';

void main() {
  test('parses LRC seconds, fractions, repeated timestamps and offsets', () {
    final cues = CustomDecoderService.parseLyrics(
      '[ar:Artist]\n[offset:100]\n[00:01.2][00:02.34]Hello\n[00:03:05]World',
    );

    expect(cues.map((cue) => cue.timestamp.inMilliseconds).toList(),
        [1300, 2440, 3150]);
    expect(cues.map((cue) => cue.text).toList(), ['Hello', 'Hello', 'World']);
  });

  test('plain text is not treated as synchronized lyrics', () {
    expect(CustomDecoderService.parseLyrics('Line one\nLine two'), isEmpty);
  });

  test('reads unsynchronized USLT lyrics from an MP3 ID3v2 tag', () async {
    final lyricsBody = <int>[
      3,
      0x65,
      0x6e,
      0x67,
      0, // description terminator
      ...'First line\nSecond line'.codeUnits,
    ];
    final uslt = _id3Frame('USLT', lyricsBody);
    final title = _id3Frame('TIT2', [3, ...'Embedded song'.codeUnits]);
    final frames = [...title, ...uslt];
    final file = await _writeId3File(frames);
    addTearDown(() => file.delete());

    final song = await CustomDecoderService.inspectFile(file.path);
    expect(song.title, 'Embedded song');
    expect(song.lyrics, 'First line\nSecond line');
    expect(song.lyricCues, isEmpty);
  });

  test('reads Vorbis-comment lyrics embedded in a FLAC file', () async {
    final comments = _vorbisCommentBlock([
      'TITLE=FLAC song',
      'ARTIST=Flac artist',
      'LYRICS=[00:01.00]First line\n[00:02.50]Second line',
    ]);
    final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}megaudio_lyrics_${DateTime.now().microsecondsSinceEpoch}.flac');
    await file.writeAsBytes(
        [0x66, 0x4c, 0x61, 0x43, 0x84, ..._be24(comments.length), ...comments]);
    addTearDown(() => file.delete());

    final song = await CustomDecoderService.inspectFile(file.path);
    expect(song.title, 'FLAC song');
    expect(song.artist, 'Flac artist');
    expect(song.lyricCues.map((cue) => cue.timestamp.inMilliseconds),
        [1000, 2500]);
    expect(
        song.lyricCues.map((cue) => cue.text), ['First line', 'Second line']);
  });

  test('reads FLAC artwork stored as a Vorbis METADATA_BLOCK_PICTURE',
      () async {
    final picture = <int>[
      ..._be32(3), // front cover
      ..._be32('image/png'.length),
      ...'image/png'.codeUnits,
      ..._be32(0), // description
      ...List<int>.filled(16, 0), // dimensions / depth / colors
      ..._be32(3),
      0x89, 0x50, 0x4e,
    ];
    final comment = 'METADATA_BLOCK_PICTURE=${base64Encode(picture)}';
    final comments = _vorbisCommentBlock([comment]);
    final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}megaudio_cover_${DateTime.now().microsecondsSinceEpoch}.flac');
    await file.writeAsBytes([
      0x66,
      0x4c,
      0x61,
      0x43,
      0x84,
      ..._be24(comments.length),
      ...comments,
    ]);
    addTearDown(() => file.delete());

    final cover = await CustomDecoderService.readCoverArt(file.path);
    expect(cover?.pictureType, 3);
    expect(cover?.bytes, [0x89, 0x50, 0x4e]);
  });

  test('reads ID3 synchronized lyrics from an SYLT frame', () async {
    final syltBody = <int>[
      3, // UTF-8
      0x65, 0x6e, 0x67, // language
      2, // millisecond timestamps
      1, // lyrics content type
      0, // empty descriptor
      ...'First'.codeUnits,
      0,
      0, 0, 3, 0xe8, // 1000 ms
      ...'Second'.codeUnits,
      0,
      0, 0, 7, 0xd0, // 2000 ms
    ];
    final file = await _writeId3File(_id3Frame('SYLT', syltBody));
    addTearDown(() => file.delete());

    final song = await CustomDecoderService.inspectFile(file.path);
    expect(song.lyricCues.map((cue) => cue.timestamp.inMilliseconds),
        [1000, 2000]);
    expect(song.lyricCues.map((cue) => cue.text), ['First', 'Second']);
  });

  test('prefers ID3 front cover over an earlier back cover', () async {
    final back = _id3Frame('APIC', _apicBody(4, [1, 2]));
    final front = _id3Frame('APIC', _apicBody(3, [9, 8, 7]));
    final file = await _writeId3File([...back, ...front]);
    addTearDown(() => file.delete());

    final cover = await CustomDecoderService.readCoverArt(file.path);

    expect(cover?.pictureType, 3);
    expect(cover?.bytes, [9, 8, 7]);
  });

  test('Song serialization keeps embedded lyric text and cue timestamps', () {
    final song = Song(
      id: 'id',
      title: 'Title',
      artist: 'Artist',
      album: 'Album',
      path: 'track.flac',
      duration: const Duration(minutes: 3),
      format: AudioFormat.flac,
      sampleRate: 96000,
      bitDepth: 24,
      isHiRes: true,
      lyrics: '[00:01.25]Hello',
      lyricCues: const [
        LyricCue(timestamp: Duration(milliseconds: 1250), text: 'Hello'),
      ],
    );

    final decoded = Song.fromJson(song.toJson());
    expect(decoded.lyrics, song.lyrics);
    expect(
        decoded.lyricCues.single.timestamp, const Duration(milliseconds: 1250));
  });
}

Future<File> _writeId3File(List<int> frames) async {
  final bytes = _id3Tag(frames);
  final file = File('${Directory.systemTemp.path}${Platform.pathSeparator}'
      'megaudio_lyrics_${DateTime.now().microsecondsSinceEpoch}.mp3');
  await file.writeAsBytes(bytes);
  return file;
}

List<int> _vorbisCommentBlock(List<String> comments) {
  final vendor = 'Megaudio test'.codeUnits;
  final bytes = <int>[
    ..._le32(vendor.length),
    ...vendor,
    ..._le32(comments.length),
  ];
  for (final comment in comments) {
    final encoded = comment.codeUnits;
    bytes
      ..addAll(_le32(encoded.length))
      ..addAll(encoded);
  }
  return bytes;
}

List<int> _le32(int value) => [
      value & 0xff,
      (value >> 8) & 0xff,
      (value >> 16) & 0xff,
      (value >> 24) & 0xff,
    ];

List<int> _be24(int value) => [
      (value >> 16) & 0xff,
      (value >> 8) & 0xff,
      value & 0xff,
    ];

List<int> _be32(int value) => [
      (value >> 24) & 0xff,
      (value >> 16) & 0xff,
      (value >> 8) & 0xff,
      value & 0xff,
    ];

List<int> _id3Tag(List<int> frames) => [
      0x49,
      0x44,
      0x33,
      4,
      0,
      0,
      ..._synchsafe(frames.length),
      ...frames,
    ];

List<int> _id3Frame(String id, List<int> body) => [
      ...id.codeUnits,
      ..._synchsafe(body.length),
      0,
      0,
      ...body,
    ];

List<int> _apicBody(int pictureType, List<int> image) => [
      3,
      ...'image/png'.codeUnits,
      0,
      pictureType,
      0, // empty UTF-8 description
      ...image,
    ];

List<int> _synchsafe(int value) => [
      (value >> 21) & 0x7f,
      (value >> 14) & 0x7f,
      (value >> 7) & 0x7f,
      value & 0x7f,
    ];
