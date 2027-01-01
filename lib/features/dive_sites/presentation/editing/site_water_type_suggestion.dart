import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/location_service_provider.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/geocoding/water_evidence.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/water_type_suggestion.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_classification_sitting.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// What a lookup said about the water at one point.
typedef _WaterAt = ({GeoPoint point, WaterEvidence? evidence});

const _evidenceKey = 'site.waterType.evidence';

ValueNotifier<_WaterAt?> _evidenceOf(EditSession<DiveSite> session) {
  final kept = session.recall<ValueNotifier<_WaterAt?>>(_evidenceKey);
  if (kept != null) return kept;
  final made = ValueNotifier<_WaterAt?>(null);
  session.remember(_evidenceKey, made);
  return made;
}

/// Keeps what a lookup of [point] said about its water for the suggestion
/// under the water type (issue #6387). It changes nothing in the sitting.
void rememberWaterEvidence(
  EditSession<DiveSite> session,
  GeoPoint point,
  WaterEvidence? evidence,
) {
  if (session.isDisposed) return;
  _evidenceOf(session).value = (point: point, evidence: evidence);
}

/// The water type suggested for a site that has none, a change only once
/// tapped (issue #6387).
///
/// Worked out from the last lookup of the site's position and its site
/// types. Without a lookup the bundled sea table answers, so opening a site
/// never makes a request.
class SiteWaterTypeSuggestion extends ConsumerStatefulWidget {
  const SiteWaterTypeSuggestion({super.key, required this.session});

  final EditSession<DiveSite> session;

  @override
  ConsumerState<SiteWaterTypeSuggestion> createState() =>
      _SiteWaterTypeSuggestionState();
}

class _SiteWaterTypeSuggestionState
    extends ConsumerState<SiteWaterTypeSuggestion> {
  /// What the sea table said of the last point it was asked about.
  _WaterAt? _sea;
  GeoPoint? _asked;

  EditSession<DiveSite> get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(SiteWaterTypeSuggestion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session == widget.session) return;
    oldWidget.session.removeListener(_askSea);
    _sea = null;
    _asked = null;
    _start();
  }

  @override
  void dispose() {
    _session.removeListener(_askSea);
    super.dispose();
  }

  void _start() {
    _session.addListener(_askSea);
    _askSea();
    // A pool or a cenote takes no suggestion, so none is made before the
    // types are known. [siteTypesList] says when they are.
    if (_session.valueOf(siteLocationField) != null) _readTypes();
  }

  void _readTypes() => unawaited(siteTypesList.currentOrRead(_session));

  /// Asks the sea table once about each position the site is given.
  void _askSea() {
    final session = _session;
    if (session.isDisposed || session.valueOf(siteWaterTypeField) != null) {
      return;
    }
    final point = session.valueOf(siteLocationField);
    if (point == null || point == _asked) return;
    _asked = point;
    _readTypes();
    ref.read(seaAreaLoaderProvider)().then((seas) {
      if (!mounted || session != _session || point != _asked) return;
      final hit = seas?.areaAt(point.latitude, point.longitude);
      setState(
        () => _sea = (
          point: point,
          evidence: hit == null
              ? null
              : waterEvidenceOfSea(hit, point.latitude, point.longitude),
        ),
      );
    });
  }

  WaterTypeSuggestion? _suggestion() {
    final session = _session;
    if (session.isDisposed || session.valueOf(siteWaterTypeField) != null) {
      return null;
    }
    final point = session.valueOf(siteLocationField);
    final types = siteTypesList.current(session);
    if (point == null || types == null) return null;
    final looked = _evidenceOf(session).value;
    final at = looked?.point == point ? looked : _sea;
    // Nothing until the position has been asked about: a site type alone
    // would show one value and then another.
    if (at == null || at.point != point) return null;
    return suggestWaterType(at.evidence, [for (final t in types) t.id]);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: Listenable.merge([
        _session,
        _evidenceOf(_session),
        siteTypesList.changes(_session),
      ]),
      builder: (context, _) {
        final suggestion = _suggestion();
        if (suggestion == null) return const SizedBox.shrink();
        return Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s6),
            child: Tooltip(
              message: l10n.diveSites_edit_waterType_suggestedTooltip,
              child: TextButton.icon(
                onPressed: () =>
                    _session.set(siteWaterTypeField, suggestion.type),
                icon: const Icon(Icons.water_drop_outlined, size: 16),
                label: Text(
                  l10n.diveSites_edit_waterType_suggested(
                    suggestion.type.localizedName(l10n),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
