import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/data/pack/species_pack_downloader.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_model_controller.dart';
import 'package:submersion/features/species_id/presentation/widgets/diver_model_offer_row.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

class _Fixed extends DiverModelController {
  _Fixed(this.fixed);

  final DiverModelState fixed;
  var downloads = 0;
  var cancels = 0;

  @override
  DiverModelState build() => fixed;

  @override
  Future<void> download() async => downloads++;

  @override
  void cancel() => cancels++;
}

/// The diver model's row on the Marine life page (issue #5887).
void main() {
  late _Fixed controller;

  /// [settle] off for a state that animates without end (an indeterminate
  /// bar), which `pumpAndSettle` would wait on forever.
  Future<void> pump(
    WidgetTester tester,
    DiverModelState state, {
    bool settle = true,
  }) async {
    controller = _Fixed(state);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          diverModelControllerProvider.overrideWith(() => controller),
        ],
        child: const Material(child: DiverModelOfferRow()),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('nothing offered shows nothing', (tester) async {
    await pump(tester, const DiverModelNotOffered());

    expect(find.text('Find divers in photos'), findsNothing);
  });

  testWidgets('an offer names it and its size, and downloads on tap', (
    tester,
  ) async {
    await pump(tester, const DiverModelOffered(52428800));

    expect(find.text('Find divers in photos'), findsOneWidget);
    await tester.tap(find.text('Download (50 MB)'));
    expect(controller.downloads, 1);
  });

  testWidgets('a download shows its progress and can be cancelled', (
    tester,
  ) async {
    await pump(tester, const DiverModelDownloading(25, 100));

    expect(find.text('Downloading 25%'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(controller.cancels, 1);
  });

  testWidgets('installing says so, with no Cancel it cannot honour', (
    tester,
  ) async {
    await pump(tester, const DiverModelInstalling(), settle: false);

    expect(find.text('Installing the model...'), findsOneWidget);
    // Indeterminate: the take has no measure of its own.
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, isNull);
    expect(find.text('Cancel'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('a failure says so and offers it again', (tester) async {
    await pump(
      tester,
      const DiverModelFailed(PackDownloadFailure.network, 100),
    );

    expect(
      find.text(
        'The download did not finish. Try again to continue where it stopped.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    expect(controller.downloads, 1);
  });
}
