import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';

part 'src/pdf_canvas.dart';

const _digits = 'packages/cantus_pdf/NotoSansDigits';
const _assets = 'packages/cantus_pdf/assets';

final scorePaper = PdfPageFormat.a4.copyWith(
  marginLeft: 36,
  marginRight: 36,
  marginTop: 36,
  marginBottom: 48,
);

// A constant engraving width keeps phone and desktop output identical.
const _width = 860.0;
final _points = scorePaper.availableWidth / _width;
final _height = scorePaper.availableHeight / _points;

void _checkSize(int bytes) {
  if (bytes > 128 << 20) throw UnsupportedError('PDF 超过 128 MiB，请减少显示的声部。');
}

/// Take all display settings before yielding. Playback and scrolling stay live.
/// Returns null only if the host cancels. [title] is a metadata fallback.
Future<Uint8List?> renderScorePdf(
  CantusController control, {
  bool staff = false,
  ({String family, String asset})? textFont,
  String title = 'CantusKit',
  bool showHarmonies = true,
  int octaveShift = 0,
  JianpuLyricMode lyricMode = JianpuLyricMode.automatic,
  bool Function()? cancelled,
}) async {
  if (cancelled?.call() == true) return null;
  final voices = control.visibleVoices;
  if (voices.isEmpty) {
    throw UnsupportedError(
      control.score.voices.isEmpty ? '这份乐谱没有音符或休止符。' : '请至少显示一个声部。',
    );
  }
  final score = control.score;
  final family = textFont?.family;
  final scale = voices.length == 1 ? 1.25 : 1.0;
  final ScoreHeader heading;
  final List<ScoreSystem> systems;
  if (staff) {
    final view = StaffView(
      score: score,
      voices: voices,
      scale: scale,
      lyricMode: lyricMode,
      lyricVoice: control.followVoice,
      style: StaffStyle(
        noteFamily: family ?? _digits,
        lyricFamily: family,
        showHarmonies: showHarmonies,
      ),
    );
    systems = view.buildSystems(_width, voices);
    heading = view.header(_width);
  } else {
    final view = JianpuView(
      score: score,
      voices: voices,
      scale: scale,
      style: JianpuStyle(
        noteFamily: family ?? _digits,
        lyricFamily: family,
        showHarmonies: showHarmonies,
        octaveShift: octaveShift,
      ),
      lyricMode: lyricMode,
      lyricVoice: control.followVoice,
    );
    systems = view.buildSystems(_width, voices);
    heading = view.header(_width);
  }
  if (systems.isEmpty) throw UnsupportedError('没有可打印的谱行。');
  final text = await rootBundle.load(
    textFont?.asset ?? '$_assets/NotoSansDigits.ttf',
  );
  final needsMusic =
      staff || systems.whereType<JianpuSystem>().any((row) => row.hasNoteMarks);
  final music = needsMusic
      ? await rootBundle.load('$_assets/CantusMusic.ttf')
      : null;
  if (cancelled?.call() == true) return null;
  final pdf = PdfDocument();
  PdfInfo(pdf, title: score.title ?? title, creator: 'CantusKit');
  final fonts = _Fonts(pdf, text, music);
  final height = _heading(heading, family);
  if (height > _height) throw UnsupportedError('谱头过长，请缩短标题或署名。');
  final pages = paginate(systems.map((s) => s.size.height), _height, height);
  late final font = PdfFont.helvetica(pdf);
  for (final (index, page) in pages.indexed) {
    if (cancelled?.call() == true) return null;
    final sheet = PdfPage(pdf, pageFormat: scorePaper);
    final g = sheet.getGraphics();
    final canvas = _PdfCanvas(g, fonts, page.scale);
    if (index == 0) {
      _heading(heading, family, canvas);
      canvas.translate(0, height);
    }
    for (var i = page.start; i < page.end; i++) {
      final system = systems[i];
      switch (system) {
        case JianpuSystem():
          JianpuSystemPainter(system).draw(canvas);
        case StaffSystem():
          StaffSystemPainter(system).draw(canvas);
        default:
          throw UnsupportedError('无法打印此谱式。');
      }
      canvas.translate(0, system.size.height);
    }
    await canvas.finish(cancelled);
    if (pages.length > 1) {
      final label = '${index + 1} / ${pages.length}';
      g
        ..setFillColor(PdfColors.grey700)
        ..drawString(
          font,
          9,
          label,
          (scorePaper.width - font.stringMetrics(label).width * 9) / 2,
          26,
        );
    }
    await Future<void>.delayed(Duration.zero);
  }
  if (cancelled?.call() == true) return null;
  final output = PdfStream();
  await pdf.write(output, enableEventLoopBalancing: true);
  if (cancelled?.call() == true) return null;
  _checkSize(output.offset);
  return output.output();
}

