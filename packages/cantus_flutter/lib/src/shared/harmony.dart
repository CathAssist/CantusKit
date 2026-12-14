import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/widgets.dart';

import 'canvas.dart';
import 'layout.dart';

/// A printed chord symbol with system-local bounds in logical pixels.
/// A label can appear between two attacks, so it has no note hit target.
@immutable
class HarmonyLabel {
  const HarmonyLabel._(
    this.measure,
    this.tick,
    this.text,
    this.rect,
    this._style,
  );

  final int measure;
  final int tick;
  final String text;
  final Rect rect;
  final TextStyle _style;
}

/// Measure chord symbols before line breaking, then center them on the
/// same columns as the music. Only the final labels use logical pixels.
class HarmonyLayout {
  HarmonyLayout(this._measure, TextStyle style)
    : _style = style.copyWith(
        fontFamilyFallback: const ['packages/cantus_flutter/Bravura'],
      );
  final ScoreTextMetrics _measure;
  final TextStyle _style;
  late final _em = _style.fontSize! / _measure.unit;
  final _boxes = <ScoreColumn, Map<String, (Size, TextStyle)>>{};

  void reserve(
    Iterable<HarmonyMark> marks,
    Map<int, ScoreColumn> columns, {
    required double firstWidth,
    required double continuationWidth,
  }) {
    for (final mark in marks) {
      final column = columns[mark.tick]!;
      final boxes = _boxes[column] ??= {};
      if (boxes.containsKey(mark.text)) continue;
      // Keep the symbol on one line. At high zoom, reduce only the
      // label that would otherwise exceed a whole available column.
      final width = mark.tick == 0 ? firstWidth : continuationWidth;
      final limit = width - _em * .8;
      if (limit <= 0) throw UnsupportedError('Insufficient space for harmony');
      var style = _style;
      var text = _measure(mark.text, style);
      if (text.width > limit) {
        style = style.copyWith(fontSize: style.fontSize! * limit / text.width);
        text = _measure(mark.text, style);
      }
      final box = Size(
        math.min(text.width, limit) + _em * .48,
        text.height + _em * .24,
      );
      boxes[mark.text] = (box, style);
      final half = box.width / 2 + _em * .16;
      column.left = math.max(column.left, half);
      column.right = math.max(column.right, half);
    }
  }

  // Identical marks from several visible parts share one label. Different
  // symbols at the same tick stack above the highest voice in source order.
  (List<HarmonyLabel>, double) place(
    List<ScoreColumn> columns,
    SystemGrid grid,
    double top,
  ) {
    if (_boxes.isEmpty) return (const [], top);
    final unit = _measure.unit;
    final labels = <HarmonyLabel>[];
    var bottom = top;
    for (final column in columns) {
      final boxes = _boxes[column];
      if (boxes == null) continue;
      var y = top;
      for (final entry in boxes.entries) {
        final (box, style) = entry.value;
        final rect = Rect.fromCenter(
          center: Offset(grid.x[column.index]!, y + box.height / 2) * unit,
          width: box.width * unit,
          height: box.height * unit,
        );
        labels.add(
          HarmonyLabel._(column.measure, column.tick, entry.key, rect, style),
        );
        y += box.height + _em * .2;
      }
      bottom = math.max(bottom, y + _em * .22);
    }
    return (List.unmodifiable(labels), bottom);
  }
}

void paintHarmonies(ScoreCanvas canvas, List<HarmonyLabel> labels) {
  if (labels.isEmpty) return;
  final pen = Paint()..style = PaintingStyle.stroke;
  for (final mark in labels) {
    final em = mark._style.fontSize!;
    pen
      ..color = mark._style.color!
      ..strokeWidth = em * .065;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        mark.rect.deflate(pen.strokeWidth / 2),
        Radius.circular(em * .2),
      ),
      pen,
    );
    paintScoreText(
      canvas,
      mark.rect.center,
      mark.text,
      mark._style,
      mark.rect.width,
    );
  }
}
