# Submersion in a Browser

Submersion runs in a web browser: the same dive log, reading your dives
from the sync store you already use and keeping them in that browser. It
is for the moments you are not on a device that has Submersion installed,
or cannot install it: a work laptop, a friend's computer, a dive centre's
machine. You look at your dives, refine them, and the changes sync back to
your phone and your computer.

Open it at **<https://web.submersion.app>**, Submersion's own copy, which
always runs the latest stable release. Betas run at
<https://beta.web.submersion.app>; see [The beta web app](#the-beta-web-app).

Nothing runs on a server. The site is a folder of static files, and your
data travels only between the browser and your own store, on Submersion's
site as on any other. You can also host a copy yourself, or use one
someone you trust hosts; that is described in the guide shipped inside
the bundle (`HOSTING.md` in `Submersion-<version>-Web.zip` on the
[releases page](https://github.com/submersion-app/submersion/releases)).
If you run containers, every stable release is also ready to run as
`ghcr.io/submersion-app/submersion-web`; the
[hosting guide](https://github.com/submersion-app/submersion/blob/main/web_hosting/HOSTING.md#a-container)
has the command.

## Opening it

Open <https://web.submersion.app>, or the address your self-hosted copy
is served from. The first visit
asks which store holds your dives and how to reach it (below); after the
first sync the app opens on your dive list, as on any device.

If you would rather start without a store, **Continue without a sync
store** on that first screen runs the normal setup wizard and keeps a
logbook in that browser alone. The same screen offers **Restore a backup
file** (below) and, when the site ships it, **Explore with sample data**:
the sample logbook, as in the installed app, with your own data set aside
until you exit from Settings, Data.

## View only

A browser can show your logbook without being able to change it: on a
shared computer, on a screen in a club or a dive centre, or when you only
want to look something up. The connect screen asks **What can this browser
do?** above the list of accounts:

- **View and edit** is the full app. Your changes sync to your other
  devices.
- **View only** reads your logbook and never changes it.

In a view-only browser a bar at the top of every page says **View only** and
when the logbook was last updated. **Update now**, at the end of the bar,
fetches what is new; the browser also updates by itself when you open it
and when you come back to its tab. If the bar says **Not fully up to date**,
tap it to see why. It also says so after another device moves the logbook to
a different account: forget this device and connect to the new account to
follow.

You can look at everything, search, filter, compare, plan and export.
Buttons that would add, edit or delete are left out, and so are imports.
Units, language and theme are yours to choose and apply to this browser
only; every other setting follows your logbook and shows as locked.

Your other devices do not list a view-only browser, because it sends
nothing to your store.

**To change your mind**, use [Forget this device](#forget-this-device) and
connect again. There is no switch: whoever sits at the browser cannot turn
editing on without your sign-in. They can read everything in the logbook,
though: view only prevents changes, it does not hide anything.

### A key that can only read

View only is a promise the app keeps. To have your store keep it as well,
connect with a key that cannot write. On an S3-compatible store, give a new
key this policy, with your bucket's name in place of `my-bucket`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:GetBucketLocation", "s3:ListBucket"],
      "Resource": ["arn:aws:s3:::my-bucket"]
    },
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject"],
      "Resource": ["arn:aws:s3:::my-bucket/*"]
    }
  ]
}
```

Cloudflare R2 offers the same as an **Object Read only** token, and
Backblaze B2 as a **Read Only** application key. On a WebDAV server, use an
account that may only read the folder. If you choose **View and edit** with
such a key, the connection check says the store cannot be written to and
offers **Use view only**.

## The beta web app

<https://beta.web.submersion.app> runs the latest beta, the same build the
beta apps on the [beta channel](https://github.com/submersion-app/submersion#beta-channel)
get, and updates with every one. Use it when your other devices are on
the beta: a device on a stable release holds back changes from beta devices
until the next stable release, so the stable site cannot open what they
sync.

The beta site is a separate address, so your browser keeps a separate
library for it: it starts empty, and your dives appear there once you
connect it to the same sync store as your beta devices. Neither site can
touch the other's library, so trying the beta never upgrades the library
the stable site keeps. Settings > About on each site links to the other,
and the beta site's version reads "(Beta)".

## What works, and what does not

Everything you do on a desktop works in a browser: the dive log and dive
details, profiles and decompression, sites, trips, equipment, buddies and
dive centres, certifications, statistics, insights, planning, compare,
data quality, rules, tags, the change log, settings, and sync itself.
File import and export use the browser's file picker and downloads;
printing and PDF export go through the browser; a dive site's location
comes from the browser's location prompt.

A browser has no hardware path and no files of its own, so these are not
offered, and the app says so where they would be:

- **Dive computer downloads**, over Bluetooth, USB or serial. Download on
  your phone or computer; the dives arrive in the browser by sync.
- **NFC** tags and gear passports, the **buddy card swap** over nearby
  devices, **Apple Health** and **Health Connect** imports, the **paper
  log scan**, the device **photo library**, and the **biometric lock**.
- **Background sync and reminders**. Sync runs while the tab is open.
- **Offline map tiles**. Maps load their tiles from the network.
- **From SSI** on a dive site's Location card. SSI's dive site pages do
  not let another website read them. Fill the site in on your phone or
  computer; it arrives in the browser by sync.
- **Depth profiles from dive computer logs inside another app's
  database**. Shearwater Cloud, MacDive, Diving Log and DiveMate databases
  import in the browser. A Shearwater Cloud dive, or a MacDive dive with
  only its raw download, arrives without its profile, and the raw log is
  kept. Once your dives have synced, run **Settings > Data > Data tools >
  Re-parse dives** on your phone or computer to fill the profiles in. A
  MacDive dive that also has MacDive's own profile arrives with that one,
  and its raw log is kept too: the same tool replaces the profile with the
  dive computer's, which adds the gas switches. The
  GF99 readings of a Shearwater Cloud file are only read by an import on a
  phone or computer.
- **Linking photos during an import**. Import the logbook on your phone or
  computer to bring its photos along.
- The **in-app updater** (the site shows its version; whoever hosts it
  updates the files) and **agent access**.

## Connecting your store

A page may only call another site when that site allows it, through
"CORS" headers in its responses. Your store must allow requests from the
address the app is served at (its origin, such as
`https://dive.example.com`). The connect screen's **Check connection**
tells you when the store refuses browser requests and shows the exact rule
to add, with your site's address filled in and a **Copy rule** button.
The rules below use `https://your-site` as that address. For Submersion's
own sites it is `https://web.submersion.app`; to sync from the
[beta web app](#the-beta-web-app) as well, allow
`https://beta.web.submersion.app` too. The S3, B2 and MinIO rules take a
list (MinIO's server-wide setting a comma-separated one). The nginx and
Apache rules set a header that names one address per response, so for
both sites they answer with the request's own address when it is one of
the two:

```nginx
# Outside the server block:
map $http_origin $submersion_origin {
    "https://web.submersion.app"      $http_origin;
    "https://beta.web.submersion.app" $http_origin;
}
# Then, in place of the Allow-Origin line below:
add_header Access-Control-Allow-Origin $submersion_origin always;
add_header Vary Origin always;
```

```apache
# In place of the Allow-Origin line in the <Location> block below:
SetEnvIf Origin "^(https://(beta\.)?web\.submersion\.app)$" SUBMERSION_ORIGIN=$1
Header always set Access-Control-Allow-Origin "%{SUBMERSION_ORIGIN}e" env=SUBMERSION_ORIGIN
Header always merge Vary Origin
```

Dropbox needs nothing. iCloud Drive has no browser interface; the connect
screen names it as unavailable and suggests the alternatives.

### Amazon S3, Cloudflare R2 and other S3-compatible stores

Paste the same endpoint, bucket, key and secret as in the app. Add this
CORS rule to the bucket (AWS: the bucket's Permissions tab, "Cross-origin
resource sharing"; R2: the bucket's Settings, "CORS policy"):

```json
[
  {
    "AllowedOrigins": ["https://your-site"],
    "AllowedMethods": ["GET", "HEAD", "PUT", "POST", "DELETE"],
    "AllowedHeaders": ["*"],
    "ExposeHeaders": ["ETag", "x-amz-request-id", "x-amz-version-id", "x-amz-bucket-region"],
    "MaxAgeSeconds": 3000
  }
]
```

Use a key scoped to the bucket and the sync prefix, not an account-wide
one: the browser holds it while the tab is open.

### Backblaze B2

```
b2 bucket update --cors-rules '[
  {
    "corsRuleName": "submersion-web",
    "allowedOrigins": ["https://your-site"],
    "allowedOperations": ["s3_get", "s3_head", "s3_put", "s3_post", "s3_delete"],
    "allowedHeaders": ["*"],
    "exposeHeaders": ["etag", "x-amz-request-id", "x-amz-bucket-region"],
    "maxAgeSeconds": 3600
  }
]' <bucket-name>
```

### MinIO

Recent MinIO sets the rule per bucket with the same JSON as S3:

```
mc cors set <alias>/<bucket> cors.json
```

Older MinIO sets allowed origins server-wide:

```
mc admin config set <alias> api cors_allow_origin="https://your-site"
mc admin service restart <alias>
```

### Git repositories

GitHub, GitLab, Codeberg and gitea.com need nothing on the server. Neither does
a GitLab you host yourself, unless its administrator has changed what other
sites may do. Create the token as the form says: on GitLab it needs the `api`
scope.

A Gitea or Forgejo you host yourself refuses other sites until you allow them.
Add this to its `app.ini`, then restart it:

```ini
[cors]
ENABLED = true
ALLOW_DOMAIN = https://your-site
HEADERS = Content-Type,User-Agent,Authorization
```

`ALLOW_DOMAIN` takes a comma-separated list, so to use the beta web app as well
add `https://beta.web.submersion.app` after a comma.

A server at a private address with its own certificate also needs that
certificate trusted by the browser: open the server's address in a new tab and
accept it, or install it.

What differs from Git sync in the installed app is under
[Git in a browser](multi-device-sync.md#git-in-a-browser).

### Nextcloud and ownCloud

Add the headers at the reverse proxy in front of Nextcloud (nginx shown;
the app prints the block for your server):

```nginx
location /remote.php/dav {
    add_header Access-Control-Allow-Origin "https://your-site" always;
    add_header Access-Control-Allow-Methods "GET, HEAD, OPTIONS, PROPFIND, PUT, DELETE, MKCOL, MOVE" always;
    add_header Access-Control-Allow-Headers "Authorization, Content-Type, Depth, Destination, Overwrite, If-Match, If-None-Match" always;
    add_header Access-Control-Expose-Headers "ETag" always;
    if ($request_method = OPTIONS) {
        return 204;
    }
}
```

### A plain WebDAV server (Apache)

```apache
<Location "/">
    Header always set Access-Control-Allow-Origin "https://your-site"
    Header always set Access-Control-Allow-Methods "GET, HEAD, OPTIONS, PROPFIND, PUT, DELETE, MKCOL, MOVE"
    Header always set Access-Control-Allow-Headers "Authorization, Content-Type, Depth, Destination, Overwrite, If-Match, If-None-Match"
    Header always set Access-Control-Expose-Headers "ETag"
    RewriteEngine On
    RewriteCond %{REQUEST_METHOD} OPTIONS
    RewriteRule ^(.*)$ $1 [R=204,L]
</Location>
```

A WebDAV server that answers plain requests but refuses `PROPFIND` looks
like a blocked store at first; Check connection tells the two apart and
shows the methods line to add.

### Dropbox

Choose Dropbox, sign in to Dropbox in the tab that opens, copy the code
Dropbox shows, and paste it back. Nothing to configure on Dropbox's side.

### Google Drive

On Submersion's own sites, <https://web.submersion.app> and the beta site
<https://beta.web.submersion.app>, choose Google Drive and sign in: both
carry
Submersion's Google client, so it opens the same library your phone and
computer sync to Google Drive.

**On a copy hosted anywhere else**, Google Drive works differently. Google
keeps each app's Drive folder apart by the Google Cloud project its client
belongs to, and the installed apps sync through Submersion's own project,
which no other site can sign in with. A copy hosted elsewhere signs in with
a client id from your own project, so it sees only a Drive library that
copy starts: the library your phone and computer sync to Google Drive
cannot open there. Use Submersion's own site for that library; a library
kept in Dropbox, S3 or WebDAV opens from any copy.

To use Google Drive on a copy hosted elsewhere, create a client id of your
own, once:

1. In the [Google Cloud console](https://console.cloud.google.com/),
   create a project (or pick one) and enable the **Google Drive API**
   under APIs & Services.
2. Configure the **OAuth consent screen** for the project if it asks:
   external, with your own Google account as a test user is enough.
3. Under **Credentials**, choose **Create credentials**, then **OAuth
   client ID**, application type **Web application**. Under **Authorised
   JavaScript origins** add the address the app is served at, such as
   `https://dive.example.com`. No redirect URI is needed.
4. Copy the client id (it ends in `.apps.googleusercontent.com`). The app
   asks for it when you choose Google Drive in a browser; paste it there.
   This browser then keeps it until you forget the device.

If Google shows an error in its sign-in window, the client id is often the
cause: it may not list the site's address, or belong to another project.
Choose **Change client id** in the message that follows, or **Google client
id** in Settings, Cloud Sync. The app may ask to reload the page, since
Google's sign-in keeps the id it started with until then. An id from another
Google Cloud project opens a different Drive library, and the app says so
before you save it. If that library already has dives, the first sync asks
before it combines them with the ones in this browser.

A web client id is public by design: it has no secret, and restricting it
to your site's address is what protects it. One thing to tell whoever
hosts the site: Google's sign-in opens a popup that must report back to the
page, and the `Cross-Origin-Opener-Policy: same-origin` header the hosting
guide recommends cuts that link, so a site whose users connect Google Drive
sends `same-origin-allow-popups` instead (the guide explains; the app then
uses the slower storage path). The browser's Google sign-in
lasts about an hour and cannot be kept across visits, so Google asks you
to sign in to the site on each visit; while the tab is open the app renews
quietly, and when it cannot, the sync status asks you to sign in again.

The app loads Google's sign-in script only when Google Drive is used, so
syncing any other way, or not at all, sends nothing to Google's sign-in. If
the browser blocks Google's sign-in window the first time, choose Google
Drive again, or allow pop-ups for the site.

## Encrypted libraries

If your library is [encrypted](encrypted-sync.md), the connect screen asks
for the passphrase, as a new device does. It is kept only while the tab is
open unless you turn on Remember sign-in on this device (next).

## Remember sign-in on this device

By default the browser forgets your store's credentials, and the
passphrase, when the tab closes: the next visit asks again. **Remember
sign-in on this device**, on the connect screen and in Settings, Cloud
Sync, keeps them in the browser's storage for this site instead, lightly
obscured, not encrypted. Leave it off on a shared machine. A Google sign-in
cannot be kept either way. A Google client id you entered always is, since
it is public by design; Forget this device removes it.

The switch covers only the sign-in. Your dives stay in the browser
whether it is on or off, so closing the tab does not remove them; Forget
this device does (below). The exception is a browser that gives the site
no lasting storage (next): there nothing is kept after the tab closes,
and the switch says so.

## Where your dives live in the browser

The browser keeps your dives in storage the browser reserves for this
site, so they are there on the next visit without a fresh download.
Settings, Cloud Sync shows a **Browser storage** row naming what is in
use, and Settings, Data says the same on its **Database storage** row:

- *Browser file storage*: the fastest. Chrome uses it when the site sends
  the two headers the hosting guide describes.
- *Browser database (slower)*: a browser without file storage, or Chrome
  on a site without the headers. Everything works; large libraries take
  longer to open.
- A warning that nothing is saved after the tab closes: a browser that
  gives the site no lasting storage, such as some private windows. Sync
  before you leave.

Whoever hosts the site can send two headers that unlock the fastest
storage; the hosting guide covers it. Without them the app still works.

The database is not encrypted at rest in the browser. Anyone with the
same operating system account and browser profile could read it, which is
what Forget this device is for.

## Forget this device

**Forget this device**, in Settings, Data (under Advanced) and in
Settings, Cloud Sync, removes everything Submersion keeps in that
browser: the dive log, the credentials and passphrase, and the device's
identity in your sync mesh. Your other devices keep their copies and
their stores. Use it before you leave a machine that is not yours. If the
browser kept the database (another tab still had it open), the page says
so rather than pretending; close the other Submersion tabs and try again.

Clearing this site's data in the browser's own settings removes the same
things. Close every Submersion tab first: as with Forget this device, a
database another tab still has open may be kept.

Your other devices list the browser like any other peer, named after the
browser and operating system ("Chrome on Windows"); an iPad's Safari
reports itself as "Safari on macOS". Forgetting the browser from another
device works the same way as for any peer.

## Browsers

Current Chromium browsers (Chrome, Edge, Brave), Firefox and Safari. The
site must be served over HTTPS (or `http://localhost` on your own machine)
for the browser to give it lasting storage.

## Photos and media

Photos and documents already linked to your dives show in the browser
when the browser can reach their files: those synced through your store
or kept at a web address. Linking new media, replacing a link, scanning
and importing files are not offered in a browser; viewing and sharing
are.

Photos copied to your photo store open in full; videos and documents show
their thumbnail, and play or open on a phone or computer. The browser
keeps what it fetches only while the tab is open. When your photo store is
a different bucket or server from your sync store, it needs the same CORS
rule naming this site, or its photos stay as placeholders.

## Downloads and backups

Every export (UDDF, CSV, PDF and the rest) is a download in the browser.
The Backups page offers **Download a backup**, a copy of your dive log as
a database file named `submersion-backup-<date>-<time>.db`, and **Restore
from a file**, which takes a backup from any Submersion device, encrypted
or not. An encrypted backup opens with the browser's sync key when it is
the same library, or asks for its passphrase or recovery code.

Restoring replaces the dive log in this browser. When that dive log holds
dives, a copy of it downloads first, named
`submersion-backup-before-restore-<date>-<time>.db`, so a restore can be
undone. As in the installed app, with a store connected you choose whether
the restored dives merge with the store on the next sync or replace the
library everywhere. Other open tabs of the site reload onto the restored
dive log.
