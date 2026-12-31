import 'package:equatable/equatable.dart';

import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/fill_gas_kind.dart';

/// Diving equipment entity
class EquipmentItem extends Equatable {
  final String id;
  final String? diverId;
  final String name;
  final EquipmentType type;
  final String? brand;
  final String? model;
  final String? serialNumber;
  final EquipmentStatus status;
  final DateTime? purchaseDate;
  final double? purchasePrice;
  final String purchaseCurrency;
  final DateTime? lastServiceDate;
  final int? serviceIntervalDays;
  final String notes;
  final bool isActive;

  /// Type-specific and user-defined attributes (equipment_attributes rows).
  /// Hydrated by detail/edit/list reads; empty on partially loaded items.
  final List<EquipmentAttribute> attributes;

  // Notification overrides
  final bool? customReminderEnabled; // NULL = use global
  final List<int>? customReminderDays; // Override reminder days

  /// The item this one is installed in (v202). Null for a standalone item.
  final String? parentEquipmentId;

  /// The media row chosen to represent this item in the equipment list and
  /// page header (issue #3355); null shows the type icon. May name a row
  /// this device does not have. Written only through the cover action, never
  /// by an item's save.
  final String? coverMediaId;

  /// The equipment catalogue record this item is (issue #5118), or null.
  final String? catalogueId;

  /// What the diver settled about catalogue records for this item.
  final EquipmentCatalogueAnswers catalogueAnswers;

  /// Who sold the item (issue #5140): a buddy or a saved dive centre, at
  /// most one. The `retailer` attribute holds the seller's name either way;
  /// see `resolveEquipmentSeller` for how the two read together.
  final String? sellerBuddyId;
  final String? sellerDiveCenterId;

  /// Who bought the item from the diver and for how much (issue #6254), as
  /// stored. A save keeps them only while the status is Sold, but a sync can
  /// leave one behind: read them only when [isSold]. The buyer is a buddy or
  /// a saved dive centre, at most one, with the name in the `buyer`
  /// attribute either way; the currency is null when there is no price.
  final String? buyerBuddyId;
  final String? buyerDiveCenterId;
  final double? salePrice;
  final String? saleCurrency;

  /// Row creation time (null for entities built before persistence); used as
  /// the last anchor fallback for service clocks.
  final DateTime? createdAt;

  const EquipmentItem({
    required this.id,
    this.diverId,
    required this.name,
    required this.type,
    this.brand,
    this.model,
    this.serialNumber,
    this.status = EquipmentStatus.active,
    this.purchaseDate,
    this.purchasePrice,
    this.purchaseCurrency = 'USD',
    this.lastServiceDate,
    this.serviceIntervalDays,
    this.notes = '',
    this.isActive = true,
    this.attributes = const [],
    this.customReminderEnabled,
    this.customReminderDays,
    this.parentEquipmentId,
    this.coverMediaId,
    this.catalogueId,
    this.catalogueAnswers = EquipmentCatalogueAnswers.empty,
    this.sellerBuddyId,
    this.sellerDiveCenterId,
    this.buyerBuddyId,
    this.buyerDiveCenterId,
    this.salePrice,
    this.saleCurrency,
    this.createdAt,
  });

  /// Curated attribute lookup helpers. Legacy field names are preserved as
  /// getters so existing consumers (weight planner, CSV export, detail page)
  /// read from the attribute store transparently.
  EquipmentAttribute? attr(String key) {
    for (final a in attributes) {
      if (!a.isCustom && a.key == key) return a;
    }
    return null;
  }

  String? attrText(String key) => attr(key)?.valueText;

  double? attrNum(String key) => attr(key)?.valueNum;

  String? get size => attrText(EquipmentAttrKeys.size);
  String? get thickness => attrText(EquipmentAttrKeys.thicknessMm);
  double? get buoyancyKg => attrNum(EquipmentAttrKeys.buoyancyKg);
  double? get weightKg => attrNum(EquipmentAttrKeys.dryWeightKg);

  /// The installed firmware version as recorded on the item (issue #5104).
  String? get firmwareVersion => attrText(EquipmentAttrKeys.firmwareVersion);

