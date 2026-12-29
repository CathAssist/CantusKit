part of '../cantus_pdf.dart';

class _Fonts {
  _Fonts(this.pdf, ByteData letters, ByteData? symbols)
    : text = PdfTtfFont(pdf, letters),
      music = symbols == null ? null : PdfTtfFont(pdf, symbols);
  final PdfDocument pdf;
  final PdfFont text;
  final PdfFont? music;
  int imageBytes = 0;
  final outlines = <String, String>{};

  Future<void> loadOutlines(Iterable<String> chars) async {
    if (kIsWeb ||
        !const {
          TargetPlatform.android,
          TargetPlatform.iOS,
        }.contains(defaultTargetPlatform)) {
      return;
    }
    const channel = MethodChannel('cantus_pdf/outlines');
    final uncached = chars
        .where((c) => !outlines.containsKey(c))
        .toSet()
        .toList();
    for (var i = 0; i < uncached.length; i += 64) {
      final batch = uncached.sublist(i, math.min(i + 64, uncached.length));
      final paths = await channel.invokeListMethod<String>('paths', batch);
      if (paths == null || paths.length != batch.length) {
        throw StateError('系统字体轮廓不完整');
      }
      outlines.addAll(Map.fromIterables(batch, paths));
    }
  }

  final fallback = <String, (PdfImage, Size, double)>{};

