import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/dive_detail_section_defaults.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Settings kept in memory, so the real [SettingsNotifier] runs without a
/// database.
class _InMemorySettingsRepository extends DiverSettingsRepository {
  AppSettings? _stored;

  @override
  Future<AppSettings?> getSettingsForDiver(String diverId) async => _stored;

  @override
  Future<AppSettings> createSettingsForDiver(
    String diverId, {
    AppSettings? settings,
  }) async => _stored = settings ?? const AppSettings();

  @override
  Future<AppSettings> getOrCreateSettingsForDiver(
    String diverId, {
    AppSettings? defaultSettings,
  }) async => _stored ??= defaultSettings ?? const AppSettings();

  @override
  Future<void> updateSettingsForDiver(
    String diverId,
    AppSettings settings, {
    AppSettings? previous,
  }) async => _stored = settings;
}

class _EmptyDiverRepository extends DiverRepository {
  @override
  Future<List<Diver>> getAllDivers() async => [];

  @override
  Future<Diver?> getDefaultDiver() async => null;

  @override
  Future<Diver?> getDiverById(String id) async => null;
}

class _NullDiverIdNotifier extends StateNotifier<String?>
    implements CurrentDiverIdNotifier {
  _NullDiverIdNotifier() : super(null);

  @override
  Future<void> setCurrentDiver(String id) async => state = id;

  @override
  Future<void> clearCurrentDiver() async => state = null;
}

void main() {
  late ProviderContainer container;
  late SettingsNotifier notifier;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        diverSettingsRepositoryProvider.overrideWithValue(
          _InMemorySettingsRepository(),
        ),
        diverRepositoryProvider.overrideWithValue(_EmptyDiverRepository()),
        currentDiverIdProvider.overrideWith((ref) => _NullDiverIdNotifier()),
      ],
    );
    notifier = container.read(settingsProvider.notifier);
    for (var i = 0; i < 10; i++) {
      await Future.delayed(Duration.zero);
    }
  });

  tearDown(() => container.dispose());

  AppSettings read() => container.read(settingsProvider);

  /// The current list with [id] moved to the top.
  List<DiveDetailSectionConfig> movedToTop(DiveDetailSectionId id) {
    final sections = read().diveDetailSections;
    return [
      sections.firstWhere((s) => s.id == id),
      for (final s in sections)
        if (s.id != id) s,
    ];
  }

  test('reorder sets the flag with the new order in one write', () async {
    final states = <AppSettings>[];
    final sub = container.listen(
      settingsProvider,
      (_, next) => states.add(next),
    );
    addTearDown(sub.close);

    final moved = movedToTop(DiveDetailSectionId.notes);
    await notifier.reorderDiveDetailSections(moved);

    expect(states, hasLength(1));
    expect(states.single.diveDetailOrderCustomised, isTrue);
    expect(
      states.single.diveDetailSections.first.id,
      DiveDetailSectionId.notes,
    );
  });

  test('no-op reorder leaves the flag off', () async {
    await notifier.reorderDiveDetailSections(
      List.of(read().diveDetailSections),
    );
    expect(read().diveDetailOrderCustomised, isFalse);
  });

  test('reset clears the flag', () async {
    await notifier.reorderDiveDetailSections(
      movedToTop(DiveDetailSectionId.notes),
    );
    expect(read().diveDetailOrderCustomised, isTrue);

    await notifier.resetDiveDetailSections();
    expect(read().diveDetailOrderCustomised, isFalse);
    expect(
      read().diveDetailSections.map((s) => s.id),
      DiveDetailSectionId.values,
    );
  });

  test('toggling visibility leaves the flag alone', () async {
    await notifier.setDiveDetailSections([
      for (final s in read().diveDetailSections)
        s.id == DiveDetailSectionId.media ? s.copyWith(visible: false) : s,
    ]);
    expect(read().diveDetailOrderCustomised, isFalse);

    await notifier.reorderDiveDetailSections(
      movedToTop(DiveDetailSectionId.notes),
    );
    await notifier.setDiveDetailSections([
      for (final s in read().diveDetailSections)
        s.id == DiveDetailSectionId.media ? s.copyWith(visible: true) : s,
    ]);
    expect(read().diveDetailOrderCustomised, isTrue);
  });

  test('a list in an order no default had is stored as the diver\'s own, '
      'as a read of it says', () async {
    final reversed = read().diveDetailSections.reversed.toList();
    await notifier.setDiveDetailSections(reversed);

    final resolved = resolveDiveDetailOrder(reversed, flag: false);
    expect(resolved.customised, isTrue);
    expect(read().diveDetailOrderCustomised, isTrue);
    expect(
      read().diveDetailSections.map((s) => s.id),
      reversed.map((s) => s.id),
    );
  });

  test('a list in an older default order follows the current one, '
      'as a read of it does', () async {
    final oldDefault = kShippedDiveDetailOrders.first;
    final byId = {
      for (final s in DiveDetailSectionConfig.defaultSections) s.id: s,
    };
    await notifier.setDiveDetailSections([
      for (final id in oldDefault)
        id == DiveDetailSectionId.media
            ? byId[id]!.copyWith(visible: false)
            : byId[id]!,
    ]);

    expect(read().diveDetailOrderCustomised, isFalse);
    expect(
      read().diveDetailSections.map((s) => s.id),
      DiveDetailSectionId.values,
    );
    expect(
      read().diveDetailSections
          .firstWhere((s) => s.id == DiveDetailSectionId.media)
          .visible,
      isFalse,
    );
  });

  test('folding leaves the flag alone', () async {
    await notifier.setDiveDetailSectionExpanded(
      DiveDetailSectionId.notes,
      true,
    );
    expect(read().diveDetailOrderCustomised, isFalse);
  });
}
