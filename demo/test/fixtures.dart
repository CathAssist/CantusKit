import 'dart:io';

// Regression scores are independent of the demo's bundled examples.
File fixtureFile(String name) => File(switch (name) {
  'choir' || 'morning' => '../packages/cantus_core/example/$name.musicxml',
  'advent' => '../testdata/advent-entrance/将临期进堂咏和声.musicxml',
  'father' => '../testdata/father/父亲啊父亲.musicxml',
  _ => throw ArgumentError.value(name),
});

String fixture(String name) => fixtureFile(name).readAsStringSync();
