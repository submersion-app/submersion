part of 'notification_service.dart';

/// Payloads of the automatic Apple Health import's message (issue #637).
const String kWatchDivePayloadPrefix = 'dive:';
const String kWatchDivesPayload = 'dives';

/// The payload of the summary notification for several firmware updates at
/// once (issue #5104): it opens the equipment list.
const String kFirmwareUpdatesPayload = 'firmware-updates';
const String kHealthReviewPayload = 'healthReview';

/// The payload prefix of a document reminder: `document:<id>`.
const String _documentPayloadPrefix = 'document:';

/// What follows the document id in a payload that names its diver.
const String _documentPayloadDiver = '?diver=';

/// A document reminder's payload: `document:<id>?diver=<diverId>`. The
/// diver lets a full schedule settle the clearances of a profile whose
/// document was deleted on another device (#4609), when the row that
/// said whose it was is gone. Payloads from before carry the id alone.
String documentReminderPayload(String documentId, String diverId) =>
    '$_documentPayloadPrefix$documentId$_documentPayloadDiver$diverId';

/// The document a reminder's [payload] is about and the diver it names,
/// null when the payload names none. Null for any other payload, or one
/// without a document id.
({String documentId, String? diverId})? parseDocumentReminderPayload(
  String payload,
) {
  if (!payload.startsWith(_documentPayloadPrefix)) return null;
  final rest = payload.substring(_documentPayloadPrefix.length);
  final at = rest.indexOf(_documentPayloadDiver);
  final documentId = at < 0 ? rest : rest.substring(0, at);
  if (documentId.isEmpty) return null;
  final diverId = at < 0
      ? null
      : rest.substring(at + _documentPayloadDiver.length);
  return (
    documentId: documentId,
    diverId: (diverId?.isEmpty ?? true) ? null : diverId,
  );
}

/// The documents [payloads] remind of, each with the diver its payload
/// names, null for a payload from before #4609. Other payloads are left
/// out. A document's two stages can differ while their payloads are
/// rewritten: the diver either one names is kept.
Map<String, String?> documentRemindersFromPayloads(Iterable<String?> payloads) {
  final out = <String, String?>{};
  for (final payload in payloads) {
    if (payload == null) continue;
    if (parseDocumentReminderPayload(payload) case final r?) {
      out[r.documentId] = r.diverId ?? out[r.documentId];
    }
  }
  return out;
}

/// The route a tapped reminder opens: a document reminder (payload
/// `document:<id>`, issue #2613, now with its diver) opens the document,
/// any other payload is an equipment id. Null for an empty payload.
String? notificationPayloadRoute(String payload) {
  // The dive mark notification (issue #637) opens the GPS log.
  if (payload == kDiveMarkPayload) return kTracksLocation;
  // An automatic Apple Health import (issue #637): the new dive, the list
  // for several, or the Health import for a workout that waits.
  if (payload.startsWith(kWatchDivePayloadPrefix)) {
    final id = payload.substring(kWatchDivePayloadPrefix.length);
    return id.isEmpty ? null : '/dives/$id';
  }
  if (payload == kWatchDivesPayload) return '/dives';
  if (payload == kFirmwareUpdatesPayload) return '/equipment';
  if (payload == kHealthReviewPayload) return '/settings/wearable-import';
  if (payload.startsWith(_fillCardPayloadPrefix)) {
    final id = _fillCardIdOf(payload);
    return id == null ? null : '/equipment/$id';
  }
  if (payload.startsWith(_documentPayloadPrefix)) {
    final id = parseDocumentReminderPayload(payload)?.documentId;
    return id == null ? null : '/documents/$id';
  }
  return payload.isEmpty ? null : '/equipment/$payload';
}

/// Prefix of a fill card reminder's payload, before the card's id.
const String _fillCardPayloadPrefix = 'fillCard:';

/// A fill card reminder's payload (issue #6093). Not the bare equipment id
/// other gear reminders carry, so a full schedule can tell the card
/// reminders pending in the OS from those.
String fillCardReminderPayload(String cardId) =>
    '$_fillCardPayloadPrefix$cardId';

/// The card a reminder's [payload] is about, null for any other payload.
String? _fillCardIdOf(String payload) {
  if (!payload.startsWith(_fillCardPayloadPrefix)) return null;
  final id = payload.substring(_fillCardPayloadPrefix.length);
  return id.isEmpty ? null : id;
}

/// The cards [payloads] remind of. Other payloads are left out.
Set<String> fillCardRemindersFromPayloads(Iterable<String?> payloads) => {
  for (final payload in payloads)
    if (payload != null) ?_fillCardIdOf(payload),
};
