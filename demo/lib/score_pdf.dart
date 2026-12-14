import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';

import 'score.dart';
import 'studio.dart';

final scorePaper = PdfPageFormat.a4.copyWith(
  marginLeft: 36,
  marginRight: 36,
  marginTop: 36,
  marginBottom: 48,
);

// A constant engraving width keeps phone and desktop output identical.
const _width = 860.0;
const _dpi = 300;
final _points = scorePaper.availableWidth / _width;
final _height = scorePaper.availableHeight / _points;
final _ratio = _points * _dpi / PdfPageFormat.inch;

void _checkSize(int bytes) {
  if (bytes > 128 << 20) throw UnsupportedError('PDF 超过 128 MiB，请减少显示的声部。');
}

/// Take all display settings before yielding. Playback and scrolling stay live.
Future<Uint8List?> scorePdf(
  Studio studio,
  ui.FlutterView window, {
  required bool Function() cancelled,
}) async {
  if (cancelled()) return null;
  final voices = studio.control.visibleVoices;
  if (voices.isEmpty) {
    throw UnsupportedError(
      studio.doc.voices.isEmpty ? '这份乐谱没有音符或休止符。' : '请至少显示一个声部。',
    );
  }
  final score = studio.doc.score;
  final scale = voices.length == 1 ? 1.25 : 1.0;
  final Widget heading;
  final List<ScoreSystem> systems;
  if (studio.staff) {
    final view = StaffView(
      score: score,
      voices: voices,
      scale: scale,
      style: staffStyle(studio.harmonies),
    );
    systems = view.buildSystems(_width, voices);
    heading = view.header(_width);
  } else {
    final view = JianpuView(
      score: score,
      voices: voices,
      scale: scale,
      style: numberedStyle(studio.harmonies, studio.octave),
      lyricMode: studio.lyrics,
      lyricVoice: studio.control.followVoice,
    );
    systems = view.buildSystems(_width, voices);
    heading = view.header(_width);
  }
  if (systems.isEmpty) throw UnsupportedError('没有可打印的谱行。');
  final header = await _renderHeader(window, heading);
  try {
    if (cancelled()) return null;
    final pages = paginate(
      systems.map((s) => s.size.height),
      _height,
      header.height / _ratio,
    );
    final pdf = PdfDocument();
    PdfInfo(pdf, title: score.title ?? studio.doc.name, creator: 'CantusKit');
    late final font = PdfFont.helvetica(pdf);
    var imageBytes = 0;
    for (final (index, page) in pages.indexed) {
      if (cancelled()) return null;
      final image = await _renderPage(
        pdf,
        page,
        systems,
        index == 0 ? header : null,
      );
      imageBytes += image.length;
      _checkSize(imageBytes);
      final canvas = PdfPage(pdf, pageFormat: scorePaper).getGraphics();
      final height = image.picture.height * PdfPageFormat.inch / _dpi;
      canvas.drawImage(
        image.picture,
        scorePaper.marginLeft,
        scorePaper.height - scorePaper.marginTop - height,
        scorePaper.availableWidth,
        height,
      );
      if (pages.length > 1) {
        final label = '${index + 1} / ${pages.length}';
        canvas
          ..setFillColor(PdfColors.grey700)
          ..drawString(
            font,
            9,
            label,
            (scorePaper.width - font.stringMetrics(label).width * 9) / 2,
            26,
          );
      }
    }
    if (cancelled()) return null;
    final output = PdfStream();
    await pdf.write(output, enableEventLoopBalancing: true);
    if (cancelled()) return null;
    // Include page dictionaries, metadata and the cross-reference table.
    _checkSize(output.offset);
    return output.output();
  } finally {
    header.dispose();
  }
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

// Lay out the same localized header as the scrolling views, even if it is
// currently offscreen. Only this small widget needs a render tree.
Future<ui.Image> _renderHeader(ui.FlutterView window, Widget header) async {
  final box = RenderRepaintBoundary();
  final holder = RenderConstrainedOverflowBox(
    maxHeight: double.infinity,
    minHeight: 0,
    alignment: Alignment.topCenter,
    child: box,
  );
  final constraints = BoxConstraints.tight(Size(_width, _height));
  final root = RenderView(
    view: window,
    child: holder,
    configuration: ViewConfiguration(
      logicalConstraints: constraints,
      physicalConstraints: constraints,
    ),
  );
  final pipeline = PipelineOwner()..rootNode = root;
  root.prepareInitialFrame();
  final focus = FocusManager();
  final owner = BuildOwner(focusManager: focus);
  final element = RenderObjectToWidgetAdapter<RenderBox>(
    container: box,
    child: Localizations(
      locale: const Locale('zh', 'CN'),
      delegates: const [DefaultWidgetsLocalizations.delegate],
      child: header,
    ),
  ).attachToRenderTree(owner);
  try {
    owner.buildScope(element);
    pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    if (box.size.height > _height) throw UnsupportedError('谱头过长，请缩短标题或署名。');
    return await box.toImage(pixelRatio: _ratio);
  } finally {
    RenderObjectToWidgetAdapter<RenderBox>(container: box)
        .attachToRenderTree(owner, element);
    owner
      ..buildScope(element)
      ..finalizeTree();
    pipeline.rootNode = null;
    root.dispose();
    holder.dispose();
    box.dispose();
    pipeline.dispose();
    focus.dispose();
  }
}

Future<({PdfImage picture, int length})> _renderPage(
  PdfDocument pdf,
  SheetPage page,
  List<ScoreSystem> systems,
  ui.Image? header,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xffffffff), BlendMode.src)
    ..scale(_ratio)
    ..translate(_width * (1 - page.scale) / 2, 0)
    ..scale(page.scale);
  if (header != null) {
    canvas.save();
    canvas.scale(1 / _ratio);
    canvas.drawImage(header, Offset.zero, Paint());
    canvas.restore();
    canvas.translate(0, header.height / _ratio);
  }
  for (var i = page.start; i < page.end; i++) {
    final system = systems[i];
    final painter = switch (system) {
      JianpuSystem() => JianpuSystemPainter(system),
      StaffSystem() => StaffSystemPainter(system),
      _ => throw UnsupportedError('无法打印此谱式。'),
    };
    painter.paint(canvas, system.size);
    canvas.translate(0, system.size.height);
  }
  final picture = recorder.endRecording();
  final width = (_width * _ratio).ceil();
  final height = math.max(1, (page.height * _ratio).ceil());
  final ui.Image image;
  try {
    image = await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
  try {
    final data = (await image.toByteData())!;
    final rgba = Uint8List.sublistView(data);
    final gray = Uint8List(width * height);
    for (var i = 0; i < gray.length; i++) {
      final offset = 4 * i;
      gray[i] =
          (77 * rgba[offset] +
              150 * rgba[offset + 1] +
              29 * rgba[offset + 2]) >>
          8;
    }
    final compressed = Uint8List.fromList(pdf.settings.deflate!(gray));
    return (
      picture: _grayImage(pdf, width, height, compressed),
      length: compressed.length,
    );
  } finally {
    image.dispose();
  }
}

// pdf exposes streamed image data via jpegStream. Declare the actual PDF
// encoding explicitly so only lossless, compressed grayscale survives per page.
PdfImage _grayImage(PdfDocument pdf, int width, int height, Uint8List data) {
  final image = PdfImage.jpegStream(
    pdf,
    width: width,
    height: height,
    length: data.length,
    write: (out) => out.putBytes(data),
  );
  image.params['/Filter'] = const PdfName('/FlateDecode');
  image.params['/ColorSpace'] = const PdfName('/DeviceGray');
  return image;
}
