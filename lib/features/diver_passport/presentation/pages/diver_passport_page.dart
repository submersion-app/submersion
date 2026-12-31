import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certifications/presentation/pages/certification_edit_routes.dart';
import 'package:submersion/features/diver_passport/data/services/diver_edit_save_service.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_card_ids.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_edit_cards.dart';
import 'package:submersion/features/diver_passport/presentation/providers/diver_passport_providers.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_identity.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_machine_strip.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_personal_details.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_stamps.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_surface.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/add_strip.dart';
import 'package:submersion/shared/widgets/record_editing/edit_card.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_frame.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_host.dart';

/// The active diver at a glance, to show when checking in at a dive center:
/// who they are and how to reach them, their experience, and their
/// certifications.
///
/// It opens locked and edits in place, as every record page does: the lock
/// starts a sitting, and one Save writes it.
class DiverPassportPage extends ConsumerWidget {
  const DiverPassportPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    Widget plain(Widget body) => Scaffold(
      appBar: AppBar(title: Text(l10n.diverPassport_title)),
      body: body,
    );
    return ref
        .watch(diverPassportProvider)
        .when(
          // A dive or card written meanwhile updates the page in place, and
          // a reload that fails must not take an open sitting with it.
          skipLoadingOnReload: true,
          skipError: true,
          loading: () =>
              plain(const Center(child: CircularProgressIndicator())),
          error: (_, _) => plain(_Message(l10n.common_error_tryAgain)),
          data: (passport) => passport == null
              ? plain(_Message(l10n.diverPassport_noDiver))
              // Another active diver is another record, with its own sitting.
              : _PassportRecord(
                  key: ValueKey(passport.diver.id),
                  passport: passport,
                ),
        );
  }
}

/// One diver's passport, which edits in place.
class _PassportRecord extends ConsumerStatefulWidget {
  final DiverPassport passport;

  const _PassportRecord({super.key, required this.passport});

  @override
  ConsumerState<_PassportRecord> createState() => _PassportRecordState();
}

class _PassportRecordState extends ConsumerState<_PassportRecord>
    with RecordEditHost<_PassportRecord, Diver> {
  @override
  String get hostRecordId => widget.passport.diver.id;

  @override
  String recordIdOf(Diver record) => record.id;

  @override
  Iterable<EditCard<Diver>> get hostEditCards => passportEditCards.values;

  @override
  Diver? get storedForUnlock => widget.passport.diver;

  @override
  String editingTitle(Diver record) =>
      context.l10n.recordEdit_editingTitle(record.name);

  /// Every card is always on the page, so there is none to add.
  @override
  List<AddStripEntry> addStripEntries(Diver working) => const [];

  @override
  Future<void> saveSitting(EditSession<Diver> session) async {
    // Read before the write: the page can be gone by the time it is done.
    final service = ref.read(diverEditSaveServiceProvider);
    final result = await service.save(
      diverId: session.stored.id,
      apply: session.applyTo,
      changedCardIds: session.changedCardIds,
    );
    justSavedRecord = result?.after ?? session.working;
  }

  @override
  Future<Diver?> rereadStored(ProviderContainer container, Diver stored) =>
      container.read(diverRepositoryProvider).getDiverById(stored.id);

  @override
  void dispose() {
    disposeEditing();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // From the passport itself, so the copy just saved is shown until the
    // page has the stored one.
    followStored(
      diverPassportProvider.select((p) => p.whenData((v) => v?.diver)),
    );
    final stored = widget.passport.diver;
    final shown = shownRecord(stored);
    return editScaffold(
      record: stored,
      shown: shown,
      lockedBar: AppBar(
        title: Text(context.l10n.diverPassport_title),
        actions: [lockButton(shown)],
      ),
      content: _PassportBody(passport: widget.passport.withDiver(shown)),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;

  const _Message(this.text);

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

/// The passport: one page on a phone, two facing pages on a desktop, the
/// diver's data first and the certification stamps after.
class _PassportBody extends ConsumerWidget {
  final DiverPassport passport;

  const _PassportBody({required this.passport});

  /// The passport stops widening here.
  static const double _maxWidth = 1100;

  /// From this width the two pages sit side by side.
  static const double _bookletWidth = 880;

  /// Stamps per section before a single page asks to show the rest.
  static const int _stampLimit = 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final catalog = ref.watch(certificationCatalogSyncProvider);
    final cards = passport.certifications;
    final highest = [
      for (final credential in cards.highestLevels)
        (
          agency: catalog.agency(credential.agency).localizedName(l10n),
          level: catalog.level(credential.level!).localizedName(l10n),
        ),
    ];
    // Several agencies' levels need the agency beside each.
    final soleLevel = highest.length == 1 ? highest.single.level : null;

    final data = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Spacing.s16,
      children: [
        RecordCardFrame<Diver>(
          card: passportEditCards[PassportCardId.header]!,
          child: PassportIdentity(
            passport: passport,
            highestLevels: soleLevel != null
                ? [soleLevel]
                : [for (final h in highest) '${h.agency} ${h.level}'],
          ),
        ),
        RecordCardFrame<Diver>(
          card: passportEditCards[PassportCardId.personalInfo]!,
          child: PassportPersonalDetails(diver: passport.diver),
        ),
        PassportMachineStrip(
          name: passport.diver.name,
          // The strip has room for one level, and picking one would rank them.
          level: soleLevel,
          dives: passport.totals.combinedDives,
          sites: passport.siteCount,
        ),
      ],
    );

    Widget stamps(int? limit) => cards.isEmpty
        ? _NoCertifications(allHidden: cards.hidden > 0)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Spacing.s16,
            children: [
              if (cards.levels.isNotEmpty)
                PassportStampSection(
                  title: l10n.nav_certifications,
                  certifications: cards.levels,
                  limit: limit,
                ),
              if (cards.specialties.isNotEmpty)
                PassportStampSection(
                  title: l10n.certifications_edit_group_specialties,
                  certifications: cards.specialties,
                  limit: limit,
                ),
            ],
          );

    const padding = EdgeInsets.all(Spacing.s20);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxWidth),
            child: PassportSurface(
              child: LayoutBuilder(
                builder: (context, constraints) =>
                    constraints.maxWidth >= _bookletWidth
                    ? Stack(
                        children: [
                          // The fold, down the middle whichever page is
                          // the taller.
                          Positioned.fill(
                            child: Center(
                              child: VerticalDivider(
                                width: 1,
                                color: Theme.of(
                                  context,
                                ).colorScheme.outlineVariant,
                              ),
                            ),
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Padding(padding: padding, child: data),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: padding,
                                  child: stamps(null),
                                ),
                              ),
                            ],
                          ),
                        ],
                      )
                    : Padding(
                        padding: padding,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: Spacing.s24,
                          children: [data, stamps(_stampLimit)],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoCertifications extends StatelessWidget {
  /// The diver has cards, but switched every one off for the passport.
  final bool allHidden;

  const _NoCertifications({required this.allHidden});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Column(
        spacing: Spacing.s16,
        children: [
          Text(
            allHidden
                ? l10n.diverPassport_allHidden
                : l10n.certifications_list_empty_title,
            textAlign: TextAlign.center,
          ),
          if (offersLogbookChanges)
            FilledButton.icon(
              onPressed: () => openNewCertification(context),
              icon: const Icon(Icons.add),
              label: Text(l10n.certifications_list_fab_addCertification),
            ),
        ],
      ),
    );
  }
}