  // Flutter can render system fallback glyphs but doesn't expose their font
  // files. Rasterize only the missing character, once per document.
  Future<(PdfImage, Size, double)> missing(String value) async {
    if (fallback[value] case final cached?) return cached;
    const em = 96.0;
    final p = TextPainter(
      text: TextSpan(
        text: value,
        style: const TextStyle(fontSize: em, color: Color(0xff000000)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final recorder = ui.PictureRecorder();
    p.paint(Canvas(recorder), Offset.zero);
    final baseline =
        p.computeDistanceToActualBaseline(TextBaseline.alphabetic) / em;
    final picture = recorder.endRecording();
    final w = math.max(1, p.width.ceil()), h = math.max(1, p.height.ceil());
    p.dispose();
    try {
      final image = await picture.toImage(w, h);
      try {
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        imageBytes += w * h * 4;
        _checkSize(imageBytes);
        final glyph = PdfImage(
          pdf,
          image: Uint8List.sublistView(bytes!),
          width: w,
          height: h,
        );
        return fallback[value] = (glyph, Size(w / em, h / em), baseline);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}

/// Map top-down logical pixels to PDF points. Text stays upright and uses
/// Flutter's measured baselines, including the SMuFL origin of each glyph.
class _PdfCanvas implements ScoreCanvas {
  _PdfCanvas(this.g, this.fonts, double scale)
    : factor = _points * scale,
      origin = Offset(
        scorePaper.marginLeft + scorePaper.availableWidth * (1 - scale) / 2,
        scorePaper.height - scorePaper.marginTop,
      );
  final PdfGraphics g;
  final _Fonts fonts;
  Offset origin;
  double factor;
  final _stack = <(Offset, double)>[];
  final _missing = <(String, double, double, double)>[];
  double _x(double x) => origin.dx + factor * x;
  double _y(double y) => origin.dy - factor * y;
  @override
  void save() => _stack.add((origin, factor));
  @override
  void restore() {
    final state = _stack.removeLast();
    origin = state.$1;
    factor = state.$2;
  }

  @override
  void translate(double x, double y) => origin = Offset(_x(x), _y(y));
  @override
  void scale(double scale) => factor *= scale;

  void _paint(Paint paint) {
    if (paint.style == PaintingStyle.stroke) {
      g
        ..setLineWidth(factor * paint.strokeWidth)
        ..strokePath();
    } else {
      g.fillPath();
    }
  }

  void _rect(Rect r) =>
      g.drawRect(_x(r.left), _y(r.bottom), factor * r.width, factor * r.height);
  @override
  void drawRect(Rect r, Paint paint) {
    _rect(r);
    _paint(paint);
  }

  @override
  void drawRRect(RRect r, Paint paint) {
    g.drawRRect(
      _x(r.left),
      _y(r.bottom),
      factor * r.width,
      factor * r.height,
      factor * r.tlRadiusY,
      factor * r.tlRadiusX,
    );
    _paint(paint);
  }

  @override
  void drawCircle(Offset c, double r, Paint paint) {
    g.drawEllipse(_x(c.dx), _y(c.dy), factor * r, factor * r);
    _paint(paint);
  }

  @override
  void drawLine(Offset a, Offset b, Paint paint) {
    g.drawLine(_x(a.dx), _y(a.dy), _x(b.dx), _y(b.dy));
    _paint(paint);
  }

  @override
  void drawPath(ScorePath path, Paint paint) {
    path.replay(
      addRect: _rect,
      moveTo: (x, y) => g.moveTo(_x(x), _y(y)),
      lineTo: (x, y) => g.lineTo(_x(x), _y(y)),
      cubicTo: (a, b, c, d, x, y) =>
          g.curveTo(_x(a), _y(b), _x(c), _y(d), _x(x), _y(y)),
      close: g.closePath,
    );
    _paint(paint);
  }

  @override
  void drawText(TextPainter painter, Offset offset) {
    final span = painter.text!;
    final style = span.style!;
    final value = span.toPlainText();
    final size = style.fontSize! * factor;
    final music = style.fontFamily == 'packages/cantus_flutter/Bravura';
    final font = music ? fonts.music! : fonts.text;
    for (final line in painter.computeLineMetrics()) {
      final pos = painter.getPositionForOffset(
        Offset(line.left + line.width / 2, line.baseline - line.ascent / 2),
      );
      final range = painter.getLineBoundary(pos);
      var text = range.textInside(value).trimRight();
      if (text.isEmpty) continue;
      if (painter.didExceedMaxLines && painter.ellipsis != null) {
        final chars = text.runes.toList();
        while (chars.isNotEmpty &&
            font.stringMetrics('${String.fromCharCodes(chars)}…').advanceWidth *
                    size >
                painter.width * factor) {
          chars.removeLast();
        }
        text = '${String.fromCharCodes(chars)}…';
      }
      final y = _y(offset.dy + line.baseline);
      var x = _x(offset.dx + line.left);
      if (music) {
        g.drawString(font, size, text, x, y);
        continue;
      }
      final width =
          text.runes.fold<double>(
            0,
            (w, c) =>
                w +
                (font.isRuneSupported(c)
                    ? font.glyphMetrics(c).advanceWidth
                    : 1),
          ) *
          size;
      final fit = width == 0 ? 1.0 : math.min(1.0, line.width * factor / width);
      // Font substitution must preserve the common left edge of recitations.
      if (painter.textAlign == TextAlign.center) {
        x += (line.width * factor - width * fit) / 2;
      }
      // Keep normal words in a single PDF text object for search and copy.
      var start = 0;
      void run(int end) {
        if (end <= start) return;
        final s = text.substring(start, end);
        g.drawString(font, size * fit, s, x, y);
        x += font.stringMetrics(s).advanceWidth * size * fit;
      }

      var index = 0;
      for (final c in text.runes) {
        final n = c > 0xffff ? 2 : 1;
        if (!font.isRuneSupported(c)) {
          run(index);
          _missing.add((String.fromCharCode(c), x, y, size * fit));
          x += size * fit;
          start = index + n;
        }
        index += n;
      }
      run(index);
    }
  }

  Future<void> finish(bool Function()? cancelled) async {
    await fonts.loadOutlines(_missing.map((m) => m.$1));
    for (final (value, x, y, size) in _missing) {
      if (cancelled?.call() == true) return;
      if (value.trim().isEmpty) continue;
      final path = fonts.outlines[value];
      if (path != null && path.isNotEmpty) {
        g
          ..saveContext()
          ..setTransform(
            Matrix4.identity()
              ..translateByDouble(x, y, 0, 1)
              ..scaleByDouble(size / 1000, size / 1000, 1, 1),
          )
          ..drawShape(path)
          ..fillPath()
          ..restoreContext();
        continue;
      }
      final (glyph, box, baseline) = await fonts.missing(value);
      g.drawImage(
        glyph,
        x,
        y + (baseline - box.height) * size,
        box.width * size,
        box.height * size,
      );
    }
  }
}
