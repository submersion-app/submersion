import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_pairing.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_catalogue_sitting.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_catalogue_review_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_review_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The diver's existing gear that equipment catalogue records match, with
/// what each record would add, to review and apply (issue #5196).
///
/// Same model rows arrive ticked; Check these rows are for the diver to
/// check. Between them, Updated in the catalogue lists linked items whose
/// record changed a value they hold (issue #5218). Nothing is written until
/// Apply, and a row left unticked stays for next time.
class GearCatalogueReviewPage extends ConsumerWidget {
  const GearCatalogueReviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(gearCatalogueReviewNotifierProvider);
    final notifier = ref.read(gearCatalogueReviewNotifierProvider.notifier);
    final pairsAsync = ref.watch(gearCataloguePairsProvider);
    final units = ref.watch(unitFormatterProvider);

    void say(String message) => ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));

    Future<void> run(Future<int?> Function() write) async {
      try {
        final written = await write();
        if (written != null && context.mounted) {
          // Every row skipped: the service found the items changed since
          // listing, or the link one would get is one its names never show.
          say(
            written == 0
                ? l10n.equipment_catalogueReview_nothingApplied
                : l10n.equipment_catalogueReview_applied(written),
          );
        }
      } catch (_) {
        // The notifier has logged it; the rows are still there to retry.
        if (context.mounted) say(l10n.equipment_catalogueReview_error);
      }
    }

    Future<void> open(GearCataloguePair pair) async {
      final result = await showGearCatalogueReview(context, pair.offer);
      if (!context.mounted) return;
      switch (result) {
        case GearCatalogueApply(:final ticked):
          await run(() => notifier.applyOne(pair, ticked));
        case GearCatalogueNotThisModel():
          await run(() async {
            await notifier.notSame(pair);
            return null;
          });
        case GearCatalogueNoThanks():
          await run(() async {
            await notifier.noThanks(pair);
            return null;
          });
        case null:
          break;
      }
    }

    const order = [
      GearPairKind.sameModel,
      GearPairKind.updated,
      GearPairKind.checkThese,
    ];
    final sections = {for (final kind in order) kind: state.of(kind)};
    // The list top to bottom: a section's header, then its pairs. Only the
    // rows on screen are built from it.
    final entries = <Object>[
      for (final kind in order)
        if (sections[kind]!.isNotEmpty) ...[kind, ...sections[kind]!],
    ];

    Widget entry(BuildContext context, int index) => switch (entries[index]) {
      final GearCataloguePair pair => _PairRow(
        pair: pair,
        fields: state.fieldsFor(pair),
        ticked: state.ticked.contains(pair.item.id),
        units: units,
        enabled: !state.isWriting,
        onToggle: () => notifier.toggle(pair.item.id),
        onOpen: () => open(pair),
      ),
      final GearPairKind kind => _SectionHeader(
        kind: kind,
        pairs: sections[kind]!,
        ticked: state.ticked,
        enabled: !state.isWriting,
        onToggle: () => notifier.toggleSection(kind),
      ),
      _ => const SizedBox.shrink(),
    };

    final Widget body;
    if (state.pairs.isEmpty && pairsAsync.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (state.pairs.isEmpty) {
      // Gear or a catalogue that could not be read is not "nothing
      // matches": the diver should know the check did not run.
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s24),
          child: Text(
            pairsAsync.hasError
                ? l10n.equipment_catalogueReview_loadError
                : l10n.equipment_catalogueReview_empty,
            textAlign: TextAlign.center,
          ),
        ),
      );
    } else {
      body = ListView.builder(
        padding: const EdgeInsets.only(bottom: Spacing.s16),
        itemCount: entries.length,
        itemBuilder: entry,
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.equipment_catalogueReview_title)),
      body: body,
      bottomNavigationBar: state.pairs.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Spacing.s16,
                  Spacing.s8,
                  Spacing.s16,
                  Spacing.s12,
                ),
                child: FilledButton(
                  onPressed: state.tickedCount == 0 || state.isWriting
                      ? null
                      : () => run(notifier.applyTicked),
                  child: Text(
                    l10n.equipment_catalogueReview_apply(state.tickedCount),
                  ),
                ),
              ),
            ),
    );
  }
}

