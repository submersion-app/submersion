import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/gas_percent.dart';
import 'package:submersion/core/utils/minutes_seconds.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/agent_access/data/writes/write_plan.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/write_confirmer.dart';
import 'package:submersion/features/change_log/presentation/change_log_labels.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How long Allow waits after the dialog appears. The window is raised and
/// focused over whatever the diver is doing, so a click meant for another
/// window must not land on Allow.
const kAgentWriteAllowDelay = Duration(milliseconds: 800);

/// Asks the diver whether a plan may run. Answers true for Allow, false for
/// Deny, and nothing when the confirmer times it out.
class AgentWriteConfirmDialog extends ConsumerWidget {
  const AgentWriteConfirmDialog({
    super.key,
    required this.request,
    required this.entityTables,
  });

  static const allowKey = ValueKey('agent-write-allow');
  static const denyKey = ValueKey('agent-write-deny');
  static const detailsKey = ValueKey('agent-write-details');

  final WriteConfirmation request;

  /// Entity name to table, for the words the change log uses for each.
  final Map<String, String> entityTables;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final divers = ref.watch(allDiversProvider).value ?? const <Diver>[];
    final names = {for (final diver in divers) diver.id: diver.name};
    // Only a record with no owner is shared. A profile the list cannot name,
    // as while it loads, shows its id rather than claiming to be shared.
    String diverName(String id) =>
        id.isEmpty ? l.settings_agentAccess_confirm_shared : names[id] ?? id;
    return AlertDialog(
      title: Text(l.settings_agentAccess_confirm_title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_clientLine(l)),
              const SizedBox(height: 12),
              Text(request.label, style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              for (final MapEntry(key: entity, value: kinds)
                  in request.countsByChange.entries)
                for (final MapEntry(key: kind, value: count) in kinds.entries)
                  Text(
                    l.settings_agentAccess_confirm_count(
                      '${_verb(l, kind)} \u00b7 '
                      '${changeLogTableLabel(l, entityTables[entity] ?? entity)}',
                      count,
                    ),
                    style: kind == ChangeKind.delete.name
                        ? TextStyle(color: theme.colorScheme.error)
                        : null,
                  ),
              const SizedBox(height: 8),
              for (final MapEntry(:key, :value)
                  in request.countsByDiver.entries)
                Text(
                  l.settings_agentAccess_confirm_count(diverName(key), value),
                ),
              for (final MapEntry(:key, :value)
                  in request.linkedDivesByDiver.entries)
                Text(
                  l.settings_agentAccess_confirm_linkedDives(
                    diverName(key),
                    value,
                  ),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              for (final MapEntry(:key, :value) in _alsoDeleted.entries)
                Text(
                  l.settings_agentAccess_confirm_alsoDeletes(
                    changeLogTableLabel(l, key),
                    value,
                  ),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              for (final MapEntry(:key, :value) in _alsoUnlinked.entries)
                Text(
                  l.settings_agentAccess_confirm_alsoUnlinks(
                    changeLogTableLabel(l, key),
                    value,
                  ),
                ),
              for (final MapEntry(:key, :value) in _moved.entries)
                Text(
                  l.settings_agentAccess_confirm_moves(
                    changeLogTableLabel(l, key),
                    value,
                  ),
                ),
              for (final MapEntry(:key, :value) in _alsoAdded.entries)
                Text(
                  l.settings_agentAccess_confirm_alsoAdds(
                    changeLogTableLabel(l, key),
                    value,
                  ),
                ),
              for (final MapEntry(:key, :value) in _alsoChanged.entries)
                Text(
                  l.settings_agentAccess_confirm_alsoChanges(
                    changeLogTableLabel(l, key),
                    value,
                  ),
                ),
              ExpansionTile(
                key: detailsKey,
                tilePadding: EdgeInsets.zero,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                expandedAlignment: AlignmentDirectional.centerStart,
                title: Text(l.settings_agentAccess_confirm_details),
                children: [
                  for (final item in request.items)
                    _PlanItemRow(
                      item: item,
                      units: units,
                      kind: changeLogTableLabel(
                        l,
                        entityTables[item.entity] ?? item.entity,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: denyKey,
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l.settings_agentAccess_confirm_deny),
        ),
        _AllowButton(label: l.settings_agentAccess_confirm_allow),
      ],
    );
  }

  /// Records deleted alongside the plan's own deletes, by table.
  Map<String, int> get _alsoDeleted => _sum((reach) => reach.records);

  /// Records that lose a link to the plan's own deletes, by table.
  Map<String, int> get _alsoUnlinked => _sum((reach) => reach.unlinked);

  /// Links the plan's merges move to the records they merge into, by table.
  Map<String, int> get _moved => _sum((reach) => reach.moved);

  /// Rows the plan's creates add alongside their records, by table.
  Map<String, int> get _alsoAdded => _sumItems((item) => item.alsoCreates);

  /// Rows of other records the plan's updates rewrite, by table.
  Map<String, int> get _alsoChanged => _sumItems((item) => item.alsoChanges);

  Map<String, int> _sum(Map<String, int> Function(DeleteReach) counted) =>
      _sumItems((item) => counted(item.reach));

  Map<String, int> _sumItems(Map<String, int> Function(PlanItem) counted) {
    final counts = <String, int>{};
    for (final item in request.items) {
      for (final MapEntry(:key, :value) in counted(item).entries) {
        counts.update(key, (n) => n + value, ifAbsent: () => value);
      }
    }
    return counts;
  }

  String _clientLine(AppLocalizations l) => switch (request.clientName) {
    final client? when client.trim().isNotEmpty =>
      l.settings_agentAccess_confirm_client(client),
    _ => l.settings_agentAccess_confirm_unknownClient,
  };
}

/// Allow, live only once [kAgentWriteAllowDelay] has passed. Deny needs no
/// wait: answering no by accident changes nothing.
class _AllowButton extends StatefulWidget {
  const _AllowButton({required this.label});

  final String label;

  @override
  State<_AllowButton> createState() => _AllowButtonState();
}

class _AllowButtonState extends State<_AllowButton> {
  var _armed = false;
  late final Timer _arm;

  @override
  void initState() {
    super.initState();
    _arm = Timer(kAgentWriteAllowDelay, () {
      if (mounted) setState(() => _armed = true);
    });
  }

  @override
  void dispose() {
    _arm.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FilledButton(
    key: AgentWriteConfirmDialog.allowKey,
    onPressed: _armed ? () => Navigator.of(context).pop(true) : null,
    child: Text(widget.label),
  );
}

String _verb(AppLocalizations l, String kind) => switch (kind) {
  'create' => l.settings_agentAccess_confirm_create,
  'delete' => l.settings_agentAccess_confirm_delete,
  _ => l.settings_agentAccess_confirm_update,
};

class _PlanItemRow extends StatelessWidget {
  const _PlanItemRow({
    required this.item,
    required this.units,
    required this.kind,
  });

  final PlanItem item;
  final UnitFormatter units;

  /// What this kind of record is called, for one with no title: a diver
  /// reads "Weight", not an id.
  final String kind;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final verb = _verb(l, item.kind.name);
    // Titles and reference names are the stored ones, English for a
    // built-in species; show its catalog translation while it still has that
    // name (issue #656). Only a catalog slug can match, so this is safe on
    // any record's id.
    final speciesId = switch (item.entity) {
      'species' => item.id,
      'sightings' || 'species_covers' => item.context['species_id'] as String?,
      _ => null,
    };
    final title = item.title;
    final name = title == null
        ? kind
        : speciesId == null
        ? title
        : localizedSpeciesName(l, speciesId, title);
    final mergeInto = item.mergeInto;
    final mergeTitle = item.mergeTitle;
    final mergeName = mergeInto == null || mergeTitle == null
        ? mergeTitle
        : localizedSpeciesName(l, mergeInto, mergeTitle);
    final date = item.date;
    // A child names the record it is on, a tank its dive.
    final where = [
      ?item.parentTitle,
      if (date != null) units.formatDateTime(DateTime.parse(date), l10n: l),
    ].join(' \u00b7 ');
    String named(String id) => switch (item.names[id]) {
      final name? => localizedSpeciesName(l, id, name),
      null => id,
    };
    // A cylinder's size reads by its working pressure: the one the plan
    // sets, else the one the tank holds.
    final pressureChange = item.fields['working_pressure_bar'];
    final storedPressure = item.context['working_pressure_bar'] as num?;
    final oldPressure = pressureChange == null
        ? storedPressure
        : pressureChange.oldValue as num?;
    final newPressure = pressureChange == null
        ? storedPressure
        : pressureChange.newValue as num?;
    // A reference reads by the name of what it points at, and so does each
    // one in a list of ids. Another list may hold a word that is also an id,
    // as shore is both an entry method and a dive type.
    String shown(String key, Object? value, num? pressure) => switch (value) {
      final String id when item.names.containsKey(id) => named(id),
      final List<Object?> ids
          when key.endsWith('_ids') && ids.any(item.names.containsKey) =>
        ids.map((id) => shown(key, id, pressure)).join(', '),
      _ => agentValueText(l, units, key, value, workingPressureBar: pressure),
    };
    // A new record had nothing, whatever null says on one that exists.
    bool startsFromNone(FieldChange change) =>
        item.kind == ChangeKind.create && change.oldValue == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$verb: $name',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (where.isNotEmpty) Text(where, style: theme.textTheme.bodySmall),
          if (mergeInto case final into?)
            Text(
              l.settings_agentAccess_confirm_merge(mergeName ?? into),
              style: theme.textTheme.bodySmall,
            ),
          for (final MapEntry(:key, :value) in item.reach.moved.entries)
            Text(
              l.settings_agentAccess_confirm_moves(
                changeLogTableLabel(l, key),
                value,
              ),
              style: theme.textTheme.bodySmall,
            ),
          for (final MapEntry(:key, :value) in item.alsoCreates.entries)
            Text(
              l.settings_agentAccess_confirm_alsoAdds(
                changeLogTableLabel(l, key),
                value,
              ),
              style: theme.textTheme.bodySmall,
            ),
          for (final MapEntry(:key, :value) in item.alsoChanges.entries)
            Text(
              l.settings_agentAccess_confirm_alsoChanges(
                changeLogTableLabel(l, key),
                value,
              ),
              style: theme.textTheme.bodySmall,
            ),
          for (final MapEntry(:key, :value) in item.fields.entries)
            Text(
              '$key: ${startsFromNone(value) ? l.settings_agentAccess_confirm_none : shown(key, value.oldValue, oldPressure)} '
              '→ ${shown(key, value.newValue, newPressure)}',
              style: theme.textTheme.bodySmall,
            ),
          for (final MapEntry(:key, :value) in item.relations.entries)
            Text(
              '$key: ${[for (final id in value.add) '+${named(id)}', for (final id in value.remove) '-${named(id)}'].join(', ')}',
              style: theme.textTheme.bodySmall,
            ),
          for (final key in {
            ...item.indirectRelations.keys,
            ...item.indirectLost.keys,
          })
            Text(
              '$key: ${[for (final id in item.indirectRelations[key] ?? const <String>{}) '+${named(id)}', for (final id in item.indirectLost[key] ?? const <String>{}) '-${named(id)}'].join(', ')}',
              style: theme.textTheme.bodySmall,
            ),
          for (final MapEntry(:key, :value) in item.reach.parts.entries)
            Text(
              l.settings_agentAccess_confirm_alsoDeletes(
                changeLogTableLabel(l, key),
                value,
              ),
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

/// What null says where it stands for a default, worded as the editors word
/// it: a site follows its types, a card's currency setting its rule.
String _unsetText(AppLocalizations l, String key) => switch (key) {
  'dive_type_ids' => l.diveSites_diveTypesUseDefaults,
  'counted_dive_type_ids' ||
  'counted_dive_modes' => l.certifications_currency_mappingDialog_reset,
  _ => l.settings_agentAccess_confirm_none,
};

/// What a list with nothing in it says: none, or any where the list only
/// narrows what a currency rule or a service type applies to.
String _emptyListText(AppLocalizations l, String key) => switch (key) {
  'dive_type_ids' => l.diveSites_diveTypesNoneFromSite,
  'agencies' ||
  'levels' ||
  'applicable_types' ||
  'counted_dive_type_ids' ||
  'counted_dive_modes' => l.media_library_filter_any,
  _ => l.settings_agentAccess_confirm_none,
};

/// A plan value in the diver's units. A key names its metric unit, as every
/// document does.
String agentValueText(
  AppLocalizations l,
  UnitFormatter units,
  String key,
  Object? value, {
  num? workingPressureBar,
}) {
  if (value == null) return _unsetText(l, key);
  if (value is List && value.isEmpty) return _emptyListText(l, key);
  // A list written whole, such as a preset's entries: each item reads as it
  // would alone, and each value of an object by its own key.
  if (value is List) {
    return value
        .map(
          (item) => agentValueText(
            l,
            units,
            key,
            item,
            workingPressureBar: workingPressureBar,
          ),
        )
        .join(value.any((item) => item is Map) ? '; ' : ', ');
  }
  if (value is Map) {
    final pressure = value['working_pressure_bar'] as num?;
    return [
      for (final MapEntry(:key, :value) in value.entries)
        if (value != null && value != '')
          '$key: ${agentValueText(l, units, '$key', value, workingPressureBar: pressure)}',
    ].join(', ');
  }
  // A time into the dive, such as a switch's or an annotation's.
  if (key.endsWith('_s') && value is int) return formatMinutesSeconds(value);
  if (value is num) {
    final number = value.toDouble();
    // Ahead of the other metres: an altitude has a unit of its own.
    if (key == 'altitude_m') return units.formatAltitude(number);
    if (key.endsWith('_m')) return units.formatDepth(number);
    if (key.endsWith('_c')) return units.formatTemperature(number);
    if (key.endsWith('_bar')) return units.formatPressure(number);
    if (key.endsWith('_kg')) return units.formatWeight(number);
    // A cylinder's size, which imperial divers know by its gas capacity.
    if (key == 'volume_l') {
      return units.formatTankVolume(number, workingPressureBar?.toDouble());
    }
    if (key.endsWith('_fraction')) {
      return formatGasPercent(gasPercentOfFraction(number));
    }
  }
  if ((key == 'date_time' || key.endsWith('_time')) && value is String) {
    return units.formatDateTime(DateTime.parse(value), l10n: l);
  }
  return '$value';
}
