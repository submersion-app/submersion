/// The X25519 public keys a debug log is sealed for, in base64. The matching
/// private keys are with the maintainers, never with the relay.
///
/// Without a key the app does not offer to send a log. `npm run log-key` in
/// submersion-app/report-relay makes one. Its page in docs/setup.md says how to
/// replace a key: add the new one here first, and drop the old one a release
/// later.
const maintainerLogKeys = <String>[];
