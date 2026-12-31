import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/domain/models/equipment_filter_state.dart';
import 'package:submersion/features/equipment/domain/models/service_due_filter_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How the "due within N days" choice (#1713) names itself: the chip, the
/// active-filter chip and the empty state all carry the window.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  test('the windowed choice names its window', () {
    const f = ServiceDueFilter.withinDays;
    expect(f.localizedName(l10n, days: 14), 'Due within 14 days');
    expect(f.localizedName(l10n, days: 1), 'Due within 1 day');
    expect(
      f.emptyStateFilterText(l10n, days: 14),
      'equipment due for service within 14 days',
    );
    expect(
      f.emptyStateSubtitle(l10n, days: 14),
      'Nothing is overdue or due in the next 14 days.',
    );
    expect(
      f.emptyStateSubtitle(l10n, days: 1),
      'Nothing is overdue or due in the next day.',
    );
  });

  test('the fixed severities ignore a window', () {
    expect(
      ServiceDueFilter.dueSoon.localizedName(l10n, days: 14),
      ServiceDueFilter.dueSoon.localizedName(l10n),
    );
  });

  test('the window error names the bounds it is given', () {
    // The picker passes kServiceDueWithinMinDays and kServiceDueWithinMaxDays,
    // so the message cannot drift from the range the field enforces.
    expect(
      l10n.equipment_filter_serviceDueWithin_error(2, 99),
      'Enter a whole number from 2 to 99',
    );
  });
}
