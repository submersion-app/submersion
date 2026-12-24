import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../helpers/fake_hosts.dart';
import '../../helpers/fake_path_provider.dart';
import '../../helpers/test_database.dart';
import '../../helpers/view_only_database.dart';
import '../../helpers/view_only_logbook.dart';

/// The pages a view-only browser opens (issue #4165), through the app's own
/// router and on a full logbook behind the real write lock: none offers a
/// control that adds, edits or deletes, and opening one writes nothing.
const _pages = [
  '/dashboard',
  '/dives',
  '/dives/:diveId',
  '/sites',
  '/sites/:siteId',
  '/trips',
  '/trips/:tripId',
  '/trips/next-trip',
  '/equipment',
  '/equipment/:equipmentId',
  '/equipment/:equipmentId/gear-passport',
  '/equipment/tank',
  '/equipment/tank/passport',
  '/equipment/rebreather',
  '/equipment/sets/:setId',
  '/buddies',
  '/buddies/:buddyId',
  '/certifications',
  '/certifications/:certificationId',
  '/certifications/wallet',
  '/courses/:courseId',
  '/dive-centers',
  '/dive-centers/:centerId',
  '/documents',
  '/documents/:documentId',
  '/species',
  '/species/:speciesId',
  '/incidents',
  '/tracks',
  '/tracks/gps/:id',
  '/media',
  '/settings/diver-profile',
  '/settings/diver-profile/emergency-card',
];

/// The icons of controls that change a record.
final _changing = {
  Icons.add,
  Icons.add_circle_outline,
  Icons.add_location,
  Icons.add_location_alt,
  Icons.add_location_alt_outlined,
  Icons.add_photo_alternate_outlined,
  Icons.edit,
  Icons.edit_outlined,
  Icons.edit_note,
  Icons.delete,
  Icons.delete_outline,
  Icons.delete_forever,
  Icons.person_add,
  Icons.playlist_add,
  Icons.file_open_outlined,
  // A record's unlock button, and a computer's firmware log.
  Icons.lock_outline,
  Icons.system_update_alt,
};

/// Controls that carry one of those icons and change nothing: what they say.
const _readingLabels = {'Ask a what-if'};
const _readingTooltips = {'Zoom in'};

/// The planner, which works from a copy of the dive.
const _readingEntries = {'planRepetitive'};

/// A transparent pixel, for every map tile.
const _tile =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
    '60e6kgAAAABJRU5ErkJggg==';

/// Where the map tiles look for their cache.
class _CacheFolder extends PathProviderPlatform {
  @override
  Future<String?> getApplicationCachePath() async => Directory.systemTemp.path;
}

void main() {
  setUp(() {
    serveFakeHost(
      'tile.openstreetmap.org',
      FakeResponse.bytes(base64Decode(_tile), contentType: 'image/png'),
    );
    // The weather a site page asks for, which it does without.
    serveFakeHost('archive-api.open-meteo.com');
  });
  tearDown(() async {
    ViewOnlyMode.instance.debugActive = false;
    await tearDownTestDatabase();
  });

  for (final (name, size) in [
    ('phone', const Size(400, 4000)),
    // No taller than a world map can fill.
    ('desktop', const Size(1280, 900)),
  ]) {
    testWidgets('no page offers to change the logbook, on a $name', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      useFakePathProvider(_CacheFolder());
      SharedPreferences.setMockInitialValues({
        currentDiverIdKey: viewOnlyDiverId,
      });
      final prefs = await SharedPreferences.getInstance();
      final refused = <String>[];
      final refusals = ViewOnlyRefusals.instance.stream.listen(refused.add);
      addTearDown(refusals.cancel);
      late final Map<String, String> ids;
      await tester.runAsync(() async {
        await setUpViewOnlyTestDatabase();
        ids = await seedViewOnlyLogbook();
      });
      ViewOnlyMode.instance.debugActive = true;

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
          logFileServiceProvider.overrideWithValue(
            LogFileService(logDirectory: Directory.systemTemp.path),
          ),
        ],
      );
      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await _settle(tester, 20);

      final offered = <String>[];
      for (final page in _pages) {
        final location = [
          for (final part in page.split('/'))
            part.startsWith(':') ? ids[part.substring(1)]! : part,
        ].join('/');
        router.go(location);
        await _settle(tester, 10);
        expect(find.byType(ErrorWidget), findsNothing, reason: page);
        offered.addAll([
          for (final control in _changingControls(tester)) '$page: $control',
          for (final table in refused) '$page: wrote $table',
        ]);
        refused.clear();
      }
      expect(offered, isEmpty);

      // Left at once, so no page's timer outlives the test.
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await tester.pump(const Duration(seconds: 10));
    });
  }
}

Future<void> _settle(WidgetTester tester, int rounds) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// What the page on screen offers that would change the logbook.
Iterable<String> _changingControls(WidgetTester tester) sync* {
  for (final element in find.byType(FloatingActionButton).evaluate()) {
    yield 'a floating button "${_label(element)}"';
  }
  final buttons = find.byWidgetPredicate(
    (w) =>
        (w is ButtonStyleButton && w.enabled) ||
        (w is IconButton && w.onPressed != null) ||
        (w is ListTile && w.onTap != null),
  );
  for (final element in buttons.evaluate()) {
    final tooltip = switch (element.widget) {
      IconButton(:final tooltip) => tooltip,
      _ => null,
    };
    if (_readingTooltips.contains(tooltip)) continue;
    if (element.widget is ButtonStyleButton && _isIconButton(element)) continue;
    if (_changes(element) && !_readingLabels.contains(_label(element))) {
      yield 'a button "${tooltip ?? _label(element)}"';
    }
  }
  for (final element
      in find.byWidgetPredicate((w) => w is PopupMenuButton).evaluate()) {
    final entries =
        // The entries of a menu of any type.
        // ignore: avoid_dynamic_calls
        (element.widget as dynamic).itemBuilder(element) as List<Object?>;
    for (final entry in entries.whereType<PopupMenuItem<Object?>>()) {
      final child = entry.child;
      final icon = child is ListTile ? child.leading : null;
      if (icon is Icon &&
          _changing.contains(icon.icon) &&
          entry.enabled &&
          !_readingEntries.contains(entry.value)) {
        yield 'a menu entry "${entry.value}"';
      }
    }
  }
}

/// An [IconButton] draws itself with a button of this kind, already counted.
bool _isIconButton(Element element) {
  var inside = false;
  element.visitAncestorElements((ancestor) {
    inside = ancestor.widget is IconButton;
    return !inside && ancestor.widget is! Material;
  });
  return inside;
}

bool _changes(Element element) {
  var found = false;
  void visit(Element child) {
    final widget = child.widget;
    if (widget is Icon && _changing.contains(widget.icon)) found = true;
    if (!found) child.visitChildren(visit);
  }

  element.visitChildren(visit);
  return found;
}

String _label(Element element) {
  String? text;
  void visit(Element child) {
    final widget = child.widget;
    if (widget is Text) text ??= widget.data;
    if (text == null) child.visitChildren(visit);
  }

  element.visitChildren(visit);
  return text ?? '';
}
