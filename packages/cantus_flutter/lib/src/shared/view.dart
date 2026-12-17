import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'cache.dart';
import 'header.dart';
import 'lyrics.dart';
import 'reflow.dart';
import 'system.dart';

/// A single scroll/gesture implementation for measured score systems.
abstract class ScoreViewport<H extends ScoreHit, S extends ScoreSystem<H>>
    extends StatefulWidget {
  const ScoreViewport({
    super.key,
    required this.score,
    this.voices,
    this.lyricMode = JianpuLyricMode.automatic,
    this.lyricVoice,
    this.scale = 1,
    this.onScaleChanged,
    this.onTap,
    this.onMeasureTap,
    this.layoutErrorBuilder,
    this.timeline,
    this.position,
    this.followPlayback = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
    this.scrollController,
    this.showHeader = true,
  }) : assert((timeline == null) == (position == null));

  final Score score;
  final Set<Voice>? voices;
  final JianpuLyricMode lyricMode;

  /// Optional visible singing voice to follow for shared or automatic lyrics.
  final Voice? lyricVoice;
  final double scale;
  final ValueChanged<double>? onScaleChanged;
  final ValueChanged<H>? onTap;

  /// Receives the written measure index for taps within its painted area.
  /// A note or lyric handled by [onTap] takes precedence.
  final ValueChanged<int>? onMeasureTap;

  /// Replaces the score when layout throws [UnsupportedError]. Without a
  /// builder the error propagates. Changing the layout inputs retries it.
  final Widget Function(BuildContext, UnsupportedError)? layoutErrorBuilder;
  final Timeline? timeline;
  final ValueListenable<Duration>? position;

  /// Keep the playing system in view as playback advances. Turning this off
  /// still allows initial positioning and manual navigation.
  final bool followPlayback;
  final EdgeInsets padding;
  final ScrollController? scrollController;
  final bool showHeader;

  ScoreStyle get style;
  Object get layoutOptions => (lyricMode, lyricVoice, style);
  List<S> buildSystems(double width, Set<Voice>? voices);
  Widget header(double width);
  CustomPainter painter(S system);
  CustomPainter highlight(
    S system,
    Timeline timeline,
    ValueListenable<Duration> position,
  );

  @override
  State<ScoreViewport<H, S>> createState() => _ViewportState<H, S>();
}

// Extrapolating from a few mounted rows can put the scroll limit several
// measures before the actual end. Use the full height known at layout time.
class _SystemDelegate extends SliverChildBuilderDelegate {
  _SystemDelegate(super.builder, this.height, {required super.childCount});

  final double height;

  @override
  double estimateMaxScrollOffset(
    int firstIndex,
    int lastIndex,
    double leadingScrollOffset,
    double trailingScrollOffset,
  ) => height;
}

