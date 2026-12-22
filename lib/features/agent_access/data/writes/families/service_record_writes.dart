import 'package:submersion/core/constants/enums.dart' show ServiceCategory;
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/service_ledger_rules.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/domain/services/default_service_cost_resolver.dart';

/// An item's service history, through the repository the log service dialog
/// uses. A record names a service type the dialog offers and a day that has
/// happened; a new one takes the category and prices the dialog fills in.
/// The repository keeps the item's last service date, so the plan says when
/// a change moves it.
class ServiceRecordWrites extends WritableEntry {
  ServiceRecordWrites(this._r, {this.refreshReminders});

  final RecordRepositories _r;

  /// Re-arms the item's reminders after the apply; null in tests.
  final GearReminderRefresh? refreshReminders;

  @override
  String get name => 'service_records';

  @override
  String get table => 'service_records';

  @override
  ChildOf get parent =>
      const ChildOf(entity: 'equipment', field: 'equipment_id');

  @override
  late final Map<String, FieldCodec> fields = {
    'equipment_id': const FieldCodec.reference('equipment'),
    // An edit may set it back to none ("Not set"), as the dialog does.
    'service_kind_id': const FieldCodec.reference(
      'service_kinds',
      nullable: true,
    ),
    'category': FieldCodec.enumName(ServiceCategory.values),
    'service_date': const FieldCodec.calendarDate(),
    'next_service_due_date': const FieldCodec.calendarDate(nullable: true),
    // The wall-clock time of day the service was done, in minutes after
    // midnight (issue #5851); hours and dives clocks count from it.
    'service_time_minutes': const FieldCodec.integer(
      min: 0,
      max: 24 * 60 - 1,
      nullable: true,
    ),
    'provider': const FieldCodec.text(
      maxLength: 200,
      nullable: true,
      trim: true,
    ),
    'cost': const FieldCodec.number(min: 0, max: 10000000, nullable: true),
    'currency': requiredCurrencyCodec,
    'notes': const FieldCodec.text(allowBlank: true, trim: true),
    // The version a firmware update installed (issue #5104).
    'firmware_version': const FieldCodec.text(
      maxLength: 60,
      nullable: true,
      trim: true,
    ),
  };

