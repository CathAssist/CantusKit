part of 'jianpu.dart';

/// Vertically scrolling, responsive numbered score. Pass [scale] from the
/// host, and optionally update it from [onScaleChanged] for pinch-to-zoom.
/// Supply the original timeline and a playback clock together to highlight
/// active notes without rebuilding the static systems.
class JianpuView extends StatefulWidget {
  const JianpuView({
    super.key,
    required this.score,
    this.voices,
    this.lyricMode = JianpuLyricMode.automatic,
    this.lyricVoice,
    this.style = const JianpuStyle(),
    this.scale = 1,
    this.onScaleChanged,
    this.onTap,
    this.timeline,
    this.position,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
    this.scrollController,
    this.showHeader = true,
  }) : assert((timeline == null) == (position == null));

  final Score score;
  final Set<Voice>? voices;
  final JianpuLyricMode lyricMode;

  /// Optional reference for shared lyrics. Automatic mode follows this
  /// voice when visible and singing, otherwise it compares the written rows.
  final Voice? lyricVoice;
  final JianpuStyle style;
  final double scale;
  final ValueChanged<double>? onScaleChanged;
  final ValueChanged<JianpuHit>? onTap;
  final Timeline? timeline;
  final ValueListenable<Duration>? position;
  final EdgeInsets padding;
  final ScrollController? scrollController;
  final bool showHeader;

  @override
  State<JianpuView> createState() => _JianpuViewState();
}

class _JianpuViewState extends State<JianpuView> {
  JianpuLayout? _cached;
  final _ownScroll = ScrollController();
  ScrollController get _scroll => widget.scrollController ?? _ownScroll;
  final _heading = GlobalKey();
  double _top = 0;

  @override
  void dispose() {
    _ownScroll.dispose();
    super.dispose();
  }

  // Keep the currently read measure on screen when width, zoom or the
  // visible voices change. A split measure also needs the column tick.
  ({int bar, int tick, double fraction})? _readingPosition() {
    if (_cached == null || !_scroll.hasClients) return null;
    var y = _scroll.offset - _top;
    if (y <= 0) return null;
    for (final row in _cached!.systems) {
      if (y < row.size.height) {
        return (
          bar: row.firstMeasure,
          tick: row._firstTick,
          fraction: y / row.size.height,
        );
      }
      y -= row.size.height;
    }
    return null;
  }

