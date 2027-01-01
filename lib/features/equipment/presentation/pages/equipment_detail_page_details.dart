part of 'equipment_detail_page.dart';

/// The gear item page's Details card (issue #6209): what the item is, in
/// named groups that sit side by side where the card is wide. How much it
/// has been used is in the header (`EquipmentHeaderFigures`).
extension _EquipmentDetailDetails on _EquipmentDetailContent {
  Widget _buildDetailsSection(
    BuildContext context,
    WidgetRef ref,
    EquipmentItem equipment,
    UnitFormatter units,
  ) {
    final l10n = context.l10n;
    // The item this one is installed in. A parent id naming nothing (a
    // parent row that never arrived) resolves to null and shows no row. Gear
    // not owned (#3326) keeps what it holds about being bought and owned,
    // shown again once it is the diver's, and about being fitted while it is
    // not kept with their own gear.
    final parentId = equipment.isRental && equipment.isOutsideKit
        ? null
        : equipment.parentEquipmentId;
    final installedIn = parentId == null
        ? null
        : ref.watch(equipmentItemProvider(parentId)).value;
    // Built here, in the page's own build: the seller and buyer rows watch
    // the buddies and dive centres.
    final about = _aboutRows(context, equipment, units, installedIn);
    final purchase = _purchaseRows(context, ref, equipment, units);
    final sale = _saleRows(context, ref, equipment, units);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.equipment_detail_detailsTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                RecordCardPencil(cardTitle: l10n.equipment_detail_detailsTitle),
              ],
            ),
            const Divider(),
            // Around every group: whether there is a specification to show
            // waits on a regulator's first stages (issue #5807).
            FirstStagesBuilder(
              item: equipment,
              session: _session,
              builder: (context, stages) {
                final specification = _specificationRows(
                  context,
                  ref,
                  equipment,
                  units,
                  stages: stages,
                  showsInstallAge: InstalledInRow.showsInstallAge(
                    equipment,
                    installedIn,
                  ),
                );
                return DetailGroupColumns(
                  groups: [
                    DetailGroup(
                      title: l10n.equipment_detail_groupAbout,
                      rows: about,
                    ),
                    if (specification.isNotEmpty)
                      DetailGroup(
                        title: l10n.equipment_detail_groupSpecification,
                        rows: specification,
                      ),
                    if (purchase.isNotEmpty)
                      DetailGroup(
                        title: l10n.equipment_detail_groupPurchase,
                        rows: purchase,
                      ),
                    if (sale.isNotEmpty)
                      DetailGroup(
                        title: l10n.equipment_detail_groupSale,
                        rows: sale,
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// What the item is and whose: never empty, since every item has a
  /// status.
  List<Widget> _aboutRows(
    BuildContext context,
    EquipmentItem equipment,
    UnitFormatter units,
    EquipmentItem? installedIn,
  ) {
    final l10n = context.l10n;
    final notOwned = equipment.isRental;
    return [
      _buildDetailRow(
        context,
        l10n.equipment_detail_statusLabel,
        // As the repository counts it, so a legacy row retired by
        // is_active alone agrees with the Retired on row below.
        equipment.effectiveStatus.localizedName(l10n),
      ),
      if (notOwned)
        if (equipment.borrowedFrom case final from?)
          _buildDetailRow(context, l10n.attrLabel_borrowed_from, from),
      // When a retired or lost item left (issue #5588); the day one sold is
      // with the rest of its sale.
      if (equipment.hasEndedOwnership && !equipment.isSold)
        if (ownershipEndLabel(l10n, equipment.effectiveStatus)
            case final label?)
          if (equipment.ownershipEndDate case final end?)
            _buildDetailRow(context, label, units.formatDate(end)),
      if (installedIn != null)
        InstalledInRow(part: equipment, host: installedIn, units: units),
      // Sharing is chosen in the Details editor; closed, the card shows
      // what the sitting holds.
      EquipmentSharingRow(
        equipment: equipment,
        shown: host.maybeEditController?.session,
      ),
      if (equipment.brand case final brand?)
        _buildDetailRow(context, l10n.equipment_detail_brandLabel, brand),
      if (equipment.model case final model?)
        _buildDetailRow(context, l10n.equipment_detail_modelLabel, model),
      if (!notOwned)
        if (equipment.serialNumber case final serial?)
          _buildDetailRow(
            context,
            l10n.equipment_detail_serialNumberLabel,
            serial,
            copyable: true,
          ),
    ];
  }

  /// The physical item: curated specs in catalog order, a regulator set's
  /// first-stage values from its first stages (issue #5807), its colour,
  /// where it sits on the figure, and the diver's own fields. The purchase
  /// group is held back to the purchase rows, and the install date to the
  /// installed-in row while it shows one.
  ///
  /// [stages] are the first stages a regulator is assembled from, null
  /// while they are being read. With any, the first-stage values are
  /// theirs, in blocks after the item's own.
  List<Widget> _specificationRows(
    BuildContext context,
    WidgetRef ref,
    EquipmentItem equipment,
    UnitFormatter units, {
    required List<EquipmentItem>? stages,
    required bool showsInstallAge,
  }) => [
    for (final def
        in EquipmentAttributeCatalog.attributesFor(equipment.type).where(
          (d) =>
              d.group == AttributeGroup.spec &&
              !(showsInstallAge && d.key == EquipmentAttrKeys.installedDate) &&
              !((stages == null || stages.isNotEmpty) &&
                  kFirstStageSpecKeys.contains(d.key)) &&
              // A DIN thread only under a DIN connection (#5808).
              attributeDependencyMet(d, equipment.attrText),
        ))
      if (equipment.attributes.firstWhereOrNull(
            (a) => !a.isCustom && a.key == def.key,
          )
          case final attr? when attr.hasValue)
        _buildSpecRow(context, ref, equipment, def, attr, units),
    if (stages != null && stages.isNotEmpty)
      FirstStageSpecsSection(
        set: equipment,
        stages: stages,
        units: units,
        onMove: () => _moveToFirstStage(context, stages),
      ),
    // The item's colour (issue #2326): its own row with a swatch, only when
    // the stored value is a colour code and the type has a colour. On a
    // type without one it shows as a custom field (issue #2520), the way
    // the Details editor keeps it.
    if (EquipmentAttributeCatalog.hasColor(equipment.type))
      if (normalizeEquipmentColor(equipment.attrText(EquipmentAttrKeys.color))
          case final code?)
        _buildColorRow(context, code),
    // Where the diver moved it on the figure (issue #4493), while the item
    // still has artwork for that spot.
    if (figurePositionLabelOf(context.l10n, equipment) case final shown?)
      _buildDetailRow(
        context,
        attributeLabel(context.l10n, EquipmentAttrKeys.figurePosition),
        shown,
      ),
    for (final attr
        in keepStrayColorAsCustom(
            equipment.type,
            equipment.attributes,
          ).where((a) => a.isCustom).toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)))
      if (attr.hasValue)
        _buildDetailRow(context, attr.key, attr.valueText ?? ''),
  ];

  /// What it cost and where it came from. Gear the diver does not own
  /// (issues #3326, #5838) was never bought: purchase values stored before
  /// are kept, not shown.
  List<Widget> _purchaseRows(
    BuildContext context,
    WidgetRef ref,
    EquipmentItem equipment,
    UnitFormatter units,
  ) {
    if (equipment.isRental) return const [];
    final l10n = context.l10n;
    return [
      if (equipment.purchaseDate case final date?)
        _buildDetailRow(
          context,
          l10n.equipment_detail_purchaseDateLabel,
          units.formatDate(date),
        ),
      if (equipment.purchasePrice case final price?)
        _buildDetailRow(
          context,
          // Wishlist gear (#2025) has a price to pay, not one paid.
          equipment.isWanted
              ? l10n.equipment_edit_expectedPriceLabel
              : l10n.equipment_detail_purchasePriceLabel,
          formatMoney(price, equipment.purchaseCurrency),
        ),
      // Purchase record (issue #1517): the receipt trail, shown with the
      // date and price rather than among the physical specs.
      for (final def in EquipmentAttributeCatalog.purchase)
        // Who sold it: a buddy or centre to open, or a typed name (issue
        // #5140).
        if (def.key == EquipmentAttrKeys.retailer)
          ?_buildContactRow(context, ref, equipment, GearContactRole.seller)
        else if (equipment.attributes.firstWhereOrNull(
              (a) => !a.isCustom && a.key == def.key,
            )
            case final attr? when attr.hasValue)
          _buildPurchaseAttributeRow(context, ref, def, attr, units),
    ];
  }

  /// When a Sold item sold, for how much and to whom (issue #6254). A price
  /// of zero is shown: the gear was given away.
  List<Widget> _saleRows(
    BuildContext context,
    WidgetRef ref,
    EquipmentItem equipment,
    UnitFormatter units,
  ) {
    if (!equipment.isSold) return const [];
    final l10n = context.l10n;
    return [
      if (equipment.ownershipEndDate case final end?)
        _buildDetailRow(
          context,
          l10n.equipment_ownershipEnd_soldOnLabel,
          units.formatDate(end),
        ),
      if (equipment.salePrice case final price?)
        _buildDetailRow(
          context,
          l10n.equipment_edit_salePriceLabel,
          formatMoney(
            price,
            equipment.saleCurrency ?? equipment.purchaseCurrency,
          ),
        ),
      ?_buildContactRow(context, ref, equipment, GearContactRole.buyer),
    ];
  }
}
