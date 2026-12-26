import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/data/services/osm_place_search_service.dart';
import 'package:submersion/features/dive_centers/domain/entities/osm_place.dart';
import 'package:submersion/features/dive_centers/presentation/providers/osm_place_search_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the sheet that looks a dive center up on OpenStreetMap (issue
/// #4663), already searching for [name] with the [city] and [country] when
/// they are known. Pops with the place picked, or null when closed; nothing
/// is filled in here.
Future<OsmPlace?> showDiveCenterSearchSheet(
  BuildContext context, {
  required String name,
  String? city,
  String? country,
}) => showModalBottomSheet<OsmPlace>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) =>
      DiveCenterSearchSheet(name: name, city: city, country: country),
);

/// The search box and matches of [showDiveCenterSearchSheet].
///
/// It searches on opening, on the button and on Enter, and never while the
/// diver types: Nominatim's usage policy forbids that.
class DiveCenterSearchSheet extends ConsumerStatefulWidget {
  const DiveCenterSearchSheet({
    super.key,
    required this.name,
    this.city,
    this.country,
  });

  final String name;
  final String? city;
  final String? country;

  @override
  ConsumerState<DiveCenterSearchSheet> createState() =>
      _DiveCenterSearchSheetState();
}

class _DiveCenterSearchSheetState extends ConsumerState<DiveCenterSearchSheet> {
  late final String _name = widget.name.trim();

  /// What the sheet opens with: the name and where the center is known to be.
  late final String _firstQuery = [
    _name,
    widget.city?.trim() ?? '',
    widget.country?.trim() ?? '',
  ].where((part) => part.isNotEmpty).join(', ');

  late final _text = TextEditingController(text: _firstQuery);

  /// Counts the searches, so the answer to an older one is dropped.
  int _searches = 0;

  /// The text last searched for.
  String _query = '';

  /// What the newest search came back with; null while it runs.
  OsmPlaceSearch? _result;

  @override
  void initState() {
    super.initState();
    unawaited(_search(_firstQuery));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final query = _text.text.trim();
    final running = _result == null && query == _query;
    if (query.isEmpty || running) return;
    _restart(query);
  }

  /// Searches for what the box says by now, or as before when it is blank.
  void _retry() {
    final query = _text.text.trim();
    _restart(query.isEmpty ? _query : query);
  }

  /// Searches again, showing at once that it does.
  void _restart(String query) {
    unawaited(_search(query));
    setState(() {});
  }

  Future<void> _search(String query) async {
    final search = ++_searches;
    _query = query;
    _result = null;
    final result = await ref
        .read(osmPlaceSearchServiceProvider)
        .search(
          query,
          // The town may be what does not match, so the name is tried alone.
          fallbackQuery: query == _firstQuery && query != _name ? _name : null,
          languageCode: ref.read(placeNameLanguageProvider),
        );
    if (!mounted || search != _searches) return;
    if (result case OsmPlacesFound(
      query: final searched,
    ) when searched != query && _text.text.trim() == query) {
      _text.text = searched;
    }
    setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the service, and the client it closes, for as long as the sheet.
    ref.watch(osmPlaceSearchServiceProvider);
    final l10n = context.l10n;
    final result = _result;
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: Spacing.s16,
        right: Spacing.s16,
        // The keyboard, or else the system's navigation bar: the sheet's own
        // safe area leaves the bottom edge out.
        bottom:
            MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.paddingOf(context).bottom +
            Spacing.s16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.diveCenters_search_title,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: Spacing.s12),
          TextField(
            key: const ValueKey('dive-center-search-field'),
            controller: _text,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: l10n.diveCenters_search_field,
              suffixIcon: IconButton(
                key: const ValueKey('dive-center-search-submit'),
                tooltip: l10n.diveCenters_search_submit,
                onPressed: _submit,
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          const SizedBox(height: Spacing.s16),
          switch (result) {
            null => _Status(
              icon: const CircularProgressIndicator(),
              title: l10n.diveCenters_search_searching,
            ),
            OsmPlaceSearchFailed() => _Status(
              icon: const Icon(Icons.cloud_off),
              title: l10n.diveCenters_search_failed,
              action: OutlinedButton(
                key: const ValueKey('dive-center-search-retry'),
                onPressed: _retry,
                child: Text(l10n.recordEdit_tryAgain),
              ),
            ),
            OsmPlacesFound(places: []) => _Status(
              icon: const Icon(Icons.search_off),
              title: l10n.diveCenters_search_noMatches,
              hint: l10n.diveCenters_search_noMatchesHint,
            ),
            OsmPlacesFound(:final places) => _Matches(
              places: places,
              onPicked: (place) => Navigator.of(context).pop(place),
            ),
          },
          const SizedBox(height: Spacing.s8),
          Center(
            child: TextButton(
              onPressed: () => launchUrl(
                Uri.https('www.openstreetmap.org', '/copyright'),
                mode: LaunchMode.externalApplication,
              ),
              // The credit OpenStreetMap asks for, the same in any language.
              child: const Text('© OpenStreetMap contributors'),
            ),
          ),
        ],
      ),
    );
  }
}

/// One line on where the search stands, read out when it changes.
class _Status extends StatelessWidget {
  const _Status({
    required this.icon,
    required this.title,
    this.hint,
    this.action,
  });

  final Widget icon;
  final String title;
  final String? hint;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s24),
      child: Column(
        spacing: Spacing.s8,
        children: [
          icon,
          Semantics(
            liveRegion: true,
            child: Text(
              title,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
          if (hint case final hint?)
            Text(
              hint,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ?action,
        ],
      ),
    );
  }
}

/// The places found: dive businesses, then the others.
class _Matches extends StatelessWidget {
  const _Matches({required this.places, required this.onPicked});

  final List<OsmPlace> places;
  final ValueChanged<OsmPlace> onPicked;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (title, isDiveBusiness) in [
          (l10n.diveCenters_search_diveBusinesses, true),
          (l10n.diveCenters_search_otherPlaces, false),
        ])
          ..._group(
            context,
            title,
            places.where((place) => place.isDiveBusiness == isDiveBusiness),
          ),
      ],
    );
  }

  List<Widget> _group(
    BuildContext context,
    String title,
    Iterable<OsmPlace> places,
  ) => [
    if (places.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(top: Spacing.s8),
        child: Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleSmall),
        ),
      ),
    for (final place in places)
      _MatchTile(place: place, onTap: () => onPicked(place)),
  ];
}

class _MatchTile extends StatelessWidget {
  const _MatchTile({required this.place, required this.onTap});

  final OsmPlace place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final has = [
      if (place.phone != null) l10n.diveCenters_label_phone,
      if (place.whatsapp != null) l10n.diveCenters_label_whatsapp,
      if (place.email != null) l10n.diveCenters_label_email,
      if (place.website != null) l10n.diveCenters_label_website,
      if (place.openingHours != null) l10n.diveCenters_section_openingHours,
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(place.name),
      subtitle: place.addressLine.isEmpty && has.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (place.addressLine.isNotEmpty) Text(place.addressLine),
                if (has.isNotEmpty)
                  Text(has, style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
      onTap: onTap,
    );
  }
}
