import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' show NearbyPeer;
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/sidemount_pair_sheet.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/media/presentation/widgets/keep_sheet.dart';
import 'package:submersion/features/reef/presentation/widgets/reef_attribution_sheet.dart';
import 'package:submersion/features/settings/presentation/widgets/sync/nearby_device_sheet.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_info_sheet.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_source_sheet.dart';

import '../../helpers/folded_duo_window.dart';
import '../../helpers/mock_providers.dart';
import '../../helpers/test_app.dart';

/// A bottom sheet gets 9/16 of the window's height, which on a folded iPhone
/// Duo held sideways is 262 points: its last row has to be in reach there.
void main() {
  Future<void> open(
    WidgetTester tester,
    void Function(BuildContext context, WidgetRef ref) show,
  ) async {
    useFoldedDuoLandscape(tester);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: overrides,
        child: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => show(context, ref),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('photo source: Remove Photo', (tester) async {
    await open(
      tester,
      (context, _) => showProfilePhotoSourceSheet(
        context: context,
        hasPhoto: true,
        allowContacts: true,
      ),
    );
    await expectCanReach(tester, find.text('Remove Photo'));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('sidemount pair: Apply', (tester) async {
    const left = DiveTank(id: 'a');
    const right = DiveTank(id: 'b');
    await open(
      tester,
      (context, _) => showSidemountPairSheet(
        context,
        pair: (first: left, second: right),
        nameOf: (tank) => tank.id,
        initial: (realTankId: 'a', leftTankId: 'a'),
      ),
    );
    await expectCanReach(tester, find.byType(FilledButton));
  });

  testWidgets('keep a file: Keep without a place', (tester) async {
    await open(tester, (context, _) => showKeepSheet(context, unkeptCount: 2));
    await expectCanReach(
      tester,
      find.byKey(const ValueKey('media_identify_keep_unplaced')),
    );
  });

  testWidgets('nearby device: Unpair', (tester) async {
    const peer = NearbyPeer(
      peerDeviceId: 'mac',
      displayName: 'MacBook',
      pairedAt: 1,
    );
    await open(tester, (context, _) => showNearbyDeviceSheet(context, peer));
    await expectCanReach(tester, find.byKey(const Key('nearby-sheet-unpair')));
  });

  testWidgets('reef sources: the last source', (tester) async {
    await open(
      tester,
      (context, _) => showModalBottomSheet<void>(
        context: context,
        builder: (_) => const ReefAttributionSheet(),
      ),
    );
    await expectCanReach(tester, find.text('ProtectedSeas Navigator'));
  });

  testWidgets('site feature: the end of long notes', (tester) async {
    final feature = SiteFeature(
      id: 'f',
      siteId: 's',
      typeName: 'wreck',
      latitude: 1,
      longitude: 1,
      depthMeters: 12,
      notes: [for (var i = 0; i < 12; i++) 'Note $i', 'The end'].join('\n\n'),
    );
    await open(
      tester,
      (context, ref) => showSiteFeatureInfoSheet(context, ref, feature),
    );
    await expectCanReach(tester, find.textContaining('The end'));
  });
}
