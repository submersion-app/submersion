import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/data/repositories/chart_preset_repository.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/settings/presentation/pages/chart_presets_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_rule_section.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_switch_groups.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_write_error.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';

/// The editor of one chart preset (issue #5504): its name, the rule that
/// picks it for a dive, its switches and its right axis metric. Every
/// change saves at once.
///
/// [presetId] is a named preset's id, or [kDefaultChartPresetId] for
/// Default, which is the diver's settings: it has no name and no rule, and
/// its switches write the same default columns they always have.
///
/// A view-only browser (issue #4165) shows a preset with every row locked
/// and says why, as it does a preference page.
class ChartPresetEditorPage extends ConsumerStatefulWidget {
  const ChartPresetEditorPage({super.key, required this.presetId});

  final String presetId;

  @override
  ConsumerState<ChartPresetEditorPage> createState() =>
      _ChartPresetEditorPageState();
}

class _ChartPresetEditorPageState extends ConsumerState<ChartPresetEditorPage> {
  final _name = TextEditingController();

  /// The preset as last edited here, shown until the stored list catches up
  /// so a switch does not flick back while its write lands.
  ChartPreset? _edited;

  /// The text this page last put in the name field: the stored name, until
  /// the diver types. Null before the field is first filled.
  String? _nameFilled;

  /// Whether the field holds something the diver typed. Only then is there
  /// a name to save: a field left as the page filled it must never write,
  /// or a rename made on another device since would be undone.
  bool get _nameTyped => _name.text != _nameFilled;

  /// A copy is being made, so a second tap on Duplicate makes no second one.
  var _duplicating = false;

  /// The preset as last shown and where it is stored, kept for [dispose],
  /// where `ref` can no longer be read.
  ChartPreset? _shown;
  ChartPresetRepository? _repository;

  bool get _isDefault => widget.presetId == kDefaultChartPresetId;

  @override
  void dispose() {
    // A name still in the field when the page is left with no tap and no
    // Enter (a back gesture, a shortcut) is saved, as every other change
    // here is. An empty one is dropped, and the old name kept.
    final shown = _shown;
    final name = validChartPresetName(_name.text);
    if (_nameTyped && shown != null && name != null && name != shown.name) {
      _repository?.rename(shown.id, name).ignore();
    }
    _name.dispose();
    super.dispose();
  }

  ChartPreset? _stored(List<ChartPreset>? named) {
    for (final preset in named ?? const <ChartPreset>[]) {
      if (preset.id == widget.presetId) return preset;
    }
    return null;
  }

  bool _sameContent(ChartPreset a, ChartPreset b) =>
      a.name == b.name && a.values == b.values && a.rule == b.rule;

  void _fillName(String name) {
    _nameFilled = name;
    if (_name.text != name) _name.text = name;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_isDefault) {
      return _scaffold(
        title: l10n.settings_chartPresets_defaultName,
        body: ListView(
          padding: const EdgeInsets.only(bottom: Spacing.s32),
          children: [
            const ViewOnlySettingsNote(),
            ChartPresetSwitchGroups(
              values: ref.watch(defaultChartPresetValuesProvider),
              onSwitchChanged: (s, on) => ref
                  .read(settingsProvider.notifier)
                  .updateChartDefaults(
                    (settings) => s.writeSetting(settings, on),
                  ),
              onRightAxisChanged: (metric) => ref
                  .read(settingsProvider.notifier)
                  .updateChartDefaults(
                    (settings) =>
                        settings.copyWith(defaultRightAxisMetric: metric),
                  ),
            ),
          ],
        ),
      );
    }

