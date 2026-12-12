import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// How the Near-misses card on the dive page lays out its reports. Stored by
/// name; an unknown name falls back to [cards].
enum DiveIncidentsLayout {
  /// One card per report: category, severity, what happened, and what
  /// contributed and would help next time.
  cards,

  /// One line per report: what happened, its category and its severity.
  compact,

  /// The compact lines under a heading per severity, most serious first.
  bySeverity,
}

/// The [DiveIncidentsLayout] chosen for the library: the same on every dive
/// and for every diver profile, and synced like the library's other display
/// settings.
final diveIncidentsLayoutProvider =
    StateNotifierProvider<DiveIncidentsLayoutNotifier, DiveIncidentsLayout>((
      ref,
    ) {
      final settings = ref.watch(appSettingsRepositoryProvider);
      final notifier = DiveIncidentsLayoutNotifier(settings);
      // A layout synced from another device, or brought back by a restore,
      // ticks the settings table. The tick fires for every key; a re-read
      // that finds the layout shown changes nothing.
      final subscription = settings.watchSettingsChanges().listen(
        (_) => logFailure(
          notifier.reload(),
          DiveIncidentsLayoutNotifier,
          'reload',
        ),
      );
      ref.onDispose(subscription.cancel);
      return notifier;
    });

class DiveIncidentsLayoutNotifier extends StateNotifier<DiveIncidentsLayout> {
  DiveIncidentsLayoutNotifier(this._settings)
    : super(DiveIncidentsLayout.cards) {
    logFailure(reload(), DiveIncidentsLayoutNotifier, 'prime');
  }

  static const String settingKey = 'dive_incidents_layout';
  final AppSettingsRepository _settings;

  /// Counts the layouts chosen here. A read that started before the latest
  /// choice must not undo it, whatever it finds.
  int _choices = 0;

  /// The layout last read from, or written to, the store; null until known.
  DiveIncidentsLayout? _stored;

  /// The save last started; the next one waits for it.
  Future<void> _lastSave = Future<void>.value();

  /// Saves started and not yet finished. While any is, the store may still
  /// hold the layout being replaced, so a read is not shown.
  int _saving = 0;

  /// Shows the stored layout. Nothing changes for no stored layout, an
  /// unknown name, a save in flight, or a layout chosen here since the read
  /// began. The tick of a save's own write re-reads once it has finished.
  Future<void> reload() async {
    if (_saving > 0) return;
    final choices = _choices;
    final raw = await _settings.getRawSetting(settingKey);
    final stored = DiveIncidentsLayout.values.asNameMap()[raw];
    if (!mounted || _saving > 0 || choices != _choices || stored == null) {
      return;
    }
    _stored = stored;
    state = stored;
  }

  /// Shows [layout] and saves it, after every earlier save, so the layout
  /// chosen last is the one left in the store.
  ///
  /// Picking the layout already shown and stored writes nothing, so it wakes
  /// no sync. The returned future fails when the save does, so the caller
  /// can tell the diver; the layout stored before then comes back, unless
  /// another was chosen since.
  Future<void> setLayout(DiveIncidentsLayout layout) {
    if (layout == state && layout == _stored) return Future<void>.value();
    final choice = ++_choices;
    state = layout;
    final previous = _lastSave;
    _saving++;
    final save = () async {
      try {
        await previous;
      } catch (_) {
        // That save's own caller was told; this one still runs.
      }
      try {
        await _settings.setRawSetting(settingKey, layout.name);
        _stored = layout;
      } catch (_) {
        // Nothing stored yet reads as the default.
        if (mounted && choice == _choices) {
          state = _stored ?? DiveIncidentsLayout.cards;
        }
        rethrow;
      } finally {
        _saving--;
      }
    }();
    _lastSave = save;
    return save;
  }
}
