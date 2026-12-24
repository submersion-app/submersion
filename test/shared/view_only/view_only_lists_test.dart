import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_unsaved_dialog.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_list_content.dart';
import 'package:submersion/features/transfer/presentation/widgets/transfer_list_content.dart';

import '../../helpers/global_test_defaults.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_database.dart';
import '../../helpers/view_only_database.dart';

/// What the lists of a view-only browser leave out (issue #4165).
void main() {
  tearDown(applyGlobalTestDefaults);

  List<String> settings() => [
    for (final s in visibleSettingsSections(
      caps: DeviceCapabilities.web,
      diverCount: 2,
    ))
      s.id,
  ];

  test('Settings leaves out the sections that only change the logbook', () {
    expect(settings(), containsAll(['manage', 'sharedData', 'units']));

    ViewOnlyMode.instance.debugActive = true;
    expect(
      settings(),
      isNot(anyOf(contains('manage'), contains('sharedData'))),
    );
    expect(settings(), containsAll(['appearance', 'data', 'units']));
  });

  test('Transfer only takes the logbook out', () {
    List<String> transfer() {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return [for (final s in container.read(transferSectionsProvider)) s.id];
    }

    expect(transfer(), containsAll(['import', 'export']));

    ViewOnlyMode.instance.debugActive = true;
    expect(transfer(), ['export']);
  });

  test("a view choice is let go quietly, and another device's stays", () async {
    await setUpViewOnlyTestDatabase();
    addTearDown(tearDownTestDatabase);
    final refused = <String>[];
    final refusals = ViewOnlyRefusals.instance.stream.listen(refused.add);
    addTearDown(refusals.cancel);
    final repository = AppSettingsRepository();
    await repository.setRawSetting('thumbnails', 'large');

    ViewOnlyMode.instance.debugActive = true;
    await repository.setRawSetting('thumbnails', 'small');
    await repository.setShareByDefault(true);

    expect(await repository.getRawSetting('thumbnails'), 'large');
    expect(await repository.getShareByDefault(), isFalse);
    expect(refused, isEmpty);
  });

  testWidgets('leaving an unsaved plan offers no save', (tester) async {
    Future<void> ask() async {
      await tester.pumpWidget(
        testApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showUnsavedPlanDialog(context, isSeries: true),
              child: const Text('leave'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('leave'));
      await tester.pumpAndSettle();
    }

    await ask();
    expect(find.text('Save'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    ViewOnlyMode.instance.debugActive = true;
    await ask();
    expect(find.text('Save'), findsNothing);
    expect(find.text('Cancel'), findsOneWidget);
  });
}
