import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/country_crossings.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/stat_section_card.dart';
import 'package:submersion/features/lake_map/presentation/lake_country_name.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

/// A row of flags per year: one for the year's first dive, and one more for
/// each dive in a different country than the dive before it (issue #4850).
///
/// The flags are the card's data rather than decoration beside a name, so
/// the switches that hide flags in the lists do not apply here.
class CountryCrossingsCard extends ConsumerWidget {
  const CountryCrossingsCard({super.key});

  /// Height of the placeholder while the flags load.
  static const double _loadingHeight = 200;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final yearsAsync = ref.watch(countryCrossingsProvider);

    return StatSectionCard(
      title: l10n.insights_geographic_crossings_title,
      subtitle: l10n.insights_geographic_crossings_subtitle,
      child: yearsAsync.when(
        data: (years) => years.isEmpty
            ? StatEmptyState(
                icon: Icons.flag_outlined,
                message: l10n.insights_geographic_crossings_empty,
              )
            // Its own layer, so scrolling the page moves a long card's flags
            // rather than painting every one again.
            : RepaintBoundary(child: _CrossingYears(years: years)),
        loading: () => const SizedBox(
          height: _loadingHeight,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => StatEmptyState(
          icon: Icons.error_outline,
          message: l10n.insights_geographic_crossings_error,
        ),
      ),
    );
  }
}

/// What [country] is called: its name in the app's language, so one country
/// reads the same however its sites spell it, else as the site stores it.
String _nameOf(BuildContext context, CrossedCountry country) {
  final code = country.code;
  if (code == null) return country.name ?? '';
  final name = lakeCountryName(
    code,
    Localizations.localeOf(context).languageCode,
  );
  return name == code ? country.name ?? code : name;
}

class _CrossingYears extends StatelessWidget {
  const _CrossingYears({required this.years});

  final List<CountryCrossingYear> years;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final yearStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600);

    // A table, so the year column is as wide as the widest year at any text
    // size and every row's flags start on one line.
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
      children: [
        for (final year in years)
          TableRow(
            children: [
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: Spacing.s16,
                    bottom: Spacing.s8,
                  ),
                  child: Text('${year.year}', style: yearStyle),
                ),
              ),
              Semantics(
                label: l10n.insights_geographic_crossings_year(
                  '${year.year}',
                  year.countries
                      .map((country) => _nameOf(context, country))
                      .join(l10n.trips_countryFlags_separator),
                ),
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.only(
                    top: Spacing.s2,
                    bottom: Spacing.s8,
                  ),
                  child: Wrap(
                    spacing: Spacing.s4,
                    runSpacing: Spacing.s4,
                    children: [
                      for (final country in year.countries)
                        _CrossingFlag(country: country),
                    ],
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// One country's flag, or a question mark when there is no flag for it, so
/// the crossing still shows. Its tooltip names the country.
class _CrossingFlag extends StatelessWidget {
  const _CrossingFlag({required this.country});

  final CrossedCountry country;

  static const double _height = 16;

  @override
  Widget build(BuildContext context) {
    final code = country.code;
    final height = MediaQuery.textScalerOf(context).scale(_height);
    return Tooltip(
      message: _nameOf(context, country),
      excludeFromSemantics: true,
      child: code != null && CountryFlag.canDraw(code)
          ? CountryFlag(code: code, height: height)
          : _UnknownFlag(height: height),
    );
  }
}

class _UnknownFlag extends StatelessWidget {
  const _UnknownFlag({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      // The size of a CountryFlag, so the row keeps its rhythm.
      width: height * 16 / 11,
      height: height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r2),
        border: Border.all(color: scheme.outlineVariant, width: 0.5),
      ),
      child: Icon(
        Icons.question_mark,
        size: height * 0.75,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}
