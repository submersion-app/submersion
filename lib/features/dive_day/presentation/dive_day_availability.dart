import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/router/track_locations.dart';
import 'package:submersion/features/gps_log/presentation/widgets/gps_record_card.dart';

/// Whether Dive day is offered here (issue #6052): the installed iOS and
/// Android apps, the devices that go on the boat.
///
/// A phone's browser reads as a phone too, but a page cannot record in the
/// background and has no lock screen actions, so a browser is left out
/// whatever it runs on.
bool diveDayAvailable(DeviceCapabilities caps) =>
    canRecordGpsTracks && !caps.isBrowser;

/// Where the Dive day route leads instead, or null where the page is
/// offered. A desktop app shows and uses the day's tracks, so it goes to
/// Tracks. (A browser never reaches this: its routes are turned away
/// earlier, to the page that says why.)
String? diveDayRedirect(DeviceCapabilities caps) =>
    diveDayAvailable(caps) ? null : kTracksLocation;
