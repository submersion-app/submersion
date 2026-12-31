part of 'equipment_detail_page.dart';

/// From this inner width the header card shows its usage figures beside the
/// name (issue #6209); narrower, under it.
const double _headerFiguresBesideMinWidth = 720;

/// The most of the header's width the figures take beside the name.
const double _headerFiguresMaxShare = 0.6;

/// The gear item page's read sections, each a card that the editing host
/// frames (issue #4527, phase 3, plan 6).
extension _EquipmentDetailSections on _EquipmentDetailContent {
  /// The item's tags under its name: the sitting's while it holds them.
  Widget _headerTagChips() {
    final session = host.maybeEditController?.session;
    if (session == null) return EquipmentTagChips(equipmentId: equipmentId);
    return ListenableBuilder(
      listenable: gearItemTagsList.changes(session),
      builder: (context, _) => EquipmentTagChips(
        equipmentId: equipmentId,
        tags: gearItemTagsList.current(session),
      ),
    );
  }

  Widget _buildHeaderSection(
    BuildContext context,
    EquipmentItem equipment,
    bool isServiceOverdue,
    RollupClock? headerClock,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: LayoutBuilder(
          builder: (context, constraints) => _buildHeaderContent(
            context,
            equipment,
            isServiceOverdue,
            headerClock,
            width: constraints.maxWidth,
          ),
        ),
      ),
    );
  }

  /// The header card's content at [width]: the usage figures (issue #6209)
  /// beside the name where there is room, under it where there is not.
  Widget _buildHeaderContent(
    BuildContext context,
    EquipmentItem equipment,
    bool isServiceOverdue,
    RollupClock? headerClock, {
    required double width,
  }) {
    final beside = width >= _headerFiguresBesideMinWidth;
    // An item not yet stored has been on no dive.
    final figures = _creating
        ? null
        : EquipmentHeaderFigures(
            equipment: equipment,
            // Worked out from the dives: faded while unlocked, with room
            // inside the fade for its word, which straddles the top edge.
            frame: (tiles) => _calculated(
              Padding(
                padding: beside
                    ? const EdgeInsets.symmetric(vertical: Spacing.s8)
                    : const EdgeInsets.only(top: Spacing.s8),
                child: tiles,
              ),
            ),
            padding: beside
                ? const EdgeInsetsDirectional.only(start: Spacing.s24)
                : const EdgeInsets.only(top: Spacing.s8),
          );
    return Column(
      children: [
        Row(
          children: [
            // The chosen cover photo, else the type icon (#3355).
            EquipmentAvatar(
              item: equipment,
              radius: 32,
              iconSize: 32,
              backgroundColor: isServiceOverdue
                  ? StatusColors.of(context).alert.container
                  : Theme.of(context).colorScheme.tertiaryContainer,
              iconColor: isServiceOverdue
                  ? StatusColors.of(context).alert.onContainer
                  : Theme.of(context).colorScheme.onTertiaryContainer,
            ),
            const SizedBox(width: Spacing.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          equipment.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      RecordCardPencil(
                        cardTitle: GearItemCardId.header.localizedDisplayName(
                          context.l10n,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    equipment.type.localizedName(context.l10n),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  // Why the item is out of the kit (#2025). The purchase
                  // of wishlist gear is made in the header block's
                  // editor.
                  EquipmentHeaderStatus(item: equipment),
                  // Tags (issue #1942), under the name and type: the
                  // sitting's while unlocked.
                  _headerTagChips(),
                ],
              ),
            ),
            // A share of the row at most, so a long name keeps its room:
            // enough for four ordinary figures on one line where the header
            // is at its narrowest for this.
            if (beside)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: width * _headerFiguresMaxShare,
                ),
                child: figures,
              ),
          ],
        ),
        if (!beside && figures != null)
          Align(alignment: AlignmentDirectional.centerStart, child: figures),
        if (headerClock case final clock?) ...[
          const SizedBox(height: Spacing.s16),
          // Worked out from the clocks: faded while unlocked.
          _calculated(_ServiceBanner(clock: clock, subjectId: equipment.id)),
        ],
      ],
    );
  }

  Widget _buildNotesSection(BuildContext context, EquipmentItem equipment) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.notes,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.equipment_detail_notesTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                RecordCardPencil(
                  cardTitle: context.l10n.equipment_detail_notesTitle,
                ),
              ],
            ),
            const SizedBox(height: 8),
            MarkdownNotesView(equipment.notes),
          ],
        ),
      ),
    );
  }

  /// One purchase-record row. A `url` attribute whose stored text resolves
  /// to an http(s) link becomes tappable; anything else (including a value
  /// [parseWebLink] rejects) renders as plain text, so a garbled link is
  /// still visible and editable rather than silently dropped.
  Widget _buildPurchaseAttributeRow(
    BuildContext context,
    WidgetRef ref,
    EquipmentAttributeDef def,
    EquipmentAttribute attr,
    UnitFormatter units,
  ) {
    final label = attributeLabel(context.l10n, def.key);
    if (def.kind == AttributeKind.url) {
      final link = parseWebLink(attr.valueText);
      if (link != null) {
        return _buildLinkRow(context, ref, label, attr.valueText!, link);
      }
    }
    return _buildDetailRow(
      context,
      label,
      formatAttributeValue(attr, def, units, context.l10n),
    );
  }

  /// The row naming who sold the item, or who bought it (issue #6254), or
  /// null when the item records none. A buddy or dive
  /// centre this profile can open is a link to it; a typed name, or a link
  /// to another profile's buddy, is plain text.
  Widget? _buildContactRow(
    BuildContext context,
    WidgetRef ref,
    EquipmentItem equipment,
    GearContactRole role,
  ) {
    final contact = resolveEquipmentSeller(
      equipment,
      role: role,
      buddies: {
        for (final b in ref.watch(allBuddiesProvider).value ?? const [])
          b.id: b,
      },
      centers: {
        for (final c in ref.watch(allDiveCentersProvider).value ?? const [])
          c.id: c,
      },
    );
    if (contact == null) return null;
    final label = attributeLabel(context.l10n, role.attrKey);
    final route = switch (contact.kind) {
      EquipmentSellerKind.buddy => '/buddies/${contact.id}',
      EquipmentSellerKind.diveCenter => '/dive-centers/${contact.id}',
      EquipmentSellerKind.typed => null,
    };
    if (route == null) return _buildDetailRow(context, label, contact.name);
    final theme = Theme.of(context);
    return DetailRow(
      label: label,
      value: InkWell(
        key: ValueKey('equipment-detail-${role.name}-link'),
        onTap: () => context.push(route),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              contact.kind == EquipmentSellerKind.buddy
                  ? Icons.person_outline
                  : Icons.storefront_outlined,
              size: 16,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                contact.name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// [_buildDetailRow] with the value rendered as a tappable link.
  Widget _buildLinkRow(
    BuildContext context,
    WidgetRef ref,
    String label,
    String value,
    Uri link,
  ) {
    final theme = Theme.of(context);
    return DetailRow(
      label: label,
      value: InkWell(
        key: const ValueKey('equipment-detail-web-link'),
        onTap: () => launchEquipmentWebLink(
          context,
          link,
          launch: ref.read(equipmentWebLinkLaunchProvider),
        ),
        child: Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.primary,
            decoration: TextDecoration.underline,
            decorationColor: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }

  /// The item's colour: its label, then a swatch and the colour's name.
  Widget _buildColorRow(BuildContext context, String code) {
    final theme = Theme.of(context);
    return DetailRow(
      label: attributeLabel(context.l10n, EquipmentAttrKeys.color),
      value: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            key: const ValueKey('detail-color-swatch'),
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: TagColors.fromHex(code),
              shape: BoxShape.circle,
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              equipmentColorName(context.l10n, code),
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }

  /// Moves the set's own first-stage values to [stages], once the diver has
  /// settled what to keep where the two differ: starts editing if the page
  /// is locked, opens Details and holds the change for Save. Dismissing the
  /// question leaves the page as it was.
  Future<void> _moveToFirstStage(
    BuildContext context,
    List<EquipmentItem> stages,
  ) async {
    final targets = await chooseFirstStageMove(
      context,
      set: equipment,
      stages: stages,
    );
    if (targets == null || !host.mounted) return;
    final controller = host.editController..unlock(equipment);
    final session = controller.session;
    if (session == null) return;
    holdFirstStageMove(session, targets);
    controller.openCard(GearItemCardId.details.name, focus: false);
  }

  /// A curated spec's row. A value the diver took as an estimate from a
  /// similar catalogue model (issue #5145) reads "about", with the model
  /// it came from beneath, until they type their own.
  Widget _buildSpecRow(
    BuildContext context,
    WidgetRef ref,
    EquipmentItem equipment,
    EquipmentAttributeDef def,
    EquipmentAttribute attr,
    UnitFormatter units,
  ) {
    final l10n = context.l10n;
    final shown = formatAttributeValue(
      attr,
      def,
      units,
      l10n,
      workingPressureBar: equipment.workingPressureBar,
    );
    final estimate = equipment.catalogueAnswers.estimateFor(
      def.key,
      attr.valueNum,
    );
    if (estimate == null) {
      return _buildDetailRow(context, attributeLabel(l10n, def.key), shown);
    }
    final theme = Theme.of(context);
    final source = switch (ref
        .watch(equipmentCatalogueProvider)
        .value
        ?.byId(estimate.from)) {
      final record? => gearEstimateModelName(record),
      null => estimate.from,
    };
    return DetailRow(
      label: attributeLabel(l10n, def.key),
      value: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.equipment_estimate_about(shown),
            style: theme.textTheme.bodyMedium,
          ),
          Text(
            l10n.equipment_estimate_source(source),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// Long values (e.g. free-text custom fields) wrap within the value
  /// column instead of overflowing the row.
  Widget _buildDetailRow(
    BuildContext context,
    String label,
    String value, {
    bool copyable = false,
  }) {
    return DetailRow.text(
      label: label,
      value: value,
      valueStyle: Theme.of(context).textTheme.bodyMedium,
      copyable: copyable,
    );
  }
}

/// The header's service banner: which service is due, on which part, and
/// when, in the swatch of its own severity (red overdue, amber due soon).
/// It used to say only "Service is overdue!", which named neither (#2260).
///
/// The text takes the swatch's onContainer rather than the indicator's
/// accent: the banner fills itself with the container colour, and an accent
/// laid on its own container does not read.
class _ServiceBanner extends StatelessWidget {
  final RollupClock clock;
  final String subjectId;

  const _ServiceBanner({required this.clock, required this.subjectId});

  @override
  Widget build(BuildContext context) {
    final colors = StatusColors.of(context);
    final swatch =
        serviceSeveritySwatch(colors, clock.status.severity) ?? colors.alert;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: swatch.container,
        border: Border.all(color: swatch.outline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.warning, color: swatch.onContainer),
          const SizedBox(width: 8),
          Expanded(
            child: ServiceStatusIndicator(
              clock: clock,
              subjectId: subjectId,
              density: ServiceIndicatorDensity.full,
              color: swatch.onContainer,
            ),
          ),
        ],
      ),
    );
  }
}
