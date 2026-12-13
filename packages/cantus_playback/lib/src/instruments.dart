import 'dart:math' as math;
import 'dart:typed_data';

/// Write a mono tone at an absolute sample offset from its attack. Implementors
/// must support random access: playback can resume in the middle of a tie.
/// The mixer applies velocity, panning, voice gain and the release envelope.
abstract interface class PlaybackInstrument {
  void render(
    Float64List mono,
    int sampleRate,
    double hz,
    int offset,
    int velocity,
  );
}

/// Program numbers follow MusicXML (1–128). Only the two patches below
/// are built in. An app can supply local samples or its own renderer.
final class InstrumentBank {
  final Map<int, PlaybackInstrument> programs;
  final PlaybackInstrument fallback;

  InstrumentBank({
    Map<int, PlaybackInstrument> programs = const {},
    this.fallback = const Piano(),
  }) : programs = Map.unmodifiable({
         1: const Piano(),
         20: const PipeOrgan(),
         ...programs,
       }) {
    for (final program in programs.keys) {
      RangeError.checkValueInInterval(program, 1, 128, 'program');
    }
  }

  PlaybackInstrument operator [](int program) => programs[program] ?? fallback;
}

/// A locally loaded mono PCM sample, tuned to [rootHz]. If [loopStart] is
/// given, the region from that sample to the end is sustained.
final class SampleInstrument implements PlaybackInstrument {
  final Float32List _data;
  final int sampleRate;
  final double rootHz;
  final int? loopStart;

  SampleInstrument(
    Float32List data, {
    required this.sampleRate,
    required this.rootHz,
    this.loopStart,
  }) : _data = Float32List.fromList(data) {
    if (data.isEmpty ||
        sampleRate <= 0 ||
        !rootHz.isFinite ||
        rootHz <= 0 ||
        data.any((s) => !s.isFinite || s.abs() > 1)) {
      throw ArgumentError('Expected normalized mono PCM and a positive tuning');
    }
    if (loopStart != null) RangeError.checkValidIndex(loopStart!, data);
  }

  @override
  void render(
    Float64List mono,
    int sampleRate,
    double hz,
    int offset,
    int velocity,
  ) {
    final step = hz / rootHz * this.sampleRate / sampleRate;
    final start = loopStart;
    for (var i = 0; i < mono.length; i++) {
      var at = (offset + i) * step;
      if (at >= _data.length) {
        if (start == null) break;
        at = start + (at - start) % (_data.length - start);
      }
      final index = at.floor();
      final a = _data[index];
      final b = index + 1 < _data.length
          ? _data[index + 1]
          : start == null
          ? 0.0
          : _data[start];
      mono[i] = a + (b - a) * (at - index);
    }
  }
}

// A damped oscillator. Seed both samples from the absolute offset so the
// phase is identical for any buffer size and after a seek. The recurrence
// needs no trigonometric calls or allocation inside the sample loop.
void _partial(
  Float64List mono,
  int rate,
  int offset,
  double hz,
  double amplitude,
  double decay,
  double phase,
) {
  if (hz > rate * .47 || amplitude.abs() < .00001) return;
  final radians = 2 * math.pi * hz / rate;
  final level = amplitude * math.exp(-decay * offset / rate);
  if (level.abs() < .000001) return;
  final angle = phase + radians * offset;
  final r = math.exp(-decay / rate);
  final c = 2 * r * math.cos(radians);
  final r2 = r * r;
  var a = level * math.sin(angle);
  var b = level * r * math.sin(angle + radians);
  // On native Dart, advance aligned blocks in eight interleaved streams
  // of doubles. Web and short/unaligned buffers use the scalar recurrence.
  // Bound the interval between exact phase seeds for near-resonant tones.
  if (!const bool.fromEnvironment('dart.library.js_interop') &&
      mono.length >= 128 &&
      mono.length <= 4096 &&
      mono.length % 16 == 0 &&
      mono.offsetInBytes % 16 == 0) {
    final data = Float64x2List.sublistView(mono);
    // Doubling the step takes (c, r²) to (c² - 2r², r⁴).
    final c2 = c * c - 2 * r2, r4 = r2 * r2;
    final c4 = c2 * c2 - 2 * r4, r8 = r4 * r4;
    final c8 = Float64x2.splat(c4 * c4 - 2 * r8);
    final r16 = Float64x2.splat(r8 * r8);
    final third = c * b - r2 * a;
    var x0 = Float64x2(a, b);
    var x1 = Float64x2(third, c * third - r2 * b);
    var x2 = x1.scale(c2) - x0.scale(r4);
    var x3 = x2.scale(c2) - x1.scale(r4);
    var x4 = x2.scale(c4) - x0.scale(r8);
    var x5 = x3.scale(c4) - x1.scale(r8);
    var x6 = x4.scale(c4) - x2.scale(r8);
    var x7 = x5.scale(c4) - x3.scale(r8);
    for (var i = 0; i < data.length; i += 8) {
      data[i] += x0;
      x0 = c8 * x4 - r16 * x0;
      data[i + 1] += x1;
      x1 = c8 * x5 - r16 * x1;
      data[i + 2] += x2;
      x2 = c8 * x6 - r16 * x2;
      data[i + 3] += x3;
      x3 = c8 * x7 - r16 * x3;
      data[i + 4] += x4;
      x4 = c8 * x0 - r16 * x4;
      data[i + 5] += x5;
      x5 = c8 * x1 - r16 * x5;
      data[i + 6] += x6;
      x6 = c8 * x2 - r16 * x6;
      data[i + 7] += x7;
      x7 = c8 * x3 - r16 * x7;
    }
    return;
  }
  for (var i = 0; i < mono.length; i++) {
    mono[i] += a;
    final next = c * b - r2 * a;
    a = b;
    b = next;
  }
}

