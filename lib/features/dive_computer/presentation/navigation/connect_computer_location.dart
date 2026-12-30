/// The scan and pairing flow, started to connect the saved computer
/// [computerId]: the device found becomes a connection of that record
/// instead of a second one (issue #6331).
String connectComputerLocation(String computerId) => Uri(
  path: '/dive-computers/discover',
  queryParameters: {'computer': computerId},
).toString();
