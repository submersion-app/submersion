part of 'equipment_detail_page.dart';

/// A new gear item, or a clone, on the item page (issue #4527, phase 3,
/// plan 11): the page's hooks for the shared [RecordCreating]. It opens
/// unlocked on a seed ([newGearItemSeed]) with the header block, Details
/// and Location laid out open, puts what the opener asked for (a type, a
/// serial, a part's host, or another item's copy) on as changes, and at
/// Save creates the item, its first place, its tags and a clone's extras
/// in one transaction. A clone then takes the place of the page it was
/// opened from, as the form did.
mixin _EquipmentDetailPageCreating
    on
        ConsumerState<EquipmentDetailPage>,
        RecordEditHost<EquipmentDetailPage, EquipmentItem>,
        RecordCreating<EquipmentDetailPage, EquipmentItem> {
  /// What a clone copies, once read.
  GearCloneSource? _clone;

  /// The type of the catalogue model the item is started from, once read.
  EquipmentType? _catalogueType;

  /// What the opener asked for is on the sitting.
  bool _prefilled = false;

  @override
  bool get isCreating => widget.newItem != null;

  bool get _isClone => widget.newItem?.isClone ?? false;

  @override
  Future<EquipmentItem?> makeNewRecordSeed(
    RecordSeedRead read,
    String id,
  ) async {
    final cloneFrom = widget.newItem?.cloneFromId;
    if (cloneFrom != null) {
      final copyName = context.l10n.equipment_clone_nameCopy;
      final clone = await readGearClone(read, cloneFrom, copyName: copyName);
      // Gone, or another profile's item it cannot see: not found.
      if (clone == null) return null;
      _clone = clone;
    }
    // The starter cards follow the diver's card settings (issue #4975),
    // read when the sitting opens on this seed: wait for the current
    // diver's to load, so a page opened at launch or right after a profile
    // switch does not lay out a card the diver switched off. A failed load
    // leaves the defaults, as every other reader of the settings has it.
    try {
      await read(settingsProvider.notifier).settingsLoaded;
    } catch (_) {
      // The defaults stand; the notifier has logged the failed load.
    }
    if (widget.newItem?.catalogueId case final catalogueId?) {
      try {
        final catalogue = await read(equipmentCatalogueProvider.future);
        _catalogueType = catalogue.byId(catalogueId)?.type;
      } catch (_) {
        // No catalogue: the item starts as any other.
      }
    }
    return newGearItemSeed(read, id: id);
  }

  /// The starter cards, less those the diver has switched off (issue
  /// #4975): a card laid out opens on the page, so a hidden one would show
  /// all the same. It waits on the add strip instead.
  @override
  List<String> newRecordLaidOut(EquipmentItem seed) => newGearItemLaidOutFor(
    ref.read(
      equipmentDetailSectionsForTypeProvider(
        _prefilled ? seed.type : _openingType(seed),
      ),
    ),
  );

  /// The type the item opens as. The seed is a regulator until the prefill
  /// has put on what the opener asked for, and a card once laid out stays
  /// open, so until then the cards go by the type that is about to be set.
  EquipmentType _openingType(EquipmentItem seed) =>
      _clone?.copy.type ?? _catalogueType ?? widget.newItem?.type ?? seed.type;

  @override
  Future<void> applyNewRecordPrefill(EditSession<EquipmentItem> session) async {
    // A catalogue model's page started the item (issue #5301).
    final catalogueId = widget.newItem?.catalogueId;
    EquipmentCatalogue? catalogue;
    if (catalogueId != null) {
      try {
        catalogue = await ref.read(equipmentCatalogueProvider.future);
      } catch (_) {
        // No catalogue: the item starts as any other.
      }
    }
    final record = catalogueId == null ? null : catalogue?.byId(catalogueId);
    await applyNewGearItemPrefill(
      session,
      request: widget.newItem,
      clone: _clone,
      record: record,
      cloneService: ref.read(equipmentCloneServiceProvider),
    );
    _prefilled = true;
    if (record == null) return;
    // Its review, once, after the page has drawn; not tracked, so Save
    // never waits on the diver reading it.
    unawaited(
      WidgetsBinding.instance.endOfFrame.then((_) async {
        if (!mounted) return;
        await reviewPickedCatalogueRecord(
          context,
          session,
          record,
          catalogue: catalogue!,
        );
      }),
    );
  }

  /// The item and its held writes, in one transaction, with what the form
  /// decides at Save: the diver active now for a seed made with none, and
  /// the parent dropped when it cannot hold the item's type.
  @override
  Future<EquipmentItem> createRecord(EditSession<EquipmentItem> session) async {
    // Read before the first wait: the page can be gone by the end.
    final service = ref.read(gearItemEditSaveServiceProvider);
    final equipment = ref.read(equipmentRepositoryProvider);
    final read = ref.read;
    var item = gearItemCatalogueAtSave(
      gearItemToSave(session.stored, session.applyTo(session.stored)),
      ref.read(equipmentCatalogueProvider).value ?? EquipmentCatalogue.empty,
    );
    final diverId =
        item.diverId ?? await newRecordDiverId(read, record: 'gear item');
    item = item.copyWith(diverId: diverId);
    item = gearParentField.write(
      item,
      await gearParentToSave(
        equipment,
        type: item.type,
        parentId: item.parentEquipmentId,
        diverId: diverId,
      ),
    );
    final created = item;
    return undoMediaOnFailure(
      session,
      () => service.create(
        item: created,
        changedCardIds: session.changedCardIds,
        alsoWrite: heldWritesForCreate(session),
      ),
    );
  }

  /// What the list does after a write, and the offer of the list's view
  /// that shows the item when the current one hides it, as the form did.
  @override
  Future<void> Function(EquipmentItem created) captureAfterRecordCreated() {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final session = maybeEditController?.session;
    final afterCommit = session == null
        ? const <Future<void> Function()>[]
        : gearItemAfterCommit(session);
    final changedCards = session?.changedCardIds ?? const <String>{};
    return (created) async {
      afterGearItemSave(
        container,
        equipmentId: created.id,
        after: created,
        afterCommit: afterCommit,
        changedCardIds: changedCards,
      );
      await offerViewRevealingSavedItem(
        messenger: messenger,
        l10n: l10n,
        container: container,
        equipmentId: created.id,
        status: created.status,
      );
    };
  }

  /// A clone on a full page takes the place of the page it was opened from,
  /// shown locked, as the form did; anything else leaves as any new record.
  @override
  void leaveCreated(EquipmentItem created) {
    if (_isClone && !widget.embedded && GoRouter.maybeOf(context) != null) {
      context.pushReplacement('/equipment/${created.id}');
      return;
    }
    super.leaveCreated(created);
  }

  @override
  String newRecordTitle(BuildContext context) => _isClone
      ? context.l10n.equipment_edit_appBar_cloneTitle
      : context.l10n.equipment_edit_appBar_newTitle;

  @override
  String get newRecordLeaveLocation => '/equipment';

  @override
  bool get newRecordEmbedded => widget.embedded;

  @override
  void Function(String id)? get onNewRecordCreated => widget.onCreated;

  @override
  VoidCallback? get onNewRecordCancelled => widget.onCreateCancelled;

  @override
  ({String title, String body}) newRecordUnavailable(
    BuildContext context, {
    Object? error,
  }) => (
    title: context.l10n.equipment_detail_notFoundTitle,
    body: error == null
        ? context.l10n.equipment_detail_notFoundMessage
        : context.l10n.equipment_detail_errorMessage('$error'),
  );
}