  @override
  Set<String> get requiredOnCreate => const {'service_kind_id', 'service_date'};

  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    if (check.kind == ChangeKind.delete) return null;
    // A firmware update (issue #5104) is the one record with no type.
    if (check.kind == ChangeKind.create &&
        check.values['service_kind_id'] == null &&
        check.values['category'] != ServiceCategory.firmwareUpdate.name) {
      return const PlanBlock(
        BlockReason.invalidValue,
        'service_kind_id: a new record names its service type.',
      );
    }
    // A firmware update is not a service (issue #5104): it resets no clock,
    // so it names no service type.
    final category =
        check.values['category'] as String? ??
        check.document?['category'] as String?;
    final kind = check.values.containsKey('service_kind_id')
        ? check.values['service_kind_id']
        : check.document?['service_kind_id'];
    if (category == ServiceCategory.firmwareUpdate.name && kind != null) {
      return const PlanBlock(
        BlockReason.invalidValue,
        'category: a firmware update fulfils no service type; set '
        'service_kind_id to null.',
      );
    }
    // ...and names the version it installed.
    final version = check.values.containsKey('firmware_version')
        ? check.values['firmware_version']
        : check.document?['firmware_version'];
    if (category == ServiceCategory.firmwareUpdate.name &&
        ((version as String?)?.trim() ?? '').isEmpty) {
      return const PlanBlock(
        BlockReason.invalidValue,
        'firmware_version: a firmware update names the version it installed.',
      );
    }
    final now = today();
    return dayRangeProblem(
          check,
          'service_date',
          from: DateTime(1950),
          to: now,
        ) ??
        dayRangeProblem(
          check,
          'next_service_due_date',
          from: DateTime(1950),
          to: DateTime(now.year + 10, now.month, now.day),
        ) ??
        currencyProblem(check, 'currency') ??
        await _kindBlock(check);
  }

  /// A block for a service type the dialog would not offer: the owner's
  /// types without the built-ins they hid, and the types of the item's
  /// clocks; an edit may keep the record's own type.
  Future<PlanBlock?> _kindBlock(WriteCheck check) async {
    final kindId = check.values['service_kind_id'] as String?;
    if (kindId == null || kindId == check.document?['service_kind_id']) {
      return null;
    }
    final itemId =
        check.values['equipment_id'] as String? ??
        check.document!['equipment_id']! as String;
    final clocks = await _r.serviceSchedules.getSchedulesForEquipment(itemId);
    if (clocks.any((c) => c.serviceKindId == kindId)) return null;
    final kind = await _r.serviceKinds.getKindById(kindId);
    if (kind == null) return null;
    final hidden = await _r.serviceSchedules.hiddenServiceKindIds(
      check.ownerId,
    );
    if (kind.isBuiltIn && hidden.contains(kind.id)) {
      return PlanBlock(
        BlockReason.invalidValue,
        'service_kind_id: ${kind.name} is hidden in Settings; show it there '
        'first.',
      );
    }
    return null;
  }

  /// What the log service dialog fills in for a new record: the type's
  /// category (else annual), the clock's or the type's price, and the
  /// currency that goes with it, else the diver's own.
  @override
  Future<Map<String, Object?>> createDefaults(
    String diverId,
    Map<String, Object?> values,
  ) async {
    final itemId = values['equipment_id'] as String?;
    final kindId = values['service_kind_id'] as String?;
    if (itemId == null || kindId == null) return const {};
    final kind = await _r.serviceKinds.getKindById(kindId);
    final kinds = [?kind];
    final prices = resolveDefaultServiceCost(
      serviceKindId: kindId,
      schedules: await _r.serviceSchedules.getSchedulesForEquipment(itemId),
      kinds: kinds,
    );
    return {
      'category':
          (resolveDefaultServiceCategory(serviceKindId: kindId, kinds: kinds) ??
                  ServiceCategory.annual)
              .name,
      if (prices.cost != null) 'cost': prices.cost,
      'currency': prices.currency ?? await defaultCurrencyOf(diverId),
    };
  }

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final now = DateTime.now();
    final category = ServiceCategory.values.byName(
      values['category'] as String? ?? ServiceCategory.annual.name,
    );
    return (await _r.serviceRecords.createRecord(
      ServiceRecord(
        id: '',
        equipmentId: values['equipment_id']! as String,
        serviceKindId: values['service_kind_id'] as String?,
        serviceCategory: category,
        serviceDate: calendarDay(values['service_date'])!,
        serviceTimeMinutes: (values['service_time_minutes'] as num?)?.toInt(),
        nextServiceDue: calendarDay(values['next_service_due_date']),
        provider: values['provider'] as String?,
        cost: (values['cost'] as num?)?.toDouble(),
        currency:
            values['currency'] as String? ?? await defaultCurrencyOf(diverId),
        notes: values['notes'] as String? ?? '',
        // Only a firmware update carries the version it installed.
        firmwareVersion: category == ServiceCategory.firmwareUpdate
            ? values['firmware_version'] as String?
            : null,
        createdAt: now,
        updatedAt: now,
      ),
    )).id;
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    final current = await _record(id);
    final v = update.values;
    T? kept<T>(String key, T? held) => v.containsKey(key) ? v[key] as T? : held;
    final named = v['category'] as String?;
    final category = named == null
        ? current.serviceCategory
        : ServiceCategory.values.byName(named);
    await _r.serviceRecords.updateRecord(
      ServiceRecord(
        id: id,
        equipmentId: current.equipmentId,
        serviceKindId: v.containsKey('service_kind_id')
            ? v['service_kind_id'] as String?
            : current.serviceKindId,
        serviceCategory: category,
        serviceDate: calendarDay(v['service_date']) ?? current.serviceDate,
        serviceTimeMinutes: kept<num>(
          'service_time_minutes',
          current.serviceTimeMinutes,
        )?.toInt(),
        nextServiceDue: v.containsKey('next_service_due_date')
            ? calendarDay(v['next_service_due_date'])
            : current.nextServiceDue,
        provider: kept('provider', current.provider),
        cost: kept<num>('cost', current.cost)?.toDouble(),
        currency: v['currency'] as String? ?? current.currency,
        notes: v['notes'] as String? ?? current.notes,
        // A record moved to an ordinary service drops the version.
        firmwareVersion: category == ServiceCategory.firmwareUpdate
            ? kept('firmware_version', current.firmwareVersion)
            : null,
        createdAt: current.createdAt,
        updatedAt: current.updatedAt,
      ),
    );
  }

  @override
  Future<void> delete(String id, String? ownerId) =>
      _r.serviceRecords.deleteRecord(id);

  @override
  Future<void> afterApply(List<AppliedChange> changes, ApplyRun run) async {
    // Once per item and apply, however many of its clocks and records the
    // set changed.
    for (final itemId in {for (final c in changes) ?c.parentId}) {
      if (run.once(('gear-reminders', itemId))) {
        await refreshReminders?.call(itemId);
      }
    }
  }

  /// The item a create moves the last service date of: the repository sets
  /// it to the newest record's day, the new one's included, so an older
  /// record leaves it (issue #4201) unless a build before that fix left it
  /// behind the newest.
  @override
  Future<Map<String, int>> createTouched(
    String diverId,
    Map<String, Object?> values,
  ) async {
    final itemId = values['equipment_id']! as String;
    return _moved(
      itemId,
      _newest([
        for (final r in await _r.serviceRecords.getRecordsForEquipment(itemId))
          if (r.serviceCategory != ServiceCategory.firmwareUpdate)
            r.serviceDate,
        if (values['category'] != ServiceCategory.firmwareUpdate.name)
          ?calendarDay(values['service_date']),
      ]),
    );
  }

  /// The item an edit moves the last service date of: the repository sets
  /// it to the newest record's day on every edit, which can move it even
  /// when the day stays, on an item a build before #4201 left behind its
  /// newest record. Read with the set's earlier changes to the item's
  /// records.
  @override
  Future<SideEffects> sideEffects(
    String id,
    String? ownerId,
    RecordUpdate update,
    Map<String, Object?> document,
  ) async {
    final itemId = document['equipment_id']! as String;
    final soFar = update.soFar;
    final gone = soFar.deleted[name] ?? const <String>{};
    // Firmware updates are not services (issue #5104), as edited.
    String categoryOf(ServiceRecord r) =>
        (r.id == id ? update.values : soFar.values[(name, r.id)])?['category']
            as String? ??
        r.serviceCategory.name;
    final days = [
      for (final r in await _r.serviceRecords.getRecordsForEquipment(itemId))
        if (!gone.contains(r.id) &&
            categoryOf(r) != ServiceCategory.firmwareUpdate.name)
          calendarDay(
                (r.id == id
                    ? update.values
                    : soFar.values[(name, r.id)])?['service_date'],
              ) ??
              r.serviceDate,
    ];
    return SideEffects(touched: await _moved(itemId, _newest(days)));
  }

  /// The item a delete moves the last service date of: the newest record
  /// left, or none.
  @override
  Future<DeleteReach> deleteReach(
    String id, {
    Map<String, Set<String>> alongside = const {},
  }) async {
    final current = await _r.serviceRecords.getRecordById(id);
    if (current == null) return const DeleteReach();
    // The set's other deletes go too, so the date the last of them leaves.
    final gone = {id, ...?alongside[name]};
    final days = [
      for (final r in await _r.serviceRecords.getRecordsForEquipment(
        current.equipmentId,
      ))
        if (!gone.contains(r.id) &&
            r.serviceCategory != ServiceCategory.firmwareUpdate)
          r.serviceDate,
    ];
    return DeleteReach(
      touched: await _moved(current.equipmentId, _newest(days)),
    );
  }

  static DateTime? _newest(List<DateTime> days) =>
      days.isEmpty ? null : days.reduce((a, b) => a.isAfter(b) ? a : b);

  /// `{'equipment': 1}` when item [itemId]'s last service date becomes
  /// [day], else nothing.
  Future<Map<String, int>> _moved(String itemId, DateTime? day) async {
    final item = await _r.equipment.getEquipmentById(itemId);
    if (item == null || item.lastServiceDate == day) return const {};
    return const {'equipment': 1};
  }

  Future<ServiceRecord> _record(String id) async =>
      await _r.serviceRecords.getRecordById(id) ??
      (throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        'Service record $id no longer exists.',
        details: {'id': id},
      ));
}
