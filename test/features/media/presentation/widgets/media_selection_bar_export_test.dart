import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/widgets/media_selection_bar.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/selection/selection_controller.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

MediaItem _item(String id) => MediaItem(
  id: id,
  diveId: 'd1',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.platformGallery,
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// The library's selection bar offers Export with overlays (issue #5143).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<bool> offered(WidgetTester tester, {bool browser = false}) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final selected = [_item('a'), _item('b')];
    final controller = SelectionController()..enterExplicit();
    for (final item in selected) {
      controller.toggle(item.id);
    }
    addTearDown(controller.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides.cast<Override>(),
          if (browser)
            deviceCapabilitiesProvider.overrideWithValue(
              DeviceCapabilities.web,
            ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(56),
              child: MediaSelectionBar(
                controller: controller,
                selectableIds: [for (final i in selected) i.id],
                selectedItems: selected,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Inline as an icon with its name as the tooltip, or in the menu.
    var offered = find.byTooltip('Export with overlays').evaluate().isNotEmpty;
    final more = find.byIcon(Icons.more_vert);
    if (!offered && more.evaluate().isNotEmpty) {
      await tester.tap(more.last);
      await tester.pumpAndSettle();
      offered = find.text('Export with overlays').evaluate().isNotEmpty;
    }
    return offered;
  }

  testWidgets('the selection can be exported with overlays', (tester) async {
    expect(await offered(tester), isTrue);
  });

  testWidgets('not in a browser, which has no files to write', (tester) async {
    expect(await offered(tester, browser: true), isFalse);
  });
}
