import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/media/presentation/helpers/media_drop_destination.dart';

MediaDropDestination _destinationFor(
  String? routeName,
  String location, {
  Map<String, String> pathParameters = const {},
  bool detailPaneVisible = true,
}) => mediaDropDestinationForRoute(
  routeName: routeName,
  pathParameters: pathParameters,
  uri: Uri.parse(location),
  isDetailVisible: (_) => detailPaneVisible,
);

void main() {
  group('mediaDropDestinationForRoute', () {
    test('the Media section imports into the library with no owner', () {
      expect(_destinationFor('media', '/media'), const MediaDropDestination());
    });

    test('a dive detail page attaches to that dive', () {
      expect(
        _destinationFor(
          'diveDetail',
          '/dives/dive-1',
          pathParameters: {'diveId': 'dive-1'},
        ),
        const MediaDropDestination(target: DiveAttachTarget('dive-1')),
      );
    });

    test('a site detail page attaches to that site', () {
      expect(
        _destinationFor(
          'siteDetail',
          '/sites/site-1',
          pathParameters: {'siteId': 'site-1'},
        ),
        const MediaDropDestination(target: SiteAttachTarget('site-1')),
      );
    });

    test('the dive list with a dive selected attaches to it', () {
      expect(
        _destinationFor('dives', '/dives?selected=dive-1'),
        const MediaDropDestination(target: DiveAttachTarget('dive-1')),
      );
    });

    test('the site list with a site selected attaches to it', () {
      expect(
        _destinationFor('sites', '/sites?selected=site-1'),
        const MediaDropDestination(target: SiteAttachTarget('site-1')),
      );
    });

    // Issue #5374: a drop with no dive or site on screen opens the Media
    // section's importer rather than a hint saying where to drop.
    const library = MediaDropDestination();

    test('a selected item the narrow window hides goes to the library', () {
      // Below the master-detail breakpoint the list stands alone, so the
      // selected id left in the URL names a dive the user cannot see.
      expect(
        _destinationFor(
          'dives',
          '/dives?selected=dive-1',
          detailPaneVisible: false,
        ),
        library,
      );
      expect(
        _destinationFor(
          'sites',
          '/sites?selected=site-1',
          detailPaneVisible: false,
        ),
        library,
      );
    });

    test('a detail page is one whatever the window width', () {
      expect(
        _destinationFor(
          'diveDetail',
          '/dives/dive-1',
          pathParameters: {'diveId': 'dive-1'},
          detailPaneVisible: false,
        ),
        const MediaDropDestination(target: DiveAttachTarget('dive-1')),
      );
    });

    test('a list with nothing selected goes to the library', () {
      expect(_destinationFor('dives', '/dives'), library);
      expect(_destinationFor('sites', '/sites'), library);
    });

    test('a selected item being edited in the pane takes the drop', () {
      // The pane shows the record's own page, unlocked, whose open sitting
      // holds the files until Save, as a drop on its detail page does.
      expect(
        _destinationFor('dives', '/dives?selected=d&mode=edit'),
        const MediaDropDestination(target: DiveAttachTarget('d')),
      );
      expect(
        _destinationFor('sites', '/sites?selected=s&mode=edit'),
        const MediaDropDestination(target: SiteAttachTarget('s')),
      );
    });

    test('a site shown in the dive list pane takes the drop', () {
      // `&site=` swaps the selected dive's detail for that site's page.
      expect(
        _destinationFor('dives', '/dives?selected=d&site=s'),
        const MediaDropDestination(target: SiteAttachTarget('s')),
      );
      expect(
        _destinationFor('dives', '/dives?selected=d&site=s&mode=edit'),
        const MediaDropDestination(target: SiteAttachTarget('s')),
      );
      expect(
        _destinationFor('dives', '/dives?selected=d&site='),
        const MediaDropDestination(target: DiveAttachTarget('d')),
      );
      expect(
        _destinationFor(
          'dives',
          '/dives?selected=d&site=s',
          detailPaneVisible: false,
        ),
        library,
      );
    });

    test('a trip page attaches to that trip itself (issue #1746)', () {
      expect(
        _destinationFor(
          'tripDetail',
          '/trips/t1',
          pathParameters: {'tripId': 't1'},
          detailPaneVisible: false,
        ),
        const MediaDropDestination(target: TripAttachTarget('t1')),
      );
    });

    test('the trip list attaches to the trip its pane shows', () {
      expect(
        _destinationFor('trips', '/trips?selected=t1'),
        const MediaDropDestination(target: TripAttachTarget('t1')),
      );
      expect(
        _destinationFor(
          'trips',
          '/trips?selected=t1',
          detailPaneVisible: false,
        ),
        const MediaDropDestination(),
      );
    });

    test('a gear item page attaches to that item', () {
      expect(
        _destinationFor(
          'equipmentDetail',
          '/equipment/g1',
          pathParameters: {'equipmentId': 'g1'},
          detailPaneVisible: false,
        ),
        const MediaDropDestination(target: EquipmentAttachTarget('g1')),
      );
    });

    test('the equipment list attaches to the item its pane shows', () {
      expect(
        _destinationFor('equipment', '/equipment?selected=g1'),
        const MediaDropDestination(target: EquipmentAttachTarget('g1')),
      );
      expect(
        _destinationFor('equipment', '/equipment?selected=g1&mode=edit'),
        const MediaDropDestination(target: EquipmentAttachTarget('g1')),
      );
      expect(
        _destinationFor(
          'equipment',
          '/equipment?selected=g1',
          detailPaneVisible: false,
        ),
        library,
      );
      expect(_destinationFor('equipment', '/equipment'), library);
      expect(_destinationFor('equipment', '/equipment?mode=new'), library);
      // The Sets tab's pane shows a set, which owns no photos.
      expect(
        _destinationFor('equipment', '/equipment?setSelected=s1'),
        library,
      );
    });

    test('asks about the section the route belongs to', () {
      final asked = <String>[];
      for (final (route, location) in [
        ('sites', '/sites?selected=s'),
        ('equipment', '/equipment?selected=g'),
      ]) {
        mediaDropDestinationForRoute(
          routeName: route,
          pathParameters: const {},
          uri: Uri.parse(location),
          isDetailVisible: (section) {
            asked.add(section);
            return true;
          },
        );
      }
      expect(asked, ['sites', 'equipment']);
    });

    test('a create pane goes to the library', () {
      // The new dive or site is not saved yet, so it cannot own the files.
      expect(_destinationFor('dives', '/dives?mode=new'), library);
      expect(_destinationFor('dives', '/dives?selected=d&mode=new'), library);
      expect(_destinationFor('sites', '/sites?mode=new'), library);
      expect(_destinationFor('newDive', '/dives/new'), library);
    });

    test(
      'pages under a dive, such as its profile editor, go to the library',
      () {
        expect(
          _destinationFor(
            'editProfile',
            '/dives/dive-1/edit-profile',
            pathParameters: {'diveId': 'dive-1'},
          ),
          library,
        );
      },
    );

    test('every other screen goes to the library', () {
      expect(_destinationFor('statistics', '/statistics'), library);
      expect(_destinationFor(null, '/home'), library);
    });
  });

  group('isListDetailVisible', () {
    bool visible({
      bool wideWindow = true,
      bool tableMode = false,
      bool tableDetailsPane = true,
      String location = '/dives?selected=d',
    }) => isListDetailVisible(
      wideWindow: wideWindow,
      tableMode: tableMode,
      tableDetailsPane: tableDetailsPane,
      uri: Uri.parse(location),
    );

    test('a wide list shows its selected item beside it', () {
      expect(visible(), isTrue);
    });

    test('a narrow window shows the list alone', () {
      expect(visible(wideWindow: false), isFalse);
      expect(visible(wideWindow: false, tableMode: true), isFalse);
    });

    test('the list layout swaps the detail for the map', () {
      expect(visible(location: '/dives?selected=d&view=map'), isFalse);
    });

    test('the table layout shows the detail only with its pane on', () {
      expect(visible(tableMode: true), isTrue);
      expect(visible(tableMode: true, tableDetailsPane: false), isFalse);
    });

    test('the table layout keeps the detail beside its map', () {
      expect(
        visible(tableMode: true, location: '/dives?selected=d&view=map'),
        isTrue,
      );
    });
  });
}