    final presets = ref.watch(chartPresetsProvider);
    // The stored list has caught up with the edit made here.
    ref.listen(chartPresetsProvider, (_, next) {
      final edited = _edited;
      final stored = _stored(next.value);
      if (stored == null) return;
      final caughtUp = edited == null || _sameContent(edited, stored);
      if (edited != null && caughtUp) setState(() => _edited = null);
      // A name changed elsewhere (another device, through sync) reaches a
      // field the diver has not typed in. One being typed is theirs to
      // finish, and a write of this page's own is waited for first.
      if (caughtUp && !_nameTyped && _nameFilled != stored.name) {
        _fillName(stored.name);
      }
    });
    final stored = _stored(presets.value);
    if (stored == null) {
      return _scaffold(
        title: l10n.settings_chartPresets_title,
        body: presets.isLoading && !presets.hasValue
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: Padding(
                  padding: const EdgeInsets.all(Spacing.s24),
                  child: Text(
                    // A list that could not be read is not a preset gone.
                    presets.hasError && !presets.hasValue
                        ? '${l10n.common_label_error}: ${presets.error}'
                        : l10n.settings_chartPresets_editor_notFound,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
      );
    }
    final preset = _edited ?? stored;
    _shown = preset;
    _repository = ref.read(chartPresetRepositoryProvider);
    if (_nameFilled == null) _fillName(preset.name);

    return _scaffold(
      title: preset.name,
      actions: [
        if (offersLogbookChanges)
          IconButton(
            icon: const Icon(Icons.copy_outlined),
            tooltip: l10n.settings_chartPresets_editor_duplicate,
            onPressed: () => _duplicate(preset),
          ),
      ],
      body: ListView(
        padding: const EdgeInsets.only(bottom: Spacing.s32),
        children: [
          const ViewOnlySettingsNote(),
          ViewOnlyLock(child: _nameField(l10n)),
          ChartPresetRuleSection(
            rule: preset.rule,
            onChanged: (rule) => _save((p) => p.copyWith(rule: rule)),
          ),
          ChartPresetSwitchGroups(
            values: preset.values,
            onSwitchChanged: (s, on) =>
                _save((p) => p.copyWith(values: p.values.withSwitch(s, on))),
            onRightAxisChanged: (ProfileRightAxisMetric metric) => _save(
              (p) => p.copyWith(values: p.values.withRightAxisMetric(metric)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _nameField(AppLocalizations l10n) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Spacing.s16,
      Spacing.s16,
      Spacing.s16,
      Spacing.s8,
    ),
    child: TextField(
      controller: _name,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.done,
      inputFormatters: [
        LengthLimitingTextInputFormatter(kChartPresetNameMaxLength),
      ],
      decoration: InputDecoration(
        labelText: l10n.settings_chartPresets_nameLabel,
        border: const OutlineInputBorder(),
      ),
      onSubmitted: (_) => _rename(),
      onTapOutside: (_) {
        FocusManager.instance.primaryFocus?.unfocus();
        _rename();
      },
    ),
  );

  Widget _scaffold({
    required String title,
    required Widget body,
    List<Widget> actions = const [],
  }) => Scaffold(
    appBar: AppBar(
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.pop(),
        tooltip: context.l10n.common_action_back,
      ),
      actions: actions,
    ),
    body: body,
  );

  /// The preset as this page last left it: an edit still being written, or
  /// the stored one. Every change starts from this, never from the copy a
  /// control captured when the page last built, so two changes made before
  /// a rebuild both land.
  ChartPreset? get _latest =>
      _edited ?? _stored(ref.read(chartPresetsProvider).value);

  /// Saves the name the diver typed. An empty one is refused: the field goes
  /// back to the name the preset has.
  Future<void> _rename() async {
    final current = _latest;
    if (current == null || !_nameTyped) return;
    final name = validChartPresetName(_name.text);
    if (name == null || name == current.name) {
      _fillName(current.name);
      return;
    }
    _fillName(name);
    final repository = ref.read(chartPresetRepositoryProvider);
    final renamed = current.copyWith(name: name);
    setState(() => _edited = renamed);
    try {
      await repository.rename(current.id, name);
    } catch (error) {
      _writeFailed(renamed, error);
      // The field goes back to the name that is stored.
      if (mounted) _fillName(_latest?.name ?? current.name);
      return;
    }
    // The page may have been left while the write ran.
    if (mounted) ref.invalidate(chartPresetsProvider);
  }

  /// Applies [change] to the preset and writes its switches, axis metric
  /// and rule on top of the config as it was stored, so keys a newer
  /// version wrote are kept.
  Future<void> _save(ChartPreset Function(ChartPreset preset) change) async {
    final current = _latest;
    if (current == null) return;
    final next = change(current);
    // A tap on the choice already selected changes nothing, and writing it
    // anyway would queue the preset for sync with a newer clock.
    if (_sameContent(next, current)) return;
    final repository = ref.read(chartPresetRepositoryProvider);
    setState(() => _edited = next);
    try {
      await repository.updateConfig(
        next.id,
        next.values,
        next.rule,
        raw: next.rawConfig,
      );
    } catch (error) {
      _writeFailed(next, error);
      return;
    }
    if (mounted) ref.invalidate(chartPresetsProvider);
  }

  /// A write did not land: the page goes back to what is stored, unless a
  /// later change has already replaced [attempted], and says what happened.
  void _writeFailed(ChartPreset attempted, Object error) {
    if (!mounted) return;
    if (identical(_edited, attempted)) setState(() => _edited = null);
    ChartPresetWriteError.of(context).show(error);
  }

  /// Makes a copy named after [preset] ("Tech CCR copy") directly after it,
  /// with the same values and no rule, and opens it in place of this page.
  Future<void> _duplicate(ChartPreset preset) async {
    if (_duplicating) return;
    _duplicating = true;
    final l10n = context.l10n;
    final failure = ChartPresetWriteError.of(context);
    // The copy's name keeps the word that marks it as one, within the limit,
    // which counts characters as the diver sees them.
    final suffix = l10n.settings_chartPresets_editor_copyName('').trim();
    final room = kChartPresetNameMaxLength - suffix.characters.length - 1;
    final base = preset.name.characters.length <= room
        ? preset.name
        : preset.name.characters.take(room).toString().trim();
    final ChartPreset copy;
    try {
      copy = await ref
          .read(chartPresetRepositoryProvider)
          .create(
            diverId: preset.diverId,
            name:
                validChartPresetName(
                  l10n.settings_chartPresets_editor_copyName(base),
                ) ??
                preset.name,
            values: preset.values,
            afterId: preset.id,
          );
    } catch (error) {
      // No copy was made: the page stays, and Duplicate works again.
      _duplicating = false;
      failure.show(error);
      return;
    }
    // Left set: this page is replaced by the copy's, and a tap that lands
    // before it is must not make another.
    if (!mounted) return;
    ref.invalidate(chartPresetsProvider);
    context.pushReplacement(chartPresetEditorLocation(copy.id));
  }
}
