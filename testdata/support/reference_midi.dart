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
/// explicit status bytes and one monophonic channel per following track.
/// Fail on other encodings instead of silently dropping reference events.
final class ReferenceMidi {
  final int ppq;
  final int microsPerQuarter;
  final List<List<ReferenceNote>> tracks;

  ReferenceMidi._(this.ppq, this.microsPerQuarter, this.tracks);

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
    int? tempo;
    final tracks = <List<ReferenceNote>>[];
    for (var i = 0; i < count; i++) {
      if (chunk() != 'MTrk') throw const FormatException('Expected track');
      final length = unsigned(4);
      final limit = offset + length;
      final notes = <ReferenceNote>[];
      int tick = 0, start = 0;
      int? pitch, program;
      int strike = 0;
      while (offset < limit) {
        tick += delta();
        final status = byte();
        if (status == 0xff) {
          final type = byte(), size = delta();
          if (type == 0x51) {
            if (tick != 0 || size != 3 || tempo != null) {
              throw const FormatException('Expected a single initial tempo');
            }
            tempo = unsigned(size);
          } else {
            offset += size;
          }
        } else if (status >> 4 == 0xc) {
          if (pitch != null) throw const FormatException('Mid-note program');
          program = byte();
        } else if (status >> 4 == 9 || status >> 4 == 8) {
          final key = byte(), velocity = byte();
          if (status >> 4 == 9 && velocity > 0) {
            if (pitch != null) throw const FormatException('Overlapping notes');
            strike = velocity;
            pitch = key;
            start = tick;
          } else {
            if (key != pitch) {
              throw const FormatException('Unexpected note off');
            }
            if (program == null) throw const FormatException('Missing program');
            notes.add((
              start: start,
              end: tick,
              pitch: key,
              velocity: strike,
              program: program,
            ));
            pitch = null;
          }
        } else {
          throw FormatException('Unexpected MIDI status $status');
        }
      }
      if (offset != limit || pitch != null || (i == 0) != notes.isEmpty) {
        throw FormatException('Malformed reference track $i');
      }
      if (i > 0) tracks.add(notes);
    }
    if (offset != data.lengthInBytes || tempo == null) {
      throw const FormatException('Invalid reference export');
    }
    return ReferenceMidi._(ppq, tempo, tracks);
  }
}
