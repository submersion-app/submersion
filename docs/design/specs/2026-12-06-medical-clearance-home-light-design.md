# Medical clearance: doctor labels and a home light

Issues: #2253 (medical report), #4994 (latest medical report on the home page).

## Intent

Divers in France (and elsewhere) must show a doctor's medical certificate at
a dive center, renewed every year from age 40. The documents store (#3240,
#2613) already holds medical clearances with an issue date, a hand-entered
expiry, scans and reminders. Two gaps remain:

1. The doctor's name has no obvious home: the field reads "Issued by".
2. Nothing on the home page leads to the current clearance while it is valid,
   so checking in at a dive center means digging through Documents.

## Goals

- A medical clearance labels its issuer field "Doctor", on the edit form and
  the detail panel, the way insurance already reads "Insurer".
- A Medical light in the home status row speaks for the diver's own current
  clearance and opens it in one tap.

## Non-goals

- Favourite certifications on the home page (#4995).
- Any schema or sync change: both parts are presentation only.
- Buddy-filed clearances (an instructor's students): they stay in the
  Documents light as today.

## Approaches considered

1. **Medical light in the status row (chosen).** Reuses the light machinery,
   shows validity at a glance, and opens the scan in one tap.
2. Quick action button: always there, but shows no validity and sits among
   logging actions.
3. Check-in panel on the home grid: most visible, but a new panel type and
   the most space, worst on a phone.

The diver picked 1.

## Design

### Doctor label

`DocumentType.medicalClearance` reads its issuer label from a new string,
"Doctor", in `document_form_fields.dart` and `document_details_panel.dart`.
Other types keep "Issued by"; insurance keeps "Insurer". Stored data does not
change.

### Medical light

- New `HomeChipType.medical`, appended to the enum so stored hide keys never
  shift, with its toggle in Home appearance.
- Its subject is the diver's own current clearance: `currentClearances`
  (issue #4541) for the holder with no buddy. That is the same clearance the
  profile and the reminders treat as current.
- States, by `documentExpiryStatus`:
  - expired: red "Medical expired", a safety light that renders even when
    the light is hidden (as the medical lapse does today);
  - due soon (inside its reminder lead): amber "Medical expires <date>";
  - ok: green "Medical valid to <date>";
  - no expiry date: green "Medical clearance on file".
- No clearance on file (the diver picked this): no light at all. Many
  countries never ask for one, so a standing prompt would be noise.
- Tap opens `/documents/<id>` for that clearance.
- The diver's own medical clearances leave the Documents light, so one
  warning never shows twice. Buddy-filed clearances stay in it. Until the
  Medical light has its clearance (the query is loading or failed), the
  diver's own clearances stay in the Documents light, so a lapse is never
  silenced.
- Dates go through the diver's date format (`UnitFormatter.formatDate`).

### Phone and desktop

The phone strip names only amber and red lights and folds green ones into the
"all clear" count, so a valid clearance adds no width on a phone. Desktop
shows the green light in the row.

## Left to the builder (calls made, open to correction)

- A clearance with neither an issue nor an expiry date is not ranked by
  `currentClearances`; if that is all the diver has, the light reads
  "Medical clearance on file" and opens the most recently created one.
- Light icon: `Icons.medical_information_outlined`, the icon the documents
  store already uses for the type.
