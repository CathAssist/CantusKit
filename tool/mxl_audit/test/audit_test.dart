import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:mxl_audit/batch.dart';
import 'package:mxl_audit/inspect.dart';
import 'package:mxl_audit/manifest.dart';
import 'package:test/test.dart';

const xml =
    '''<score-partwise version="4.0"><work><work-title>题名</work-title></work>
<part id="P"><measure number="1">
<attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time></attributes>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration>
<lyric number="1"><text>晨</text></lyric></note></measure></part></score-partwise>''';

List<int> mxl(String music) => ZipEncoder().encodeBytes(
  Archive()
    ..add(
      ArchiveFile.string(
        'META-INF/container.xml',
        '<container><rootfiles><rootfile full-path="score.xml"/></rootfiles></container>',
      ),
    )
    ..add(ArchiveFile.string('score.xml', music)),
);

Iterable<String> codes(Inspection i) => i.issues.map((v) => v.code);

void main() {
  test(
    'father preserves the half-beat pickup, lyrics, harmony offsets and explicit route',
    () {
      final bytes = File(
        '../../testdata/father/父亲啊父亲.musicxml',
      ).readAsBytesSync();
      final one = inspect(bytes);
      expect(one.facts['measures'], 25);
      expect(one.facts['ppq'], 480);
      expect(one.facts['pickupTicks'], 240);
      expect(one.facts['firstBeatUs'], 375000);
      expect(one.facts['lines'], ['1', '2']);
      expect(one.facts['harmonies'], 26);
      expect(one.facts['midBarHarmonies'], 5);
      final chords = one.facts['chords'][16] as List;
      expect(chords.map((c) => [c[2], c[3]]), [
        [0, 'D'],
        [480, 'Em'],
      ]);
      expect(one.facts['durationUs'], 36375000);
      expect(
        codes(one),
        containsAll(['pickup', 'core.duplicate-lyric-number', 'line-unused']),
      );
      expect(codes(one), isNot(contains('short-bar')));
      final two = inspect(bytes, verses: ['1', '2']);
      expect(two.facts['durationUs'], 72750000);
      expect(two.facts['beats'], 96);
      expect(two.facts['attacks'], 124);
      expect(two.facts['lyricEvents'], 124);
      expect(two.facts['route'], [
        ...one.facts['route'],
        ...one.facts['route'],
      ]);
      expect(codes(two), isNot(contains('line-unused')));
      expect(two.status, 'REVIEW');
    },
  );

  test('named jumps follow main and free time has no false short bars', () {
    Inspection sample(String name) => inspect(
      File('../../testdata/support/$name.musicxml').readAsBytesSync(),
    );
    expect(sample('navigation').facts['route'], [1, 2, 3, 1, 2, 4]);
    expect(sample('free_time').status, 'CHECKED');
  });

  test('differentiate incomplete bars, ordinary repeats and no sound', () {
    Inspection change(String from, String to) =>
        inspect(utf8.encode(xml.replaceFirst(from, to)));
    expect(codes(change('duration>2', 'duration>1')), contains('short-bar'));
    expect(codes(change('duration>2', 'duration>3')), contains('overfull'));
    expect(
      change(
        '</measure>',
        '<barline><repeat direction="backward"/></barline></measure>',
      ).facts['route'],
      [1, 1],
    );
    expect(
      codes(
        change('<pitch><step>C</step><octave>4</octave></pitch>', '<rest/>'),
      ),
      contains('no-sound'),
    );
  });

  late Directory root, input, out;
  File write(String path, List<int> bytes) => File('${input.path}/$path')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);
  File output(String name) => File('${out.path}/$name');
  Manifest manifest(List<Json> tracks) => Manifest.read(
    File('${root.path}/sheet.json')
      ..writeAsStringSync(jsonEncode({'tracks': tracks})),
  );
  Json track(File file) => {
    'file': file.uri.pathSegments.last,
    'id': 1,
    'sha256': sha256.convert(file.readAsBytesSync()).toString(),
    'source': {'sha': 'a' * 64},
  };
  setUp(() {
    root = Directory.systemTemp.createTempSync('audit-');
    input = Directory('${root.path}/scores')..createSync();
    out = Directory('${root.path}/reports');
  });
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'scan compressed files, skip links, isolate failures, keep CSV safe',
    () {
      write('0.mxl', [80, 75, 3, 4]);
      write('=1,"分".xml', utf8.encode(xml.replaceFirst('题名', '@bad')));
      write('nested/test.MXL', mxl(xml.replaceFirst('step>C', 'step>D')));
      write('raw.mxl', utf8.encode(xml));
      write('ignore.txt', []);
      if (!Platform.isWindows) {
        Link('${input.path}/loop').createSync(input.path);
      }
      final rows = scan(input, out);
      expect(rows.length, 4);
      expect(rows.first.result.status, 'BLOCK');
      expect(rows[2].result.status, 'CHECKED');
      expect(codes(rows.last.result), contains('not-mxl'));
      final text = output('scores.csv').readAsStringSync();
      expect(text, contains("""'=1,""分"".xml"""));
      expect(text, contains("'@bad"));
      expect(text, contains('\r\n'));
      expect(output('issues.csv').readAsStringSync(), contains('parse-error'));
      expect(output('bars.csv').readAsStringSync(), contains('晨'));
    },
  );

  test(
    'checkpoint recovers, detects same-size changes and recomputes groups',
    () {
      final a = write('a.xml', utf8.encode(xml));
      expect(scan(input, out).single.cached, isFalse);
      final b = write('b.xml', a.readAsBytesSync());
      final c = write('c.mxl', mxl(xml.replaceFirst('题名', '别名')));
      final rows = scan(input, out);
      expect(rows.first.cached, isTrue);
      expect(
        codes(rows.first.result),
        containsAll(['same-bytes', 'same-pattern']),
      );
      expect(codes(rows.last.result), contains('same-pattern'));
      c.deleteSync();
      b.deleteSync();
      expect(scan(input, out).single.result.status, 'CHECKED');
      final marker = jsonDecode(output('complete.json').readAsStringSync());
      expect(marker['files'], 1);
      expect(marker['CHECKED'], 1);
      expect(
        marker['sha256']['scores.csv'],
        sha256.convert(output('scores.csv').readAsBytesSync()).toString(),
      );
      final old = a.lastModifiedSync();
      a.writeAsStringSync(xml.replaceFirst('step>C', 'step>E'));
      a.setLastModifiedSync(old);
      expect(scan(input, out).single.cached, isFalse);
      for (final file in Directory(
        '${out.path}/cache',
      ).listSync().whereType<File>()) {
        file.writeAsStringSync('{bad');
      }
      expect(scan(input, out).single.cached, isFalse);
      expect(scan(input, out).single.cached, isTrue);
      expect(scan(input, out, fresh: true).single.cached, isFalse);
    },
  );

  test(
    're-evaluate manifest after cache hit, and separate different performance plans',
    () {
      final a = write('a.mxl', mxl(xml));
      final item = track(a);
      Entry run(Json extra) => scan(
        input,
        out,
        manifest: manifest([
          {...item, ...extra},
        ]),
      ).single;
      expect(
        run({
          'lyricsByBar': ['晨_'],
          'visits': [1],
        }).result.status,
        'CHECKED',
      );
      final mismatch = run({
        'lyricsByBar': ['晚'],
        'visits': [1, 1],
        'barLengthsInSixteenths': [1],
        'validation': {'harmonies': 2},
        'uncertainties': [
          {'bar': 1},
        ],
      });
      expect(mismatch.cached, isTrue);
      expect(
        codes(mismatch.result),
        containsAll([
          'lyrics',
          'expected-visits',
          'length',
          'expected-harmonies',
          'ai-uncertain',
        ]),
      );
      final two = run({
        'verses': ['1', '1'],
        'visits': [1, 1],
      });
      expect(two.cached, isFalse);
      expect(two.result.status, 'CHECKED');
      expect(run({'sha256': 'f' * 64}).result.status, 'BLOCK');
      expect(run({}).result.status, 'CHECKED');
    },
  );

  test(
    'report missing, extra, duplicate ID and duplicate source on both sides',
    () {
      final a = write('a.mxl', mxl(xml));
      final b = write('b.mxl', mxl(xml.replaceFirst('step>C', 'step>D')));
      write('d.mxl', mxl(xml));
      final m = manifest([
        track(a),
        track(b),
        {...track(a), 'file': 'c.mxl', 'id': 3},
      ]);
      final rows = scan(input, out, manifest: m);
      for (final row in rows.take(2)) {
        expect(row.result.status, 'BLOCK');
        expect(codes(row.result), containsAll(['same-id', 'same-source']));
      }
      expect(codes(rows[2].result), contains('missing-file'));
      expect(codes(rows[3].result), contains('unlisted'));
      expect(() => manifest([track(a), track(a)]), throwsFormatException);
      expect(
        () => manifest([
          {...track(a), 'file': '../a.mxl'},
        ]),
        throwsFormatException,
      );
    },
  );

  test(
    'preflight binds each candidate to the final bytes and rejects ID mismatches',
    () {
      final file = write('1.mxl', mxl(xml));
      final item = track(file);
      expect(() => scan(input, out, preflight: true), throwsFormatException);
      expect(
        () => scan(input, out, preflight: true, manifest: manifest([item])),
        throwsFormatException,
      );
      List<Entry> check(List<Json> items) {
        final m = manifest(items);
        return scan(
          input,
          out,
          preflight: true,
          manifest: Manifest('run-1', m.tracks),
        );
      }

      expect(check([item]).single.result.status, 'CHECKED');
      expect(
        check([
          {...item, 'id': 2},
        ]).single.result.status,
        'BLOCK',
      );
      expect(
        check([
          {...item, 'id': '1'},
        ]).single.result.status,
        'BLOCK',
      );
      write('2.mxl', mxl(xml.replaceFirst('step>C', 'step>D')));
      final rows = check([
        {
          ...item,
          'uncertainties': ['pitch'],
        },
      ]);
      expect(rows.first.result.status, 'REVIEW');
      expect(codes(rows.last.result), contains('candidate-id'));
      final marker = jsonDecode(output('complete.json').readAsStringSync());
      expect(marker['batch'], 'run-1');
      expect(marker['candidates'][0], {
        'id': 1,
        'file': '1.mxl',
        'sha256': item['sha256'],
        'status': 'REVIEW',
        'issues': ['ai-uncertain'],
      });
      expect(marker['candidates'][1]['status'], 'BLOCK');
      file.writeAsBytesSync(mxl(xml.replaceFirst('step>C', 'step>E')));
      expect(codes(check([item]).first.result), contains('integrity'));
    },
  );

  test('empty input cannot be mistaken for a clean batch', () {
    expect(() => scan(input, out), throwsFormatException);
  });
}