  /// The maker's firmware page the diver saved for this item.
  String? get firmwarePageUrl => attrText(EquipmentAttrKeys.firmwarePageUrl);

  /// The O2 cell slot this item sits in, 1 to 6 (the `o2Sensor1` to
  /// `o2Sensor6` a dive computer reports), or null when unset or out of that
  /// range. The form takes any number, and a slot no reading can match must
  /// not be shown as one, claim a trend or a slot finding, or succeed a cell.
  int? get cellSlot {
    final slot = attrNum(EquipmentAttrKeys.cellSlot)?.round();
    return slot != null && slot >= 1 && slot <= 6 ? slot : null;
  }

  /// The fills a fill card was sold with (issue #6093), or null when unset or
  /// below one, which no card is.
  int? get fillCapacity {
    final fills = attrNum(EquipmentAttrKeys.fillCapacity)?.round();
    return fills != null && fills >= 1 ? fills : null;
  }

  /// The gas a fill card pays for; any gas when unset.
  FillGasKind get fillGasKind =>
      FillGasKind.fromKey(attrText(EquipmentAttrKeys.fillGasKind));

  /// The fills used from a card that are on no logged dive.
  int get otherFillsUsed {
    final fills = attrNum(EquipmentAttrKeys.otherFillsUsed)?.round() ?? 0;
    return fills < 0 ? 0 : fills;
  }

  /// The last day a fill card can be used, the same day in every timezone.
  DateTime? get fillCardExpiresOn {
    final number = attrNum(EquipmentAttrKeys.expiresOn);
    return number == null
        ? null
        : EquipmentAttributeCatalog.defFor(
            EquipmentAttrKeys.expiresOn,
          )?.dateOfNumber(number);
  }

