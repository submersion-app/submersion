import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_browse.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_filters.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_routes.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_state.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_model_page.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_model_view.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_record_row.dart';
import 'package:submersion/features/equipment/presentation/helpers/catalogue_suggestion_actions.dart';
import 'package:submersion/features/equipment/presentation/providers/catalogue_gear_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// How wide a wide window lays the list out beside the chosen model: the
/// width of the app's other list panes, wide enough for a name and a line
/// of specs.
const double kCatalogueBrowserListWidth = 420;

/// The built-in equipment catalogue, one type at a time (issue #5301): to
/// compare models, and to find something close when the diver's own model
/// is not listed. Narrowed by maker and words, sorted by name or a spec.
/// Words that find nothing list the models they are a typo of (issue #5770).
///
/// With [onPick] it is the gear editor's picker: no comparing, and a
/// model's page offers "Use this model", which hands it to [onPick].
class CatalogueBrowserPage extends ConsumerStatefulWidget {
  const CatalogueBrowserPage({
    super.key,
    this.initialType,
    this.initialMaker,
    this.initialWords,
    this.typeLocked = false,
    this.onPick,
  });

  final EquipmentType? initialType;
  final String? initialMaker;
  final String? initialWords;
  final bool typeLocked;
  final ValueChanged<EquipmentCatalogueRecord>? onPick;

  bool get isPicking => onPick != null;

  @override
  ConsumerState<CatalogueBrowserPage> createState() =>
      _CatalogueBrowserPageState();
}

class _CatalogueBrowserPageState extends ConsumerState<CatalogueBrowserPage> {
  late final TextEditingController _search = TextEditingController(
    text: widget.initialWords ?? '',
  );

  /// Null until the catalogue is known, which decides the starting type.
  CatalogueBrowseQuery? _query;

  /// The models ticked to compare, in the order ticked.
  List<String> _ticked = const [];

  /// The model a wide window shows beside the list.
  String? _selectedId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  CatalogueBrowseQuery _startingQuery(EquipmentCatalogue catalogue) {
    final counts = catalogue.typeCounts;
    // A locked type stays, models or none: an existing item picks within
    // its own type, and one of another type would bring that type's specs.
    final locked = widget.typeLocked ? widget.initialType : null;
    final type =
        locked ??
        [
          widget.initialType,
          ref.read(catalogueBrowserLastTypeProvider),
          counts.keys.first,
        ].firstWhere((t) => t != null && counts.containsKey(t))!;
    // A maker in any spelling or alias opens on the catalogue's own; one
    // the type has no models of is dropped rather than emptying the list.
    final makerKey = catalogueNameKey(widget.initialMaker ?? '');
    String? maker;
    for (final MapEntry(key: name, value: keys)
        in catalogue.manufacturerKeys(type).entries) {
      if (makerKey.isNotEmpty && keys.contains(makerKey)) maker = name;
    }
    return CatalogueBrowseQuery(type: type, maker: maker, words: _search.text);
  }

  void _setQuery(CatalogueBrowseQuery query) {
    final typeChanged = query.type != _query?.type;
    setState(() {
      _query = query;
      if (typeChanged) {
        _ticked = const [];
        _selectedId = null;
      }
    });
    if (typeChanged) {
      ref.read(catalogueBrowserLastTypeProvider.notifier).state = query.type;
    }
  }

