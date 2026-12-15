part of 'instruments.dart';

// One stereo pair per three semitones. Decode each pair just once, on demand.
final class _Zone {
  _Zone(
    this.key,
    this.cents,
    this.attenuation,
    this.loop,
    this.end,
    this.peak,
    this.data,
  );

  final int key, cents, attenuation, loop, end, peak;
  final String data;
  late final Int16List pcm = _decode();

  Int16List _decode() {
    final bytes = base64Decode(data);
    if (Endian.host == Endian.little) return Int16List.sublistView(bytes);
    final view = ByteData.sublistView(bytes);
    final samples = Int16List(end * 2);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = view.getInt16(i * 2, Endian.little);
    }
    return samples;
  }

  // Sample pitch correction is added to playback pitch (SoundFont shdr).
  late final double rootHz =
      440 * math.pow(2, (key - 69 - cents / 100) / 12).toDouble();
  // Match the pair peaks before applying relative SoundFont attenuation.
  // One gain for both channels preserves the recorded stereo balance.
  late final double gain =
      1.95 / peak * math.pow(10, (70 - attenuation) * .002);
}

/// MuseScore General Choir Aahs. The bank contains only the fifteen stereo
/// zones of this preset. The mono interface folds down both channels.
final class SampledChoir extends BuiltInInstrument {
  const SampledChoir();

  @override
  void render(Float64List mono, int rate, double hz, int offset, int velocity) {
    _read(mono, null, rate, hz, offset);
  }

  /// Read the original left/right pair at an absolute note offset.
  void renderStereo(
    Float64List left,
    Float64List right,
    int rate,
    double hz,
    int offset,
  ) {
    if (left.length != right.length) {
      throw ArgumentError('Expected equal stereo channel lengths');
    }
    _read(left, right, rate, hz, offset);
  }

  void _read(
    Float64List left,
    Float64List? right,
    int rate,
    double hz,
    int offset,
  ) {
    if (hz >= rate * .47 || hz <= 0) {
      left.fillRange(0, left.length, 0);
      right?.fillRange(0, right.length, 0);
      return;
    }
    final key = (69 + 12 * math.log(hz / 440) / math.ln2).round();
    // The original regions end at keys 39, 42, ..., 78, 96. Continue
    // transposing the outermost samples for notes beyond the vocal range.
    final zone = _zones[((key - 37) ~/ 3).clamp(0, _zones.length - 1)];
    final step = 32000 / rate * hz / zone.rootHz;
    final data = zone.pcm;
    final end = zone.end;
    final loop = zone.loop;
    final gain = zone.gain;
    // Four-point cubic interpolation, including taps across the loop seam.
    double interpolate(int a, int b, int c, int d, double t) =>
        b +
        .5 *
            t *
            (c -
                a +
                t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));

    for (var i = 0; i < left.length; i++) {
      var at = (offset + i) * step;
      final repeated = at >= end;
      if (repeated) at = loop + (at - loop) % (end - loop);
      final k = at.floor();
      final prev = repeated && k == loop ? end - 1 : math.max(0, k - 1);
      final next = k + 1 < end ? k + 1 : loop;
      final last = next + 1 < end ? next + 1 : loop;
      final t = at - k;
      final l =
          gain * interpolate(data[prev], data[k], data[next], data[last], t);
      final r =
          gain *
          interpolate(
            data[end + prev],
            data[end + k],
            data[end + next],
            data[end + last],
            t,
          );
      if (right == null) {
        left[i] = (l + r) * .5;
      } else {
        left[i] = l;
        right[i] = r;
      }
    }
  }
}
