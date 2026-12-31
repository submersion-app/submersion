import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/media/presentation/helpers/media_group_labels.dart';
import 'package:submersion/features/media/presentation/widgets/media_library_groupers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

const _units = UnitFormatter(AppSettings());

/// The By dive view's group labels come from one place, so the Library's
/// scrubber names a group exactly as its header does (issue #5449).
void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await initializeDateFormatting('en');
  });

  String dive({int? number, String? site, DateTime? date}) =>
      mediaDiveGroupLabel(
        diveNumber: number,
        siteName: site,
        diveDateTime: date,
        units: _units,
        l10n: l10n,
      );

  test('a dive with a number and a site', () {
    expect(dive(number: 412, site: 'Blue Hole'), '#412 · Blue Hole');
  });

  test('a number alone, or a site alone', () {
    expect(dive(number: 7), '#7');
    expect(dive(site: 'Salt Pier'), 'Salt Pier');
    expect(dive(number: 7, site: ''), '#7');
  });

  test('neither: the dive date', () {
    final date = DateTime.utc(2025, 6, 10);
    expect(dive(date: date), _units.formatDate(date));
  });

  test('nothing at all: untitled', () {
    expect(dive(), l10n.media_library_untitledDiveHeader);
  });

  test('a named group uses its template, or the fallback when unnamed', () {
    expect(
      mediaNamedGroupLabel(
        ' Housing ',
        l10n.media_library_equipmentHeader,
        'x',
      ),
      l10n.media_library_equipmentHeader('Housing'),
    );
    expect(
      mediaNamedGroupLabel('  ', l10n.media_library_equipmentHeader, 'x'),
      'x',
    );
    expect(mediaNamedGroupLabel(null, l10n.media_library_siteHeader, 'y'), 'y');
  });

  test('the group a row belongs to follows the By dive precedence', () {
    expect(
      mediaGroupKindOf(diveId: 'd', siteId: 's', equipmentId: 'e'),
      MediaGroupKind.dive,
    );
    expect(
      mediaGroupKindOf(siteId: 's', equipmentId: 'e'),
      MediaGroupKind.site,
    );
    expect(
      mediaGroupKindOf(equipmentId: 'e', diveCenterId: 'c'),
      MediaGroupKind.equipment,
    );
    expect(mediaGroupKindOf(diveCenterId: 'c'), MediaGroupKind.diveCenter);
    expect(mediaGroupKindOf(), isNull);
  });
}
