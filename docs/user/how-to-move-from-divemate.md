# Moving from DiveMate to Submersion

When you finish this guide, your DiveMate logbook will be in Submersion: your dives with their profiles, and your sites, buddies, gear and gear sets, dive centers, dive computers, marine life, dive photos and the pictures of your sites and gear.

Submersion reads DiveMate's own database file, `DiveMate.ddb`, which holds more than any of DiveMate's other exports.

## What comes across

| Comes across | Does not come across |
|---|---|
| Dives with their profiles, cylinders and transmitter pressures | Dives you deleted in DiveMate |
| Dive sites, with place, region and country | |
| Buddies and dive masters | |
| Gear, on every dive that used it | |
| Gear sets, including a set inside a set | |
| Dive centers and dive computers | |
| Dive types | |
| Marine life you recorded | |
| Ratings, conditions and notes, with the weight of the gear you wore and a **Deco** tag on dives DiveMate marked as decompression dives | |
| Photos linked to your dives | |
| Pictures and documents of your sites and gear, such as gear manuals | |
| Your personal data (name, contact details, blood type, emergency contact), into the fields of your profile that are still empty | |

## Before you start

You need:

- DiveMate on your phone, with your logbook, and a Google account for its Google Drive export.
- Submersion on a computer (Windows, macOS or Linux) or on a phone or tablet. The web app at web.submersion.app cannot read databases.
- Submersion on a computer, if you want your photos linked too.
- About 15 minutes.

## 1. Export your logbook from DiveMate

1. In DiveMate, open the export to **Google Drive**.
2. Choose the format **DiveMate**. To bring your photos too, also tick the option that syncs pictures, signatures and maps.
3. Upload. DiveMate puts the file `DiveMate.ddb`, and with the tick also your photos, in your Google Drive.
4. Download `DiveMate.ddb` from Google Drive to the device where Submersion runs. If you ticked the photos, download the `Media` folder too and keep it next to the database.

Without Google Drive, copy the `DiveMate` folder from your phone to your computer with a USB cable. It holds `DiveMate.ddb` and the `Media` folder with your photos.

> [!IMPORTANT]
> Use the **DiveMate** format, not one of the others. **DivingLog 5/6** leaves out your gear and dive types, and **Subsurface** and **UDDF** leave out even more. Choose one of them only if the DiveMate format is not available to you.

## 2. Open it in Submersion

![File Import, whose description names the logbook databases of MacDive, Diving Log, DiveMate and Shearwater Cloud](images/how-to/move-from-divemate/01-file-import.png)

1. Open **Transfer** (on a phone it is under **More**), choose **File Import**, then tap the **File Import** card. Its description names the DiveMate database.
2. Tap **Select Files** and choose `DiveMate.ddb`. On a computer you can also drag it onto the Submersion window.
3. Submersion shows **Detected DiveMate file**. Tap **Next**.

![Confirm Source showing a detected DiveMate file](images/how-to/move-from-divemate/02-confirm-source.png)

## 3. Link your photos

If your logbook has photos, Submersion asks where they are. Click **Choose photo folder...** and pick the `Media` folder; Submersion links to the dive photos there, and to the pictures and documents DiveMate keeps for your sites and gear, and never copies them.

On a phone or tablet, tap **Skip photos**. Dives import as normal; run the import again on a computer to link the photos.

## 4. Review and import

The review screen has a tab for each kind of record: **Dives**, **Sites**, **Buddies**, **Equipment** and more. Everything new is ticked.

- Any dive that looks like one already in Submersion is listed under **Potential Duplicates** or **Possible Duplicates**. Choose **Skip**, **Import as New** or **Consolidate** for each before importing.
- Dive types such as **Boat** and **Shore** match ones Submersion already has, so they are listed under **Dive Types**, even in an empty logbook. Tap the **Dive Types** tab and choose **Skip all**.
- Submersion numbers your dives in date order. Tap **Options** to keep DiveMate's dive numbers instead (**Retain source dive numbers**).

Tap **Import Selected**.

![The review step on the Equipment tab, next to the Dives, Sites, Buddies and Dive Types tabs](images/how-to/move-from-divemate/03-review.png)

## Check it worked

When **Successfully Imported** appears, the summary counts each kind of record, and **Import notes** explains anything that needs your attention, such as the dives you had deleted in DiveMate. Tap **View Dives** and open a few dives to check their site, buddies and gear.

## Good to know

- **End pressure.** Submersion cuts a cylinder's pressure curve where you surfaced, so the end pressure can read a little higher than in DiveMate. To keep the whole curve, turn off **Cylinder pressure at surfacing** in the settings before you import.
- **Water type.** When every dive at a site has the same water type, Submersion keeps it on the site rather than on each dive.
- **Buddies.** A buddy written as text on some dives and picked from your buddy list on others comes in once.
- **Your profile.** The import fills only the fields of your profile that are still empty and never replaces what you entered. Your emergency contact comes in only when your profile has none yet.
- **Importing again.** A gear set you already have, with the same gear, is reused rather than added twice.

## If something goes wrong

**"This format is not yet supported. Please export as UDDF or CSV."** You are using the web app, which cannot read databases. Import `DiveMate.ddb` in the Submersion app on a computer or a phone instead; do not switch to UDDF or CSV, which leave much of your logbook behind.

**Some photos were not found.** The Photos step shows how many it matched. Choose the `Media` folder you downloaded in step 1; a photo you did not download from Google Drive, or did not copy from your phone, cannot be linked.

## Next steps

- [Import & Export](import-export.md): every format Submersion reads, and how duplicates are handled.
- [Equipment](equipment.md): your imported gear, its gear sets and service records.
- [Set Up Sync, Backups and Photos](how-to-sync-backups-photos.md): your logbook on all your devices.
