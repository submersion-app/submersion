import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/view_only/trusted_writes.dart';

void main() {
  test('nothing is trusted by itself', () {
    expect(writesAreTrusted, isFalse);
  });

  test('the body is trusted, across its awaits', () async {
    final seen = await trustedWrites(TrustedWriter.sync, () async {
      final before = writesAreTrusted;
      await Future<void>.delayed(Duration.zero);
      return [before, writesAreTrusted];
    });
    expect(seen, [true, true]);
    expect(writesAreTrusted, isFalse);
  });

  test('work the body leaves running is not', () async {
    final late = Completer<bool>();
    await trustedWrites(TrustedWriter.computedResult, () async {
      Timer(
        const Duration(milliseconds: 1),
        () => late.complete(writesAreTrusted),
      );
    });
    expect(await late.future, isFalse);
  });

  test('nor is it after a throw', () async {
    final late = Completer<bool>();
    await expectLater(
      trustedWrites(TrustedWriter.startup, () async {
        Timer(
          const Duration(milliseconds: 1),
          () => late.complete(writesAreTrusted),
        );
        throw StateError('stopped');
      }),
      throwsStateError,
    );
    expect(await late.future, isFalse);
  });

  test('a body inside another ends on its own', () async {
    final seen = await trustedWrites(TrustedWriter.sync, () async {
      await trustedWrites(TrustedWriter.computedResult, () async {});
      return writesAreTrusted;
    });
    expect(seen, isTrue);
  });

  test('code beside a trusted body is not trusted', () async {
    final gate = Completer<void>();
    final body = trustedWrites(TrustedWriter.sync, () => gate.future);
    expect(writesAreTrusted, isFalse);
    gate.complete();
    await body;
  });
}
