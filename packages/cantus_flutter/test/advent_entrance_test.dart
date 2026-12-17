import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'jianpu_token.dart';

// Independently transcribed from the two numbered PDFs. A caret or comma
// represents an octave dot. Each underscore is one reduction line.
const _printed = [
  [
    '0 0 0 1_ 2_',
    '3 3 5 3_ 5_',
    '6 3 – 0',
    '5 6 ^1 7_ 6_',
    '5 6 5 –',
    '0 6 ^1 7',
    '6 – – 0',
    '5_ 6_ 3 2 1_ 2_',
    '3 – ,6 –',
    ',6 – – 0',
  ],
  [
    '0 0 0 1_ 1_',
    '1 1 ,7 ,7_ ,7_',
    ',6_ ,7_ 1 ,7_ ,6_ ,5_ ,6_',
    ',7 2 3 2_ 1_',
    ',7 ,6 2 –',
    '1 – 1_ 2_ 3',
    '3_ 2_ 3_ 4_ 3_ 2_ 1',
    '1_ 2 1 ,7_ ,6',
    ',6_ ,6_ ♯,5 ,3 ,4',
    ',3 – – 0',
  ],
  [
    '0 0 0 6_ 6_',
    '5 5. 5_ 5_ 5_',
    '3_ 5_ 6_ 3_ 5 –',
    '5_ 3_ ♯4_ 2_ 5 2_ 2_',
    '3_ 2_ 3_ ♯4_ 5 ♮4',
    '3_ 2_ 3. 4_ ♯5_ 3_',
    '6 – – 3_ ♯4_',
    '5 5 4 6_ 6_',
    '7 3_ 2_ 1 2',
    '1 – – 0',
  ],
  [
    '0 0 0 0',
    '1_ 1_ 1_ 2_ 3 2_ 2_',
    '1 – – ,7_ ,6_',
    ',5 ,3 ,1_ ,2_ ,3_ ♯,4_',
    ',5 2_ 1_ ,7_ ,5_ ,6_ ,7_',
    '1. ,7_ ,6 2',
    '1. 2_ 1_ ,7_ ,6',
    ',7 1 2 4_ 4_',
    '3 ,3 ,6 –',
    ',6 – – 0',
  ],
];

// Transcribed from the three staff PDF pages (bars 1–4, 5–7 and 8–10).
// Half-spaces from the bottom line, r = rest, h = half, e = beamed eighth,
// f = flagged eighth, no suffix = quarter. Only printed signs are listed.
const _staff = [
  [
    'r r r 1e 2e',
    '3 3 5 3e 5e',
    '6 3h r',
    '5 6 8 7e 6e',
    '5 6 5h',
    'r 6 8 7',
    '6h. r',
    '5e 6e 3 2 1e 2e',
    '3h -1h',
    '-1h. r',
  ],
  [
    'r r r 1e 1e',
    '1 1 0 0e 0e',
    '-1e 0e 1 0e -1e -2e -1e',
    '0 2 3 2e 1e',
    '0 -1 2h',
    '1h 1e 2e 3',
    '3e 2e 3e 4e 3e 2e 1',
    '1f 2 1 0f -1',
    '-1e -1e ♯-2 -4 -3',
    '-4h. r',
  ],
  [
    'r r r 6e 6e',
    '5 5. 5e 5e 5e',
    '3e 5e 6e 3e 5h',
    '5e 3e ♮4e 2e 5 2e 2e',
    '3e 2e 3e ♮4e 5 ♭4',
    '3e 2e 3. 4e ♯5e 3e',
    '6h. 3e ♮4e',
    '5 5 ♭4 6e 6e',
    '7 3e 2e 1 2',
    '1h. r',
  ],
  [
    'r r r r',
    '1e 1e 1e 2e 3 2e 2e',
    '1h. 0e -1e',
    '-2 -4 -6e -5e -4e ♮-3e',
    '-2 2e 1e 0e -2e -1e 0e',
    '1. 0f -1 2',
    '1. 2f 1e 0e -1',
    '0 1 2 4e 4e',
    '3 -4 -1h',
    '-1h. r',
  ],
];

