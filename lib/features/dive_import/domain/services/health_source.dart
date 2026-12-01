/// The source HealthKit records for everything this app saves to Apple
/// Health: the iOS app's bundle identifier (`PRODUCT_BUNDLE_IDENTIFIER` of
/// the Runner target).
///
/// Reads skip this source, so a dive saved to Health never comes back as an
/// Apple Watch import. It is the phone app's bundle only: a watch app has a
/// bundle of its own, and what it records is the diver's to import.
const String submersionHealthSourceId = 'app.submersion';