  /// When a child item was installed in its parent; the parent's dives on or
  /// after this date count for the child.
  DateTime? get installedDate {
    final ms = attrNum(EquipmentAttrKeys.installedDate);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms.round());
  }

  /// From when a child inherits its parent's dives: its install date, or
  /// its creation when none is set (the design's attribute catalog). Every
  /// exposure read for a child goes through this, so the clocks, the
  /// condition engine and the charts all count the same dives.
  ///
  /// In the dive-time frame, because the exposure SQL compares it with
  /// `dive_date_time`, which holds wall-clock time as UTC. The install date
  /// is a local calendar day (the date picker stores local midnight;
  /// replacing a child stores the local moment), so it becomes that day's
  /// midnight in UTC; the creation time is a local instant, so it becomes
  /// its wall clock in UTC. Comparing the raw instants shifted the boundary
  /// by the device's UTC offset, counting dives from the evening before east
  /// of UTC and dropping the install day's early dives west of it.
  DateTime? get parentDivesFrom {
    final installed = installedDate;
    if (installed != null) {
      return DateTime.utc(installed.year, installed.month, installed.day);
    }
    final created = createdAt;
    if (created == null || created.isUtc) return created;
    return DateTime.utc(
      created.year,
      created.month,
      created.day,
      created.hour,
      created.minute,
      created.second,
      created.millisecond,
      created.microsecond,
    );
  }

  /// Still in service: active, and not carrying a terminal status. Older
  /// rows can be retired or sold with isActive left true, and the
  /// repository's own active-gear queries treat both statuses as gone.
  /// Gear that is not the diver's ([isOutsideKit]) is never fitted either,
  /// even on a row whose isActive was left true.
  bool get isFitted =>
      isActive &&
      status != EquipmentStatus.retired &&
      status != EquipmentStatus.sold &&
      !isOutsideKit;

  /// On the diver's wishlist rather than in the kit (#2025).
  bool get isWanted => status == EquipmentStatus.wanted;

  /// A prepaid card of cylinder fills (issue #6093), which tanks name as
  /// where they were filled from and no dive wears.
  bool get isFillCard => type == EquipmentType.fillCard;

  /// Not in the diver's kit: wanted, or a rental they do not keep with their
  /// own gear. What every surface about the kit leaves out. One about what
  /// happened on a dive leaves out [isWanted] alone.
  bool get isOutsideKit => isWanted || isRental && !isActive;

  /// Dived but not owned: rented, borrowed or tried gear (#5838, #3326). In
  /// the kit while [isActive], the editor's "Keep with my gear" switch, and
  /// outside it otherwise. Never [isMaintained].
  bool get isRental => status == EquipmentStatus.rental;

  /// Gear that is, or once was, the diver's own: neither wanted nor a rental.
  /// What every surface about owning and looking after gear starts from,
  /// whatever a rental's switch says.
  bool get isOwnGear => !isWanted && !isRental;

  /// Gear the diver looks after: in the kit and their own (#5838). What
  /// service clocks, reminders, location, the ownership reports and
  /// condition findings cover. A rental is fitted without being maintained.
  bool get isMaintained => isFitted && !isRental;

  /// Owned once, out of the active list now: retired, sold, or lost and
  /// marked inactive (`departedStatusOf` names which). Still worth offering
  /// on a past dive's pickers, since it was really used there (#3210).
  /// Gear outside the kit never joined it, so it has not left it.
  bool get hasLeftKit => !isFitted && !isOutsideKit;

  /// The status the diver reads: the stored one, except a legacy row
  /// retired by is_active alone, whose stored status still says Active or
  /// the like, which reads Retired as the repository counts it (#636).
  /// Agrees with `departedStatusOf` wherever that names a status, so the
  /// picker filters by the same status it labels (#3210).
  EquipmentStatus get effectiveStatus =>
      effectiveStatusOf(status, isActive: isActive);

  /// [effectiveStatus] for a stored [status] and is_active flag, for code
  /// that reads the row rather than the entity.
  static EquipmentStatus effectiveStatusOf(
    EquipmentStatus status, {
    required bool isActive,
  }) => !isActive && !_ownInactiveStatuses.contains(status)
      ? EquipmentStatus.retired
      : status;

  /// The statuses an inactive row keeps rather than reading Retired.
  static const _ownInactiveStatuses = {
    EquipmentStatus.retired,
    EquipmentStatus.sold,
    EquipmentStatus.lost,
    EquipmentStatus.wanted,
    EquipmentStatus.rental,
  };

  /// Wing/BCD rated lift capacity in kg (curated attribute; see the BCD entry
  /// in [EquipmentAttributeCatalog]). Feeds the buoyancy twin's peak-lift
  /// demand comparison; null when unspecified.
  double? get liftCapacityKg => attrNum(EquipmentAttrKeys.liftCapacityKg);

  /// Cylinder specs (curated tank attributes). Null when unspecified.
  double? get volumeL => attrNum(EquipmentAttrKeys.volumeL);
  double? get workingPressureBar =>
      attrNum(EquipmentAttrKeys.workingPressureBar);

  /// DPV specs (curated attributes; see the DPV entry in
  /// [EquipmentAttributeCatalog]). Null when unspecified. Burn time is stored
  /// in hours and the tow factors are dimensionless (issue #2086).
  double? get dpvSpeedMps => attrNum(EquipmentAttrKeys.dpvSpeedMps);
  double? get dpvBurnTimeHours => attrNum(EquipmentAttrKeys.dpvBurnTimeH);
  double? get dpvBatteryCapacityWh =>
      attrNum(EquipmentAttrKeys.dpvBatteryCapacityWh);
  double? get dpvTowSpeedFactor => attrNum(EquipmentAttrKeys.towSpeedFactor);
  double? get dpvTowBurnFactor => attrNum(EquipmentAttrKeys.towBurnFactor);

  /// Whether this cylinder is marked as a drysuit's inflation bottle
  /// (issue #4243). Unset is breathing gas. A default for the role of a dive
  /// tank picked or linked from it, never the source of truth: marking a
  /// bottle rewrites no dive.
  bool get isSuitInflationCylinder =>
      attrText(EquipmentAttrKeys.cylinderUse) == 'suit_inflation';

  /// Whether this tank is a pair of manifolded cylinders kept as one item,
  /// such as a "D12" (issue #4641): Worn as is Twin set. Like
  /// [isSuitInflationCylinder] it is a default for a dive tank picked from
  /// it, never the source of truth; the dive tank's role is.
  bool get isWornAsTwinSet =>
      type == EquipmentType.tank &&
      attrText(EquipmentAttrKeys.wornAs) == kWornAsTwinSet;

  /// The catalog stores the choice key ('aluminum', 'steel',
  /// 'carbon_composite'); the enum name for the last one differs.
  TankMaterial? get tankMaterial =>
      switch (attrText(EquipmentAttrKeys.tankMaterial)) {
        'aluminum' => TankMaterial.aluminum,
        'steel' => TankMaterial.steel,
        'carbon_composite' => TankMaterial.carbonFiber,
        _ => null,
      };

  /// Purchase record (issue #1517): the manufacturer or retailer SKU, who it
  /// was bought from, and the product/receipt listing. Null when unrecorded.
  String? get sku => attrText(EquipmentAttrKeys.sku);
  String? get retailer => attrText(EquipmentAttrKeys.retailer);
  String? get productUrl => attrText(EquipmentAttrKeys.productUrl);

  /// Where gear the diver does not own came from (issue #3326): a dive
  /// center, a friend, a test event. Null when blank. Kept once the item is
  /// theirs, but shown only while [isRental].
  String? get borrowedFrom {
    final from = attrText(EquipmentAttrKeys.borrowedFrom)?.trim();
    return from == null || from.isEmpty ? null : from;
  }

  /// The name of who bought the item (issue #6254), as stored; see
  /// [buyerBuddyId].
  String? get buyer => attrText(EquipmentAttrKeys.buyer);

  /// The diver's own mark for this item ("P2", "Bill's spare"), shown in
  /// gear lists to tell identical items apart (issue #1549).
  String? get identifier => attrText(EquipmentAttrKeys.identifier);

  /// Full name including brand and model
  String get fullName {
    final parts = <String>[];
    if (brand != null && brand!.isNotEmpty) parts.add(brand!);
    if (model != null && model!.isNotEmpty) parts.add(model!);
    return parts.isEmpty ? name : parts.join(' ');
  }

  /// Next service due date
  DateTime? get nextServiceDue {
    if (lastServiceDate == null || serviceIntervalDays == null) return null;
    return lastServiceDate!.add(Duration(days: serviceIntervalDays!));
  }

  /// Whether service is currently due or overdue
  bool get isServiceDue {
    final dueDate = nextServiceDue;
    if (dueDate == null) return false;
    return DateTime.now().isAfter(dueDate);
  }

  /// Days until next service (negative if overdue)
  int? get daysUntilService {
    final dueDate = nextServiceDue;
    if (dueDate == null) return null;
    return dueDate.difference(DateTime.now()).inDays;
  }

  /// When the item left the diver's hands (issue #5588), as stored. Only
  /// meaningful while [hasEndedOwnership]; the editor clears it when the
  /// item comes back.
  DateTime? get ownershipEndDate {
    final ms = attrNum(EquipmentAttrKeys.ownershipEndDate);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms.round());
  }

  /// Retired, sold or lost: no longer the diver's (issue #5588). Read
  /// through [effectiveStatus], so a legacy row retired by is_active alone
  /// counts. Loaned gear is still owned; wanted gear never was.
  bool get hasEndedOwnership => endsOwnershipStatuses.contains(effectiveStatus);

  /// Sold by the diver, the one status that has a sale (issue #6254).
  bool get isSold => effectiveStatus == EquipmentStatus.sold;

  /// The statuses that end ownership (issue #5588).
  static const endsOwnershipStatuses = {
    EquipmentStatus.retired,
    EquipmentStatus.sold,
    EquipmentStatus.lost,
  };

  /// How long the diver has owned the item: from the purchase to today,
  /// or, once it is gone, to [ownershipEndDate]. Null without a purchase
  /// date, and for gone gear with no usable end date, since counting to
  /// today would claim decades for gear sold long ago (issue #5588). Null too
  /// for gear that was never the diver's (issues #3326, #5838), whatever
  /// purchase date its row still holds.
  Duration? get ownershipDuration {
    final bought = purchaseDate;
    if (bought == null || isRental) return null;
    if (!hasEndedOwnership) return DateTime.now().difference(bought);
    final end = ownershipEndDate;
    if (end == null || end.isBefore(bought)) return null;
    return end.difference(bought);
  }

  EquipmentItem copyWith({
    String? id,
    String? diverId,
    String? name,
    EquipmentType? type,
    String? brand,
    String? model,
    String? serialNumber,
    EquipmentStatus? status,
    DateTime? purchaseDate,
    double? purchasePrice,
    String? purchaseCurrency,
    DateTime? lastServiceDate,
    int? serviceIntervalDays,
    String? notes,
    bool? isActive,
    List<EquipmentAttribute>? attributes,
    bool? customReminderEnabled,
    List<int>? customReminderDays,
    String? parentEquipmentId,
    bool clearParentEquipmentId = false,
    String? coverMediaId,
    bool clearCoverMediaId = false,
    String? catalogueId,
    bool clearCatalogueId = false,
    EquipmentCatalogueAnswers? catalogueAnswers,
    String? sellerBuddyId,
    String? sellerDiveCenterId,
    bool clearSellerLinks = false,
    String? buyerBuddyId,
    String? buyerDiveCenterId,
    bool clearBuyerLinks = false,
    double? salePrice,
    String? saleCurrency,
    bool clearSale = false,
    DateTime? createdAt,
  }) {
    return EquipmentItem(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      name: name ?? this.name,
      type: type ?? this.type,
      brand: brand ?? this.brand,
      model: model ?? this.model,
      serialNumber: serialNumber ?? this.serialNumber,
      status: status ?? this.status,
      purchaseDate: purchaseDate ?? this.purchaseDate,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      purchaseCurrency: purchaseCurrency ?? this.purchaseCurrency,
      lastServiceDate: lastServiceDate ?? this.lastServiceDate,
      serviceIntervalDays: serviceIntervalDays ?? this.serviceIntervalDays,
      notes: notes ?? this.notes,
      isActive: isActive ?? this.isActive,
      attributes: attributes ?? this.attributes,
      customReminderEnabled:
          customReminderEnabled ?? this.customReminderEnabled,
      customReminderDays: customReminderDays ?? this.customReminderDays,
      parentEquipmentId: clearParentEquipmentId
          ? null
          : (parentEquipmentId ?? this.parentEquipmentId),
      coverMediaId: clearCoverMediaId
          ? null
          : (coverMediaId ?? this.coverMediaId),
      catalogueId: clearCatalogueId ? null : (catalogueId ?? this.catalogueId),
      catalogueAnswers: catalogueAnswers ?? this.catalogueAnswers,
      // Cleared first, then any link given: one call moves a seller from a
      // buddy to a centre.
      sellerBuddyId:
          sellerBuddyId ?? (clearSellerLinks ? null : this.sellerBuddyId),
      sellerDiveCenterId:
          sellerDiveCenterId ??
          (clearSellerLinks ? null : this.sellerDiveCenterId),
      buyerBuddyId:
          buyerBuddyId ??
          (clearBuyerLinks || clearSale ? null : this.buyerBuddyId),
      buyerDiveCenterId:
          buyerDiveCenterId ??
          (clearBuyerLinks || clearSale ? null : this.buyerDiveCenterId),
      salePrice: salePrice ?? (clearSale ? null : this.salePrice),
      saleCurrency: saleCurrency ?? (clearSale ? null : this.saleCurrency),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    name,
    type,
    brand,
    model,
    serialNumber,
    status,
    purchaseDate,
    purchasePrice,
    purchaseCurrency,
    lastServiceDate,
    serviceIntervalDays,
    notes,
    isActive,
    attributes,
    customReminderEnabled,
    customReminderDays,
    parentEquipmentId,
    coverMediaId,
    catalogueId,
    catalogueAnswers,
    sellerBuddyId,
    sellerDiveCenterId,
    buyerBuddyId,
    buyerDiveCenterId,
    salePrice,
    saleCurrency,
    createdAt,
  ];
}
