import 'dart:ui';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'palette.dart';

const sheetStyle = JianpuStyle(
  noteFamily: 'packages/cantus_pdf/NotoSansDigits',
  lyricFamily: kIsWeb ? 'NotoSansSC-Subset' : null,
  ink: ink,
  lyricInk: Color(0xff344237),
  secondary: muted,
);

class Document {
  Document._(this.name, this.score, this.xml, this.example);

  factory Document.read(String name, String source, {bool example = false}) {
    return Document._parsed(name, readMusicXmlDocument(source), example);
  }

  factory Document.readBytes(
    String name,
    List<int> bytes, {
    bool example = false,
  }) {
    return Document._parsed(name, readMusicXmlDocumentBytes(bytes), example);
  }

  factory Document._parsed(
    String name,
    ({Score score, String xml}) parsed,
    bool example,
  ) {
    // Reject unsupported engraving before replacing the working document.
    JianpuLayout(parsed.score, width: 800, style: sheetStyle);
    return Document._(name, parsed.score, parsed.xml, example);
  }

  final String name;
  final Score score;
  final String xml;
  final bool example;
  late final lines = score.lyricLines.values.expand((l) => l).toSet().toList();
  late final voices = score.voices.toList();
  late final singers = voices
      .where((v) => score.lyricLines[v]!.isNotEmpty)
      .toList();

  String voiceName(Voice voice) {
    final part = score.parts[voice.part]!;
    if (score.parts.values.any((p) => p.id != part.id && p.name == part.name)) {
      return '${part.name} · ${voice.part}.${voice.staff}.${voice.voice}';
    }
    if (voices.where((v) => v.part == voice.part).length > 1) {
      return '${part.name} · ${voice.staff}.${voice.voice}';
    }
    return switch (part.name) {
      'S' => '女高音',
      'A' => '女低音',
      'T' => '男高音',
      'B' => '男低音',
      'Org' => '管风琴',
      _ => part.name,
    };
  }

  String badge(int index) {
    final part = score.parts[voices[index].part]!;
    final name = part.abbreviation ?? part.name;
    if (name.isEmpty ||
        name.length > 1 ||
        voices.where((v) => v.part == part.id).length > 1) {
      return '${index + 1}';
    }
    return name;
  }
}

class RouteSpec {
  const RouteSpec({this.verse, this.plan, this.reuse = true});
  final bool reuse;
  final String? verse;
  final PerformancePlan? plan;

  CantusController build(Score score, {CantusController? previous}) {
    final control = CantusController(
      score,
      plan: plan,
      verse: verse,
      reuseSharedEndings: reuse,
    );
    if (previous != null) {
      final visible = previous.visibleVoices;
      control.followVoice = previous.followVoice;
      for (final v in score.voices) {
        control.setVisible(v, visible.contains(v));
        control.setMuted(v, previous.isMuted(v));
        control.setSolo(v, previous.isSolo(v));
        control.setVolume(v, previous.volume(v));
      }
    }
    return control;
  }
}

String clockText(Duration time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(time.inMinutes)}:${two(time.inSeconds % 60)}';
}

String number(num value) =>
    value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

JianpuStyle numberedStyle(bool harmonies, int octave) => JianpuStyle(
  noteFamily: sheetStyle.noteFamily,
  lyricFamily: sheetStyle.lyricFamily,
  ink: sheetStyle.ink,
  lyricInk: sheetStyle.lyricInk,
  secondary: sheetStyle.secondary,
  highlight: sheetStyle.highlight,
  octaveShift: octave,
  showHarmonies: harmonies,
);

StaffStyle staffStyle(bool harmonies) => StaffStyle(
  noteFamily: sheetStyle.noteFamily,
  lyricFamily: sheetStyle.lyricFamily,
  ink: sheetStyle.ink,
  highlight: sheetStyle.highlight,
  showHarmonies: harmonies,
);
