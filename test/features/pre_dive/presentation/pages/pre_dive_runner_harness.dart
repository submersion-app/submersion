import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/overdue_service_entry.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_session_repository.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/domain/services/checklist_session_engine.dart';
import 'package:submersion/features/pre_dive/presentation/pages/pre_dive_session_runner_page.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

typedef ItemWrite = ({
  String itemId,
  PreDiveItemState state,
  double? valueNumber,
  String? note,
});

/// An in-memory session store: writes change what the page's real providers
/// read next, so a test can answer a dialog and then tap on. Stamps come from
/// `package:clock`, which a widget test advances with `tester.pump(duration)`.
class FakeRunStore implements PreDiveSessionRepository {
  FakeRunStore(this.session, this.items, this.sections);

  PreDiveSession session;
  List<PreDiveSessionItem> items;
  List<PreDiveSessionSection> sections;

  final writes = <ItemWrite>[];
  final reconfirmed = <String>[];
  final failed = <String>[];
  final completed = <String>[];

  /// The run was completed on another device: every write is refused.
  bool lockedElsewhere = false;

  /// Off, the store changes without telling the page, as when a sync or a
  /// write has landed and the page's providers have not caught up yet.
  bool announceChanges = true;

  /// How long each read of the run takes, as when a sync holds the database.
  Duration readDelay = Duration.zero;

  Future<T> _read<T>(T Function() value) async {
    if (readDelay > Duration.zero) await Future<void>.delayed(readDelay);
    return value();
  }

  bool _isTick(String id, DateTime tickedAt) => items.any(
    (i) =>
        i.id == id &&
        i.state == PreDiveItemState.done &&
        i.completedAt == tickedAt,
  );

  final _changes = StreamController<void>.broadcast();

  void _announce() {
    if (announceChanges) announce();
  }

  /// Tells the page that the store changed.
  void announce() => _changes.add(null);

  void _refuseIfLocked() {
    if (lockedElsewhere) throw StateError('locked');
  }

  void _replace(
    String id,
    PreDiveSessionItem Function(PreDiveSessionItem i) change,
  ) {
    items = [for (final i in items) i.id == id ? change(i) : i];
    _announce();
  }

  @override
  Stream<void> watchSessionsChanges() => _changes.stream;

  @override
  Future<PreDiveSession?> getSessionById(String id) => _read(
    () => lockedElsewhere
        ? session.copyWith(status: PreDiveSessionStatus.completed)
        : session,
  );

  @override
  Future<List<PreDiveSessionItem>> getItemsForSession(String id) =>
      _read(() => items);

  @override
  Future<List<PreDiveSessionSection>> getSectionsForSession(String id) =>
      _read(() => sections);

  @override
  Future<void> updateItemState({
    required String sessionId,
    required String itemId,
    required PreDiveItemState state,
    double? valueNumber,
    String? valueText,
    String? note,
    List<OverdueServiceEntry>? overdueServices,
    double? sourceValueNumber,
    bool clearsReading = false,
  }) async {
    _refuseIfLocked();
    writes.add((
      itemId: itemId,
      state: state,
      valueNumber: valueNumber,
      note: note,
    ));
    _replace(
      itemId,
      (i) => i.copyWith(
        state: state,
        completedAt: state == PreDiveItemState.pending ? null : clock.now(),
        reconfirmedAt: null,
        valueNumber: clearsReading ? null : valueNumber ?? i.valueNumber,
        note: note ?? i.note,
        sourceValueNumber: sourceValueNumber ?? i.sourceValueNumber,
      ),
    );
  }

  @override
  Future<bool> recordReconfirmed({
    required String sessionId,
    required String itemId,
    required DateTime tickedAt,
  }) async {
    _refuseIfLocked();
    if (!_isTick(itemId, tickedAt)) return false;
    reconfirmed.add(itemId);
    _replace(itemId, (i) => i.copyWith(reconfirmedAt: clock.now()));
    return true;
  }

