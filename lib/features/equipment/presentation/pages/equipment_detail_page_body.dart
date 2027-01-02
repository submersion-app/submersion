part of 'equipment_detail_page.dart';

/// The gap above every section of the page.
const _sectionGap = SizedBox(height: Spacing.s24);

/// The page's body: the pinned header, then the sections the diver shows, in
/// the diver's order (issue #4975), in one column or, on a wide page, a
/// main column and a side rail (issue #6209).
///
/// Every section brings its own top gap. The cards that hide themselves
/// after loading (a dive computer's controls, the condition findings and
/// trends, the linked files) keep theirs inside, so a hidden or empty card
/// leaves no gap behind. In the default order a narrow page is the layout
/// the page always had.
extension _EquipmentDetailBody on _EquipmentDetailContent {
  Widget _body(
    BuildContext context,
    WidgetRef ref,
    UnitFormatter units, {
    required Widget header,
  }) => SingleChildScrollView(
    controller: DetailScrollController.maybeOf(context),
    padding: const EdgeInsets.all(Spacing.s16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        // Built here, in the page's own build, and only arranged by width
        // below: a section reads its providers in an ordinary build pass.
        EquipmentDetailColumns(
          sections: [
            for (final id in _shownSections(ref))
              (id: id, widgets: _section(context, ref, id, units)),
          ],
        ),
        if (_hidesSections(ref))
          HiddenEquipmentSectionsLine(
            type: equipment.type,
            onShow: () => host._revealHidden(equipment.type),
          ),
      ],
    ),
  );

  /// The sections this item's page builds, in the diver's order: the ones
  /// that belong on the item and are switched on, and a switched-off one
  /// with a card the sitting has open or brought in from the strip.
  List<EquipmentDetailSectionId> _shownSections(WidgetRef ref) {
    final sections = ref.watch(
      equipmentDetailSectionsForTypeProvider(equipment.type),
    );
    final multipleDivers = ref.watch(hasMultipleDiversProvider);
    return [
      for (final section in sections)
        if (equipmentDetailSectionApplies(
              section.id,
              equipment,
              creating: _creating,
              multipleDivers: multipleDivers,
            ) &&
            (section.visible ||
                _showsHidden(section.id) ||
                _revealed(ref) ||
                _warnsOfCondition(ref, section.id)))
          section.id,
    ];
  }

  /// Whether the diver asked this page to show what is hidden.
  bool _revealed(WidgetRef ref) => host._revealsHidden(ref, equipment.type);

  /// Whether [id] is the Condition section and the item has an active
  /// warning, which shows however the section is set.
  bool _warnsOfCondition(WidgetRef ref, EquipmentDetailSectionId id) =>
      id == EquipmentDetailSectionId.condition &&
      !_creating &&
      ref.watch(hasActiveConditionWarningProvider(equipmentId));

  /// Whether the page ends by saying that it hides sections. Only while it is
  /// locked: unlocked, the add strip offers the cards that can be edited, and
  /// the line is back after the sitting.
  bool _hidesSections(WidgetRef ref) {
    if (_creating || _session != null || _revealed(ref)) return false;
    final multipleDivers = ref.watch(hasMultipleDiversProvider);
    return ref
        .watch(equipmentDetailSectionsForTypeProvider(equipment.type))
        .any(
          (section) =>
              !section.visible &&
              equipmentDetailSectionApplies(
                section.id,
                equipment,
                creating: false,
                multipleDivers: multipleDivers,
              ) &&
              _hasContent(ref, section.id),
        );
  }

  /// Whether the hidden section [id] would add anything to the page. Most
  /// cards show an empty state; these draw nothing when they have nothing to
  /// say, and Show must not come up empty.
  bool _hasContent(WidgetRef ref, EquipmentDetailSectionId id) {
    switch (id) {
      case EquipmentDetailSectionId.notes:
        return equipment.notes.trim().isNotEmpty;
      case EquipmentDetailSectionId.manufacturer:
        final catalogueId = equipment.catalogueId;
        if (catalogueId == null) return false;
        final record = ref
            .watch(equipmentCatalogueProvider)
            .value
            ?.byId(catalogueId);
        return record != null && !record.links.isEmpty;
      case EquipmentDetailSectionId.linkedFiles:
        final files = ref.watch(mediaForEquipmentProvider(equipmentId));
        return files.hasError ||
            (files.value?.any((m) => !m.isGearPhoto) ?? false);
      case EquipmentDetailSectionId.condition:
        // The findings show already for a warning: then only a trend is
        // missing.
        if (!_warnsOfCondition(ref, id) &&
            hasVisibleConditionFindings(
              ref.watch(equipmentConditionProvider(equipmentId)).value,
              enabled: ref.watch(conditionEngineEnabledProvider),
              disabled: ref.watch(
                settingsProvider.select((s) => s.conditionDisabledRules),
              ),
            )) {
          return true;
        }
        return [
          null,
          if (equipment.type == EquipmentType.rebreather)
            ConditionTrendKind.scrubberMinutes,
        ].any(
          (kind) => switch (ref
              .watch(
                conditionTrendProvider((equipmentId: equipmentId, kind: kind)),
              )
              .value) {
            null => false,
            final trend => !trend.isEmpty,
          },
        );
      default:
        return true;
    }
  }

  /// Whether the diver has section [id] switched on for this type of gear,
  /// or asked this page to show what is hidden.
  bool _sectionVisible(WidgetRef ref, EquipmentDetailSectionId id) =>
      _revealed(ref) ||
      ref
          .watch(equipmentDetailSectionsForTypeProvider(equipment.type))
          .any((s) => s.id == id && s.visible);

  /// Whether the switched-off section [id] is shown all the same: its card
  /// is open, or was brought in from the strip, in the sitting.
  bool _showsHidden(EquipmentDetailSectionId id) {
    final card = equipmentDetailSectionCards[id];
    return card != null && _shows(card);
  }

  /// Section [id]'s widgets, its top gap first.
  List<Widget> _section(
    BuildContext context,
    WidgetRef ref,
    EquipmentDetailSectionId id,
    UnitFormatter units,
  ) => switch (id) {
    // The device's controls (issue #3676): this item is its one entry.
    // Brings its own top gap: it takes no room while it loads or fails.
    EquipmentDetailSectionId.diveComputer => [
      _framed(
        GearItemCardId.diveComputer,
        DiveComputerSection(equipmentId: equipmentId),
        topGap: Spacing.s24,
      ),
    ],
    EquipmentDetailSectionId.details => [
      _sectionGap,
      _framed(
        GearItemCardId.details,
        _buildDetailsSection(context, ref, equipment, units),
      ),
    ],
    // Calculated from the dives (issue #6093).
    EquipmentDetailSectionId.fills => [
      _sectionGap,
      _calculated(FillCardFillsCard(card: equipment)),
    ],
    // The manufacturer's pages from the equipment catalogue (issue #5118).
    // Brings its own top gap and fades only the card inside it, so it takes
    // no room, and shows no "Calculated" word, when it is hidden.
    EquipmentDetailSectionId.manufacturer => [
      GearManufacturerCard(item: equipment, frame: _calculated),
    ],
    // The firmware it runs and the catalogue's word on it (issue #5104).
    EquipmentDetailSectionId.firmware => [
      _sectionGap,
      _calculated(FirmwareCard(item: equipment)),
    ],
    EquipmentDetailSectionId.transmitter => [
      _sectionGap,
      TransmitterSection(equipmentId: equipmentId),
    ],
    EquipmentDetailSectionId.location => [
      _sectionGap,
      _framed(
        GearItemCardId.location,
        EquipmentLocationCard(equipment: equipment, shown: _session),
      ),
    ],
    // A cylinder's passport, or any other gear's tag (issue #2652).
    EquipmentDetailSectionId.passport => [
      _sectionGap,
      _calculated(
        equipment.type == EquipmentType.tank
            ? PassportEntryCard(equipment: equipment)
            : GearPassportEntryCard(equipment: equipment),
      ),
    ],
    // Twin set pairing (issue #4242). It hides as Worn as says, as the
    // sitting has it.
    EquipmentDetailSectionId.twinSet => [
      _sectionGap,
      _framed(
        GearItemCardId.twinSet,
        TwinSetCard(equipmentId: equipmentId, working: equipment),
      ),
    ],
    EquipmentDetailSectionId.serviceClocks => [
      _sectionGap,
      _framed(
        GearItemCardId.serviceClocks,
        ServiceClocksCard(
          equipmentId: equipmentId,
          customReminder: (
            enabled: equipment.customReminderEnabled,
            days: equipment.customReminderDays,
          ),
          shown: _session,
        ),
      ),
    ],
    EquipmentDetailSectionId.exposure => [
      _sectionGap,
      _calculated(ExposureCard(equipmentId: equipmentId)),
    ],
    // The findings and trend cards carry their own top gap and render
    // nothing when they have nothing to say, so the page never shows a
    // blank slot for a rule engine.
    // Switched off but brought in from the strip, only the findings come:
    // the trends are calculated, and a hidden calculated card is not built.
    EquipmentDetailSectionId.condition => [
      _framed(
        GearItemCardId.conditionFindings,
        ConditionFindingsCard(
          equipment: equipment,
          shownThoughHidden:
              !_sectionVisible(ref, id) &&
              !_showsHidden(id) &&
              _warnsOfCondition(ref, id),
        ),
        topGap: Spacing.s24,
      ),
      if (_sectionVisible(ref, id)) ...[
        _calculated(ConditionTrendCard(equipment: equipment)),
        if (equipment.type == EquipmentType.rebreather)
          _calculated(
            ConditionTrendCard(
              equipment: equipment,
              kind: ConditionTrendKind.scrubberMinutes,
            ),
          ),
      ],
    ],
    EquipmentDetailSectionId.childItems => [
      _sectionGap,
      ChildrenCard(equipment: equipment),
    ],
    // Reference photos of the item (issue #3355).
    EquipmentDetailSectionId.photos => [
      _sectionGap,
      _framed(
        GearItemCardId.photos,
        EquipmentPhotosSection(equipment: equipment, shown: _session),
      ),
    ],
    // Dive photos that show the item (issue #5046), apart from its
    // reference photos.
    EquipmentDetailSectionId.divePhotos => [
      _sectionGap,
      _framed(
        GearItemCardId.divePhotos,
        EquipmentDivePhotosSection(equipment: equipment, shown: _session),
      ),
    ],
    EquipmentDetailSectionId.observations => [
      _sectionGap,
      _framed(
        GearItemCardId.observations,
        ObservationsCard(equipment: equipment, shown: _session),
      ),
    ],
    EquipmentDetailSectionId.components => [
      _sectionGap,
      _framed(
        GearItemCardId.components,
        ComponentsCard(equipmentId: equipmentId),
      ),
    ],
    EquipmentDetailSectionId.unitConfigurations => [
      _sectionGap,
      UnitConfigurationsCard(equipmentId: equipmentId),
    ],
    // Brings its own top gap: it hides itself once every linked file has
    // moved into Documents.
    EquipmentDetailSectionId.linkedFiles => [
      _framed(
        GearItemCardId.legacyFiles,
        EquipmentDocumentsSection(
          equipmentId: equipmentId,
          onOpenDocument: (item) => DocumentOpenHelper.open(context, ref, item),
          shown: _session,
        ),
        topGap: Spacing.s24,
      ),
    ],
    // Who used it and every share (issue #2046).
    EquipmentDetailSectionId.sharingHistory => [
      _sectionGap,
      _calculated(EquipmentHistoryCard(equipmentId: equipmentId)),
    ],
    EquipmentDetailSectionId.serviceHistory => [
      _sectionGap,
      _framed(
        GearItemCardId.serviceHistory,
        ServiceHistorySection(equipmentId: equipmentId, shown: _session),
      ),
    ],
    // Notes of only spaces are empty, as the card counts them.
    EquipmentDetailSectionId.notes =>
      equipment.notes.trim().isNotEmpty || _shows(GearItemCardId.notes)
          ? [
              _sectionGap,
              _framed(
                GearItemCardId.notes,
                _buildNotesSection(context, equipment),
              ),
            ]
          : const [],
    EquipmentDetailSectionId.documents => [
      _sectionGap,
      _framed(
        GearItemCardId.documents,
        DocumentsSection<EquipmentItem>(
          owner: DocumentOwner(DocumentOwnerKind.equipment, equipmentId),
        ),
      ),
    ],
  };
}
