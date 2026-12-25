import 'package:submersion/features/dive_log/data/repositories/chart_preset_repository.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';

/// An in-memory [ChartPresetRepository] for widget tests: the same list
/// order rules, no database.
class FakeChartPresetRepository implements ChartPresetRepository {
  FakeChartPresetRepository([List<ChartPreset> initial = const []])
    : presets = [...initial];

  List<ChartPreset> presets;
  final reorders = <List<String>>[];
  final restored = <ChartPreset>[];

  /// How many times a preset's config was written.
  var configWrites = 0;
  var _nextId = 1;

  /// When set, every write waits for it before it lands.
  Future<void>? hold;

  /// When set, every write throws it.
  Object? fail;

  Future<void> _gate() async {
    final error = fail;
    if (error != null) throw error;
    await hold;
  }

  List<ChartPreset> _renumbered(List<ChartPreset> list) => [
    for (final (index, preset) in list.indexed)
      preset.copyWith(sortOrder: index),
  ];

  @override
  Future<List<ChartPreset>> getAll(
    String diverId, {
    required ChartPresetValues builtIn,
  }) async => [
    for (final preset in presets)
      if (preset.diverId == diverId) preset,
  ];

  @override
  Future<ChartPreset> create({
    required String diverId,
    required String name,
    required ChartPresetValues values,
    ChartPresetRule rule = ChartPresetRule.none,
    String? afterId,
  }) async {
    await _gate();
    final created = ChartPreset(
      id: 'new-${_nextId++}',
      diverId: diverId,
      name: name,
      values: values,
      rule: rule,
      sortOrder: 0,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final after = afterId == null
        ? -1
        : presets.indexWhere((preset) => preset.id == afterId);
    final at = after < 0 ? presets.length : after + 1;
    presets = _renumbered([...presets.take(at), created, ...presets.skip(at)]);
    return presets[at];
  }

  @override
  Future<void> rename(String id, String name) async {
    await _gate();
    presets = [
      for (final preset in presets)
        preset.id == id ? preset.copyWith(name: name) : preset,
    ];
  }

  @override
  Future<void> updateConfig(
    String id,
    ChartPresetValues values,
    ChartPresetRule rule, {
    Map<String, dynamic> raw = const {},
  }) async {
    await _gate();
    configWrites++;
    presets = [
      for (final preset in presets)
        preset.id == id
            ? preset.copyWith(values: values, rule: rule, rawConfig: raw)
            : preset,
    ];
  }

  @override
  Future<void> reorder(String diverId, List<String> orderedIds) async {
    await _gate();
    reorders.add(orderedIds);
    presets = _renumbered([
      for (final id in orderedIds)
        ...presets.where((preset) => preset.id == id),
      ...presets.where((preset) => !orderedIds.contains(preset.id)),
    ]);
  }

  @override
  Future<void> delete(String id) async {
    await _gate();
    presets = presets.where((preset) => preset.id != id).toList();
  }

  @override
  Future<void> restore(ChartPreset preset) async {
    await _gate();
    restored.add(preset);
    final list = [...presets, preset]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    presets = list;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
