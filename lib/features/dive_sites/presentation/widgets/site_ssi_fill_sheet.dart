import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/location_service_provider.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_sites/data/services/ssi_site_fetch_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/ssi_dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/ssi_site_reference.dart';
import 'package:submersion/features/dive_sites/presentation/providers/ssi_site_fetch_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A dive site read from SSI's locator, with what the app's own place
/// lookup found at its position when that was asked for.
typedef SiteSsiFillPick = ({SsiDiveSite site, PlaceLookup? place});

/// Opens the sheet that reads a dive site from SSI's dive site locator
/// (issue #5659). Pops with the site read, or null when closed; nothing is
/// filled in here. With [lookUpPlace], the site's position is also looked
/// up for its place names, which the site takes only with that position.
Future<SiteSsiFillPick?> showSiteSsiFillSheet(
  BuildContext context, {
  required bool lookUpPlace,
}) => showModalBottomSheet<SiteSsiFillPick>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => SiteSsiFillSheet(lookUpPlace: lookUpPlace),
);

/// Why the sheet has no site to give.
enum _Trouble {
  /// The box names no SSI dive site. SSI was not asked.
  notALink,

  /// SSI has no site with that number.
  notFound,

  /// The page could not be reached or read.
  failed,
}

/// The box and the one button of [showSiteSsiFillSheet].
///
/// It asks SSI on the button and on Enter, once each, and never while the
/// diver types.
class SiteSsiFillSheet extends ConsumerStatefulWidget {
  const SiteSsiFillSheet({super.key, required this.lookUpPlace});

  final bool lookUpPlace;

  @override
  ConsumerState<SiteSsiFillSheet> createState() => _SiteSsiFillSheetState();
}

class _SiteSsiFillSheetState extends ConsumerState<SiteSsiFillSheet> {
  /// How long a site already read waits for its place names. The lookup
  /// allows itself far longer, and the names can be looked up from the card
  /// afterwards; closing the sheet to stop waiting would lose the site.
  static const _placeLookupLimit = Duration(seconds: 8);

  /// The least width the box keeps beside the button: enough to see the
  /// end of a link being typed. Narrower than this (a small phone, a large
  /// text size, a long word for Fill) and the button goes under the box.
  static const double _minBoxWidth = 200;

  final _text = TextEditingController();
  final _focus = FocusNode();

  /// Counts the reads, so the answer to an older one is dropped.
  int _reads = 0;

  /// The site last asked for.
  String? _lastId;

  bool _reading = false;
  _Trouble? _trouble;

  /// What the box said when it was last looked at.
  String _lastText = '';

  /// The route this sheet is, to tell where it stands among the others.
  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  /// Closes the sheet with [pick], whatever stands over it.
  ///
  /// A pop closes the route on top, and that is not always this one. A
  /// sheet that was swiped away stays mounted while it leaves, and a pop
  /// would then close the page under it: the diver closed the sheet, so
  /// nothing is handed over. A sheet another page has covered meanwhile (a
  /// dialog the app opened, a shared file) is still wanted: it is taken out
  /// from under that page with its site, since left there it would go on
  /// saying that it is reading.
  void _handOver(SiteSsiFillPick pick) {
    final route = _route;
    if (route == null || route.isCurrent) {
      Navigator.of(context).pop(pick);
    } else if (route.isActive) {
      route.navigator?.removeRoute(route, pick);
    }
  }