  void _tick(String id, bool on) {
    if (on && _ticked.length >= kCatalogueCompareMax) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(context.l10n.equipment_catalogueBrowser_compareLimit),
          ),
        );
      return;
    }
    setState(() {
      _ticked = on
          ? [..._ticked, id]
          : [
              for (final t in _ticked)
                if (t != id) t,
            ];
    });
  }

  void _open(EquipmentCatalogueRecord record, {required bool wide}) {
    if (wide) {
      setState(() => _selectedId = record.id);
      return;
    }
    final onPick = widget.onPick;
    if (onPick != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              CatalogueModelPage(recordId: record.id, onPick: onPick),
        ),
      );
      return;
    }
    context.push(catalogueRecordLocation(record.id));
  }

  void _suggestModel() {
    final query = _query;
    suggestCatalogueModel(
      context,
      ref,
      type: query?.type,
      maker: query?.maker,
      model: _search.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final catalogueValue = ref.watch(equipmentCatalogueProvider);
    final catalogue = catalogueValue.value;
    final title = Text(
      widget.isPicking
          ? l10n.equipment_catalogueBrowser_pickTitle
          : l10n.equipment_catalogueBrowser_title,
    );
    if (catalogue == null) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: catalogueValue.isLoading
            ? const Center(child: CircularProgressIndicator())
            : _Message(l10n.equipment_catalogueBrowser_unavailable),
      );
    }
    if (catalogue.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: _Message(l10n.equipment_catalogueBrowser_unavailable),
      );
    }
    // A newer catalogue copy can lack the type on screen: start over on
    // one it has, rather than keep a type the type list no longer holds.
    if (_query case final shown?
        when !widget.typeLocked &&
            !catalogue.typeCounts.containsKey(shown.type)) {
      _query = null;
      _ticked = const [];
      _selectedId = null;
    }
    final query = _query ??= _startingQuery(catalogue);
    final wide = ResponsiveBreakpoints.isMasterDetail(context);
    final list = _List(
      catalogue: catalogue,
      query: query,
      search: _search,
      typeLocked: widget.typeLocked,
      ticked: widget.isPicking ? null : _ticked,
      selectedId: wide ? _selectedId : null,
      onQuery: _setQuery,
      onTick: _tick,
      onOpen: (record) => _open(record, wide: wide),
      onSuggest: _suggestModel,
    );
    final selected = _selectedId == null ? null : catalogue.byId(_selectedId!);
    return Scaffold(
      appBar: AppBar(
        title: title,
        actions: [
          if (!widget.isPicking && _ticked.length >= 2)
            AppBarTextAction(
              key: const ValueKey('catalogue-compare'),
              label: l10n.equipment_catalogueBrowser_compare(_ticked.length),
              onPressed: () => context.push(catalogueCompareLocation(_ticked)),
            ),
        ],
      ),
      body: !wide
          ? list
          : Row(
              children: [
                SizedBox(width: kCatalogueBrowserListWidth, child: list),
                const VerticalDivider(width: 1),
                Expanded(
                  child: selected == null
                      ? _Message(l10n.equipment_catalogueBrowser_choosePrompt)
                      : CatalogueModelView(
                          key: ValueKey('catalogue-pane-${selected.id}'),
                          recordId: selected.id,
                          onPick: widget.onPick,
                          onOpenRecord: (other) =>
                              setState(() => _selectedId = other.id),
                        ),
                ),
              ],
            ),
    );
  }
}

/// The filters, the count line and the list of models.
class _List extends ConsumerWidget {
  const _List({
    required this.catalogue,
    required this.query,
    required this.search,
    required this.typeLocked,
    required this.ticked,
    required this.selectedId,
    required this.onQuery,
    required this.onTick,
    required this.onOpen,
    required this.onSuggest,
  });

  final EquipmentCatalogue catalogue;
  final CatalogueBrowseQuery query;
  final TextEditingController search;
  final bool typeLocked;

  /// Null in pick mode: no boxes to tick.
  final List<String>? ticked;
  final String? selectedId;
  final ValueChanged<CatalogueBrowseQuery> onQuery;
  final void Function(String id, bool on) onTick;
  final ValueChanged<EquipmentCatalogueRecord> onOpen;
  final VoidCallback onSuggest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final gear =
        ref.watch(catalogueGearByRecordProvider).value ??
        const <String, List<Object>>{};
    final matches = browseCatalogue(catalogue, query);
    final records = matches.isEmpty
        ? closestInCatalogue(catalogue, query)
        : matches;
    final date = catalogue.generatedAt;
    final count = l10n.equipment_catalogueBrowser_modelCount(records.length);
    return Column(
      children: [
        CatalogueBrowserFilters(
          catalogue: catalogue,
          query: query,
          search: search,
          typeLocked: typeLocked,
          onChanged: onQuery,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              matches.isEmpty && records.isNotEmpty
                  ? l10n.equipment_catalogueBrowser_closest
                  : date == null
                  ? count
                  : l10n.equipment_catalogueBrowser_header(
                      count,
                      units.formatDate(date),
                    ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Expanded(
          child: records.isEmpty
              ? _NoMatch(type: query.type, onSuggest: onSuggest)
              : ListView.builder(
                  itemCount: records.length + 1,
                  itemBuilder: (context, index) {
                    if (index == records.length) {
                      return ListTile(
                        leading: const Icon(Icons.add_comment_outlined),
                        title: Text(l10n.equipment_catalogueBrowser_cantFind),
                        onTap: onSuggest,
                      );
                    }
                    final record = records[index];
                    final ticks = ticked;
                    return CatalogueRecordRow(
                      key: ValueKey('catalogue-row-${record.id}'),
                      record: record,
                      sortKey: query.sortKey,
                      inYourGear: gear.containsKey(record.id),
                      selected: record.id == selectedId,
                      ticked: ticks?.contains(record.id) ?? false,
                      onTick: ticks == null
                          ? null
                          : (on) => onTick(record.id, on),
                      onTap: () => onOpen(record),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _NoMatch extends StatelessWidget {
  const _NoMatch({required this.type, required this.onSuggest});

  final EquipmentType type;
  final VoidCallback onSuggest;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.equipment_catalogueBrowser_noMatch(type.localizedName(l10n)),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Spacing.s12),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_comment_outlined),
              label: Text(l10n.equipment_catalogueBrowser_suggestModel),
              onPressed: onSuggest,
            ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
