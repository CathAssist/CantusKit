import 'dart:convert';
import 'dart:io';

import 'inspect.dart';

final _hash = RegExp(r'^[a-fA-F0-9]{64}$');

class Track {
  final Json data;
  final String id, file, sha, source;
  final List<String> verses;

  Track._(this.data, this.id, this.file, this.sha, this.source, this.verses);

  factory Track.parse(Json data) {
    final id = data['id'];
    final file = data['file'];
    final sha = data['sha256'];
    final source = data['source'];
    final verses = data['verses'] ?? [];
    if ((id is! String && id is! int) ||
        '$id'.trim().isEmpty ||
        file is! String ||
        file.contains(RegExp(r'[:\\]')) ||
        file.split('/').any((s) => s.isEmpty || s == '.' || s == '..') ||
        sha is! String ||
        !_hash.hasMatch(sha) ||
        (source != null && source is! Json) ||
        (data['validation'] != null && data['validation'] is! Json) ||
        verses is! List ||
        verses.length > 16 ||
        verses.any((v) => v is! String || v.trim().isEmpty)) {
      throw FormatException(
        '清单记录无效，请检查 id、file、sha256、source、validation、verses ($id)',
      );
    }
    final sourceHash = source?['sha'] ?? '';
    if (sourceHash is! String ||
        (sourceHash.isNotEmpty && !_hash.hasMatch(sourceHash))) {
      throw FormatException('source.sha 无效 ($id)');
    }
    return Track._(
      data,
      '$id',
      file,
      sha.toLowerCase(),
      sourceHash.toLowerCase(),
      verses.cast<String>(),
    );
  }

  void compare(Inspection r, String actualHash, int bytes) {
    if (actualHash != sha ||
        (data.containsKey('bytes') && data['bytes'] != bytes)) {
      r.add(Level.block, 'integrity', 'MXL 的 SHA-256 或字节数与清单不一致');
    }
    if (source.isEmpty) r.add(Level.review, 'source-missing', '缺少原谱 SHA-256');
    if (data['uncertainties'] case final u?) {
      if (u is! List || u.isNotEmpty) {
        r.add(Level.review, 'ai-uncertain', jsonEncode(u));
      }
    }
    final f = r.facts;
    if (!f.containsKey('measures')) return;
    final validation = data['validation'] as Json? ?? {};
    void check(String key, dynamic expected, dynamic actual) {
      if (expected != null && jsonEncode(expected) != jsonEncode(actual)) {
        r.add(
          Level.review,
          'expected-$key',
          '清单 ${jsonEncode(expected)}，实测 ${jsonEncode(actual)}',
        );
      }
    }

    check('title', data['title'], f['title']);
    check('measures', data['measures'], f['measures']);
    check('visits', data['visits'], f['route']);
    check('lines', data['lyricLines'], f['lines']);
    check('harmonies', validation['harmonies'], f['harmonies']);
    check(
      'duration',
      validation['playbackMicrosecondsAtDefaultTempo'],
      f['durationUs'],
    );
    if (data['expectLyrics'] == true && f['lyricEvents'] == 0) {
      r.add(Level.review, 'missing-lyrics', '要求演唱歌词，但未唱出文字');
    }
    if (data['lyricsByBar'] case final expected?) {
      final words = f['words'] as List;
      if (expected is! List || expected.length != words.length) {
        r.add(Level.review, 'lyric-count', '清单歌词数量与实际小节数不符');
      } else {
        for (var i = 0; i < words.length; i++) {
          final text = expected[i];
          if (text is! String || text.replaceAll('_', '') != words[i]) {
            r.add(
              Level.review,
              'lyrics',
              '清单 $text，主唱声部实测 ${words[i]}',
              bar: i + 1,
            );
          }
        }
      }
    }
    if (data['barLengthsInSixteenths'] case final expected?) {
      final lengths = f['lengths'] as List;
      if (expected is! List || expected.length != lengths.length) {
        r.add(Level.review, 'length-count', '清单时值数量与实际小节数不符');
      } else {
        for (var i = 0; i < lengths.length; i++) {
          if (expected[i] is! num || expected[i] * f['ppq'] != lengths[i] * 4) {
            r.add(
              Level.review,
              'length',
              '需核对十六分音符单位的时值 ${expected[i]}',
              bar: i + 1,
            );
          }
        }
      }
    }
  }
}

class Manifest {
  final String batch;
  final Map<String, Track> tracks;

  Manifest(this.batch, this.tracks);

  factory Manifest.read(File file) {
    final doc = jsonDecode(file.readAsStringSync());
    if (doc is! Json || doc['tracks'] is! List || doc['tracks'].isEmpty) {
      throw const FormatException('请提供非空 tracks 数组');
    }
    final tracks = <String, Track>{};
    for (final item in doc['tracks']) {
      if (item is! Json) throw const FormatException('tracks 应包含对象');
      final t = Track.parse(item);
      if (tracks.containsKey(t.file)) throw FormatException('清单路径重复 ${t.file}');
      tracks[t.file] = t;
    }
    return Manifest('${doc['batch'] ?? ''}', tracks);
  }
}