String _staffToken(StaffHit hit) {
  final s = hit.symbol!;
  final sign = const {-1: '♭', 0: '♮', 1: '♯'}[s.accidental] ?? '';
  final value = switch (s.type) {
    'half' => 'h',
    'eighth' => s.beamed ? 'e' : 'f',
    'quarter' => '',
    _ => throw StateError('Unexpected duration ${s.type}'),
  };
  return '$sign${s.step ?? 'r'}$value${'.' * s.dots}';
}

const _verses = [
  '我们来到上主的圣殿围绕天父的祭坛欢欣歌唱期待救恩的来临',
  '我们信赖上主的诺言从这黑暗的深渊抬头仰望等候上主的救援',
  '我们歌颂上主的慈善摆脱罪恶的牵连一心仰望期待救主的圣诞',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml(
    File('../../testdata/advent-entrance/将临期进堂咏和声.musicxml').readAsStringSync(),
  );
  final lead = score.voices.first;

  for (final solo in [true, false]) {
    test(
      '${solo ? 'Melody' : 'Choir'} matches the staff PDF and all verses',
      () {
        for (final width in [288.0, 358.0, 740.0, 944.0]) {
          final layout = StaffLayout(
            score,
            width: width,
            voices: solo ? {lead} : null,
          );
          expect(layout.voices, hasLength(solo ? 1 : 4));
          final hits = layout.systems.expand((s) => s.hits);
          for (final (i, voice) in layout.voices.indexed) {
            final row = hits.where((h) => h.note.voice == voice);
            for (final (m, expected) in _staff[i].indexed) {
              final notes = row.where(
                (h) => h.measure == m && h.symbol != null,
              );
              expect(
                notes.map(_staffToken).join(' '),
                expected,
                reason: '$voice in measure ${m + 1} at width $width',
              );
            }
            for (final (j, verse) in _verses.indexed) {
              final words = row.where((h) => h.lyricLine == '${j + 1}');
              expect(
                words.map((h) => h.note.lyrics[h.lyricLine]!.text).join(),
                verse,
              );
            }
          }
        }
      },
    );

    test(
      '${solo ? 'Melody' : 'Choir'} matches all printed measures and verses at different widths',
      () {
        for (final width in [288.0, 358.0, 756.0, 944.0]) {
          final layout = JianpuLayout(
            score,
            width: width,
            voices: solo ? {lead} : null,
            lyricMode: JianpuLyricMode.automatic,
          );
          final hits = layout.systems.expand((s) => s.hits);
          expect(layout.voices, hasLength(solo ? 1 : 4));
          expect(layout.lyricVoice, solo ? lead : null);
          for (final (i, v) in layout.voices.indexed) {
            final row = hits.where((h) => h.note.voice == v);
            for (final (m, expected) in _printed[i].indexed) {
              final actual = row
                  .where((h) => h.measure == m && h.symbol != null)
                  .map(jianpuToken)
                  .join(' ');
              expect(
                actual,
                expected,
                reason: '$v in measure ${m + 1} at width $width',
              );
            }
            for (final (j, verse) in _verses.indexed) {
              final words = row.where((h) => h.lyricLine == '${j + 1}');
              expect(
                words.map((h) => h.note.lyrics[h.lyricLine]!.text).join(),
                verse,
              );
            }
          }
        }
      },
    );
  }

  test(
    'shared lyrics appear once below the entire group, aligned to their source',
    () {
      for (final width in [288.0, 358.0, 740.0, 944.0]) {
        const mode = JianpuLyricMode.shared;
        final numbered = JianpuLayout(score, width: width, lyricMode: mode);
        final staff = StaffLayout(score, width: width, lyricMode: mode);
        expect(numbered.lyricVoice, lead);
        expect(staff.lyricVoice, lead);
        for (final systems in <List<ScoreSystem<ScoreHit>>>[
          numbered.systems,
          staff.systems,
        ]) {
          final hits = systems.expand((s) => s.hits);
          final shared = hits.where((h) => h.lyricLine != null);
          expect(shared, hasLength(81));
          for (final (i, verse) in _verses.indexed) {
            final words = shared.where((h) => h.lyricLine == '${i + 1}');
            expect(
              words.map((h) => h.note.lyrics[h.lyricLine]!.text).join(),
              verse,
            );
          }
          for (final system in systems) {
            final notes = system.hits.where((h) => h.lyricLine == null);
            final bottom = notes.fold<double>(
              0,
              (y, n) => y > n.rect.bottom ? y : n.rect.bottom,
            );
            for (final word in system.hits.where((h) => h.lyricLine != null)) {
              expect(word.note.voice, lead);
              expect(word.rect.top, greaterThan(bottom));
              final source = notes.singleWhere(
                (n) => n.note.id == word.note.id && n.tick == word.tick,
              );
              expect(word.rect.center.dx, closeTo(source.rect.center.dx, .001));
              expect(system.hitTest(word.rect.center), same(word));
            }
          }
        }
      }
    },
  );

  test(
    'changing the lyric voice respects the bass entrance and hidden voices',
    () {
      final bass = score.voices.last;
      final timeline = Timeline(score);
      JianpuHit first(JianpuLayout layout) => layout.systems
          .expand((s) => s.hits)
          .firstWhere((h) => h.lyricLine == '1');
      final a = first(
        JianpuLayout(score, width: 358, lyricMode: JianpuLyricMode.shared),
      );
      final b = first(JianpuLayout(score, width: 358, lyricVoice: bass));
      expect((a.measure, a.tick, a.note.voice), (0, 1440, lead));
      expect((b.measure, b.tick, b.note.voice), (1, 0, bass));
      expect(a.positionIn(timeline)!.inMicroseconds, 2571429);
      expect(b.positionIn(timeline)!.inMicroseconds, 3428571);
      final hidden = JianpuLayout(
        score,
        width: 358,
        voices: {lead},
        lyricVoice: bass,
      );
      expect(first(hidden).note.id, a.note.id);
    },
  );

  test(
    'same tick and lyric centers align, every target fits and resolves after reflow',
    () {
      for (final width in [268.0, 288.0, 358.0, 812.0, 944.0]) {
        for (final scale in [.8, 1.0, 1.55, 2.5]) {
          final layout = JianpuLayout(score, width: width, scale: scale);
          final ids = <String>{};
          for (final system in layout.systems) {
            final anchors = <(int, int), double>{};
            for (final hit in system.hits) {
              final key = (hit.measure, hit.tick);
              final bounds = Offset.zero & system.size;
              expect(bounds.inflate(.01).contains(hit.rect.topLeft), isTrue);
              expect(
                bounds.inflate(.01).contains(hit.rect.bottomRight),
                isTrue,
              );
              final x = hit.rect.center.dx;
              expect(x, closeTo(anchors.putIfAbsent(key, () => x), .01));
              expect(system.hitTest(hit.rect.center), same(hit));
              if (hit.symbol != null && hit.tick == hit.note.start) {
                expect(ids.add(hit.note.id), isTrue);
              }
            }
          }
          expect(ids, score.notation.keys.toSet());
        }
      }
    },
  );

  test(
    'selecting a printed verse locates its visit even when sung out of order',
    () {
      final layout = JianpuLayout(score, width: 358, voices: {lead});
      final plan = PerformancePlan.verses(score, ['3', '1', '2']);
      final timeline = Timeline(score, plan: plan);
      final hits = layout.systems.expand((s) => s.hits);
      final word = hits.firstWhere((h) => h.lyricLine == '2' && h.measure == 1);
      final event = timeline
          .activeAt(word.positionIn(timeline)!)
          .singleWhere((e) => e.note.voice == lead);
      expect(event.lyric, '信');
      expect(event.pass, 3);
      expect(word.positionIn(Timeline(score)), isNull);
      final digit = hits.singleWhere(
        (h) => h.note.id == word.note.id && h.symbol != null,
      );
      expect(digit.positionIn(timeline, near: event.start), event.start);
    },
  );
}
