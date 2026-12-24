import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

List<SiteDetailSectionId> _ids(List<SiteDetailSectionConfig> list) => [
  for (final s in list) s.id,
];

void main() {
  group('SiteDetailSectionId', () {
    test('declares the planning-first default order (issue #3387)', () {
      // What the site is and whether it suits me, then how to get in and
      // when, then what is down there, then my own history and records.
      expect(SiteDetailSectionId.values, const [
        SiteDetailSectionId.description,
        SiteDetailSectionId.divePhotos,
        SiteDetailSectionId.depth,
        SiteDetailSectionId.difficulty,
        SiteDetailSectionId.rating,
        SiteDetailSectionId.hazards,
        SiteDetailSectionId.access,
        SiteDetailSectionId.location,
        SiteDetailSectionId.contact,
        SiteDetailSectionId.openingHours,
        SiteDetailSectionId.weather,
        SiteDetailSectionId.tide,
        SiteDetailSectionId.seascape,
        SiteDetailSectionId.features,
        SiteDetailSectionId.marineLife,
        SiteDetailSectionId.reefHealth,
        SiteDetailSectionId.nearby,
        SiteDetailSectionId.media,
        SiteDetailSectionId.diveStatistics,
        SiteDetailSectionId.notes,
        SiteDetailSectionId.tags,
        SiteDetailSectionId.altitude,
        SiteDetailSectionId.documents,
      ]);
    });

    test('each card is named with the title the card itself shows', () {
      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(
        {
          for (final id in SiteDetailSectionId.values)
            id: id.localizedDisplayName(l10n),
        },
        const {
          SiteDetailSectionId.diveStatistics: 'Dives at this Site',
          SiteDetailSectionId.description: 'Description',
          SiteDetailSectionId.divePhotos: 'Media from dives',
          SiteDetailSectionId.location: 'Location',
          SiteDetailSectionId.contact: 'Contact',
          SiteDetailSectionId.openingHours: 'Opening Hours',
          SiteDetailSectionId.seascape: 'Site Seascape',
          SiteDetailSectionId.depth: 'Depth Range',
          SiteDetailSectionId.altitude: 'Altitude',
          SiteDetailSectionId.features: 'Features',
          SiteDetailSectionId.weather: 'Weather',
          SiteDetailSectionId.tide: 'Tides',
          SiteDetailSectionId.reefHealth: 'Ecosystem',
          SiteDetailSectionId.nearby: 'Nearby',
          SiteDetailSectionId.marineLife: 'Species',
          SiteDetailSectionId.media: 'Site Media',
          SiteDetailSectionId.tags: 'Tags',
          SiteDetailSectionId.difficulty: 'Difficulty Level',
          SiteDetailSectionId.rating: 'Rating',
          SiteDetailSectionId.hazards: 'Hazards & Safety',
          SiteDetailSectionId.access: 'Access & Logistics',
          SiteDetailSectionId.notes: 'Notes',
          SiteDetailSectionId.documents: 'Documents',
        },
      );
    });

    test('every card has a description in every locale', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        for (final id in SiteDetailSectionId.values) {
          expect(
            id.localizedDescription(l10n),
            isNotEmpty,
            reason: '${locale.languageCode} ${id.name}',
          );
        }
      }
    });

    test('every card has its own icon', () {
      final icons = {for (final id in SiteDetailSectionId.values) id.icon};
      expect(icons.length, SiteDetailSectionId.values.length);
    });
  });

  group('SiteDetailSectionConfig', () {
    test('the defaults list every card visible and folded, in order', () {
      const defaults = SiteDetailSectionConfig.defaultSections;
      expect(_ids(defaults), SiteDetailSectionId.values);
      expect(defaults.every((s) => s.visible && !s.expanded), isTrue);
    });

    test('toJson writes expanded only when a card is unfolded', () {
      expect(
        const SiteDetailSectionConfig(
          id: SiteDetailSectionId.notes,
          visible: false,
        ).toJson(),
        {'id': 'notes', 'visible': false},
      );
      expect(
        const SiteDetailSectionConfig(
          id: SiteDetailSectionId.notes,
          visible: true,
          expanded: true,
        ).toJson(),
        {'id': 'notes', 'visible': true, 'expanded': true},
      );
    });

    test('a custom order round-trips through JSON', () {
      final custom = [
        for (final id in SiteDetailSectionId.values.reversed)
          SiteDetailSectionConfig(
            id: id,
            visible: id != SiteDetailSectionId.notes,
            expanded: id == SiteDetailSectionId.depth,
          ),
      ];
      final back = SiteDetailSectionConfig.sectionsFromJson(
        SiteDetailSectionConfig.sectionsToJson(custom),
      );
      expect(_ids(back), _ids(custom));
      expect(
        [for (final s in back) s.visible],
        [for (final s in custom) s.visible],
      );
      expect(
        [for (final s in back) s.expanded],
        [for (final s in custom) s.expanded],
      );
    });

    test('null, empty and unreadable values read back as the defaults', () {
      for (final json in [null, '', 'not json', '{}', '[]']) {
        expect(
          _ids(SiteDetailSectionConfig.sectionsFromJson(json)),
          SiteDetailSectionId.values,
          reason: '$json',
        );
      }
    });

    test('unknown ids are dropped and known ones kept', () {
      final result = SiteDetailSectionConfig.sectionsFromJson(
        '[{"id":"bogus","visible":false},{"id":"notes","visible":false}]',
      );
      expect(result.length, SiteDetailSectionId.values.length);
      expect(
        result.firstWhere((s) => s.id == SiteDetailSectionId.notes).visible,
        isFalse,
      );
    });

    test('settings saved while Map was a card still read back', () {
      // Map was the first card before it became the pinned header's map.
      // A diver's stored order still names it, and nothing rewrites that
      // row, so the read has to drop it and keep the rest of the order.
      final result = SiteDetailSectionConfig.sectionsFromJson(
        '[{"id":"map","visible":false},'
        '{"id":"notes","visible":false},'
        '{"id":"description","visible":true}]',
      );

      // The saved cards keep their order and their visibility; the entry no
      // card answers to is simply dropped, and the rest are filled in.
      final ids = _ids(result);
      expect(
        ids.indexOf(SiteDetailSectionId.notes),
        lessThan(ids.indexOf(SiteDetailSectionId.description)),
      );
      expect(
        result.firstWhere((s) => s.id == SiteDetailSectionId.notes).visible,
        isFalse,
      );
      expect(result.length, SiteDetailSectionId.values.length);
    });

    test(
      'a saved layout without divePhotos gets it right after Description',
      () {
        // Every card that existed before the dive photos card (issue #4502),
        // with Description moved last, the way a diver could have saved it.
        final saved = [
          for (final id in SiteDetailSectionId.values)
            if (id != SiteDetailSectionId.divePhotos &&
                id != SiteDetailSectionId.description)
              '{"id":"${id.name}","visible":true}',
          '{"id":"description","visible":true}',
        ];
        final result = SiteDetailSectionConfig.sectionsFromJson(
          '[${saved.join(',')}]',
        );

        final ids = _ids(result);
        expect(
          ids.indexOf(SiteDetailSectionId.divePhotos),
          ids.indexOf(SiteDetailSectionId.description) + 1,
        );
        expect(
          result
              .firstWhere((s) => s.id == SiteDetailSectionId.divePhotos)
              .visible,
          isTrue,
        );
      },
    );

    test('a card missing from a saved order lands after its neighbour', () {
      // A saved order without Altitude, which belongs right after Tags.
      final saved = [
        for (final id in SiteDetailSectionId.values.reversed)
          if (id != SiteDetailSectionId.altitude)
            SiteDetailSectionConfig(id: id, visible: true),
      ];
      final ids = _ids(
        SiteDetailSectionConfig.sectionsFromJson(
          SiteDetailSectionConfig.sectionsToJson(saved),
        ),
      );
      expect(
        ids.indexOf(SiteDetailSectionId.altitude),
        ids.indexOf(SiteDetailSectionId.tags) + 1,
      );
    });

    test('an order saved before the seascape card existed gains it, '
        'visible, right after Tides', () {
      // Every card a v1.8.1 diver could have saved, rearranged, with Tides
      // moved to the top and Notes hidden. Seascape follows Tides in the
      // default order, so that is where it joins the saved one.
      final saved = [
        const SiteDetailSectionConfig(
          id: SiteDetailSectionId.tide,
          visible: true,
        ),
        for (final id in SiteDetailSectionId.values.reversed)
          if (id != SiteDetailSectionId.tide &&
              id != SiteDetailSectionId.seascape)
            SiteDetailSectionConfig(
              id: id,
              visible: id != SiteDetailSectionId.notes,
            ),
      ];
      final result = SiteDetailSectionConfig.sectionsFromJson(
        SiteDetailSectionConfig.sectionsToJson(saved),
      );
      final ids = _ids(result);

      expect(ids.take(2), [
        SiteDetailSectionId.tide,
        SiteDetailSectionId.seascape,
      ]);
      expect(
        result.firstWhere((s) => s.id == SiteDetailSectionId.seascape).visible,
        isTrue,
      );
      // The diver's own choices survive the insertion.
      expect(
        result.firstWhere((s) => s.id == SiteDetailSectionId.notes).visible,
        isFalse,
      );
      expect(ids.last, SiteDetailSectionId.description);
    });

    test('an order saved before the weather card existed gains it, '
        'visible, just before Tides (issue #6022)', () {
      // Every card a v1.8.8 diver could have saved, in the default order with
      // Tides hidden: the new card joins ahead of it, and shows.
      final saved = [
        for (final id in SiteDetailSectionId.values)
          if (id != SiteDetailSectionId.weather)
            SiteDetailSectionConfig(
              id: id,
              visible: id != SiteDetailSectionId.tide,
            ),
      ];
      final result = SiteDetailSectionConfig.sectionsFromJson(
        SiteDetailSectionConfig.sectionsToJson(saved),
      );
      final ids = _ids(result);
      final weather = ids.indexOf(SiteDetailSectionId.weather);

      expect(ids[weather + 1], SiteDetailSectionId.tide);
      expect(result[weather].visible, isTrue);
      expect(result[weather + 1].visible, isFalse);
    });

    test('an order saved before the Nearby card existed gains it, '
        'visible, right after Ecosystem (issue #5159)', () {
      // Every card a v1.8.8 diver could have saved, in reverse, with
      // Ecosystem hidden: the new card still joins next to it, and shows.
      final saved = [
        for (final id in SiteDetailSectionId.values.reversed)
          if (id != SiteDetailSectionId.nearby)
            SiteDetailSectionConfig(
              id: id,
              visible: id != SiteDetailSectionId.reefHealth,
            ),
      ];
      final result = SiteDetailSectionConfig.sectionsFromJson(
        SiteDetailSectionConfig.sectionsToJson(saved),
      );
      final ids = _ids(result);

      expect(
        ids.indexOf(SiteDetailSectionId.nearby),
        ids.indexOf(SiteDetailSectionId.reefHealth) + 1,
      );
      expect(
        result.firstWhere((s) => s.id == SiteDetailSectionId.nearby).visible,
        isTrue,
      );
      expect(
        result
            .firstWhere((s) => s.id == SiteDetailSectionId.reefHealth)
            .visible,
        isFalse,
      );
    });

    test('moveRenderedSection leaves unrendered cards in place', () {
      const rendered = [
        SiteDetailSectionId.description,
        SiteDetailSectionId.depth,
        SiteDetailSectionId.notes,
      ];
      final ids = _ids(
        SiteDetailSectionConfig.moveRenderedSection(
          List.of(SiteDetailSectionConfig.defaultSections),
          rendered,
          2,
          0,
        ),
      );
      expect(ids.first, SiteDetailSectionId.notes);
      expect(
        ids.indexOf(SiteDetailSectionId.notes),
        ids.indexOf(SiteDetailSectionId.description) - 1,
      );
      // Every other card, rendered or not, keeps its default place.
      expect(
        ids.where((id) => id != SiteDetailSectionId.notes),
        SiteDetailSectionId.values.where(
          (id) => id != SiteDetailSectionId.notes,
        ),
      );
    });

    test('copyWith keeps the id and changes only what it is given', () {
      const config = SiteDetailSectionConfig(
        id: SiteDetailSectionId.tide,
        visible: true,
      );
      final hidden = config.copyWith(visible: false);
      expect(hidden.id, SiteDetailSectionId.tide);
      expect(hidden.visible, isFalse);
      expect(hidden.expanded, isFalse);
      expect(config.copyWith(expanded: true).visible, isTrue);
    });
  });
}
