import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/bounded_output.dart';

void main() {
  test('refuses bytes past its limit, before they land', () {
    final out = BoundedOutput(8)..writeBytes(List.filled(8, 1));

    expect(() => out.writeBytes([1]), throwsA(isA<OutputLimitExceeded>()));
    expect(() => out.writeByte(1), throwsA(isA<OutputLimitExceeded>()));
    expect(
      () => out.writeStream(InputMemoryStream.fromList([1, 2])),
      throwsA(isA<OutputLimitExceeded>()),
    );
    expect(out.length, 8);
  });

  test('the refusal is a FormatException carrying its message', () {
    final out = BoundedOutput(0, message: 'too big');

    expect(
      () => out.writeByte(1),
      throwsA(
        isA<FormatException>().having((e) => e.message, 'message', 'too big'),
      ),
    );
  });
}
