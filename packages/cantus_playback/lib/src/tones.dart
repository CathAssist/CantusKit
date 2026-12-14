part of 'instruments.dart';

// All time-varying terms use the age of the note, including on a cold seek.
void _onset(Float64List mono, int rate, int offset, double seconds) {
  final frames = seconds * rate;
  for (var i = 0; i < mono.length && offset + i < frames; i++) {
    final t = (offset + i) / frames;
    mono[i] *= t * t * (3 - 2 * t);
  }
}

// A mellow electric grand. The upper register is almost a pure tone after
// the attack. Let the paired strings beat and the upper partials die first.
final class _SoftGrand extends BuiltInInstrument {
  const _SoftGrand();

  @override
  void render(Float64List mono, int rate, double hz, int offset, int velocity) {
    final damping = .82 + hz * .00225;
    final color = (.52 + velocity / 150) * math.min(1.65, 520 / hz);
    const levels = [1.0, .19, .026, .023, .011, .006];
    for (final (i, level) in levels.indexed) {
      final n = i + 1;
      final f = hz * n * math.sqrt(1 + .0000022 * hz * (n * n - 1));
      final gain = level * (i == 0 ? 1 : color);
      final decay = damping * (1 + .98 * i);
      final phase = n * 1.41;
      _partial(mono, rate, offset, f, gain * .62, decay, phase);
      _partial(
        mono,
        rate,
        offset,
        f * 1.001,
        gain * .34,
        decay * .85,
        phase - .18,
      );
    }
    _partial(mono, rate, offset, 148, .035, 39, .5);
    _onset(mono, rate, offset, .012);
  }
}

// A struck tine, with a bell-like attack that brightens at higher velocities.
final class _ElectricPiano extends BuiltInInstrument {
  const _ElectricPiano();

  @override
  void render(Float64List mono, int rate, double hz, int offset, int velocity) {
    final strike = velocity / 127;
    _partial(mono, rate, offset, hz, .79, .72, .3);
    _partial(mono, rate, offset, hz * 2, .12, 1.8, 2.1);
    _partial(mono, rate, offset, hz * 3, .18 * strike, 2.8, 1);
    _partial(mono, rate, offset, hz * 7.02, .44 * strike, 7, .4);
    _partial(mono, rate, offset, hz * 10.01, .17 * strike, 14, 2);
    _onset(mono, rate, offset, .006);
  }
}

final class _MusicBox extends BuiltInInstrument {
  const _MusicBox();

  @override
  void render(Float64List mono, int rate, double hz, int offset, int velocity) {
    _partial(mono, rate, offset, hz, .82, 2.4, 1.5);
    _partial(mono, rate, offset, hz * 2.004, .29, 3.1, .5);
    _partial(mono, rate, offset, hz * 5.43, .24, 6, .1);
    _partial(mono, rate, offset, hz * 8.78, .09, 12, 2.2);
    _partial(mono, rate, offset, 3160, .08, 95, 1);
  }
}

final class _Plucked extends BuiltInInstrument {
  const _Plucked({required this.harp});
  final bool harp;

  @override
  void render(Float64List mono, int rate, double hz, int offset, int velocity) {
    // Plucking nearer the bridge emphasizes upper harmonics. Nodes at the
    // pluck point suppress different harmonics on each instrument.
    final point = harp ? .35 : .19;
    final damping = (harp ? .72 : 1.55) + hz * .001;
    final scale = .83 / math.sin(math.pi * point);
    for (var n = 1; n <= 12; n++) {
      final gain = scale * math.sin(math.pi * point * n) / (n * n);
      final f = hz * n * (1 + .000024 * (n * n - 1));
      _partial(mono, rate, offset, f, gain, damping * (1 + .08 * n * n), 1.57);
      if (harp && n <= 4) {
        _partial(mono, rate, offset, f * 1.0018, gain * .23, 1.5, .7);
      }
    }
    if (!harp) {
      _partial(mono, rate, offset, 102, .12, 24, .7);
      _partial(mono, rate, offset, 205, .11, 18, 2.4);
      _partial(mono, rate, offset, hz * 4.1, .12, 62, .4);
    }
  }
}

final class _Ensemble extends BuiltInInstrument {
  const _Ensemble({required this.pad});
  final bool pad;

  @override
  void render(Float64List mono, int rate, double hz, int offset, int velocity) {
    final levels = pad
        ? const [.69, .21, .08, .036, .011]
        : const [.56, .32, .23, .18, .14, .1, .087, .08, .07, .055, .04, .028];
    for (final (i, level) in levels.indexed) {
      final f = hz * (i + 1);
      final phase = i * 2.13 + i * i * .23;
      final spread = math.min(pad ? 1.3 : 3.3, hz * .004) * (i + 1);
      _partial(mono, rate, offset, f, level * .78, 0, phase);
      _partial(mono, rate, offset, f - spread, level * .32, 0, phase - 1.7);
      _partial(
        mono,
        rate,
        offset,
        f + spread * 1.19,
        level * .38,
        0,
        phase + 1,
      );
    }
    _onset(mono, rate, offset, pad ? .19 : .075);
  }
}

final class _Choir extends BuiltInInstrument {
  const _Choir();

  @override
  void render(Float64List mono, int rate, double hz, int offset, int velocity) {
    // Fixed vowel resonances, independent of the sung pitch.
    for (var n = 1; n <= 24; n++) {
      final f = hz * n;
      if (f > 3900 && n > 1) break;
      double resonance(double center, double width) {
        final x = (f - center) / width;
        return 1 / (1 + x * x);
      }

      final level =
          (n == 1 ? .35 : .04 / n) +
          (.66 * resonance(790, 125) +
                  .43 * resonance(1170, 150) +
                  .18 * resonance(2650, 200)) /
              math.sqrt(n);
      final phase = n * n * .67;
      _partial(mono, rate, offset, f, level * .82, 0, phase);
      _partial(mono, rate, offset, f * .9955, level * .37, 0, phase + 1);
      _partial(mono, rate, offset, f * 1.006, level * .32, 0, phase - 1.3);
    }
    _onset(mono, rate, offset, .095);
  }
}

final class _Flute extends BuiltInInstrument {
  const _Flute();

  @override
  void render(Float64List mono, int rate, double hz, int offset, int velocity) {
    _partial(mono, rate, offset, hz, .68, 0, 0);
    _partial(mono, rate, offset, hz * 2, .15 * velocity / 100, 0, .35);
    _partial(mono, rate, offset, hz * 3, .045, 0, 1.2);
    _partial(mono, rate, offset, hz * 2.01, .085, 22, .6);
    // Narrow sidebands give the sustained note a light vibrato.
    final depth = math.min(.12, hz * .00025);
    _partial(mono, rate, offset, hz + 5.1, depth, 0, 0);
    _partial(mono, rate, offset, hz - 5.1, -depth, 0, 0);
    _onset(mono, rate, offset, .047);
  }
}
