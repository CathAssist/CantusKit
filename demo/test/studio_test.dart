import 'dart:io';
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_demo/components.dart';
import 'package:cantus_demo/details.dart';
import 'package:cantus_demo/main.dart' show samples;
import 'package:cantus_demo/score.dart';
import 'package:cantus_demo/studio.dart';
import 'package:cantus_demo/synth.dart';
import 'package:cantus_demo/workspace.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:cantus_playback/cantus_synthesis.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures.dart';

Studio studio(String score) =>
    Studio(Document.read('$score.musicxml', fixture(score)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await (FontLoader('packages/cantus_pdf/NotoSansDigits')..addFont(
          rootBundle.load('packages/cantus_pdf/assets/NotoSansDigits.ttf'),
        ))
        .load();
  });

  testWidgets('details follow the active grace note and mid-bar clef', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final s = Studio(
      Document.read(
        'fuer-elise.musicxml',
        File('../testdata/grace/fuer-elise.musicxml').readAsStringSync(),
      ),
    );
    addTearDown(s.dispose);
    final timeline = s.control.timeline;
    s.seek(timeline.events.firstWhere((e) => e.note.length == 0).start);
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(body: Details(s)),
      ),
    );
    expect(find.textContaining('倚音'), findsOneWidget);
    for (final tick in [12, 30]) {
      final e = timeline
          .eventsInMeasure(13)
          .firstWhere((e) => e.note.voice.staff == '2' && e.note.start == tick);
      s.seek(e.start);
      await tester.pump();
      final ticks = s.doc.score.columnTicks(
        13,
        voices: s.control.visibleVoices,
      );
      expect(find.text(ticks.join(' · ')), findsOneWidget);
      final label = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .firstWhere((text) => text.startsWith('E4 · MIDI 64'));
      expect(label, contains(tick == 12 ? 'F 谱号' : 'G 谱号'));
    }
  });

  test(
    'all bundled scores parse, normalize, engrave and schedule locally',
    () async {
      expect(samples.keys, [
        '上主自会照料',
        '将临期答唱咏',
        '四旬期·领主咏（一）',
        '我已经战胜了世界中文版合唱谱',
        '贝多芬-致爱丽丝',
      ]);
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      expect(
        manifest.listAssets().where((path) => path.endsWith('.musicxml')),
        unorderedEquals(
          samples.keys.map((key) => 'assets/scores/$key.musicxml'),
        ),
      );
      for (final title in samples.keys) {
        final name = '$title.musicxml';
        final s = Studio(
          Document.read(
            name,
            await rootBundle.loadString('assets/scores/$name'),
            example: true,
          ),
        );
        expect(s.lyrics, JianpuLyricMode.automatic, reason: name);
        final normalized = readMusicXml(s.doc.xml);
        expect(
          normalized.notation.keys,
          orderedEquals(s.doc.score.notation.keys),
        );
        expect(StaffLayout(s.doc.score, width: 720).systems, isNotEmpty);
        expect(s.sound.renderer(s.control).notes, isNotEmpty);
        s.dispose();
      }
      expect(
        () => Document.read('bad.xml', '<invalid/>'),
        throwsFormatException,
      );
    },
  );

  test(
    'ordered sections preserve independent visibility, mix and lyric source',
    () {
      final s = studio('morning');
      addTearDown(s.dispose);
      final c = s.control;
      final melody = c.score.voices.first;
      final organ = c.score.voices.last;
      c.followVoice = melody;
      c.setVisible(melody, false);
      c.setSolo(organ, true);
      c.setVolume(organ, .5);
      final route = RouteSpec(
        plan: PerformancePlan.verses(c.score, ['2', '1']),
      );
      final next = route.build(c.score, previous: c);
      expect(next.visibleVoices, isNot(contains(melody)));
      expect(next.audibleVoices, {organ});
      expect(next.gain(organ), .5);
      expect(next.at(Duration.zero).lyrics.single.lyric, '晚');
      final again = next.timeline.visits.firstWhere(
        (v) => v.measure == 0 && v.pass == 2,
      );
      expect(next.at(again.start).lyrics.single.lyric, '晨');
      expect(s.sound.renderer(next).audibleNotes.map((n) => n.voice).toSet(), {
        organ,
      });
    },
  );

  test('WAV export snapshots speed, transpose, patch and live mute', () async {
    final s = studio('choir');
    addTearDown(s.dispose);
    final solo = s.doc.voices.first;
    s.control.setSolo(solo, true);
    s.sound
      ..transpose = 2
      ..speed = 2
      ..programs[solo] = 53;
    final renderer = s.sound.renderer(s.control);
    expect(renderer.audibleNotes.first.program, 53);
    expect(renderer.audibleNotes.first.midi, 62);
    final export = s.exportWave();
    s.control.setMuted(solo, true);
    final wave = (await export)!;
    final header = ByteData.sublistView(wave);
    expect(String.fromCharCodes(wave.take(4)), 'RIFF');
    expect(header.getUint32(24, Endian.little), 44100);
    expect(wave.length, 44 + 44100 * 4 * 5);
    expect(wave.skip(44).any((b) => b != 0), isTrue);
    // The practice click is preview-only, even with every voice muted.
    s.sound.metronome = true;
    expect((await s.exportWave())!.skip(44).every((b) => b == 0), isTrue);
    expect(await waveBytes(renderer, () => true), isNull);
  });

  test('correcting an out-of-range transposition restores playback', () {
    final s = studio('choir');
    addTearDown(s.dispose);
    s.player.prepare();
    const at = Duration(milliseconds: 320);
    s.seek(at);
    s.sound.transpose = 100;
    s.configureSound();
    expect(s.player.error, isNotNull);
    s.sound.transpose = 0;
    s.configureSound();
    expect(s.player.ready, isTrue);
    expect(s.player.position.value, at);
  });

  test('navigation uses performed visits even when a measure repeats', () {
    final s = studio('choir');
    addTearDown(s.dispose);
    const first = Duration(milliseconds: 320);
    const second = Duration(milliseconds: 5320);
    s.seek(first);
    final initial = s.player.current.value.$2.firstWhere(
      (e) => e.lyric.isNotEmpty,
    );
    expect(initial.lyric, '晨');
    s.seek(second);
    final repeated = s.player.current.value.$2.firstWhere(
      (e) => e.lyric.isNotEmpty,
    );
    expect(repeated.note.id, initial.note.id);
    expect(repeated.lyric, '晚');
    s.step(-1);
    expect(s.player.current.value.$1, s.control.timeline.visits[1]);
    s.step(1);
    expect(s.player.current.value.$1, s.control.timeline.visits[2]);
  });

  testWidgets('step buttons track repeats and clamp at both ends', (
    tester,
  ) async {
    final s = studio('choir');
    addTearDown(s.dispose);
    final t = s.control.timeline;
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(body: Workspace(s)),
      ),
    );
    Future<void> step(String tip, Duration expected) async {
      await tester.tap(find.byTooltip(tip));
      await tester.pumpAndSettle();
      expect(s.player.position.value, expected);
    }

    await step('上一小节', Duration.zero);
    s.seek(t.visits[1].start);
    await step('下一小节', t.visits[2].start);
    expect(find.textContaining('第 1 / 2 小节   ·   第 2 轮'), findsOneWidget);
    await step('下一小节', t.visits.last.start);
    await step('下一小节', t.duration);
    expect(find.text('已结束'), findsOneWidget);
    await step('下一小节', t.duration);
    await step('上一小节', t.visits.last.start);
    expect(find.textContaining('第 2 / 2 小节   ·   第 2 轮'), findsOneWidget);
  });

  test('custom routes can reuse or omit the shared ending', () {
    final doc = Document.read('father.xml', fixture('father'));
    final plan = PerformancePlan.verses(doc.score, doc.lines);
    final shared = RouteSpec(plan: plan).build(doc.score);
    final exact = RouteSpec(plan: plan, reuse: false).build(doc.score);
    const tail = Duration(seconds: 60);
    expect(shared.at(tail).lyrics.single.lyric, '你');
    expect(exact.at(tail).lyrics, isEmpty);
    expect(shared.timeline.duration, exact.timeline.duration);
  });

  testWidgets(
    'a score with only forward gaps has no hidden voices to restore',
    (tester) async {
      final doc = Document.read('gaps.musicxml', '''
      <score-partwise><part id="P"><measure number="1">
        <attributes><divisions>1</divisions></attributes>
        <forward><duration>4</duration></forward>
      </measure></part></score-partwise>
    ''');
      final s = Studio(doc);
      addTearDown(s.dispose);
      s.player.prepare();
      expect(s.player.duration, const Duration(seconds: 2));
      await tester.pumpWidget(
        MaterialApp(
          theme: studioTheme(),
          home: Scaffold(body: Workspace(s)),
        ),
      );
      expect(find.text('显示全部声部'), findsNothing);
      expect(find.textContaining('没有音符或休止符'), findsOneWidget);
    },
  );

  testWidgets('per-note instruments do not show a fixed tone for the part', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    final doc = Document.read('mixed.musicxml', '''
      <score-partwise>
        <part-list><score-part id="P"><part-name>Mixed</part-name>
          <midi-instrument id="A"><midi-program>3</midi-program></midi-instrument>
          <midi-instrument id="B"><midi-program>74</midi-program></midi-instrument>
        </score-part></part-list>
        <part id="P"><measure><attributes><divisions>1</divisions></attributes>
          <note><pitch><step>C</step><octave>4</octave></pitch>
            <duration>1</duration><instrument id="A"/></note>
          <note><pitch><step>D</step><octave>4</octave></pitch>
            <duration>1</duration><instrument id="B"/></note>
        </measure></part>
      </score-partwise>
    ''');
    final s = Studio(doc);
    addTearDown(s.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(body: Workspace(s)),
      ),
    );
    expect(find.text('跟随原谱'), findsOneWidget);
    expect(s.sound.renderer(s.control).notes.map((n) => n.program), [3, 74]);
    s.edit(() => s.sound.programs[doc.voices.single] = 53);
    await tester.pump();
    expect(find.text('合唱'), findsOneWidget);
    expect(s.sound.renderer(s.control).notes.map((n) => n.program), [53, 53]);
  });

  testWidgets(
    'voice menu uses library tones and restores the original program',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final s = studio('morning');
      s.player.prepare();
      addTearDown(s.dispose);
      final lead = s.doc.voices.first;
      final timeline = s.control.timeline;
      const at = Duration(milliseconds: 320);
      s.seek(at);
      await tester.pumpWidget(
        MaterialApp(
          theme: studioTheme(),
          home: Scaffold(body: Workspace(s)),
        ),
      );
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      Future<void> select(String name) async {
        await tester.tap(find.byTooltip('切换音色').first);
        await tester.pumpAndSettle();
        expect(find.byType(CheckedPopupMenuItem<int>), findsNWidgets(3));
        await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, name));
        await tester.pumpAndSettle();
        expect(s.control.timeline, same(timeline));
        expect(s.player.position.value, at);
      }

      await select('钢琴');
      expect(s.sound.programs, {lead: BuiltInTone.piano.program});
      await select('合唱');
      expect(s.sound.programs, {lead: BuiltInTone.choir.program});
      expect(find.text('合唱'), findsWidgets);
      final r = s.sound.renderer(s.control);
      expect(r.notes.firstWhere((n) => n.voice == lead).program, 53);
      expect(
        r.notes.firstWhere((n) => n.voice == s.doc.voices.last).program,
        20,
      );
      await select('跟随原谱');
      expect(s.sound.programs, isEmpty);
      expect(
        s.sound
            .renderer(s.control)
            .notes
            .firstWhere((n) => n.voice == lead)
            .program,
        53,
      );
    },
  );

  testWidgets('phone shows D.C. verses and seeks through the shared refrain', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final s = Studio(
      Document.read(
        'free_time.musicxml',
        File('../testdata/support/free_time.musicxml').readAsStringSync(),
      ),
    );
    addTearDown(s.dispose);
    s.seek(const Duration(milliseconds: 4500));
    s.step(1);
    expect(s.player.current.value.$1!.measure, 0);
    s.step(1);
    expect(s.player.current.value.$1!.verse, '2');
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(body: Workspace(s)),
      ),
    );
    await tester.tap(find.byTooltip('控制面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('路线'));
    await tester.pumpAndSettle();
    expect(find.textContaining('自由节奏共 4 段'), findsOneWidget);
    expect(find.textContaining('D.C.'), findsOneWidget);
    expect(find.textContaining('13 小节'), findsOneWidget);
    await tester.tap(find.text('自动选择').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('第 3 段').hitTestable());
    await tester.pumpAndSettle();
    expect(find.textContaining('末尾按 D.C.'), findsOneWidget);
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.textContaining('自由节奏').hitTestable(), findsWidgets);
    expect(find.textContaining('白云飘向远方'), findsWidgets);
  });

  testWidgets('phone metronome controls keep the playhead and volume', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 740);
    addTearDown(tester.view.reset);
    final s = studio('choir');
    addTearDown(s.dispose);
    final p = s.player;
    const at = Duration(milliseconds: 5320);
    s.seek(at);
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(body: Workspace(s)),
      ),
    );
    await tester.tap(find.byTooltip('控制面板'));
    await tester.pumpAndSettle();
    final toggle = find.bySemanticsLabel('节拍器');
    final volume = find.bySemanticsLabel('节拍器音量');
    expect(s.sound.metronome, isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(s.sound.metronome, isTrue);
    await tester.tapAt(tester.getCenter(volume) - const Offset(22, 0));
    await tester.pumpAndSettle();
    final level = s.sound.metronomeVolume;
    expect(level, inExclusiveRange(0, .5));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(s.sound.metronome, isFalse);
    await tester.tapAt(const Offset(12, 12));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('控制面板'));
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(s.sound.metronomeVolume, level);
    expect(s.player, same(p));
    expect(p.position.value, at);
    expect(p.current.value.$1!.pass, 2);
  });

  testWidgets('recover from an unsupported clef without losing the song', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final xml = fixture('morning').replaceFirst('<sign>G', '<sign>percussion');
    final s = Studio(Document.read('clef.musicxml', xml));
    addTearDown(s.dispose);
    final timeline = s.control.timeline;
    final at = timeline.visits.last.start;
    s.player.seek(at);
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(body: Workspace(s)),
      ),
    );
    await tester.tap(find.text('五线谱'));
    await tester.pumpAndSettle();
    final error = find.textContaining('当前五线谱无法排版');
    expect(
      find.descendant(of: find.byType(StaffView), matching: error),
      findsOneWidget,
    );
    s.edit(() => s.control.setVisible(s.doc.voices.first, false));
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    final rows = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<StaffSystemPainter>();
    expect(rows.last.system.lastMeasure, timeline.visits.last.measure);
    s.edit(() => s.control.setVisible(s.doc.voices.first, true));
    await tester.pumpAndSettle();
    expect(error, findsOneWidget);
    await tester.tap(find.text('简谱'));
    await tester.pumpAndSettle();
    expect(find.byType(JianpuView), findsOneWidget);
    expect(s.control.timeline, same(timeline));
    expect(s.player.position.value, at);
  });

  testWidgets('follow switch stays in sync across notations on a phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final s = studio('advent');
    addTearDown(s.dispose);
    final timeline = s.control.timeline;
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(body: Workspace(s)),
      ),
    );
    expect(
      tester.widget<JianpuView>(find.byType(JianpuView)).followPlayback,
      isTrue,
    );
    Future<void> toggle() async {
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      final label = find.text('播放时自动滚动');
      await tester.dragUntilVisible(
        label,
        find.widgetWithText(ListView, '声部混音'),
        const Offset(0, -280),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find
                  .ancestor(of: label, matching: find.byType(MergeSemantics))
                  .first,
              matching: find.byType(Switch),
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(12, 12));
      await tester.pumpAndSettle();
    }

    await toggle();
    expect(
      tester.widget<JianpuView>(find.byType(JianpuView)).followPlayback,
      isFalse,
    );
    await tester.tap(find.text('五线谱'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<StaffView>(find.byType(StaffView)).followPlayback,
      isFalse,
    );
    final at = timeline.visits.last.start;
    s.player.position.value = at;
    await tester.pumpAndSettle();
    final scroll = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(StaffView),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    expect(scroll.pixels, 0);
    await toggle();
    expect(scroll.pixels, greaterThan(0));
    expect(s.player.position.value, at);
    expect(s.control.timeline, same(timeline));
  });

  testWidgets('mix and notation edits keep the same highlighted performance', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    final s = studio('advent');
    addTearDown(s.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(body: Workspace(s)),
      ),
    );
    final time = s.control.timeline;
    const at = Duration(seconds: 5);
    s.player.seek(at);
    await tester.tap(find.text('M').first);
    await tester.pump();
    expect(s.control.isMuted(s.doc.voices.first), isTrue);
    await tester.tap(find.byIcon(Icons.visibility_outlined).first);
    await tester.pump();
    expect(s.control.visibleVoices.length, 3);
    s.edit(() {
      for (final v in s.doc.voices) {
        s.control.setVisible(v, false);
      }
    });
    await tester.pump();
    await tester.tap(find.text('显示全部声部'));
    await tester.pump();
    expect(s.control.visibleVoices.length, 4);
    expect(s.control.isMuted(s.doc.voices.first), isTrue);
    await tester.tap(find.text('五线谱'));
    await tester.pumpAndSettle();
    for (final (label, mode) in [
      ('分声部', JianpuLyricMode.perVoice),
      ('共享歌词', JianpuLyricMode.shared),
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(tester.widget<StaffView>(find.byType(StaffView)).lyricMode, mode);
    }
    final staff = tester.widget<StaffView>(find.byType(StaffView));
    expect(staff.timeline, same(time));
    expect(staff.position!.value, at);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(s.scale, closeTo(1.1, 1e-6));
    await tester.tap(find.text('简谱'));
    await tester.pumpAndSettle();
    final numbered = tester.widget<JianpuView>(find.byType(JianpuView));
    expect(numbered.timeline, same(time));
    expect(numbered.lyricMode, JianpuLyricMode.shared);
    for (final width in [1024.0, 920.0, 820.0, 601.0, 390.0, 320.0]) {
      tester.view.physicalSize = Size(width, 760);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $width');
    }
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('路线'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自选顺序'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('按歌词顺序唱完所有段落'));
    await tester.pumpAndSettle();
    expect(find.textContaining('小节 1–10'), findsNWidgets(3));
  });
}
