# Debug log in a problem report

Issue: #6239. Builds on the
[phase 1 design](2026-12-22-in-app-problem-report-design.md) (#5979, #6061).
Screenshots are #6238.

"Decided" marks the maintainer's choices. "Call" marks a choice made while
writing this document, open to correction.

## Intent

Failed imports, sync problems and dive computer downloads often cannot be
diagnosed without the debug log. Today a maintainer has to ask for it, and a
reporter without a GitHub account has no way to send it. Let a reporter add the
log to a bug report, privately, after reading exactly what is sent.

## Goals

- One switch on the form adds the log. Off by default, bugs only.
- Only the maintainers can read it. The relay and Cloudflare cannot.
- The reporter can read the exact text before agreeing, and agrees to the log
  separately from the public report.
- An issue mentions a log only when one really arrived.

## Non-goals

Dive data, logbooks and database files, screenshots, email, and answering
maintainers' questions from the app. A general clean-up of the app's log calls:
only those that write the diver's own words change.

## Anti-goals

- A log that carries dive data or names the diver's friends and places.
- Sending a line the reporter could not have read first.
- A failure in the log that costs the reporter their written report.
- A log that outlives what the privacy policy says.

## Approaches

1. **One request for report and log (decided).** Both arrive or neither does, so
   the public text can state that a log was sent, and the existing protection
   against duplicates covers the log. A failed upload also holds up the text; the
   reporter can switch the log off and send without it.
2. **Log after the report.** The text always gets through, but an issue can
   promise a log that never comes, and My reports needs a way to resend it.
3. **Log before the report.** Two calls, and unclaimed logs to clean up.

Where the log ends up: **private and encrypted on the device (decided)**, over
readable storage behind an admin secret (one leaked secret exposes every log)
and over the public issue (only safe if masking never misses anything).

## Two deliverables

- **Relay:** a pull request in `submersion-app/report-relay`, merged and deployed
  first.
- **App:** a pull request here, which closes #6239.

The app holds a list of the maintainers' public keys. While it is empty the
switch is not shown, so the app change can merge before the relay is live.

## App

### Form

Below "What did you expect", for bugs only: a switch **Include debug log** with
the line "Private. Only Submersion's maintainers can read it."

- The choice is saved with the draft. Switching to Change request hides it, keeps
  it, and sends no log.
- With the switch on and debug mode off, a notice says that the log holds less
  detail, and that turning on debug mode, repeating the problem and coming back
  gives a better one, with the draft kept. A button in the notice turns debug
  mode on, as the notice in the log viewer does.
- In a browser the notice says that the log covers only the time since the page
  was opened. (Call)

### What is sent

The log is read once, when the preview opens, so it covers what happened while
the draft was open. The same copy is shown, agreed to, encrypted and sent, also
for a retry and after choosing among similar issues. The issue asks for a log
read at send time; this is the latest moment that still lets the reporter see
exactly what goes out. (Call) Opening the preview again reads it again. The copy
stays in memory and is never written to disk.

The text is the export header that the log viewer's Share already adds, followed
by the newest lines, at most 1 MB of text after masking. (Call) It is cut at a
line start, and a first line says that older entries were left out. If the
encrypted result is over the relay's limit, the oldest lines go until it fits.

If the log is empty or holds nothing but the header, the preview says so and the
report goes without one.

### Masking

The rules apply to this copy only. The viewer and its Copy, Share and Save do not
use them, because the diver chooses where those go. (Call)

The first line of an entry is masked in its message; time, category and level
stay. The rules, in order:

| What | Becomes |
|---|---|
| Credentials, by the existing `redactSecrets` | `[REDACTED]` |
| The failing statement in a database error | table and column names stay; quoted text and everything from `parameters:` to the end of the entry become `[values]` |
| Other lines that continue an entry, unless they are stack trace frames | one line: `[2 lines left out]` |
| What older versions wrote about named records, searches and places | the known wording stays, the name or text becomes `[name]` or `[text]` |
| Names of Bluetooth and USB devices that are not the dive computer looked for, and of Garmin watches | `[name]` |
| What a Git host or a WebDAV server answers in its own words | `[answer]`; the usual reasons of Git, such as "non-fast-forward", stay |
| Resource names of AWS, which hold the account number, user or bucket | `arn:[name]` |
| Email addresses | `[email]` |
| Coordinates: decimal pairs, and values named latitude, longitude, lat or lon; keys and tile numbers of depth maps | `[position]` |
| Bluetooth and network hardware addresses, IP addresses | `[address]` |
| Web addresses | scheme, host and `[path]`. The host becomes `[host]` unless it belongs to a service the app itself uses |
| Folder paths on every platform, including `file:` and `content:` addresses | `[folder]` |
| File names | `[file].fit`, keeping the extension. The app's own fixed names, such as `submersion.log`, stay |
| What a system message sets in typographic quotes, such as “Red Sea” | `[file].fit` for a file, else `[name]` |
| Runs of 32 or more hexadecimal digits, and other unbroken encoded runs of 40 or more | `[data]` |
| Names from the logbook | `[diver 1]`, `[site 3]`, the same name always the same label |

**Record IDs stay.** They are random, and they are what connects one line to
another. The exceptions are dive types, site types and tank presets, whose IDs are
made from their names: those become `[name]`.

**Names from the logbook** cover every diver profile on the device: whatever the
diver or a synced device can name, such as divers, buddies, sites, trips, gear,
dive centers, dive computers, courses, certifications, plans, tags, the diver's
own types and roles, connected accounts and synced devices, with their email
addresses, phone numbers and serial numbers. They match ignoring case, longest
name first. A gear item or dive computer that is simply called by its brand or
model keeps its name, because the model is often what a maintainer needs most.

Names match whole words, and those under three characters are skipped, or half the
log would go. In scripts written without spaces, such as Chinese, Japanese and
Thai, a name matches anywhere from two characters on. An ordinary word that is
also a name gets masked too. All three are accepted. (Call)

**Names that are not in the logbook** need their own answer: a buddy whose import
failed, a site since renamed, a search term, an address looked up. The app logs
them today, partly as errors that are kept without debug mode. (Call)

- Log calls that write the diver's own words write the record's ID instead, or
  nothing. About 220 of the app's 2,800 calls write a name, a path or a text and
  are checked; technical names stay. Copy, Share and Save profit as
  well. A test keeps such calls from coming back.
- The log file survives an update, so lines from older versions are recognised by
  the wording of the calls that changed. Nothing is cut off by version: a reporter
  who updates and reports at once still sends a useful log.
- Calls that log a file name or a folder put it in quotes, so that a name with
  spaces is recognised as a whole. The same test demands the quotes.

If the names cannot be read, or masking fails for any other reason, no log is
offered: the preview says that the log could not be prepared and the report can
go without it. A log is never sent with a rule skipped.

Masking cannot catch everything, which is why the log is also private and the
reporter can read it first. The privacy text says so.

Preparing the log must not freeze the app: 1 MB of log and a logbook with 10,000
names take under two seconds on a desktop and run off the interface's thread.

### Preview

Between the public and the "Not public" part, a card **Private debug log**:

- "Encrypted on this device. Only Submersion's maintainers can read it, not the
  service that passes it on, and it is not shown on GitHub. It is deleted after
  90 days at the latest."
- What it holds: number of lines, time span, size.
- That personal details are masked where the app recognises them, and to check
  the log before sending, because short names, for example, can remain.
- **Read the log** opens a page with the complete text, exactly as sent, in order
  from oldest to newest, selectable and searchable.
- **Send without the log** switches it off.

Two boxes, neither ticked: "I agree to publish this report" and, only with a log,
"I agree to send this debug log to the maintainers". Send needs every box shown.
Going back and opening the preview again clears both.

The public card shows one more line under Environment, exactly as published:
`Debug log: sent privately to the maintainers`.

### Encryption

Each log gets a new random AES-256-GCM key. That key is sealed once for every
public key in the app, using X25519 with a one-time key pair and HKDF-SHA-256.
The text is compressed first. The report ID is bound into the encryption, so a
stored log cannot be passed off as belonging to another report. The result starts
with a format version. It uses the `cryptography` package the app already has.

Several public keys allow for several maintainers and for a change of key. Old
app versions keep using the old key, so a retired private key is kept until logs
sealed with it have expired. (Call)

### Sending

The log travels in the existing `POST /v1/reports`. A report with a log uses text
format 2, which adds the public line. A report without one keeps using format 1,
unchanged, so it does not depend on the new relay.

With a log the app waits up to two minutes for an answer instead of 30 seconds.
If the relay refuses the log, because it is too large or its storage is full,
nothing is published, and the message offers **Send without the log**. The same
button is offered next to Retry after any failed send with a log.

If an earlier send did arrive after all, the app finds that out first, as it does
today. The log choice does not count as a change to the report, so switching it
never leads to a second issue with the same text. If that earlier send had no log,
the confirmation says that none was sent. (Call)

The confirmation says whether a log was sent. My reports shows "Debug log sent
privately" on such a report until 90 days after sending. **Remove** says that the
log is deleted at once.

Everything is localised in the app's 12 languages. The log and its header stay as
written, in English.

## Relay

- `POST /v1/reports` accepts an optional sealed log with format 2, up to 512 KB.
  A log without format 2, or format 2 without a log, is `invalid`. The limit on
  other requests stays 128 KB.
- The log is stored in its own D1 table by report ID, in the same transaction as
  the pending record and before GitHub is called. D1 allows 2 MB per row, and R2
  would need a subscription checkout. (Call)
- If nothing is published (similar issues, a closed target, GitHub refusing), no
  log is kept. If the outcome is unknown, it stays with the pending record. A
  retry replaces it; a retry of a published report stores nothing.
- New error `log_refused`: the log is too large, or all logs together would pass
  300 MB, which leaves room in the free plan's 500 MB. Both limits are
  configurable without an app release. (Call)
- The work per request stays within the free plan's 10 ms of processing time.
- No address on the internet returns a log, not even encrypted.

### Retention

A log is deleted at whichever comes first:

- 90 days after sending (Call)
- at once, when the reporter removes the report
- with the report's record, which is 30 days after its issue closes, or 30 days
  after sending if it never reached GitHub

A send can still be on its way when the reporter removes the report. So that its
log is not stored after all, the relay keeps a keyed hash of the removed report's
key for up to 24 hours and refuses a send with that key. The privacy policy names
this hash.

Expired logs go hourly, so that none is kept longer than 90 days. The other
scheduled deletions run daily, as now. Cloudflare can restore a D1 database to an
earlier time for 7 days on the free plan and 30 on the paid one, so an encrypted
log can remain in those recovery copies for up to 30 days more. The privacy
policy says so.

### Reading a log

Two scripts in the relay repository, run on a maintainer's machine:

- `npm run log-key` creates a key pair. It writes the private key to a file
  outside the repository that only that user can read, never prints it, never
  overwrites one, and prints the public key for the app.
- `npm run log -- <issue number or report reference>` fetches the log through the
  maintainer's Cloudflare login, as `npm run block` does, decrypts it locally and
  prints it, or saves it with `--out <file>`. An issue with several logs lists
  them with their references and times.

Anyone can encrypt something with a public key, so the script treats a log as
untrusted: it limits the unpacked size and removes control characters that could
act on a terminal.

A lost private key means its logs stay unreadable. The setup guide asks for a copy
in a password manager.

## Privacy texts

`PRIVACY.md`, the relay's README and setup guide, `app-store-privacy.md` and
`play-production-access.md` state what a log contains, that masking can miss
something, who can read it, where it is stored and for how long. Sentences that
say no content is stored are corrected. The iOS and macOS privacy manifests add
Other Diagnostic Data, linked to the user, for app functionality. The policy also
says that maintainers delete their decrypted copies when the issue is resolved.

## Testing

- **Masking:** one table of real log lines per rule, on paths from every platform,
  plus lines that must stay readable. A test logbook with distinctive names,
  places and notes, run through failing imports and database errors, must leave
  none of them in the prepared log. The same goes for lines as older versions
  wrote them, and for names in Chinese and Japanese.
- **Encryption:** shared test data, sealed by the app and opened by the relay's
  script, with a throwaway key. Tampering, a wrong report ID and a wrong key fail.
- **App:** the switch, both notices, the preview's boxes, that the shown text is
  the sent text, an empty log, a failed preparation, every refusal, sending
  without the log, an old draft without the new field; at phone and desktop
  width, light and dark, with an empty and a 1 MB log, and with 5 and with
  thousands of names.
- **Relay:** limits, storing with the pending record, no log left after a refusal,
  retries, every deletion, and format 1 unchanged.

## What the maintainer does

1. Merge the relay pull request and run its Deploy workflow, which also updates
   the database.
2. Run `npm run log-key`, store a copy of the private key, and give the public
   key to the app pull request.
3. Send one real report with a log and open it with `npm run log`.
4. Update the App Store and Play privacy forms before the release.

## Left to the builder

File layout, how the log is encoded in the request, the table's columns, the byte
layout of the sealed log, the matching method, the app's own file names and
service hosts that stay readable, and exact wording.
