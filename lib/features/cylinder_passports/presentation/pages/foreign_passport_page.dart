import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_passport_repository.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_passport_payload.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_attribute_keys.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_dive_tank.dart';
import 'package:submersion/features/cylinder_passports/domain/services/passport_payload_codec.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/cylinder_passports/presentation/utils/fill_summary.dart';
import 'package:submersion/features/cylinder_passports/presentation/widgets/passport_usage_card.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(ForeignPassportPage);

/// Where a scanned tag the diver does not hold opens. The tag rides in the
/// query so the page survives a restart; its payload is public by design.
String foreignPassportLocation(CylinderPassportPayload tag) => Uri(
  path: '/equipment/tag',
  queryParameters: {'t': PassportPayloadCodec.httpsUrl(tag)},
).toString();

/// The tag a foreign passport route carried, or null when it is not one.
CylinderPassportPayload? foreignTagFromQuery(String? t) {
  if (t == null) return null;
  final decoded = PassportPayloadCodec.decode(t);
  return decoded is PassportDecoded ? decoded.payload : null;
}

/// A read-only passport built from a tag alone (spec section 9): what the
/// label said when it was written, for a cylinder that is not the diver's.
class ForeignPassportPage extends ConsumerStatefulWidget {
  const ForeignPassportPage({super.key, required this.tag});

  final CylinderPassportPayload? tag;

  @override
  ConsumerState<ForeignPassportPage> createState() =>
      _ForeignPassportPageState();
}

class _ForeignPassportPageState extends ConsumerState<ForeignPassportPage> {
  bool _busy = false;

  Future<void> _addToGear(CylinderPassportPayload tag) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      final item = await ref
          .read(passportAdoptionServiceProvider)
          .adopt(
            tag,
            diverId: diverId,
            fallbackName: l10n.passport_foreign_defaultName,
          );
      if (!mounted) return;
      router.pushReplacement('/equipment/${item.id}/passport');
    } on PassportIdInUse catch (e) {
      // The holder's name is a courtesy: if it cannot be read, name the id
      // rather than leave the button disabled with no message.
      String? holderName;
      try {
        holderName =
            (await ref
                    .read(equipmentRepositoryProvider)
                    .getEquipmentById(e.equipmentId))
                ?.name;
      } catch (lookupError, stackTrace) {
        _log.error(
          'Failed to read the cylinder holding a tag',
          error: lookupError,
          stackTrace: stackTrace,
        );
      }
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.passport_tag_linkInUse(holderName ?? e.equipmentId),
          ),
        ),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to add a scanned cylinder to gear',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.passport_foreign_addFailed)),
      );
    }
  }

  /// The page's actions (Use on a dive, Add to my gear).
  List<Widget> _actions(CylinderPassportPayload tag) => [
    FilledButton.icon(
      key: const Key('foreign_useOnDive'),
      icon: const Icon(Icons.scuba_diving),
      label: Text(context.l10n.passport_foreign_useOnDive),
      onPressed: () => context.push(
        '/dives/new',
        extra: DivePrefill(
          tank: tankFromPassport(tag, mix: tag.fill?.gasMix ?? const GasMix()),
        ),
      ),
    ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      key: const Key('foreign_addToGear'),
      icon: const Icon(Icons.add),
      label: Text(context.l10n.passport_foreign_addToGear),
      onPressed: _busy ? null : () => _addToGear(tag),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tag = widget.tag;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.passport_foreign_title)),
      body: tag == null
          ? Center(child: Text(l10n.passport_tag_linkInvalid))
          : _body(context, tag),
    );
  }

  Widget _body(BuildContext context, CylinderPassportPayload tag) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final rows = <(String, String)>[
      if (tag.volumeL != null)
        (
          attributeLabel(l10n, EquipmentAttrKeys.volumeL),
          // A tank's size: liters of water, or rated gas capacity in cuft.
          units.formatTankVolume(
            tag.volumeL,
            tag.workingPressureBar?.toDouble(),
          ),
        ),
      if (tag.workingPressureBar != null)
        (
          attributeLabel(l10n, EquipmentAttrKeys.workingPressureBar),
          units.formatPressure(tag.workingPressureBar!.toDouble()),
        ),
      if (tag.material case final m?)
        (
          attributeLabel(l10n, EquipmentAttrKeys.tankMaterial),
          attributeChoiceLabel(
            l10n,
            EquipmentAttrKeys.tankMaterial,
            tankMaterialChoiceKey(m),
          ),
        ),
      if (tag.valve case final v?)
        (
          attributeLabel(l10n, 'valve_type'),
          attributeChoiceLabel(l10n, 'valve_type', valveChoiceKey(v)),
        ),
      if (tag.lastHydro case final d?)
        (attributeLabel(l10n, 'last_hydro_test'), units.formatDate(d)),
      if (tag.lastVip case final d?)
        (attributeLabel(l10n, 'last_visual_inspection'), units.formatDate(d)),
    ];
    final hasDetails =
        rows.isNotEmpty || tag.name != null || tag.o2Clean || tag.fill != null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tag.name ?? l10n.passport_foreign_defaultName,
          style: theme.textTheme.headlineMedium,
        ),
        if (tag.serial case final serial?)
          Text(l10n.passport_foreign_serial(serial)),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(l10n.passport_foreign_notInGear),
          ),
        ),
        // A rental scanned again a season later: the diver's own history
        // with this physical cylinder (issue #2650).
        PassportUsageCard(
          passportId: tag.passportId,
          title: PassportUsageTitle.foreign,
          topGap: 8,
        ),
        if (tag.formatVersion > CylinderPassportPayload.currentFormatVersion)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(l10n.passport_scan_newerFormat),
          ),
        if (tag.writtenOn case final written?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l10n.passport_foreign_writtenOn(units.formatDate(written)),
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(label)),
                Text(
                  value,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        if (tag.o2Clean)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(l10n.passport_foreign_o2Clean),
          ),
        if (!hasDetails)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(l10n.passport_foreign_noDetails),
          ),
        // Shown, not stored: a buddy's or a rental's fill is not the
        // diver's history (spec section 11).
        if (tag.fill case final fill?)
          Card(
            margin: const EdgeInsets.only(top: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.passport_foreign_lastFill,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.passport_foreign_fillSummary(
                      fillSummary(l10n, fill.gasMix, fill.pressureBar, units),
                      units.formatDate(fill.filledAt.toLocal()),
                    ),
                  ),
                  if (fill.filledBy != null)
                    Text(l10n.passport_fill_station(fill.filledBy!)),
                  Text(
                    l10n.passport_fill_analyseBeforeDiving,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        if (offersLogbookChanges) ...[
          const SizedBox(height: 24),
          ..._actions(tag),
        ],
      ],
    );
  }
}