  void _restore(
    JianpuLayout layout,
    ({int bar, int tick, double fraction})? anchor,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _cached != layout || !_scroll.hasClients) return;
      _top = _heading.currentContext?.size?.height ?? 0;
      if (anchor == null) return;
      var y = _top;
      for (final row in layout.systems) {
        if (row.lastMeasure > anchor.bar ||
            (row.lastMeasure == anchor.bar && row._lastTick >= anchor.tick)) {
          y += row.size.height * anchor.fraction;
          _scroll.jumpTo(y.clamp(0.0, _scroll.position.maxScrollExtent));
          return;
        }
        y += row.size.height;
      }
    });
  }

  double? _width;
  Set<Voice>? _voices;
  final _touches = <int, Offset>{};
  double? _initialDistance;
  double _initialScale = 1;
  bool _suppressTap = false;

  @override
  void didUpdateWidget(JianpuView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.score != widget.score ||
        oldWidget.scrollController != widget.scrollController) {
      _cached = null;
    }
    if (oldWidget.score != widget.score ||
        oldWidget.lyricMode != widget.lyricMode ||
        oldWidget.lyricVoice != widget.lyricVoice ||
        oldWidget.style != widget.style ||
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
      if (_width != width || _cached == null) {
        final anchor = _readingPosition();
        _width = width;
        _voices = widget.voices?.toSet();
        _cached = JianpuLayout(
          widget.score,
          width: width,
          scale: widget.scale,
          voices: _voices,
          lyricMode: widget.lyricMode,
          lyricVoice: widget.lyricVoice,
          style: widget.style,
        );
        _restore(_cached!, anchor);
      }
      final layout = _cached!;
      if (layout.systems.isEmpty) return const SizedBox.shrink();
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
                    ? _Header(
                        widget.score,
                        layout.voices.first,
                        widget.style,
                        width,
                      )
                    : const SizedBox.shrink(),
              ),
            ),
            SliverPadding(
              padding: padding.copyWith(top: 0),
              sliver: SliverVariedExtentList.builder(
                itemCount: layout.systems.length,
                itemExtentBuilder: (i, _) => i < layout.systems.length
                    ? layout.systems[i].size.height
                    : null,
                itemBuilder: (context, i) => _system(layout.systems[i]),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _system(JianpuSystem system) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapUp: widget.onTap == null
        ? null
        : (e) {
            if (_suppressTap) return;
            final hit = system.hitTest(e.localPosition);
            if (hit != null) widget.onTap!(hit);
          },
    child: Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(painter: JianpuSystemPainter(system)),
        ),
        if (widget.position != null)
          RepaintBoundary(
            child: CustomPaint(
              painter: _PlayingPainter(
                system,
                widget.timeline!,
                widget.position!,
              ),
            ),
          ),
      ],
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header(this.score, this.voice, this.style, this.width);
  final Score score;
  final Voice voice;
  final JianpuStyle style;
  final double width;

  String _credit(Creator creator, Locale? locale) {
    final name = creator.name;
    if (locale == null || locale.languageCode != 'zh') return name;
    // Some scores already include the credit in the creator text.
    if (name.endsWith(' 词') || name.endsWith(' 詞') || name.endsWith(' 曲')) {
      return name;
    }
    final traditional =
        locale.scriptCode == 'Hant' ||
        (locale.scriptCode == null &&
            const {'TW', 'HK', 'MO'}.contains(locale.countryCode));
    return switch (creator.type) {
      'lyricist' => traditional ? '$name 詞' : '$name 词',
      'composer' => '$name 曲',
      _ => name,
    };
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    final bar = score.measures.first;
    final staff = bar.staffFor(voice);
    final key = _Key(staff.key?.fifths ?? 0);
    final meter = staff.time;
    final unit = (width / 20).clamp(16.0, 22.0);
    final text = TextStyle(
      fontFamily: style.noteFamily,
      fontSize: unit * .86,
      height: 1.15,
      color: style.ink,
      fontWeight: FontWeight.w500,
    );
    final tempo = bar.tempo.toStringAsFixed(bar.tempo % 1 == 0 ? 0 : 1);
    return Padding(
      padding: EdgeInsets.only(bottom: unit * .89),
      child: DefaultTextStyle(
        style: text,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (score.title?.isNotEmpty == true)
              Padding(
                padding: EdgeInsets.only(bottom: unit * .88),
                child: Text(
                  score.title!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: style.lyricFamily,
                    fontWeight: FontWeight.w600,
                    fontSize: unit * 1.42,
                    height: 1.32,
                    letterSpacing: unit * .04,
                  ),
                ),
              ),
            Wrap(
              spacing: unit * .9,
              runSpacing: unit * .45,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: unit * .75,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('1 = ${key.name}'),
                    if (meter != null)
                      DefaultTextStyle(
                        style: text.copyWith(fontSize: unit * .69, height: 1),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${meter.beats}'),
                            Container(
                              height: 1.1,
                              width: unit * .78,
                              color: style.ink,
                            ),
                            Text('${meter.beatType}'),
                          ],
                        ),
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CustomPaint(
                          size: Size(unit * .59, unit),
                          painter: _QuarterNote(style.ink),
                        ),
                        Text(' = $tempo'),
                      ],
                    ),
                  ],
                ),
                if (score.creators.isNotEmpty)
                  Text(
                    score.creators.map((c) => _credit(c, locale)).join('\n'),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: style.secondary,
                      fontFamily: style.lyricFamily,
                      fontSize: unit * .83,
                      height: 1.35,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QuarterNote extends CustomPainter {
  const _QuarterNote(this.ink);
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final brush = Paint()..color = ink;
    canvas.drawRect(Rect.fromLTWH(h * .417, h * .08, h * .066, h * .68), brush);
    canvas.save();
    canvas.translate(h * .253, h * .76);
    canvas.rotate(-.44);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: h * .486, height: h * .325),
      brush,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_QuarterNote oldDelegate) => oldDelegate.ink != ink;
}
