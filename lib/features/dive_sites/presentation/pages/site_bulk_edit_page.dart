import 'package:flutter/material.dart';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show Value;
import 'package:go_router/go_router.dart';

import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' show DiveSitesCompanion;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_field_gate.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/dive_sites/data/services/bulk_site_edit_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    show SiteDifficulty;
import 'package:submersion/features/dive_sites/domain/entities/site_bulk_edit_request.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/site_difficulty_display.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/edit_sections/site_type_chips.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';
import 'package:submersion/features/rules/data/services/rule_undo_service.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/features/rules/presentation/run_rules_after_edit.dart';
import 'package:submersion/features/site_types/presentation/site_type_display.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_input_widget.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_picker_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/bulk_edit/bulk_change_summary.dart';
import 'package:submersion/shared/bulk_edit/bulk_membership_editor.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';
import 'package:submersion/shared/widgets/forms/form_section.dart';
import 'package:submersion/shared/widgets/forms/responsive_form_columns.dart';

part 'site_bulk_edit_page_classification.dart';
part 'site_bulk_edit_page_rows.dart';
part 'site_bulk_edit_page_save.dart';

/// A field the page can switch on. The text fields come first, in the order
/// the Location section shows them.
enum _Field {
  country,
  region,
  city,
  island,
  bodyOfWater,
  waterType,
  difficulty,
  entry,
  exit,
}

const _textFields = [
  _Field.country,
  _Field.region,
  _Field.city,
  _Field.island,
  _Field.bodyOfWater,
];

/// Edits the selected sites together (issue #1973): location, water type,
/// difficulty, site types, tags, and entry and exit methods. Library sites
/// the profile may not edit are left out and counted. One Save writes every
/// edited site in one transaction, and a SnackBar offers Undo.
class SiteBulkEditPage extends ConsumerStatefulWidget {
  const SiteBulkEditPage({super.key, required this.siteIds});

  final List<String> siteIds;

  @override
  ConsumerState<SiteBulkEditPage> createState() => _SiteBulkEditPageState();
}

class _SiteBulkEditPageState extends ConsumerState<SiteBulkEditPage> {
  static final _log = LoggerService.forClass(SiteBulkEditPage);

  late final Future<void> _loading = _load();

  /// The sites the edit writes, and the library sites it leaves out.
  List<String> _editable = const [];
  int _skipped = 0;
  String? _actingDiverId;

  final Set<_Field> _enabled = {};
  final Map<_Field, TextEditingController> _text = {
    for (final f in _textFields) f: TextEditingController(),
  };
  WaterType? _waterType;
  SiteDifficulty? _difficulty;
  SiteMethodsMode _entryMode = SiteMethodsMode.add;
  SiteMethodsMode _exitMode = SiteMethodsMode.add;
  Set<EntryMethod> _entryPicked = {};
  Set<EntryMethod> _exitPicked = {};

  List<BulkMembershipItem> _tagMembers = [];
  Map<String, int> _tagCounts = {};
  MembershipDelta _tagDelta = MembershipDelta.empty;
  List<BulkMembershipItem> _typeMembers = [];
  Map<String, int> _typeCounts = {};
  MembershipDelta _typeDelta = MembershipDelta.empty;

  /// The rows picked through Add, switched on for every site even when some
  /// already have them.
  ({int serial, Set<String> ids})? _typeEnsureOn;
  ({int serial, Set<String> ids})? _tagEnsureOn;

