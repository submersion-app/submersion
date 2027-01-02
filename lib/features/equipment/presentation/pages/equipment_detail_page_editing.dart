part of 'equipment_detail_page.dart';

/// The gear item page's use of the shared editing host (issue #4527, phase
/// 3, plan 6): its cards, the frames its sections sit in and its pane. How a
/// sitting on an item loads and saves is [GearItemSittingHost]'s.
mixin _EquipmentDetailPageEditing
    on
        ConsumerState<EquipmentDetailPage>,
        RecordEditHost<EquipmentDetailPage, EquipmentItem>,
        RecordOpenUnlocked<EquipmentDetailPage, EquipmentItem>,
        GearItemSittingHost<EquipmentDetailPage> {
  @override
  String get hostRecordId => widget.equipmentId;

  @override
  bool openUnlockedOf(EquipmentDetailPage widget) => widget.openUnlocked;

  @override
  VoidCallback? get onOpenedSittingEnded => widget.onSittingEnded;

  @override
  void initState() {
    super.initState();
    _tellDropSlot();
  }

  @override
  void didUpdateWidget(EquipmentDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.equipmentId != widget.equipmentId) _revealedFor = null;
    // The list's pane can hand this page another item.
    _tellDropSlot();
  }

  @override
  void onEditChanged() {
    _tellDropSlot();
    noteOpenedSittingEnded();
    super.onEditChanged();
  }

  @override
  void disposeEditing() {
    _tellDropSlot(gone: true);
    super.disposeEditing();
  }

  /// The hidden sections the diver asked this page to show, for as long as it
  /// is open, or null.
  String? _revealedFor;

  String _hiddenFor(List<EquipmentDetailSectionConfig> sections) => [
    for (final section in sections)
      if (!section.visible) section.id.name,
  ].sorted().join(',');

  /// Whether the page shows what is hidden for [type]. Only while that is what
  /// the diver asked for: a change to the choice shows on the page at once.
  bool _revealsHidden(WidgetRef ref, EquipmentType type) =>
      _revealedFor != null &&
      _revealedFor ==
          _hiddenFor(ref.watch(equipmentDetailSectionsForTypeProvider(type)));

  void _revealHidden(EquipmentType type) => setState(
    () => _revealedFor = _hiddenFor(
      ref.read(equipmentDetailSectionsForTypeProvider(type)),
    ),
  );

  /// Where a photo drop finds this page, read once so the page's entry can
  /// still be taken away once the page has gone.
  late final StateController<List<OpenGearSitting>> _dropSlot = ref.read(
    openGearSittingsProvider.notifier,
  );

  /// What this page last told [_dropSlot]: its item and its sitting.
  (String, EditSession<EquipmentItem>?)? _told;

  /// Tells a photo drop which item this page shows and its open sitting,
  /// or that the page has gone (issue #5374), as the dive page does. Every
  /// page keeps an entry, locked or not, so a locked page on top refuses a
  /// drop that an unlocked pane below on the same item would hold. Set
  /// after the frame's work, since a lock can come while the page is being
  /// built; a drop in between finds the ended sitting disposed and is
  /// refused.
  void _tellDropSlot({bool gone = false}) {
    final session = gone ? null : maybeEditController?.session;
    final id = session?.stored.id ?? hostRecordId;
    final told = gone ? null : (id, session);
    if (told == _told) return;
    _told = told;
    final slot = _dropSlot;
    final entry = gone
        ? null
        : OpenGearSitting(
            page: this,
            equipmentId: id,
            session: session,
            showPhotosCard: () =>
                maybeEditController?.showCard(GearItemCardId.photos.name),
          );
    Future.microtask(() {
      // The app (its provider scope) may have gone with the page.
      if (!slot.mounted) return;
      slot.state = withGearPage(slot.state, page: this, entry: entry);
    });
  }

  @override
  Iterable<EditCard<EquipmentItem>> get hostEditCards =>
      gearItemEditCards.values;

  /// In the list's pane, an item the list's view no longer shows (its
  /// status, its tags) is offered the view that does, as the form did.
  @override
  void onGearItemSaved(
    EditSession<EquipmentItem> session,
    EquipmentItem? after,
    ProviderContainer container,
  ) {
    if (after == null || !widget.embedded || !mounted) return;
    unawaited(
      offerViewRevealingSavedItem(
        messenger: ScaffoldMessenger.of(context),
        l10n: context.l10n,
        container: container,
        equipmentId: after.id,
        status: after.status,
      ),
    );
  }

  /// The cards the page leaves out, in the diver's section order: hidden by
  /// the diver (issue #4975), or optional and empty. One brought in from the
  /// strip stays on the page for the sitting.
  @override
  List<AddStripEntry> addStripEntries(EquipmentItem working) {
    final session = maybeEditController?.session;
    if (session == null) return const [];
    final sections = ref.watch(
      equipmentDetailSectionsForTypeProvider(working.type),
    );
    // What `isCreating` reads: that mixin is applied after this one, so its
    // getter is out of reach here.
    final creating = widget.newItem != null;
    // Shown although switched off: no card to bring in.
    final revealed = _revealsHidden(ref, working.type);
    bool warns(EquipmentDetailSectionId id) =>
        id == EquipmentDetailSectionId.condition &&
        !creating &&
        ref.watch(hasActiveConditionWarningProvider(working.id));
    return [
      for (final section in sections)
        if (equipmentDetailSectionCards[section.id] case final id?
            when !_showsWhileEmpty(id) &&
                equipmentDetailSectionApplies(
                  section.id,
                  working,
                  creating: creating,
                  // Watched only for the one section that depends on it:
                  // the sharing history has no card today, so the strip
                  // does not rebuild when a profile is added or removed.
                  multipleDivers:
                      section.id == EquipmentDetailSectionId.sharingHistory &&
                      ref.watch(hasMultipleDiversProvider),
                ) &&
                ((!section.visible && !revealed && !warns(section.id)) ||
                    (gearItemOptionalCards.contains(id) &&
                        gearItemEditCards[id]!.isEmpty(working))))
          AddStripEntry(
            cardId: id.name,
            // The name the diver switched it off by in Settings.
            label: section.id.localizedDisplayName(context.l10n),
            hidden: !section.visible,
            changed: session.changedCardIds.contains(id.name),
          ),
    ];
  }

  /// Whether [id] is shown though empty: open or brought in from the strip
  /// during the sitting.
  bool _showsWhileEmpty(GearItemCardId id) {
    final controller = maybeEditController;
    if (controller == null || !controller.isUnlocked) return false;
    return controller.openCardIds.contains(id.name) ||
        controller.addedCardIds.contains(id.name);
  }

  /// [child] as the card [id], framed for editing in place; [topGap] is the
  /// gap a card that places its own puts above itself.
  Widget _framed(GearItemCardId id, Widget child, {double topGap = 0}) =>
      RecordCardFrame<EquipmentItem>(
        card: gearItemEditCards[id]!,
        topGap: topGap,
        child: child,
      );
}

/// [child], a section the page calculates, faded and labelled
/// "Calculated" while unlocked; untouched where the page does not edit in
/// place.
Widget _calculated(Widget child) => RecordCardFade<EquipmentItem>(
  reason: RecordCardFadeReason.calculated,
  child: child,
);
