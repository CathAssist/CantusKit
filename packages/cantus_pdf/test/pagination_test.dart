import 'package:cantus_pdf/cantus_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pagination never separates the heading or splits a voice group', () {
    expect(paginate([80, 50, 50, 200, 90], 100, 40), [
      (start: 0, end: 1, scale: 100 / 120, height: 100.0),
      (start: 1, end: 3, scale: 1.0, height: 100.0),
      (start: 3, end: 4, scale: .5, height: 100.0),
      (start: 4, end: 5, scale: 1.0, height: 90.0),
    ]);
    expect(paginate([], 100, 40), isEmpty);
  });
}
