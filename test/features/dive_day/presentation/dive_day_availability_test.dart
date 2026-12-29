import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/router/dive_day_location.dart';
import 'package:submersion/core/router/track_locations.dart';
import 'package:submersion/core/router/web_unavailable_routes.dart';
import 'package:submersion/features/dive_day/presentation/dive_day_availability.dart';

/// Where Dive day is offered (#6052): the installed iOS and Android apps.
void main() {
  final app = DeviceCapabilities.web.copyWith(isBrowser: false);
  const browser = DeviceCapabilities.web;

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('offered in the Android and iOS apps', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(diveDayAvailable(app), isTrue, reason: '$platform');
      expect(diveDayRedirect(app), isNull, reason: '$platform');
    }
  });

  test('not offered in a desktop app, where the route leads to Tracks', () {
    for (final platform in [
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(diveDayAvailable(app), isFalse, reason: '$platform');
      expect(diveDayRedirect(app), kTracksLocation, reason: '$platform');
    }
  });

  test('not offered in a browser, that of a phone included', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(diveDayAvailable(browser), isFalse, reason: '$platform');
    }
  });

  test('in a browser the route opens the unavailable page', () {
    expect(
      webUnavailableFeatureFor(kDiveDayLocation),
      WebUnavailableFeature.diveDay,
    );
    expect(
      WebUnavailableFeature.diveDay.reason,
      WebUnavailableReason.background,
    );
    expect(
      webUnavailableRedirect(browser, kDiveDayLocation),
      '$webUnavailableLocation?feature=diveDay',
    );
    expect(webUnavailableRedirect(app, kDiveDayLocation), isNull);
  });
}