class _ViewportState<H extends ScoreHit, S extends ScoreSystem<H>>
    extends State<ScoreViewport<H, S>> {
  SystemIndex<S>? _cached;
  UnsupportedError? _layoutError;
  ScrollController? _ownScroll;
  ScrollController get _scroll =>
      widget.scrollController ?? (_ownScroll ??= ScrollController());
  final _heading = GlobalKey();
  double _top = 0;
  HighlightClock? _highlight;
  final _cursor = ValueNotifier<PlaybackCursor?>(null);
  Future<void>? _followAnimation;

  void _unbindClock() {
    _highlight?.clock.removeListener(_advance);
    _highlight?.dispose();
    _highlight = null;
  }

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  void _fontsChanged() => setState(() => _width = null);

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    _unbindClock();
    _cursor.dispose();
    _ownScroll?.dispose();
    super.dispose();
  }

  // Keep the currently read measure on screen when width, zoom or the
  // visible voices change. A split measure also needs the column tick.
  ({int bar, int tick, double fraction})? _readingPosition() {
    if (_cached == null || !_scroll.hasClients) return null;
    final y = _scroll.offset - _top;
    if (y <= 0) return null;
    final index = _cached!;
    final i = index.find((i) => index.offsets[i + 1] <= y);
    if (i == index.metrics.length) return null;
    final row = index.metrics[i];
    return (
      bar: row.first,
      tick: row.tick,
      fraction: (y - index.offsets[i]) / row.height,
    );
  }

  PlaybackCursor? _locate(SystemIndex<S> index) {
    if (widget.timeline == null || index.metrics.isEmpty) return null;
    final at = widget.timeline!.writtenPositionAt(widget.position!.value);
    if (at == null) return null;
    final row = index.atPosition(at.measure, at.tick);
    final next = row + 1 < index.metrics.length ? index.metrics[row + 1] : null;
    return (
      row: row,
      measure: at.measure,
      tick: at.tick,
      endTick: next != null && next.first == at.measure
          ? next.tick
          : widget.score.measures[at.measure].length,
    );
  }

  void _advance() {
    final index = _cached;
    if (index == null) return;
    final old = _cursor.value;
    final at = _locate(index);
    _cursor.value = at;
    if (!widget.followPlayback) return;
    if (at?.row != old?.row) _cancelFollow();
    if (at != null && (at.row != old?.row || at.measure != old?.measure)) {
      _follow();
    }
  }

  // A new destination can already be visible while an earlier animation
  // is about to carry it off screen. Only cancel our own pending scroll.
  void _cancelFollow() {
    if (_followAnimation == null) return;
    _followAnimation = null;
    if (_scroll.hasClients && _touches.isEmpty) _scroll.jumpTo(_scroll.offset);
  }

  // Recheck only at a bar or line change. Never pull against a drag or
  // continuously recenter a tall system while the user reads its lower voices.
  void _follow() {
    final index = _cached;
    final at = _cursor.value;
    if (index == null ||
        at == null ||
        !_scroll.hasClients ||
        _touches.isNotEmpty) {
      return;
    }
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    final y = _top + index.offsets[at.row];
    final height = math.min(
      index.metrics[at.row].height,
      position.viewportDimension,
    );
    final room = position.viewportDimension - height;
    if (y >= position.pixels - .5 && y <= position.pixels + room + .5) return;
    final target = at.row == 0 && y <= room
        ? 0.0
        : (y - room * .25).clamp(0.0, position.maxScrollExtent);
    if ((target - position.pixels).abs() > position.viewportDimension * 1.5 ||
        MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _scroll.jumpTo(target);
    } else {
      final animation = _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
      _followAnimation = animation;
      animation.whenComplete(() {
        if (_followAnimation == animation) _followAnimation = null;
      });
    }
  }

  int? _initialRow() {
    final at = _cursor.value;
    if (at == null ||
        (widget.position!.value == Duration.zero && at.measure == 0)) {
      return null;
    }
    return at.row;
  }

  // On remount the previous heading measurement lets us start at the
  // correct system, skipping an entire frame painting the start of the
  // piece. The normal post-frame restore still checks actual dimensions.
  void _startAtPlayback(SystemIndex<S> index, double viewport) {
    final heading = index.headerHeight;
    if (widget.scrollController != null ||
        _ownScroll != null ||
        heading == null ||
        !viewport.isFinite) {
      return;
    }
    final i = _initialRow();
    if (i == null ||
        i == 0 ||
        i == index.metrics.length ||
        heading + index.offsets[i + 1] <= viewport) {
      return;
    }
    final max = heading + index.offsets.last + widget.padding.bottom - viewport;
    _ownScroll = ScrollController(
      initialScrollOffset: math.min(heading + index.offsets[i], max),
    );
  }

  void _restore(
    SystemIndex<S> layout,
    ({int bar, int tick, double fraction})? anchor, {
    required bool initial,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _cached != layout || !_scroll.hasClients) return;
      _top = _heading.currentContext?.size?.height ?? 0;
      layout.headerHeight = _top;
      final i = initial
          ? _initialRow()
          : anchor == null
          ? null
          : layout.atPosition(anchor.bar, anchor.tick);
      if (i == null || i == layout.metrics.length) return;
      final y = _top + layout.offsets[i];
      final height = layout.metrics[i].height;
      if (initial &&
          y >= _scroll.offset &&
          (i == 0 ||
              y + height <=
                  _scroll.offset + _scroll.position.viewportDimension)) {
        return;
      }
      final offset = (y + height * (anchor?.fraction ?? 0)).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (offset != _scroll.offset) _scroll.jumpTo(offset);
    });
  }

  double? _width;
  Set<Voice>? _voices;
  final _touches = <int, Offset>{};
  double? _initialDistance;
  double _initialScale = 1;
  bool _suppressTap = false;

  @override
  void didUpdateWidget(ScoreViewport<H, S> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final clockChanged =
        oldWidget.position != widget.position ||
        oldWidget.timeline != widget.timeline;
    if (clockChanged || !widget.followPlayback) _cancelFollow();
    if (clockChanged) _unbindClock();
    if ((clockChanged || !oldWidget.followPlayback) && widget.followPlayback) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.followPlayback) _follow();
      });
    }
    if (oldWidget.score != widget.score ||
        oldWidget.scrollController != widget.scrollController) {
      _cached = null;
      _width = null;
    } else if (oldWidget.layoutOptions != widget.layoutOptions ||
        oldWidget.scale != widget.scale ||
        oldWidget.padding != widget.padding ||
        oldWidget.showHeader != widget.showHeader ||
        !setEquals(_voices, widget.voices)) {
      _width = null;
    }
  }

  void _pointer(PointerEvent e) {
    if (e is PointerUpEvent || e is PointerCancelEvent) {
      _touches.remove(e.pointer);
      _initialDistance = null;
      return;
    }
    if (e is PointerDownEvent && _touches.isEmpty) _suppressTap = false;
    _touches[e.pointer] = e.position;
    if (_touches.length != 2) return;
    // A short pinch can also qualify as a tap. Keep both releases suppressed
    // until the next gesture starts, even across different systems.
    _suppressTap = true;
    if (widget.onScaleChanged == null) return;
    final distance = (_touches.values.first - _touches.values.last).distance;
    if (_initialDistance == null) {
      _initialScale = widget.scale;
      _initialDistance = math.max(distance, 1);
    } else {
      widget.onScaleChanged!(
        (_initialScale * distance / _initialDistance!).clamp(.65, 2.5),
      );
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth - widget.padding.horizontal;
      if (width <= 0) return const SizedBox.shrink();
      final changed = _width != width;
      final initial = _cached == null;
      final anchor = changed ? _readingPosition() : null;
      if (changed) {
        _voices = widget.voices?.toSet();
        try {
          _cached = ScoreRenderCache.instance.systems<S>(
            widget.score,
            (
              widget.runtimeType,
              width,
              widget.scale,
              widget.layoutOptions,
              widget.padding.top,
              widget.showHeader,
            ),
            _voices,
            () => widget.buildSystems(width, _voices),
          );
          _layoutError = null;
        } on UnsupportedError catch (error) {
          _unbindClock();
          if (widget.layoutErrorBuilder == null) rethrow;
          // A failed pinch removes the listener before the fingers lift.
          _touches.clear();
          _initialDistance = null;
          _cached = null;
          _layoutError = error;
        }
        _width = width;
      }
      if (_layoutError case final error?) {
        final builder = widget.layoutErrorBuilder;
        if (builder == null) throw error;
        return builder(context, error);
      }
      final index = _cached!;
      final position = widget.position;
      if (_highlight == null && position != null) {
        _highlight = HighlightClock(widget.timeline!, position);
        position.addListener(_advance);
      }
      _cursor.value = _locate(index);
      if (changed) {
        if (initial) _startAtPlayback(index, constraints.maxHeight);
        _restore(index, anchor, initial: initial);
      }
      final layout = index.systems;
      final metrics = index.metrics;
      if (layout.isEmpty) return const SizedBox.shrink();
      final padding = widget.padding;
      return Listener(
        onPointerDown: _pointer,
        onPointerMove: _pointer,
        onPointerUp: _pointer,
        onPointerCancel: _pointer,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                key: _heading,
                padding: padding.copyWith(bottom: 0),
                child: widget.showHeader
                    ? widget.header(width)
                    : const SizedBox.shrink(),
              ),
            ),
            SliverPadding(
              padding: padding.copyWith(top: 0),
              sliver: SliverVariedExtentList(
                delegate: _SystemDelegate(
                  (context, i) => _system(layout[i], i),
                  index.offsets.last,
                  childCount: layout.length,
                ),
                itemExtentBuilder: (i, _) =>
                    i < metrics.length ? metrics[i].height : null,
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _system(S system, int row) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapUp: widget.onTap == null && widget.onMeasureTap == null
        ? null
        : (e) {
            if (_suppressTap) return;
            final hit = system.hitTest(e.localPosition);
            if (hit != null && widget.onTap != null) {
              widget.onTap!(hit);
              return;
            }
            final measure = hit?.measure ?? system.measureAt(e.localPosition);
            if (measure != null) widget.onMeasureTap?.call(measure);
          },
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (_highlight != null)
          RepaintBoundary(
            child: CustomPaint(painter: PlayheadPainter(system, row, _cursor)),
          ),
        RepaintBoundary(child: CustomPaint(painter: widget.painter(system))),
        if (_highlight != null)
          RepaintBoundary(
            child: CustomPaint(
              painter: widget.highlight(system, widget.timeline!, _highlight!),
            ),
          ),
      ],
    ),
  );
}
