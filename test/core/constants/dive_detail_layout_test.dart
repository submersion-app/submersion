import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dashboard/presentation/widgets/dashboard_grid.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  group('DiveDetailLayout.fromName', () {
    test('round-trips every layout', () {
      for (final layout in DiveDetailLayout.values) {
        expect(DiveDetailLayout.fromName(layout.name), layout);
      }
    });

    // The column is nullable, so every diver who predates it reads back null.
    test('null and unknown names fall back to detailed', () {
      expect(DiveDetailLayout.fromName(null), DiveDetailLayout.detailed);
      expect(DiveDetailLayout.fromName(''), DiveDetailLayout.detailed);
      expect(DiveDetailLayout.fromName('spacious'), DiveDetailLayout.detailed);
      // 'compact' was a layout that shipped in an earlier revision.
      expect(DiveDetailLayout.fromName('compact'), DiveDetailLayout.detailed);
    });
  });

  group('spacing', () {
    // The dashboard's card gap, in either layout (issue #5539).
    test('both layouts space their cards by the shared card gap', () {
      for (final layout in DiveDetailLayout.values) {
        expect(layout.sectionGap, CardSpacing.gap);
      }
      expect(DashboardGrid.gap, CardSpacing.gap);
    });

    test('the list layout pads the page tighter than detailed', () {
      expect(DiveDetailLayout.detailed.pagePadding, 16);
      expect(
        DiveDetailLayout.list.pagePadding,
        lessThan(DiveDetailLayout.detailed.pagePadding),
      );
    });
  });

  group('section arrangement', () {
    test('only the list layout folds its sections', () {
      expect(DiveDetailLayout.detailed.foldsSections, isFalse);
      expect(DiveDetailLayout.list.foldsSections, isTrue);
    });

    // A folded section is one full-width row; pairing it would put two
    // headers on a line and hide which content belongs to which.
    test('the list layout does not pair sections side by side', () {
      expect(DiveDetailLayout.detailed.pairsSections, isTrue);
      expect(DiveDetailLayout.list.pairsSections, isFalse);
    });
  });

  group('localizedName', () {
    late AppLocalizations l10n;

    setUp(() async {
      l10n = await AppLocalizations.delegate.load(const Locale('en'));
    });

    test('names every layout', () {
      expect(DiveDetailLayout.detailed.localizedName(l10n), 'Detailed');
      expect(DiveDetailLayout.list.localizedName(l10n), 'List');
    });
  });
}