  bool _saving = false;

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Splits off the read-only library sites, then reads the tags and types
  /// the editable sites carry, for the membership editors.
  Future<void> _load() async {
    try {
      await _read();
    } catch (e, stackTrace) {
      _log.error(
        'Could not load sites for bulk edit',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> _read() async {
    final service = ref.read(bulkSiteEditServiceProvider);
    final classification = ref.read(siteClassificationRepositoryProvider);
    _actingDiverId = await ref.read(validatedCurrentDiverIdProvider.future);
    final parts = await service.partitionEditable(
      widget.siteIds,
      actingDiverId: _actingDiverId,
    );
    // In chunks, as the service reads, so a very large selection stays
    // under SQLite's bound-variable limit.
    final tagsBySite = <String, List<Tag>>{};
    final typesBySite = <String, List<SiteTypeEntity>>{};
    for (final part in parts.editable.slices(500)) {
      tagsBySite.addAll(await classification.getTagsBySite(siteIds: part));
      typesBySite.addAll(await classification.getTypesBySite(siteIds: part));
    }
    if (!mounted) return;
    final l10n = context.l10n;
    final tagCounts = <String, int>{};
    final tagItems = <String, BulkMembershipItem>{};
    for (final tags in tagsBySite.values) {
      for (final t in tags) {
        tagCounts[t.id] = (tagCounts[t.id] ?? 0) + 1;
        tagItems[t.id] ??= _tagItem(t);
      }
    }
    final typeCounts = <String, int>{};
    final typeItems = <String, BulkMembershipItem>{};
    for (final types in typesBySite.values) {
      for (final t in types) {
        typeCounts[t.id] = (typeCounts[t.id] ?? 0) + 1;
        typeItems[t.id] ??= BulkMembershipItem(
          id: t.id,
          label: t.localizedName(l10n),
          icon: Icons.category_outlined,
        );
      }
    }
    setState(() {
      _editable = parts.editable;
      _skipped = parts.skipped.length;
      _tagCounts = tagCounts;
      _tagMembers = tagItems.values.toList();
      _typeCounts = typeCounts;
      _typeMembers = typeItems.values.toList();
    });
  }

  BulkMembershipItem _tagItem(Tag t) =>
      BulkMembershipItem(id: t.id, label: t.name, icon: Icons.label_outline);

  /// setState for the part files, whose extensions may not call it.
  void _update(VoidCallback fn) => setState(fn);

  void _toggle(_Field field, bool on) => setState(() {
    if (on) {
      _enabled.add(field);
    } else {
      _enabled.remove(field);
    }
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<void>(
      future: _loading,
      builder: (context, snapshot) {
        final loaded = snapshot.connectionState == ConnectionState.done;
        final failed = snapshot.hasError;
        // The selection until the editable sites are known, and when none
        // is: the page then explains why, under the count the diver chose.
        final count = loaded && _editable.isNotEmpty
            ? _editable.length
            : widget.siteIds.length;
        final canSave = loaded && !failed && _editable.isNotEmpty;
        // A save in flight finishes before the page may close, so its Undo
        // is always offered.
        return PopScope(
          canPop: !_saving,
          child: Scaffold(
            appBar: AppBar(
              title: Text(l10n.diveSites_bulkEdit_title(count)),
              actions: [
                if (canSave)
                  AppBarTextAction(
                    key: const ValueKey('siteBulk_save'),
                    label: l10n.common_action_save,
                    busy: _saving,
                    onPressed: _saving ? null : _save,
                  ),
              ],
            ),
            body: switch ((loaded, failed)) {
              (false, _) => const Center(child: CircularProgressIndicator()),
              (_, true) => _message(l10n.diveSites_bulkEdit_loadFailed),
              // Nothing skipped means every selected site was deleted
              // since it was picked, not that a library holds them.
              _ when _editable.isEmpty => _message(
                _skipped == 0
                    ? l10n.diveSites_bulkEdit_allGone
                    : l10n.diveSites_bulkEdit_allSkipped,
              ),
              _ => _form(),
            },
          ),
        );
      },
    );
  }

  Widget _message(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );

  Widget _form() {
    final l10n = context.l10n;
    return ResponsiveFormColumns(
      children: [
        FormSection(
          label: l10n.diveSites_edit_group_location,
          expanded: true,
          onToggle: null,
          children: [
            for (final f in _textFields) _textRow(f),
            _waterTypeRow(),
            _difficultyRow(),
          ],
        ),
        FormSection(
          label: l10n.diveSites_bulkEdit_sectionClassification,
          expanded: true,
          onToggle: null,
          children: [_typesEditor(), _tagsEditor()],
        ),
        FormSection(
          label: l10n.diveSites_bulkEdit_sectionAccess,
          expanded: true,
          onToggle: null,
          children: [_methodsRow(_Field.entry), _methodsRow(_Field.exit)],
        ),
        if (_skipped > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
            child: Text(
              l10n.diveSites_bulkEdit_skipped(_skipped),
              key: const ValueKey('siteBulk_skipped'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}