  @override
  Future<bool> recordRecheckFailed({
    required String sessionId,
    required String itemId,
    required DateTime tickedAt,
  }) async {
    _refuseIfLocked();
    if (!_isTick(itemId, tickedAt)) return false;
    failed.add(itemId);
    _replace(
      itemId,
      (i) => i.copyWith(
        state: PreDiveItemState.pending,
        completedAt: null,
        reconfirmedAt: null,
        recheckFailedAt: clock.now(),
      ),
    );
    return true;
  }

  @override
  Future<bool> completeSession(String id) async {
    _refuseIfLocked();
    if (!ChecklistSessionEngine.canComplete(items)) return false;
    completed.add(id);
    session = session.copyWith(
      status: PreDiveSessionStatus.completed,
      completedAt: clock.now(),
    );
    _announce();
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _created = DateTime(2026, 12, 13);

PreDiveSession run({
  bool strict = true,
  PreDiveSessionStatus status = PreDiveSessionStatus.inProgress,
}) => PreDiveSession(
  id: 's1',
  templateName: 'CCR Build',
  strictOrder: strict,
  startedAt: _created,
  status: status,
  createdAt: _created,
  updatedAt: _created,
);

/// 'Step [n]'. With [minutesAgo] it is resolved that long before now.
PreDiveSessionItem step(
  int n, {
  String? title,
  String notes = '',
  PreDiveItemState? state,
  int? minutesAgo,
  bool required = true,
  bool valueOptional = false,
  PreDiveItemType type = PreDiveItemType.check,
  String? sectionId,
  String? label,
  String? unit,
  double? min,
  double? max,
  double? value,
  String? sourceItemId,
}) => PreDiveSessionItem(
  id: 'i$n',
  sessionId: 's1',
  title: title ?? 'Step $n',
  notes: notes,
  sortOrder: n,
  sectionId: sectionId,
  itemType: type,
  isRequired: required,
  valueOptional: valueOptional,
  state:
      state ??
      (minutesAgo == null ? PreDiveItemState.pending : PreDiveItemState.done),
  completedAt: minutesAgo == null
      ? null
      : clock.now().subtract(Duration(minutes: minutesAgo)),
  valueLabel: label,
  valueUnit: unit,
  valueMin: min,
  valueMax: max,
  valueNumber: value,
  sourceItemId: sourceItemId,
  createdAt: _created,
  updatedAt: _created,
);

PreDiveSessionSection section(String id, String title, int order) =>
    PreDiveSessionSection(
      id: id,
      sessionId: 's1',
      title: title,
      sortOrder: order,
      createdAt: _created,
      updatedAt: _created,
    );

/// Pumps the run screen over a [FakeRunStore] with the page's real providers.
Future<FakeRunStore> pumpRun(
  WidgetTester tester, {
  required List<PreDiveSessionItem> items,
  PreDiveSession? session,
  List<PreDiveSessionSection> sections = const [],
  ChecklistRecheckPause pause = ChecklistRecheckPause.min10,
  SettingsNotifier? settings,
  Size size = const Size(400, 800),
  double textScale = 1,
  bool hideDone = false,
  bool nested = false,
  List<dynamic> overrides = const [],
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({'pre_dive_hide_done': hideDone});
  final prefs = await SharedPreferences.getInstance();
  final store = FakeRunStore(session ?? run(), items, sections);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        preDiveSessionRepositoryProvider.overrideWithValue(store),
        settingsProvider.overrideWith(
          (ref) =>
              settings ??
              MockSettingsNotifier(AppSettings(checklistRecheckPause: pause)),
        ),
        ...overrides.cast(),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        // The app shows this page in a shell, whose navigator is not the one
        // dialogs open on.
        home: nested
            ? Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) =>
                      const PreDiveSessionRunnerPage(sessionId: 's1'),
                ),
              )
            : const PreDiveSessionRunnerPage(sessionId: 's1'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}
