/// Resolves the source HealthKit records for everything this app saves to
/// Apple Health: the running iOS app's bundle identifier.
///
/// Reads skip this source, so a dive saved to Health never comes back as an
/// Apple Watch import. It is the phone app's bundle only: a watch app has a
/// bundle of its own, and what it records is the diver's to import.
///
/// The identifier is the running build's, not a constant, because a build
/// signed with another bundle identifier (a contributor's team, a fork, a
/// flavour) saves under that one.
typedef HealthSourceIdResolver = Future<String> Function();

/// The release app's bundle identifier (`PRODUCT_BUNDLE_IDENTIFIER` of the
/// Runner target), used when the running build's cannot be read.
const String releaseHealthSourceId = 'app.submersion';
