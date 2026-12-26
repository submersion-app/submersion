import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/domain/data_health/media_health.dart';

void main() {
  MediaHealthInputs inputs({
    bool storeAttachedHere = true,
    bool storeAnnounced = true,
    bool photoServiceConnected = false,
    int mediaSetupItems = 0,
    int photoServiceSetupItems = 0,
    bool transfersWaitingWithReason = false,
    bool storeUnreachable = false,
    String? storeLabel,
    int subscriptionCount = 0,
    String? subscriptionNeedingPassword,
    String? subscriptionFailing,
    String? synologyFailing,
    int immichSetupItems = 0,
    String? immichKeyRejected,
    String? immichFailing,
  }) => MediaHealthInputs(
    storeAttachedHere: storeAttachedHere,
    storeAnnounced: storeAnnounced,
    photoServiceConnected: photoServiceConnected,
    storeSetupItems: mediaSetupItems,
    photoServiceSetupItems: photoServiceSetupItems,
    transfersWaitingWithReason: transfersWaitingWithReason,
    storeUnreachable: storeUnreachable,
    storeLabel: storeLabel,
    subscriptionCount: subscriptionCount,
    subscriptionNeedingPassword: subscriptionNeedingPassword,
    subscriptionFailing: subscriptionFailing,
    synologyFailing: synologyFailing,
    immichSetupItems: immichSetupItems,
    immichKeyRejected: immichKeyRejected,
    immichFailing: immichFailing,
  );

  void expectHealth(FeatureHealth h, HealthLevel level, HealthReason reason) {
    expect(h.feature, DataFeature.media);
    expect((h.level, h.reason), (level, reason));
  }

  test('nothing attached and no Lightroom is notSetUp', () {
    expectHealth(
      evaluateMediaHealth(
        inputs(storeAttachedHere: false, storeAnnounced: false),
      ),
      HealthLevel.notSetUp,
      HealthReason.notSetUp,
    );
  });

  test('dismissed attach is not set up', () {
    expectHealth(
      evaluateMediaHealth(inputs(storeAttachedHere: false, mediaSetupItems: 0)),
      HealthLevel.notSetUp,
      HealthReason.notSetUp,
    );
  });

  test('announced with attach item pending is attention finishSetup', () {
    expectHealth(
      evaluateMediaHealth(inputs(storeAttachedHere: false, mediaSetupItems: 1)),
      HealthLevel.attention,
      HealthReason.mediaFinishSetup,
    );
  });

  test('Lightroom needing sign-in here is attention, not unset', () {
    expectHealth(
      evaluateMediaHealth(
        inputs(
          storeAttachedHere: false,
          storeAnnounced: false,
          photoServiceConnected: false,
          mediaSetupItems: 1,
        ),
      ),
      HealthLevel.attention,
      HealthReason.mediaFinishSetup,
    );
  });

  test('attached store, all fine, is healthy', () {
    expectHealth(
      evaluateMediaHealth(inputs()),
      HealthLevel.healthy,
      HealthReason.ok,
    );
  });

  test('Lightroom only, all fine, is healthy', () {
    expectHealth(
      evaluateMediaHealth(
        inputs(
          storeAttachedHere: false,
          storeAnnounced: false,
          photoServiceConnected: true,
        ),
      ),
      HealthLevel.healthy,
      HealthReason.ok,
    );
  });

  test('setup items is attention', () {
    expectHealth(
      evaluateMediaHealth(inputs(mediaSetupItems: 2)),
      HealthLevel.attention,
      HealthReason.mediaFinishSetup,
    );
  });

  test('waiting with reason is attention paused', () {
    expectHealth(
      evaluateMediaHealth(inputs(transfersWaitingWithReason: true)),
      HealthLevel.attention,
      HealthReason.mediaTransfersPaused,
    );
  });

  group('findings (#4561)', () {
    test('store and Lightroom setup items each get their own finding', () {
      final h = evaluateMediaHealth(
        inputs(mediaSetupItems: 1, photoServiceSetupItems: 1),
      );
      expectHealth(h, HealthLevel.attention, HealthReason.mediaFinishSetup);
      expect(
        [for (final f in h.findings) (f.reason, f.subjectId)],
        [
          (HealthReason.mediaFinishSetup, mediaSetupStore),
          (HealthReason.mediaFinishSetup, mediaSetupLightroom),
        ],
      );
    });

    test('a Lightroom item alone counts as set up and unfinished', () {
      final h = evaluateMediaHealth(
        inputs(
          storeAttachedHere: false,
          storeAnnounced: false,
          photoServiceSetupItems: 1,
        ),
      );
      expectHealth(h, HealthLevel.attention, HealthReason.mediaFinishSetup);
      expect(h.findings.single.subjectId, mediaSetupLightroom);
    });

    test('an Immich sign-in is its own finding, apart from Lightroom', () {
      final h = evaluateMediaHealth(
        inputs(
          storeAttachedHere: false,
          storeAnnounced: false,
          photoServiceSetupItems: 1,
          immichSetupItems: 1,
        ),
      );
      expectHealth(h, HealthLevel.attention, HealthReason.mediaFinishSetup);
      expect(
        [for (final f in h.findings) (f.reason, f.subjectId)],
        [
          (HealthReason.mediaFinishSetup, mediaSetupLightroom),
          (HealthReason.mediaFinishSetup, mediaSetupImmich),
        ],
      );
    });

    test("an Immich server's refused key and failed check need attention, "
        'named', () {
      final h = evaluateMediaHealth(
        inputs(
          storeAttachedHere: false,
          storeAnnounced: false,
          photoServiceConnected: true,
          immichKeyRejected: 'photos.example.test',
          immichFailing: 'other.test',
        ),
      );
      expectHealth(
        h,
        HealthLevel.attention,
        HealthReason.mediaImmichKeyRejected,
      );
      expect(
        [for (final f in h.findings) (f.reason, f.subjectId, f.name)],
        [
          (
            HealthReason.mediaImmichKeyRejected,
            mediaSetupImmich,
            'photos.example.test',
          ),
          (HealthReason.mediaImmichFailing, mediaSetupImmich, 'other.test'),
        ],
      );
    });

    test('an attached store that cannot be opened needs attention', () {
      final h = evaluateMediaHealth(
        inputs(storeUnreachable: true, storeLabel: 'B2'),
      );
      expectHealth(
        h,
        HealthLevel.attention,
        HealthReason.mediaStoreUnreachable,
      );
      expect(h.name, 'B2');
    });

    test('an unreachable flag without an attached store is ignored', () {
      final h = evaluateMediaHealth(
        inputs(
          storeAttachedHere: false,
          photoServiceConnected: true,
          storeUnreachable: true,
        ),
      );
      expectHealth(h, HealthLevel.healthy, HealthReason.ok);
      expect(h.findings, isEmpty);
    });
  });

  group('photo subscriptions', () {
    test('subscriptions alone count as set up', () {
      final h = evaluateMediaHealth(
        inputs(
          storeAttachedHere: false,
          storeAnnounced: false,
          subscriptionCount: 1,
        ),
      );
      expectHealth(h, HealthLevel.healthy, HealthReason.ok);
    });

    test('a subscription wanting its password needs attention', () {
      final h = evaluateMediaHealth(
        inputs(
          storeAttachedHere: false,
          storeAnnounced: false,
          subscriptionCount: 2,
          subscriptionNeedingPassword: 'Dives',
        ),
      );
      expectHealth(
        h,
        HealthLevel.attention,
        HealthReason.mediaSubscriptionNeedsPassword,
      );
      expect(h.name, 'Dives');
      // Only a shared Synology album asks for a password (issue #5984).
      expect(h.subjectId, mediaSetupSynology);
    });

    test('a failing subscription needs attention', () {
      final h = evaluateMediaHealth(
        inputs(subscriptionCount: 1, subscriptionFailing: 'Feed'),
      );
      expectHealth(
        h,
        HealthLevel.attention,
        HealthReason.mediaSubscriptionFailing,
      );
      expect(
        findingFor(h, {
          HealthReason.mediaSubscriptionFailing,
        }, subjectId: mediaSetupSubscriptions)?.name,
        'Feed',
      );
    });

    test('a failing Synology album is marked on its own row (issue #5984)', () {
      final h = evaluateMediaHealth(
        inputs(subscriptionCount: 2, synologyFailing: 'Album'),
      );
      expect(
        findingFor(h, {
          HealthReason.mediaSubscriptionFailing,
        }, subjectId: mediaSetupSynology)?.name,
        'Album',
      );
      expect(
        findingFor(h, {
          HealthReason.mediaSubscriptionFailing,
        }, subjectId: mediaSetupSubscriptions),
        isNull,
      );
    });

    test('both findings are kept for the Network sources row', () {
      final h = evaluateMediaHealth(
        inputs(
          subscriptionCount: 2,
          subscriptionNeedingPassword: 'A',
          subscriptionFailing: 'B',
        ),
      );
      expect(
        h.findings.map((f) => f.reason),
        containsAll([
          HealthReason.mediaSubscriptionNeedsPassword,
          HealthReason.mediaSubscriptionFailing,
        ]),
      );
    });
  });
}
