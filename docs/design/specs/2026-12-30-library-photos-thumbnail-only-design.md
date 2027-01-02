# Photo library items: keep only a thumbnail in the cloud

Issue: #5815. Date: 2026-12-30. Size: a project.

## Intent

When a media store is connected, Submersion uploads a copy of every photo and
video on a dive. A diver whose media all come from Apple Photos or Google
Photos already pays for that storage once. One reports about 71 GB of copies
(2,168 items) that duplicate his iCloud Photos library, and an Android diver
asked for the same.

Give them a way to keep dives illustrated everywhere without storing the media
twice: the cloud keeps a thumbnail, and the photo library keeps the original.

## Goals

- A choice under Settings > Photos & videos to keep only a thumbnail in the
  cloud for media linked from the device's photo library.
- A way to remove the full copies already uploaded for those items, with the
  number of items and the size shown first.
- Dives still look complete on every device, including Windows, Linux and the
  web app, which can never read a photo library.
- The trade-off is said where the choice is made.

## Non-goals

- Reading originals from Google Photos' cloud. Since March 2025 Google lets an
  app read only what that app uploaded.
- Any change for media from files, Immich, Lightroom, Synology or web links.
- A per-photo exception, or a larger preview size.
- Deleting anything from a photo library. Submersion never does.

## What would make this a failure

- The only remaining copy of a photo is deleted.
- Turning the setting on or off uploads or deletes anything unasked.
- "Upload everything", "Verify the copies" or a retry puts full copies back
  while the setting is on.
- Removing copies downloads the originals from iCloud first.
- Full copies left behind in the store with nothing that will ever remove them.

## Facts the design rests on

