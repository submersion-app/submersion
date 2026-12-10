import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/presentation/widgets/immich_load_state.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  test('each Immich error has its own words', () {
    final texts = {
      for (final error in ImmichError.values)
        immichErrorText(l10n, ImmichException(error, statusCode: 500)),
    };
    expect(texts, hasLength(ImmichError.values.length));
  });

  test('a server error names its status code', () {
    expect(
      immichErrorText(
        l10n,
        const ImmichException(ImmichError.status, statusCode: 502),
      ),
      contains('502'),
    );
  });

  test('an error that is not from the client reads as a bad answer', () {
    expect(
      immichErrorText(l10n, const FormatException('bad address')),
      l10n.media_immich_error_badAnswer,
    );
  });
}
