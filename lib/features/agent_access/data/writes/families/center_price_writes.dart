import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/service_ledger_rules.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

/// A dive centre's price list (issue #5286), through the repository the
/// centre page saves it with. A package names how many dives it covers, and
/// its amount is the whole package's price.
class CenterPriceWrites extends WritableEntry {
  CenterPriceWrites(this._r);

  final RecordRepositories _r;

  @override
  String get name => 'center_prices';

  @override
  String get table => 'dive_center_prices';

  @override
  ChildOf get parent => const ChildOf(
    entity: 'centers',
    field: 'center_id',
    column: 'dive_center_id',
  );

  @override
  String get note =>
      'A price the centre charges. kind singleDive is one dive; '
      'divePackage needs dive_count and its amount is the whole package. '
      'unit says what the amount is per. currency null is the diver default.';

  @override
  late final Map<String, FieldCodec> fields = {
    'center_id': const FieldCodec.reference('centers'),
    'kind': FieldCodec.enumName(PriceKind.values),
    'label': const FieldCodec.text(maxLength: 100, nullable: true, trim: true),
    'dive_count': const FieldCodec.integer(min: 1, max: 1000, nullable: true),
    'unit': FieldCodec.enumName(PriceUnit.values),
    'amount': const FieldCodec.number(min: 0, max: 1000000),
    'currency': currencyCodec,
    'notes': const FieldCodec.text(allowBlank: true, trim: true),
    'sort_order': const FieldCodec.integer(min: 0, max: 100000),
  };

  @override
  Set<String> get requiredOnCreate => const {'kind', 'amount'};

  @override
  String? titleOf(Map<String, Object?> document) =>
      document['label'] as String? ?? document['kind'] as String?;

  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    if (check.kind == ChangeKind.delete) return null;
    Object? held(String key) => check.values.containsKey(key)
        ? check.values[key]
        : check.document?[key];
    if (held('kind') == PriceKind.divePackage.name &&
        held('dive_count') == null) {
      return const PlanBlock(
        BlockReason.invalidValue,
        'dive_count: a dive package names how many dives it covers.',
      );
    }
    return currencyProblem(check, 'currency');
  }

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final now = DateTime.now().toUtc();
    final kind = PriceKind.values.byName(values['kind']! as String);
    final centerId = values['center_id']! as String;
    // With no order named, a new price joins the end of the list.
    final listed = await _r.centerPrices.getForCenter(centerId);
    final last = listed.fold(-1, (n, p) => p.sortOrder > n ? p.sortOrder : n);
    final price = await _r.centerPrices.create(
      _applied(
        DiveCenterPrice(
          id: '',
          diveCenterId: centerId,
          kind: kind,
          unit: kind.defaultUnit,
          amount: (values['amount']! as num).toDouble(),
          sortOrder: last + 1,
          createdAt: now,
          updatedAt: now,
        ),
        values,
      ),
    );
    return price.id;
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    final current = await _r.centerPrices.getById(id);
    if (current == null) {
      throw AgentToolException(
        AgentToolErrorCode.writeRefused,
        'Price $id no longer exists.',
        details: {'id': id},
      );
    }
    await _r.centerPrices.update(_applied(current, update.values));
  }

  @override
  Future<void> delete(String id, String? ownerId) => _r.centerPrices.delete(id);

  /// [price] with the named values, a key sent as null cleared.
  DiveCenterPrice _applied(DiveCenterPrice price, Map<String, Object?> v) {
    T? kept<T>(String key, T? now) => v.containsKey(key) ? v[key] as T? : now;
    return price.copyWith(
      kind: v['kind'] == null
          ? null
          : PriceKind.values.byName(v['kind']! as String),
      label: kept('label', price.label),
      diveCount: kept('dive_count', price.diveCount),
      unit: v['unit'] == null
          ? null
          : PriceUnit.values.byName(v['unit']! as String),
      amount: (v['amount'] as num?)?.toDouble(),
      currency: kept('currency', price.currency),
      notes: v['notes'] as String?,
      sortOrder: v['sort_order'] as int?,
    );
  }
}