- **Apple Photos.** Other Apple devices on the same iCloud library find the
  original by its iCloud identifier, else by filename, time and size (#1937).
  Submersion already looks there before it uses its own copy.
- **Android.** Submersion reads the files on the phone, not Google Photos
  itself. Google Photos' "Free up space" deletes those files once they are
  backed up. After that Submersion cannot reach the original, even on the phone
  that linked it. Another Android phone finds a photo by filename and time, and
  only if the file is on it.
- **Thumbnails** are at most 512 px on the long edge. A video's is a still.
- **Immich** items already work this way: only their thumbnail is uploaded, and
  it stands in for the full size elsewhere.
- **Apple's identifier is exact but proves nothing about iCloud.** It names one
  photo on every device, and exists even on a device never signed in to iCloud.
  Only iOS 27 and macOS 27 can say whether a photo is synced.
- **Who uploads.** "Upload everything" takes only items this device linked, plus
  old rows that name no device. Repairs and the info panel's upload button take
  any item this device can read.
- **Old devices.** An item keeps the id of the device that linked it. A replaced
  or reset phone gets a new id, so nothing in use today "linked" its items.

## Approaches

1. **Thumbnail only (chosen).** Saves nearly all the space and extends what
   Immich items already do. Full screen is soft and videos do not play where the
   library cannot be read.
2. **A larger preview (1280 px).** Sharper, but several times the space, and it
   relies on the compression reported broken in #5736.
3. **Nothing uploaded.** Saves everything, but dives look empty on Windows,
   Linux and the web, and after "Free up space".

## Design

### The setting

- One switch in Photos & videos, under Advanced > Upload quality. Shown only on
  a device that has a photo library and keeps cloud copies.
- Off by default.
- Two stored values, one for Apple devices and one for Android, because the
  risks differ. A device shows and obeys only the one for its own library. Both
  sync, so all of a diver's iPhones, iPads and Macs agree, as upload quality
  does.
- Wording on Apple devices: "Only keep thumbnails of Apple Photos items", with
  "Full photos and videos stay in your Photos library. Your other Apple devices
  find them there. Other devices and the web app show a thumbnail."
- Wording on Android: "Only keep thumbnails of photos from this phone's
  library", with "Full photos and videos stay on this phone. If Google Photos
  frees up space, Submersion can show only the thumbnail."

### Uploads while it is on

- A library item uploads its thumbnail and is then finished. Upload quality does
  not apply to it.
- The upload step itself decides, so every route in obeys it: new photos, scans,
  "Upload everything", retries, repairs, and uploads already waiting when the
  switch is turned on.
- Which switch applies: this device's own for items it linked; the Apple one for
  any item with an Apple identifier; for anything else linked elsewhere, the
  thumbnail rule applies if either switch is on. So an Android phone never
  uploads the full copy of an iPhone's item that the Apple switch excludes.
- A finished thumbnail counts in the "copied" total, and the item gets no "not
  backed up" badge on any device. The info panel says "Thumbnail only".
- A thumbnail never counts as standing in for the original. That stays a separate
  fact, so a lost original is not reported as safe in the cloud.
- The per-photo re-upload menu is hidden for these items, as it is for Immich.

### Removing full copies already uploaded

- Turning the switch on saves it. If the store holds full copies this
  device may remove, a dialog then offers to remove them, with the number and
  size ("up to", since each is checked only when its turn comes). "Keep them" is always available and changes nothing.
- While any remain, a row under the switch says how many and how large, and
  opens the same dialog. That covers a diver who said no, or a second device
  that got the setting by sync.
- Removal runs in the background and survives a restart. It appears in Uploads
  like other transfers.
- Any Apple device may remove a copy, whichever device linked the item, if its
  own Photos library holds that exact photo, matched by Apple's identifier and
  never by filename or time. An Android phone handles only the items it linked.
- For each item, in this order:
  1. Its thumbnail must be in the store; one is made and uploaded if not, as
     long as the photo is in the library and the cellular setting for photos
     allows it. Otherwise the removal waits.
  2. The photo must be in this device's library, asked last, right before the
     deletion. On Apple this never downloads the original. On Android the photo
     must also have the file name it was linked under, because Android can give
     its id to another file, and its bytes must still have the hash that was
     uploaded: a gallery app may save an edit over the original, and the copy is
     then the only unedited one. Dates cannot tell, since an edit can fall
     between the upload reading the photo and its first record.
  3. Only then does the full copy go. It stays if another item still needs that
     copy.
- An item that fails a check keeps its full copy, and so does one linked by an
  old Android phone. When the run ends, the row says how many stay and why: "38
  full copies stay: not found in this device's library."
- No answer from the library (access denied, limited access) is not a yes: the
  copy stays.
- An Android photo whose file cannot be read, as when the phone has no room for
  the copy that takes, is neither: the removal fails with that reason in Uploads
  and is tried again.
- Repairing a missing thumbnail leaves the record alone when the photo was edited
  since its full copy was made. The record is what names that copy.
- Submersion does not check that the library itself is backed up, so the dialog
  says so. Apple: "Submersion can't check that iCloud Photos is on. If it's off,
  the only full copy is on this device." Android: "Submersion can't check that
  Google Photos has backed these up."
- Two devices removing the same copy at once is harmless.
- A removal waits while this device has not caught up with its peers, by the rule
  the storage cleanup follows: another device may have added an item with the
  same bytes, or turned the switch off.
- A removal that stops halfway is finished on the next run. "Verify the copies"
  also has to recognise and remove a full copy no item uses any more; today a
  thumbnail alone keeps every copy with the same bytes.
- Every removal needs the user's agreement on record when it deletes: "Remove
  copies" confirmed on this device for this store, with the switch as it was
  last set. "Keep them" and any later change of the switch end the agreement,
  also on another device, and also when it ends up on again. The change itself
  is compared, not its time, since another device's clock may be slow.
- The check for copies no item uses, and the scheduled cleanup, remove only ones
  that had arrived when the user agreed.
- A removal is for the bytes it was queued for. If the item has others on record
  by the time it runs or is tried again, it removes nothing.
- An item can have several copies, each a delete of its own in the store. The
  switch, the agreement, the bytes on record, the photo in the library and who
  else needs them are checked again before every one, and the first no leaves the
  rest. A photo edited while its original goes keeps its smaller copy.
- "Remove copies" is a yes to what the dialog described: the store it was opened
  for, the switch as it was set then, and the copies it counted. If the store or
  the switch changed while it was open, nothing starts and the page says so.
  Copies that arrived meanwhile stay, and the row offers them afterwards.
- No copy is deleted while a sync runs, nor after a sync, a restore or a change
  of the attached store that began since the removal did: these are the guards
  the storage cleanup has. The removal is put off for a minute and starts over.
- What was deleted is taken off an item's record only while the record still
  names the same bytes, store and upload. One that arrived by sync meanwhile is
  about another copy.
- The same photo linked as `.jpg` and `.jpeg` has a copy under each name. An item
  that needs the bytes keeps the copy under its own name, and the other one may
  go once that copy is seen in the store. Until the item has one on record, both
  stay, and both stay on record, so the row still offers what is left.
- Turning the switch off stops removals that have not run yet.

### Turning it off

Nothing uploads by itself. New items upload in full again, and a message points
to "Upload everything already attached" for the rest. That action then uploads
the originals this device can still read.

### On devices that cannot read the original

- Grids and dives show the thumbnail, as for any uploaded photo.
- The full-size viewer shows the thumbnail with a small label, in the style of
  the slow-download label: "Thumbnail only. The full photo is in the photo
  library on {device}." A video says the same and has no play button.
- When the device is not known, the label ends "in the photo library it was
  added from". Where photo access is off, it says so instead.

### When the original is gone

- **Android, switch on, only a thumbnail in the cloud:** the item is not marked
  missing, because "Free up space" would mark a whole library. The label reads
  "Thumbnail only. The full photo isn't on this phone. Look for it in Google
  Photos." A photo that was really deleted looks the same.
- **Android, full copy still in the cloud:** shown as in the cloud only, as today,
  so a device that keeps offline copies still keeps this one.
- **Apple, or no thumbnail in the cloud:** marked missing, as today. The label on
  the device that linked it reads "Thumbnail only. The full photo is no longer
  in your Photos library." The photo can still be a trip's automatic cover, drawn
  from its thumbnail.

### Offline copies

- Copies kept for offline use come from the cloud's full copies, so these items
  are no longer offered for it. Copies already downloaded stay and are still
  shown full size.

## Limits

- A device on an older version ignores the setting and keeps uploading full
  copies of what it links.
- An item deleted from the photo library is left with only its thumbnail.
- A photo linked while the switch is on gets only a thumbnail even if iCloud
  Photos or Google Photos has not backed it up.
- Full copies linked by an old Android phone stay in the cloud.

## Testing

- Unit: the upload decision for each source type, platform and switch; every
  route that queues an upload; the counts and badge agreeing with it; each
  removal check failing on its own; shared bytes; a crash between steps; the
  verify sweep neither restoring nor missing a removed copy.
- Widget: the switch per platform, hidden where there is no library; the dialog
  and row with none, one and thousands of items; phone and desktop width; the
  viewer label for photos and videos.
- By hand on real devices, since no simulator has iCloud Photos: a second
  Apple device opening the original after removal; a Mac clearing copies an old
  iPhone linked; Android after "Free up space".
- The user guide's media sync page gains a section on the setting.

## Left to the builder

Names, where the synced values are stored (no schema change is expected: upload
quality uses the synced settings table), how removals are queued, and how the
sweep recognises a leftover full copy.
