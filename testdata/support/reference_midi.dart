import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

typedef ReferenceNote = ({
  int start,
  int end,
  int pitch,
  int velocity,
  int program,
});

/// Read only the fixed reference exports in testdata. They have one tempo track,
/// explicit status bytes and one channel per following track.
/// Fail on other encodings instead of silently dropping reference events.
final class ReferenceMidi {
  final int ppq;
  final Map<int, int> tempos;
  int get microsPerQuarter => tempos.values.single;
  final List<List<ReferenceNote>> tracks;

  ReferenceMidi._(this.ppq, this.tempos, this.tracks);

  factory ReferenceMidi(File file) {
    final data = ByteData.sublistView(file.readAsBytesSync());
    var offset = 0;
    int byte() => data.getUint8(offset++);
    int unsigned(int bytes) {
      var value = 0;
      for (var i = 0; i < bytes; i++) {
        value = (value << 8) | byte();
      }
      return value;
    }

    int delta() {
      var result = 0;
      for (var i = 0; i < 4; i++) {
        final b = byte();
        result = (result << 7) | (b & 0x7f);
        if (b < 128) return result;
      }
      throw const FormatException('Invalid MIDI variable length');
    }

    String chunk() => String.fromCharCodes(List.generate(4, (_) => byte()));
    if (chunk() != 'MThd' || unsigned(4) != 6 || unsigned(2) != 1) {
      throw const FormatException('Expected MIDI format 1');
    }
    final count = unsigned(2), ppq = unsigned(2);
    final tempos = <int, int>{};
    final tracks = <List<ReferenceNote>>[];
    for (var i = 0; i < count; i++) {
      if (chunk() != 'MTrk') throw const FormatException('Expected track');
      final length = unsigned(4);
      final limit = offset + length;
      final notes = <ReferenceNote>[];
      final active = <int, Queue<({int start, int velocity})>>{};
      int tick = 0;
      int? channel, program;
      while (offset < limit) {
        tick += delta();
        final status = byte();
        if (status < 0xf0) {
          channel ??= status & 15;
          if (channel != (status & 15)) {
            throw const FormatException('Multiple channels per track');
          }
        }
        if (status == 0xff) {
          final type = byte(), size = delta();
          if (type == 0x51) {
            if (i != 0 || size != 3 || tempos.containsKey(tick)) {
              throw const FormatException('Invalid tempo map');
            }
            tempos[tick] = unsigned(size);
          } else {
            offset += size;
          }
        } else if (status >> 4 == 0xb && tick == 0) {
          // Sibelius sets initial volume, pan, reverb and resets pedals.
          final controller = byte(), value = byte();
          if (!const {7, 10, 91}.contains(controller) &&
              !(const {64, 121}.contains(controller) && value == 0)) {
            throw const FormatException('Unexpected initial controller');
          }
        } else if (status >> 4 == 0xc) {
          if (active.isNotEmpty) {
            throw const FormatException('Mid-note program');
          }
          program = byte();
        } else if (status >> 4 == 9 || status >> 4 == 8) {
          final key = byte(), velocity = byte();
          if (status >> 4 == 9 && velocity > 0) {
            // Simultaneous unisons share a key. Retain every attack. MIDI
            // doesn't identify which singer releases first, so use FIFO.
            (active[key] ??= Queue()).add((start: tick, velocity: velocity));
          } else {
            final pending = active[key];
            if (pending == null) {
              throw const FormatException('Unexpected note off');
            }
            if (program == null) throw const FormatException('Missing program');
            final attack = pending.removeFirst();
            if (pending.isEmpty) active.remove(key);
            notes.add((
              start: attack.start,
              end: tick,
              pitch: key,
              velocity: attack.velocity,
              program: program,
            ));
          }
        } else {
          throw FormatException('Unexpected MIDI status $status');
        }
      }
      if (offset != limit || active.isNotEmpty || (i == 0) != notes.isEmpty) {
        throw FormatException('Malformed reference track $i');
      }
      if (i > 0) tracks.add(notes);
    }
    if (offset != data.lengthInBytes || !tempos.containsKey(0)) {
      throw const FormatException('Invalid reference export');
    }
    return ReferenceMidi._(ppq, tempos, tracks);
  }
}
