import 'dart:ui' as ui;

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'canvas.dart';
import 'reflow.dart';
import 'system.dart';

/// Only viewport painters reuse pictures. A direct draw always emits vectors.
abstract class SystemPainter<S extends ScoreSystem> extends CustomPainter {
  const SystemPainter(this.system) : _cached = false;
  const SystemPainter.cached(this.system) : _cached = true;

  final S system;
  final bool _cached;

  void draw(ScoreCanvas canvas);

  @override
  void paint(Canvas canvas, Size size) {
    if (_cached) {
      ScoreRenderCache.instance._paint(this, canvas);
    } else {
      draw(FlutterScoreCanvas(canvas));
    }
  }

  @override
  bool shouldRepaint(SystemPainter<S> oldDelegate) =>
      oldDelegate.system != system;
}

typedef _Layout = ({Object key, Set<Voice>? voices, SystemIndex rows});

/// Reuse only immutable layout and static drawing. A viewport still owns
/// its scroll position, selected lyrics, callbacks and playback clock.
class ScoreRenderCache with WidgetsBindingObserver {
  ScoreRenderCache._() {
    WidgetsBinding.instance.addObserver(this);
    PaintingBinding.instance.systemFonts.addListener(clear);
  }

  static final instance = ScoreRenderCache._();

  // Do not keep a closed score alive. A pair of layouts covers switching
  // notation or alternating full choir and a single voice.
  var _layouts = Expando<List<_Layout>>();
  final _pictures = <ScoreSystem, ui.Picture>{};
  int _bytes = 0;

  SystemIndex<S> systems<S extends ScoreSystem>(
    Score score,
    Object key,
    Set<Voice>? voices,
    List<S> Function() compute,
  ) {
    final entries = _layouts[score] ??= [];
    for (var i = 0; i < entries.length; i++) {
      final item = entries[i];
      if (item.key == key && setEquals(item.voices, voices)) {
        entries.add(entries.removeAt(i));
        return item.rows as SystemIndex<S>;
      }
    }
    final rows = SystemIndex<S>(compute());
    if (entries.length == 2) entries.removeAt(0);
    entries.add((key: key, voices: voices, rows: rows));
    return rows;
  }

  // Record vector commands in local coordinates. There is no bitmap scaling
  // or resolution-dependent cache, and the moving overlay is never recorded.
  void _paint(SystemPainter painter, Canvas canvas) {
    final row = painter.system;
    var picture = _pictures.remove(row);
    if (picture == null) {
      final recorder = ui.PictureRecorder();
      painter.draw(FlutterScoreCanvas(Canvas(recorder)));
      picture = recorder.endRecording();
      _bytes += picture.approximateBytesUsed;
    }
    _pictures[row] = picture;
    canvas.drawPicture(picture);
    while (_pictures.length > 32 || _bytes > 4 * 1024 * 1024) {
      final oldest = _pictures.remove(_pictures.keys.first)!;
      _bytes -= oldest.approximateBytesUsed;
      oldest.dispose();
    }
  }

  @override
  void didHaveMemoryPressure() => clear();

  void clear() {
    _layouts = Expando<List<_Layout>>();
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
    _bytes = 0;
  }
}