/// A struck string model with slightly stretched partials, paired strings,
/// a short hammer transient and two-stage decay. No external samples.
final class Piano implements PlaybackInstrument {
  const Piano();
  static const _levels = [
    1.0,
    .56,
    .29,
    .16,
    .11,
    .075,
    .028,
    .014,
    .04,
    .033,
    .025,
    .016,
    .009,
  ];

  @override
  void render(
    Float64List mono,
    int sampleRate,
    double hz,
    int offset,
    int velocity,
  ) {
    final stretch = .00014 * math.pow(hz / 330, 1.35);
    final damping = .78 + hz * .00083;
    final brightness = .65 + velocity / 155;
    for (int i = 0; i < _levels.length; i++) {
      final n = i + 1;
      final f = hz * n * math.sqrt(1 + stretch * (n * n - 1));
      if (f >= sampleRate * .47) break;
      final level = _levels[i] * (i == 0 ? 1 : brightness);
      final phase = n * 1.72 + n * n * .21;
      final decay = damping * (1 + .32 * i + .105 * i * i);
      _partial(mono, sampleRate, offset, f, level * .45, decay, phase);
      _partial(
        mono,
        sampleRate,
        offset,
        f * 1.00072,
        level * .22,
        decay * .7,
        phase + .31,
      );
      _partial(
        mono,
        sampleRate,
        offset,
        f * .99915,
        level * .26,
        decay + 8,
        phase - .25,
      );
      _partial(
        mono,
        sampleRate,
        offset,
        f,
        level * .22 * brightness,
        28 + 2.0 * i,
        phase,
      );
    }
    // A brief filtered felt transient, deterministic even for random reads.
    for (int i = 0; i < mono.length && i + offset < sampleRate * .045; i++) {
      final t = (i + offset) / sampleRate;
      final strike =
          math.sin(11517 * t + 2 * math.sin(4381 * t)) +
          .6 * math.sin(21309 * t + math.sin(8735 * t));
      mono[i] += .036 * strike * math.exp(-110 * t);
    }
    // Soundboard and hammer resonances only last through the attack.
    _partial(mono, sampleRate, offset, 113, .061, 41, .3);
    _partial(mono, sampleRate, offset, 207, .045, 52, 1.3);
    _partial(mono, sampleRate, offset, 1830, .024, 120, 2.2);
  }
}

/// A sustained open pipe with an octave rank and a soft onset.
final class PipeOrgan implements PlaybackInstrument {
  const PipeOrgan();
  static const _levels = [.68, .32, .135, .092, .054, .032, .017, .009];
  @override
  void render(
    Float64List mono,
    int sampleRate,
    double hz,
    int offset,
    int velocity,
  ) {
    for (final (i, level) in _levels.indexed) {
      _partial(mono, sampleRate, offset, hz * (i + 1), level, 0, i * 1.27);
    }
    _partial(mono, sampleRate, offset, hz * 2.003, .085, 0, .7);
    _partial(mono, sampleRate, offset, hz * 3, .09, 39, 1.2);
    for (var i = 0; i < mono.length && i + offset < sampleRate * .035; i++) {
      mono[i] *= (i + offset) / (sampleRate * .035);
    }
  }
}