  @override
  void initState() {
    super.initState();
    _text.addListener(_edited);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// What was said about the old text goes with it. That the page could not
  /// be read is not about the text, and stays with its Try again.
  ///
  /// The controller also tells of a caret that moved and of a selection: a
  /// desktop box selects its text as it takes the focus, and neither is an
  /// edit.
  void _edited() {
    if (_text.text == _lastText) return;
    _lastText = _text.text;
    setState(() {
      if (_trouble != _Trouble.failed) _trouble = null;
    });
  }

  void _submit() {
    if (_reading) return;
    if (_text.text.trim().isEmpty) {
      // Enter gave the focus up, and the box is still to be filled.
      _refocus();
      return;
    }
    final id = ssiSiteIdOf(_text.text);
    if (id == null) {
      setState(() => _trouble = _Trouble.notALink);
      // Enter gave the focus up, and the text is the diver's to correct.
      _refocus();
      return;
    }
    unawaited(_read(id));
  }

  /// Reads what the box says by now, or the same site when it is blank.
  void _retry() {
    final id = _lastId;
    if (_text.text.trim().isEmpty && id != null) {
      unawaited(_read(id));
    } else {
      _submit();
    }
  }

  Future<void> _read(String id) async {
    final read = ++_reads;
    _lastId = id;
    setState(() {
      _reading = true;
      _trouble = null;
    });
    SsiSiteFetch result;
    try {
      result = await ref.read(ssiSiteFetchServiceProvider).fetch(id);
    } catch (_) {
      // Whatever went wrong, the sheet must not stay reading for good.
      result = const SsiSiteFetchFailed();
    }
    if (!mounted || read != _reads) return;
    switch (result) {
      case SsiSiteNotFound():
        _stop(_Trouble.notFound);
      case SsiSiteFetchFailed():
        _stop(_Trouble.failed);
      case SsiSiteFound(:final site):
        final place = await _placeOf(site);
        if (!mounted || read != _reads) return;
        _handOver((site: site, place: place));
    }
  }

  /// Says why there is no site, and hands the box back to the diver.
  void _stop(_Trouble trouble) {
    setState(() {
      _reading = false;
      _trouble = trouble;
    });
    // The box lost the focus when it was switched off.
    _refocus();
  }

  void _refocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  /// Whether the button fits beside the box in [width] with the box still
  /// [_minBoxWidth] wide, at the diver's text size and in their language.
  bool _fitsBeside(BuildContext context, double width, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    // A filled button's own padding, either side of its label.
    final button = painter.width + Spacing.s24 * 2;
    painter.dispose();
    return width - button - Spacing.s8 >= _minBoxWidth;
  }

  /// The place names at [site]'s position, as every other way of placing a
  /// site looks them up. None found, a lookup that fails in any way, or one
  /// that takes longer than [_placeLookupLimit], is no reason to hold the
  /// site back.
  Future<PlaceLookup?> _placeOf(SsiDiveSite site) async {
    final point = site.location;
    if (!widget.lookUpPlace || point == null) return null;
    try {
      return await ref
          .read(locationServiceProvider)
          .reverseGeocode(
            point.latitude,
            point.longitude,
            languageCode: ref.read(placeNameLanguageProvider),
          )
          .timeout(_placeLookupLimit);
    } catch (_) {
      // Whatever went wrong, the site is read and must not be lost with it.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the service, and the client it closes, for as long as the sheet.
    ref.watch(ssiSiteFetchServiceProvider);
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final canSubmit = !_reading && _text.text.trim().isNotEmpty;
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
          Text(l10n.diveSites_ssiFill_title, style: theme.textTheme.titleLarge),
          const SizedBox(height: Spacing.s12),
          LayoutBuilder(
            builder: (context, constraints) {
              final beside = _fitsBeside(
                context,
                constraints.maxWidth,
                l10n.diveSites_ssiFill_submit,
              );
              // One shape either way, so the box keeps its state and its
              // focus when the window is resized across the two.
              return Flex(
                direction: beside ? Axis.horizontal : Axis.vertical,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: beside
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.end,
                spacing: Spacing.s8,
                children: [
                  Flexible(
                    flex: beside ? 1 : 0,
                    fit: FlexFit.tight,
                    child: TextField(
                      key: const ValueKey('site-ssi-fill-field'),
                      controller: _text,
                      focusNode: _focus,
                      enabled: !_reading,
                      autofocus: true,
                      autocorrect: false,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.go,
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: l10n.diveSites_ssiFill_field,
                      ),
                    ),
                  ),
                  FilledButton(
                    key: const ValueKey('site-ssi-fill-submit'),
                    onPressed: canSubmit ? _submit : null,
                    child: Text(l10n.diveSites_ssiFill_submit),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: Spacing.s8),
          Text(
            l10n.diveSites_ssiFill_hint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (_reading || _trouble != null) const SizedBox(height: Spacing.s16),
          if (_reading)
            _StatusLine(
              icon: const SizedBox.square(
                dimension: Spacing.s16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              text: l10n.diveSites_ssiFill_reading,
            )
          else if (_trouble case final trouble?)
            _StatusLine(
              icon: Icon(switch (trouble) {
                _Trouble.notALink => Icons.link_off,
                _Trouble.notFound => Icons.search_off,
                _Trouble.failed => Icons.cloud_off,
              }, color: theme.colorScheme.error),
              text: switch (trouble) {
                _Trouble.notALink => l10n.diveSites_ssiFill_notALink,
                _Trouble.notFound => l10n.diveSites_ssiFill_notFound,
                _Trouble.failed => l10n.diveSites_ssiFill_failed,
              },
              color: theme.colorScheme.error,
              action: trouble == _Trouble.failed
                  ? OutlinedButton(
                      key: const ValueKey('site-ssi-fill-retry'),
                      onPressed: _retry,
                      child: Text(l10n.recordEdit_tryAgain),
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}

/// One line on where the read stands, read out when it changes: an icon
/// and words, never colour alone.
class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.icon,
    required this.text,
    this.color,
    this.action,
  });

  final Widget icon;
  final String text;
  final Color? color;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Spacing.s8,
      children: [
        Row(
          spacing: Spacing.s8,
          children: [
            icon,
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(text, style: style?.copyWith(color: color)),
              ),
            ),
          ],
        ),
        ?action,
      ],
    );
  }
}
