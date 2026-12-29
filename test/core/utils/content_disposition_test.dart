import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/content_disposition.dart';

void main() {
  test('names the file twice: plainly, and exactly', () {
    expect(
      attachmentDisposition('GOPR 0012.MP4'),
      'attachment; filename="GOPR 0012.MP4"; '
      "filename*=UTF-8''GOPR%200012.MP4",
    );
  });

  test('characters the plain name cannot carry become underscores', () {
    expect(
      attachmentDisposition('a"b\\c%d\ne.mp4'),
      'attachment; filename="a_b_c_d_e.mp4"; '
      "filename*=UTF-8''a%22b%5Cc%25d%0Ae.mp4",
    );
  });

  test('a name in another script survives in the exact form', () {
    final header = attachmentDisposition('\u6d77.mp4');
    expect(header, contains('filename="_.mp4"'));
    expect(header, endsWith("filename*=UTF-8''%E6%B5%B7.mp4"));
    expect(header.codeUnits.every((unit) => unit < 0x80), isTrue);
  });

  test("the exact form encodes its own delimiter, ' and the rest", () {
    expect(
      attachmentDisposition("Eric's (2)*.mp4"),
      endsWith("filename*=UTF-8''Eric%27s%20%282%29%2A.mp4"),
    );
  });
}