/// A section's title with a tick for all of its rows.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.kind,
    required this.pairs,
    required this.ticked,
    required this.enabled,
    required this.onToggle,
  });

  final GearPairKind kind;
  final List<GearCataloguePair> pairs;
  final Set<String> ticked;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final count = pairs.where((p) => ticked.contains(p.item.id)).length;
    final title = switch (kind) {
      GearPairKind.sameModel => l10n.equipment_catalogueReview_sectionSame(
        pairs.length,
      ),
      GearPairKind.checkThese => l10n.equipment_catalogueReview_sectionCheck(
        pairs.length,
      ),
      GearPairKind.updated => l10n.equipment_catalogueReview_sectionUpdated(
        pairs.length,
      ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s8,
        Spacing.s16,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Row(
        children: [
          Checkbox(
            key: ValueKey('gear-review-section-${kind.name}'),
            tristate: true,
            value: count == 0
                ? false
                : count == pairs.length
                ? true
                : null,
            semanticLabel: title,
            onChanged: enabled ? (_) => onToggle() : null,
          ),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One pairing: a tick, the item, the catalogue model when its names
/// differ, and what applying would add.
class _PairRow extends StatelessWidget {
  const _PairRow({
    required this.pair,
    required this.fields,
    required this.ticked,
    required this.units,
    required this.enabled,
    required this.onToggle,
    required this.onOpen,
  });

  final GearCataloguePair pair;

  /// The fields the row's tick would apply.
  final Set<String> fields;
  final bool ticked;
  final UnitFormatter units;
  final bool enabled;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final item = pair.item;
    final record = pair.record;
    final names = [
      for (final name in [item.brand, item.model])
        if (name != null && name.trim().isNotEmpty) name.trim(),
    ].join(' ');
    final recordName = '${record.manufacturer} ${record.model}';
    final described = [
      if (names.isNotEmpty) names,
      item.type.localizedName(l10n),
    ].join(' · ');
    return ListTile(
      leading: Checkbox(
        value: ticked,
        // Its own stop for a screen reader: unnamed, every tick reads as
        // just "tick box".
        semanticLabel: item.name,
        onChanged: enabled ? (_) => onToggle() : null,
      ),
      title: Text(item.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(described),
          if (names != recordName)
            Text(l10n.equipment_catalogueReview_record(recordName)),
          if (_correctsLine(l10n) case final corrects?) Text(corrects),
          if (_addsLine(l10n) case final adds?) Text(adds),
          if (pair.offer.hasUpdates) Text(_changedLine(l10n)),
        ],
      ),
      isThreeLine: true,
      trailing: IconButton(
        icon: const Icon(Icons.chevron_right),
        tooltip: l10n.equipment_catalogue_review,
        onPressed: enabled ? onOpen : null,
      ),
      onTap: enabled ? onOpen : null,
    );
  }

  /// Whether [row] replaces a misspelled brand or model (issue #5770).
  static bool _isCorrection(CatalogueOfferRow row) =>
      row.kind != CatalogueOfferFieldKind.attribute &&
      row.itemValue != null &&
      !row.isUpdate;

  /// "Corrects: Brand Shearwater, Model Perdix 2"; null when the item's
  /// names are spelled as they should be.
  String? _correctsLine(AppLocalizations l10n) {
    final corrections = [
      for (final row in pair.offer.rows)
        if (fields.contains(row.fieldName) && _isCorrection(row))
          _rowText(l10n, row),
    ];
    return corrections.isEmpty
        ? null
        : l10n.equipment_catalogueReview_corrects(corrections.join(', '));
  }

  /// "Adds: manufacturer links, Cold water rated, Dry weight 0.4 lb", in
  /// the order the record offers them; null for a row that only updates.
  String? _addsLine(AppLocalizations l10n) {
    final offer = pair.offer;
    final items = <String>[
      if (offer.addsLink && !pair.record.links.isEmpty)
        l10n.equipment_catalogueReview_addsLinks,
      for (final row in offer.rows)
        if (fields.contains(row.fieldName) &&
            !row.isUpdate &&
            !_isCorrection(row))
          _rowText(l10n, row),
    ];
    if (items.isEmpty) {
      return offer.hasUpdates ? null : l10n.equipment_catalogueReview_linkOnly;
    }
    return l10n.equipment_catalogueReview_adds(items.join(', '));
  }

  /// "Changed: Dry weight 0.25 kg (yours 0.20 kg)", every update the
  /// record makes, in the diver's units (issue #5218).
  String _changedLine(AppLocalizations l10n) =>
      l10n.equipment_catalogueReview_changed(
        [
          for (final row in pair.offer.updates)
            l10n.equipment_catalogueReview_changedField(
              catalogueOfferRowLabel(l10n, row),
              catalogueOfferValueText(l10n, units, row, row.recordValue),
              catalogueOfferValueText(l10n, units, row, row.itemValue),
            ),
        ].join(', '),
      );

  String _rowText(AppLocalizations l10n, CatalogueOfferRow row) {
    final label = catalogueOfferRowLabel(l10n, row);
    final isFlag =
        row.kind == CatalogueOfferFieldKind.attribute &&
        EquipmentAttributeCatalog.defFor(row.fieldName)?.kind ==
            AttributeKind.flag;
    // A flag the record sets reads as its name alone ("Cold water rated").
    if (isFlag && row.recordValue == 1) return label;
    return '$label ${catalogueOfferValueText(l10n, units, row, row.recordValue)}';
  }
}