typedef SheetPage = ({int start, int end, double scale, double height});

/// Keep the heading with the first system and all voices of a system together.
/// Scale only a group that would otherwise exceed an entire available page.
List<SheetPage> paginate(
  Iterable<double> heights,
  double limit,
  double heading,
) {
  final pages = <SheetPage>[];
  var start = 0, end = 0;
  var used = heading, scale = 1.0;
  void finish() {
    pages.add((start: start, end: end, scale: scale, height: used * scale));
    start = end;
    used = 0;
    scale = 1;
  }

  for (final height in heights) {
    if (end > start && used + height > limit) finish();
    used += height;
    end++;
    if (used > limit) {
      scale = limit / used;
      finish();
    }
  }
  if (end > start) finish();
  return pages;
}

// Measure the fixed-width print heading with the same font used for lyrics.
double _heading(ScoreHeader header, String? family, [_PdfCanvas? canvas]) {
  final score = header.score;
  var y = 0.0;
  TextPainter label(
    String text,
    double size, {
    double width = _width,
    TextAlign align = TextAlign.left,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontFamily: family, fontSize: size, height: 1.35),
    ),
    textDirection: TextDirection.ltr,
    textAlign: align,
  )..layout(maxWidth: width);
  if (score.title?.isNotEmpty == true) {
    final title = label(score.title!, 31, align: TextAlign.center);
    canvas?.drawText(title, Offset((_width - title.width) / 2, y));
    y += title.height + 19;
    title.dispose();
  }
  final credits = label(
    header.credits(const Locale('zh', 'CN')),
    18,
    width: _width * .67,
  );
  final h = math.max(34.0, credits.height);
  final mid = y + h / 2;
  canvas?.drawText(credits, Offset(_width - credits.width, y));
  credits.dispose();
  var x = 0.0;
  void item(String text, double size, double dy) {
    final p = label(text, size);
    canvas?.drawText(p, Offset(x, mid + dy - p.height / 2));
    p.dispose();
  }

  if (header.keyName != null) {
    item('1 = ${header.keyName}', 19, 0);
    x += 82;
  }
  if (header.meter case final meter?) {
    final top = label('${meter.beats}', 15),
        bottom = label('${meter.beatType}', 15);
    final w = math.max(top.width, bottom.width) + 6;
    canvas?.drawText(top, Offset(x + (w - top.width) / 2, mid - 18));
    canvas?.drawRect(Rect.fromLTWH(x, mid, w, 1.1), Paint());
    canvas?.drawText(bottom, Offset(x + (w - bottom.width) / 2, mid - 2));
    top.dispose();
    bottom.dispose();
    x += w + 16;
  }
  if (header.showTempo) {
    final tempo = score.measures.first.tempo;
    canvas?.drawRect(Rect.fromLTWH(x + 9, mid - 10, 1.4, 15), Paint());
    canvas?.drawPath(
      ScorePath()
        ..moveTo(x + 10.4, mid + 5)
        ..cubicTo(x + 10.4, mid + 10, x, mid + 13, x, mid + 7)
        ..cubicTo(x, mid + 3, x + 10.4, mid, x + 10.4, mid + 5)
        ..close(),
      Paint(),
    );
    x += 14;
    item('= ${tempo.toStringAsFixed(tempo % 1 == 0 ? 0 : 1)}', 19, 0);
  }
  return y + h + 20;
}
