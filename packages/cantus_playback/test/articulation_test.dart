import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:test/test.dart';

CantusRenderer render(
  String symbols, {
  String tie = '',
  String stop = '',
  int level = 72,
}) {
  String note(String text, String marks, String ties) =>
      '''<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>$ties$marks<lyric><text>$text</text></lyric></note>''';
  final score = readMusicXml(
    '''<score-partwise><part id="P"><measure><attributes><divisions>1</divisions></attributes><sound tempo="60"/>
 <direction><direction-type><words>accent</words></direction-type></direction>
 ${note('one', '<notations><articulations>$symbols</articulations></notations>', tie)}
 ${note('two', '', stop)}</measure></part></score-partwise>''',
  );
  return CantusRenderer(
    CantusController(score),
    sampleRate: 8000,
    ambience: 0,
    defaultVelocity: level,
  );
}

void main() {
  test('tenuto preserves timing, lyrics and the full audio signal', () {
    final normal = render('');
    final marked = render('<tenuto/>');
    expect(marked.frameCount, normal.frameCount);
    expect(marked.notes.map((n) => n.endFrame), [8000, 16000]);
    expect(marked.controller.timeline.events.map((e) => e.lyric), [
      'one',
      'two',
    ]);
    expect(
      marked.open().read(marked.frameCount),
      normal.open().read(normal.frameCount),
    );
  });

  test('staccato and accent only change release and attack level', () {
    final normal = render('');
    final marked = render('<staccato/><accent/>');
    final t = marked.controller.timeline;
    expect(t.events.map((e) => e.note.length), [1, 1]);
    expect(t.activeAt(const Duration(milliseconds: 800)).single.lyric, 'one');
    expect(t.activeAt(const Duration(milliseconds: 1000)).single.lyric, 'two');
    expect(marked.frameCount, normal.frameCount);
    expect(marked.notes.map((n) => n.startFrame), [0, 8000]);
    expect(marked.notes.map((n) => n.endFrame), [4000, 16000]);
    expect(marked.notes.map((n) => n.velocity), [90, 72]);
    expect(render('<accent/>', level: 120).notes.first.velocity, 127);
    final pcm = marked.open().read(8000);
    final reference = normal.open().read(8000);
    expect(
      pcm.take(1000).fold<double>(0, (v, s) => v + s.abs()),
      greaterThan(reference.take(1000).fold<double>(0, (v, s) => v + s.abs())),
    );
    expect(pcm.skip(15000).take(1000).every((s) => s == 0), isTrue);
    expect(
      reference.skip(15000).take(1000).any((s) => s.abs() > .0001),
      isTrue,
    );
  });
  test('a tie start is never cut short', () {
    final r = render(
      '<staccato/>',
      tie: '<tie type="start"/>',
      stop: '<tie type="stop"/>',
    );
    expect(r.notes.single.endFrame, 16000);
  });
}
