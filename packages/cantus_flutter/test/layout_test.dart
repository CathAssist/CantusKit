import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Score _score(
  String body, {
  int fifths = 0,
  int beats = 4,
  int unit = 4,
  int divisions = 4,
}) => readMusicXml('''<score-partwise><part id="P"><measure>
      <attributes><divisions>$divisions</divisions><key><fifths>$fifths</fifths></key>
      <time><beats>$beats</beats><beat-type>$unit</beat-type></time></attributes>
      $body</measure></part></score-partwise>''');

String _note(
  String step, {
  int duration = 4,
  int octave = 4,
  int alter = 0,
  String extra = '',
}) =>
    '<note><pitch><step>$step</step><alter>$alter</alter><octave>$octave</octave></pitch>'
    '<duration>$duration</duration>$extra</note>';

List<Invocation> _paint(JianpuSystem row) {
  final canvas = TestRecordingCanvas();
  JianpuSystemPainter(row).paint(canvas, row.size);
  return canvas.invocations.map((x) => x.invocation).toList();
}

class _SungLetters implements ScoreCanvas {
  final centers = <String, double>{};

  @override
  void drawText(TextPainter painter, Offset origin) {
    final text = painter.text!.toPlainText();
    final index = text.indexOf('风');
    if (index < 0) return;
    final box = painter
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + 1),
        )
        .single;
    centers[text] = origin.dx + box.toRect().center.dx;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('punctuation leaves the sung letter on its note in both views', () {
    String verse(String a, String b) => _note(
      'D',
      extra:
          '<lyric number="1"><text>$a</text></lyric>'
          '<lyric number="2"><text>$b</text></lyric>',
    );
    const chord =
        '<harmony><root><root-step>C</root-step></root>'
        '<kind>major</kind></harmony>';
    final score = _score(
      chord +
          verse('风，', '「风') +
          verse('风。」', '风') +
          verse('（风）', '风!') +
          verse('清晨，', '1、清'),
    );
    for (final width in [166.0, 560.0]) {
      for (final rows in <List<ScoreSystem<ScoreHit>>>[
        JianpuLayout(score, width: width).systems,
        StaffLayout(score, width: width).systems,
      ]) {
        for (final row in rows) {
          final ink = _SungLetters();
          if (row is StaffSystem) {
            StaffSystemPainter(row).draw(ink);
          } else {
            JianpuSystemPainter(row as JianpuSystem).draw(ink);
          }
          final words = row.hits.where((h) => h.lyricLine != null).toList();
          for (final (i, word) in words.indexed) {
            final text = word.note.lyrics[word.lyricLine]!.text;
            final note = row.hits.singleWhere(
              (h) => h.lyricLine == null && h.note.id == word.note.id,
            );
            final x = text.contains('风')
                ? ink.centers[text]!
                : word.rect.center.dx;
            expect(x, closeTo(note.rect.center.dx, .1), reason: text);
            if (text == '风，') {
              expect(row.harmonies.single.rect.center.dx, closeTo(x, .1));
            }
            expect(word.rect.left, greaterThanOrEqualTo(0));
            expect(word.rect.right, lessThanOrEqualTo(width));
            expect(row.hitTest(word.rect.center), same(word));
            for (final other in words.skip(i + 1)) {
              expect(word.rect.overlaps(other.rect), isFalse);
            }
          }
        }
      }
    }
  });

  test(
    'movable do preserves spelling, octave, accidental scope and cancellation',
    () {
      final s = _score(
        [
          _note('D'),
          _note('F', alter: 1),
          _note('F'),
          _note('F'),
          _note('F', alter: 1),
          _note('D', octave: 6),
          _note('A', octave: 2),
          _note('C', octave: 5, alter: 1),
        ].join(),
        fifths: 2,
      );
      final row = JianpuLayout(s, width: 900).systems.single;
      expect(row.hits.map((h) => h.symbol!.digit), [
        '1',
        '3',
        '3',
        '3',
        '3',
        '1',
        '5',
        '7',
      ]);
      expect(row.hits.map((h) => h.symbol!.accidental), [
        '',
        '',
        '♭',
        '',
        '♮',
        '',
        '',
        '',
      ]);
      expect(row.hits.map((h) => h.symbol!.octave), [0, 0, 0, 0, 0, 2, -2, 0]);
      final bFlat = _score(
        _note('B', alter: -1) + _note('C', octave: 5),
        fifths: -2,
      );
      expect(
        JianpuLayout(
          bFlat,
          width: 300,
        ).systems.single.hits.map((h) => h.symbol!.digit),
        ['1', '2'],
      );
    },
  );

  test(
    '6/8 groups eighths by threes, 3/4 in pairs, explicit beams override',
    () {
      int beams(Score s) {
        final row = JianpuLayout(s, width: 400).systems.single;
        final lines = _paint(row).where((c) => c.memberName == #drawLine);
        return lines.where((l) {
          final a = l.positionalArguments.first as Offset;
          final b = l.positionalArguments[1] as Offset;
          return a.dy == b.dy;
        }).length;
      }

      final six = _note('C', duration: 2) * 6;
      expect(beams(_score(six, beats: 6, unit: 8)), 2);
      expect(beams(_score(six, beats: 3)), 3);
      final connected =
          ['begin', 'continue', 'continue', 'continue', 'continue', 'end']
              .map(
                (value) =>
                    _note('C', duration: 2, extra: '<beam>$value</beam>'),
              )
              .join();
      expect(beams(_score(connected, beats: 3)), 1);
      expect(beams(_score(_note('C', duration: 1) * 4)), 2);
    },
  );

  test('a narrow 6/8 measure breaks between the two groups of three', () {
    final s = _score(_note('C', duration: 2) * 6, beats: 6, unit: 8);
    final rows = JianpuLayout(s, width: 120).systems;
    expect(rows.map((r) => r.hits.length), [3, 3]);
  });

  test('a tuplet label interrupts its line and remains legible', () {
    String eighth(String marking) => _note(
      'C',
      duration: 1,
      extra:
          '<type>eighth</type>'
          '<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>'
          '<notations>$marking</notations>',
    );
    final s = _score(
      eighth('<tuplet type="start"/>') +
          eighth('') +
          eighth('<tuplet type="stop"/>'),
      divisions: 3,
    );
    final row = JianpuLayout(s, width: 220).systems.single;
    final curve = _paint(row).singleWhere((c) => c.memberName == #drawPath);
    final path = curve.positionalArguments.first as Path;
    expect(path.computeMetrics().toList(), hasLength(2));
  });

  test('rejects time modifications that would duplicate extension ticks', () {
    final s = _score(
      _note(
        'C',
        extra:
            '<time-modification><actual-notes>12</actual-notes><normal-notes>1</normal-notes></time-modification>',
      ),
    );
    expect(() => JianpuLayout(s, width: 320), throwsUnsupportedError);
  });

  test('bounds the number of symbols expanded from one duration', () {
    final s = _score(
      _note(
        'C',
        duration: 8200,
        extra:
            '<time-modification><actual-notes>2</actual-notes><normal-notes>1</normal-notes></time-modification>',
      ),
    );
    expect(() => JianpuLayout(s, width: 320), throwsUnsupportedError);
  });

  test('a dash between compound beats precedes the next attack', () {
    final s = _score(_note('C', duration: 8) + _note('D'), beats: 6, unit: 8);
    expect(s.columnTicks(0), [0, 6, 8, 12]);
    final hits = JianpuLayout(s, width: 390).systems.single.hits;
    expect(hits.map((h) => h.tick), [0, 4, 8]);
    expect(hits[1].rect.center.dx, lessThan(hits.last.rect.center.dx));
  });

  test('dotted beats, long rests and dashes keep their source note', () {
    final s = _score(
      '${_note('D', duration: 6, extra: '<type>quarter</type><dot/>')}${_note('F', duration: 2)}${_note('B', duration: 12, extra: '<type>half</type><dot/>')}<note><rest/><duration>8</duration></note>',
    );
    final hits = JianpuLayout(s, width: 500).systems.single.hits;
    expect(hits.map((h) => h.symbol!.digit), [
      '2',
      '4',
      '7',
      '–',
      '–',
      '0',
      '0',
    ]);
    expect(hits.first.symbol!.dots, 1);
    expect(hits[1].symbol!.lines, 1);
    expect(hits[2].symbol!.dots, 0);
    expect(hits[2].note.id, hits[4].note.id);
    expect(hits[4].tick, 16);
    expect(hits[4].positionIn(Timeline(s)), const Duration(seconds: 1));
  });

  test('a chord stacks on one horizontal anchor with independent targets', () {
    final score = readMusicXml(
      File('../cantus_core/example/morning.musicxml').readAsStringSync(),
    );
    final organ = score.voices.singleWhere((v) => v.part == 'POrg');
    final system = JianpuLayout(
      score,
      width: 358,
      voices: {organ},
    ).systems.first;
    final chord = system.hits
        .where((h) => h.measure == 0 && h.tick == 0)
        .toList();
    expect(chord, hasLength(3));
    expect(chord.map((h) => h.rect.center.dx).toSet(), hasLength(1));
    for (final (i, n) in chord.indexed) {
      expect(system.hitTest(n.rect.center), same(n));
      if (i > 0) {
        expect(n.rect.bottom, lessThanOrEqualTo(chord[i - 1].rect.top));
      }
    }
    expect(_paint(system), isNotEmpty);
  });

  test('simultaneous lyrics on chord tones have distinct tap targets', () {
    final s = _score(
      _note('C', extra: '<lyric><text>A</text></lyric>') +
          _note(
            'E',
            extra: '<lyric><text>B</text></lyric>',
          ).replaceFirst('<note>', '<note><chord/>'),
    );
    final row = JianpuLayout(s, width: 300).systems.single;
    final words = row.hits.where((h) => h.lyricLine != null).toList();
    expect(words, hasLength(2));
    expect(words.first.rect.overlaps(words.last.rect), isFalse);
    for (final word in words) {
      expect(row.hitTest(word.rect.center), same(word));
    }
  });

  test('very long syllables wrap without colliding or losing the verse', () {
    const long = 'Gloria-in-excelsis-Deo-阿肋路亚-阿肋路亚-阿肋路亚';
    final source = _note(
      'C',
      duration: 2,
      extra:
          '<lyric number="1"><text>$long</text></lyric>'
          '<lyric number="2"><text>短</text></lyric>',
    );
    final score = _score(source * 8);
    final small = JianpuLayout(score, width: 288, scale: 1.6);
    expect(small.systems.length, greaterThan(1));
    for (final system in small.systems) {
      final words = system.hits.where((h) => h.lyricLine != null).toList();
      for (final (i, word) in words.indexed) {
        expect(word.rect.left, greaterThanOrEqualTo(0));
        expect(word.rect.right, lessThanOrEqualTo(288));
        if (word.lyricLine == '1') {
          expect(word.rect.height, greaterThan(50));
          expect(
            system.hitTest(word.rect.bottomCenter - const Offset(0, .5)),
            same(word),
          );
        }
        for (final other in words.skip(i + 1)) {
          expect(word.rect.overlaps(other.rect), isFalse);
        }
      }
      expect(_paint(system), isNotEmpty);
    }
    expect(
      small.systems.expand((r) => r.hits).where((h) => h.lyricLine == '1'),
      hasLength(8),
    );
  });

  test('a slur spanning a split measure is drawn on every fragment', () {
    final s = _score(
      _note('C', extra: '<notations><slur type="start"/></notations>') +
          _note('D') * 12 +
          _note('E', extra: '<notations><slur type="stop"/></notations>'),
    );
    final narrow = JianpuLayout(s, width: 200);
    expect(narrow.systems.length, greaterThan(1));
    for (final row in narrow.systems) {
      final paths = _paint(row).where((c) => c.memberName == #drawPath);
      expect(paths, hasLength(1));
      final arc = (paths.single.positionalArguments.first as Path).getBounds();
      expect(arc.left, greaterThanOrEqualTo(0));
      expect(arc.right, lessThanOrEqualTo(200));
      expect(arc.bottom, lessThan(row.hits.first.rect.center.dy));
    }
  });

  test(
    'automatic sharing compares words and timing and skips instrumental parts',
    () {
      String part(String id, String lyric) =>
          '<part id="$id"><measure><attributes><divisions>1</divisions></attributes>'
          '<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>'
          '$lyric</note></measure></part>';
      const line = '<lyric number="1"><text>同</text></lyric>';
      Score duet(String word) => readMusicXml(
        '<score-partwise>${part("organ", "")}${part("lead", line)}${part("other", word)}</score-partwise>',
      );
      final score = duet(line);
      final layout = JianpuLayout(score, width: 300);
      expect(layout.lyricVoice!.part, 'lead');
      expect(StaffLayout(score, width: 300).lyricVoice, layout.lyricVoice);
      expect(
        layout.systems.single.hits.where((h) => h.lyricLine != null),
        hasLength(1),
      );
      final separate = JianpuLayout(
        score,
        width: 300,
        lyricMode: JianpuLyricMode.perVoice,
      );
      expect(
        separate.systems.single.hits.where((h) => h.lyricLine != null),
        hasLength(2),
      );
      for (final change in [
        line.replaceFirst('同', '异'),
        line.replaceFirst('1', '2'),
        line.replaceFirst('<lyric', '<lyric time-only="2"'),
      ]) {
        final changed = duet(change);
        expect(JianpuLayout(changed, width: 300).lyricVoice, isNull);
        expect(StaffLayout(changed, width: 300).lyricVoice, isNull);
      }
    },
  );

  test('empty and invalid display selections have defined behavior', () {
    final s = _score(_note('C'));
    expect(JianpuLayout(s, width: 288, voices: {}).systems, isEmpty);
    expect(
      () => JianpuLayout(
        s,
        width: 288,
        voices: {(part: 'missing', staff: '1', voice: '1')},
      ),
      throwsArgumentError,
    );
    expect(() => JianpuLayout(s, width: double.infinity), throwsArgumentError);
    expect(() => JianpuLayout(s, width: 288, scale: 0), throwsArgumentError);
  });
}
