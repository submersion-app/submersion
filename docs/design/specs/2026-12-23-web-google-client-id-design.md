# Managing the pasted Google client id: design

Issue: #4167. Release: v1.8.9. Size: a small change to the web app.

## Intent

A self-hosted copy of the web app asks for a Google web client id before the
first Google Drive sign-in. Two things about it are awkward today:

- With "Remember sign-in on this device" off, the id is forgotten when the tab
  closes, so every visit asks for it again.
- A stored id that is well formed but wrong (another project, or a client that
  does not list this site's address) can only be cleared with Forget this
  device, which also removes the dives.

**Goals:** paste the id once per browser, and correct it where the problem shows.

**Not in this change:** Submersion's own sites, which carry a built-in id and
show none of this; installed apps; keeping the Google sign-in itself across
visits; checking an id with Google before saving it.

**What would make it a failure:** a page that reloads by itself and loses a
passphrase or dives, or a new id that is saved while the old one stays in use
without saying so.

## Approaches

| Decision | Options | Picked |
| --- | --- | --- |
| Remember off | **Always keep the id** (public by design, nothing secret is exposed), or follow the switch (stricter, asks on every visit) | Always keep it (maintainer) |
| Changing it | A row on the Sync page (smallest, but not reachable in first-run setup); **the row plus a button on the failed sign-in message**; or the filled-in dialog at every Google sign-in (an extra step on each visit) | Row plus button (maintainer) |

## Behaviour

**Storage.** The id is always kept in the browser's local storage, whatever the
remember switch says, and turning the switch on or off leaves it in place.
Forget this device removes it. An id remembered today is already in that place,
so nothing is migrated. A browser that refuses the write keeps the id for the
tab, as today.

**Row.** "Google client id" on the Sync page, between the remember switch and
Forget this device, with the stored id as its subtitle. Shown only when the site
has no built-in id and an id is stored. A tap opens the dialog.

**Button.** The red message after a failed Google sign-in gains "Change client
id", which opens the same dialog. It also appears when the sign-in was
cancelled: Google reports an unauthorised address inside its own popup, and the
app only sees the popup close. It does not appear with a built-in id.

**Dialog.** Today's dialog, filled in with the stored id. Saving the same id
just closes it. When the new id's project number (the digits before the dash)
differs from the stored one, it warns before saving:

> This id is from a different Google Cloud project, so it opens a different
> Google Drive library. Anything synced with the current id stays in the old
> project.

**Reload.** Google's web sign-in accepts one id per page load. When it has
already started with another id, saving is followed by a question:

> **Reload to use the new client id?**
> Google sign-in has already started on this page with the old id.

- With remember off it adds: "Reloading also forgets your other sign-in details
  and the passphrase."
- When the browser keeps no database it adds: "This browser cannot keep dives,
  so the ones on this page are lost."
- Buttons: **Later** and **Reload page**. Only this tab reloads.

After Later, the next Google sign-in on that page asks the same question instead
of using the old id.

**Another project.** The sync records of the old project's library do not carry
over. Once a page starts Google with an id of another project, sync treats
Google Drive as an account it has not met: it asks before joining a library it
finds there, and uploads this browser's library in full. This is what a switch
between two accounts of one kind already does.

Nothing chosen for the old library is carried out on the new one. A Replace that
still waits, the merge a restore asked for, and an offer to delete old sync data
on Google Drive are all dropped. Which replaced library this browser has
accepted is kept for each project, and taken up again on the way back.

**Several tabs.** Tabs share one database, and a reload moves only its own tab
to the new project. So every sync first checks whose the records are, and drops
them when another tab has moved them to its project. A sync that drops them
asks before it joins a library, even when the user started it. So does one the
user started while another sync ran, when the check behind the button could not
yet tell whose the records were. Tabs left on two projects therefore ask again
each time they take turns, until the old one is reloaded.

**Going back.** The first sync with an account or project this browser used
before uploads its library in full again, since dives taken over elsewhere can
be older than what it last sent there. An account whose other devices retired this one (a year without
a sync) is met as a first contact too. This device's dives and the account's are
both kept, where a rejoin otherwise takes the cloud's library and adds only the
changes it can tell were never sent.

**Text.** The dialog body and the user guide say the id is kept in this browser
until the user forgets the device. New strings go in every supported language.

## Builder's notes

- `WebSecureStorageCore` gets a fixed set of always-kept keys holding only this
  id; reads, writes and `setRemember` honour it, and `clearAll` needs no change.
- `SyncedGoogleProject` keeps the project number the sync records belong to in
  the preferences, and drops the records when the page's id has another one. It
  reads the preferences afresh each time, since every tab keeps its own copy.
- Records are dropped only under the lock all tabs sync under, or a sync still
  running would write them back. Steps outside a sync (page load, the check
  before Sync now) take it only when it is free, and otherwise leave it to the
  next sync. They still note the first project then, which drops nothing.
- Steps that must not go by another project's records wait for the lock: before
  a Replace is recorded (Replace, encryption on or off) and before old sync data
  is deleted. A restore holds the lock already, so it checks directly.
- Pending choices and the accepted library epoch name no service, so they stay
  when sync uses something other than Google Drive.
- `GoogleSignInAuthenticator` records, per page rather than per instance, which
  id the SDK started with. That decides whether a reload is needed.
- The remember and database facts come from `rememberCredentialsProvider` and
  `webDatabaseStatusProvider`. The reload is injectable for tests.

## Tests

- Storage: kept with remember off, unmoved by the switch in both directions,
  removed by Forget this device, tab-only when the browser refuses the write.
- Row: hidden with a built-in id or no stored id; shows the new id after a save.
- Button: shown on failure and on a closed popup; absent with a built-in id and
  for other providers.
- Dialog: filled in, unchanged save, same-project and other-project ids.
- Tabs: another tab on the old project, a sync that finds the records moved, and
  a page loaded while another tab syncs.
- Old project: a waiting Replace or merge is not run on the new library, its
  accepted epoch is not written there, and old data is not deleted from it.
- Going back to an account that retired this device keeps both sides' dives, and
  a project returned to receives the dives taken over elsewhere.
- Reload: asked only when needed, each extra line only when it applies, Later
  does not reload, and the next sign-in asks again.
- Phone and desktop widths, since the id is long.
