# Download Routes from a Seacraft ENC

When you finish this guide, the routes your Seacraft ENC scooter console recorded are in Submersion, each linked to its dive and placed on the map where you went in, straight over Bluetooth and without the Seacraft app or a CSV export.

The console records your path under water as distances from where you started. Submersion reads the console's own files, which also hold the GPS positions the console took at the surface, and uses them to put the route on the map.

## Before you start

You need:

- Submersion on a phone, tablet or computer with Bluetooth. The download is not offered in the browser version.
- The console switched on and close to the device.
- The Seacraft app closed. While it is connected, the console does not show up for anyone else.
- Your dives downloaded from your dive computer first, so each route finds its dive.

## 1. Find the console

1. Open **Transfer**, then **Navigation consoles**, and tap **Seacraft ENC**. Or open **Tracks** (on a phone it is under **More**), tap **Import** at the top and choose **Download from a navigation console**, which opens the same section.
2. The first time, your device asks to use Bluetooth. Allow it.
3. The console appears as **SEACRAFT-** followed by its serial number. Tap it.

Submersion reads the list of routes on the console. This takes a few seconds and changes nothing on the console.

## 2. Choose the routes

Each route shows its number, its size, how long the download takes and whether it has GPS positions.

- Routes not yet in Submersion are ticked for you.
- **Already imported** routes are not ticked. Tick one to download it again.
- A route with **GPS fixes only, no recording** holds no path and cannot be chosen.
- **Select all** and **Select none** at the top tick or clear every route at once. The console keeps up to 50 routes.

The console's list has no dates. Each route shows when it was recorded once it is downloaded.

The console sends about a quarter of a kilobyte a second, so a long dive takes several minutes. Tap **Download** to start.

## 3. Review each route as it arrives

The routes download one after another. As soon as one is in, its row shows **Review**:

1. Tap **Review**. The usual route review opens: the dive it belongs to, the site, and whether the route is already in your log.
2. Tap **Save**. The review closes and you are back in the list, where the next routes keep downloading.

To stop, tap **Stop** at the bottom: the route being downloaded and those still waiting go back to the list, and routes already in stay ready for review.

Keep the screen on while routes download: Submersion keeps it awake for you. If you leave the page with routes still downloading or not yet saved, Submersion asks first; anything not saved is lost and can be downloaded again later.

## Where the route is placed

Submersion places the start of the route in this order:

1. The GPS positions the console took during the recording, when it surfaced or before it went down.
2. The starting point of the dive plan loaded on the console, when it matches where the console last had GPS.
3. Otherwise the dive site's pin, or the dive's entry position, as for any route.

You can always move the route on its alignment page.

## What is kept

Submersion keeps the console's files exactly as they came, with the route. On the route's page, **Export original files** hands them back as a ZIP. You can also import such a ZIP, or a `.dat` file exported by the Seacraft PC software, with **Import** on the **Tracks** page, with the dive import (which hands it on to the route review when the ZIP holds only one route's files, its CSV export included; any other ZIP it opens as dive logs), by opening it in Submersion from another app, or by dropping it on the window. A `.dat` file must keep the console's name for it, a three-digit route number such as `013.DAT` (anything in front of the number is fine): other apps write `.dat` files too, and the name is how Submersion tells the console's apart.

The time on the console is world time (UTC). Submersion converts it to the time of your dives, using your logged dives where it can and the device's time zone otherwise.

The route keeps the name of the file it last came from: the ZIP's name for a ZIP, `013.DAT` for a download or a `.dat` file, the CSV's name for a CSV. Updating a route from another file, from the import or from **Update from file**, gives it that file's name. Submersion still recognises a renamed ZIP of the console's files as the same route: it reads the route number from the files inside. Only a ZIP whose name carries another route's number, such as `014.zip` holding route 013, is renamed after the route it holds (`013.zip`).

## The console's settings and plan

When the route came with the console's settings file (`.T`), the route's page shows a **Console settings** card: when the plan was loaded, the compass calibration, declination and deviation, how the console measured distance, its mounting angle and the selected target. Below them it lists the dive plan with each waypoint's distance and bearing from the plan's start; the selected target is highlighted.

The route's map draws the planned course as a dashed magenta line from the plan's start through its waypoints, next to the route you actually drove. The flag button at the map's top left hides and shows it. The plan is drawn from its own start point: moving or correcting the route does not move the plan. A plan without a start point is listed on the card but not drawn.

## Something went wrong

- **The console does not appear**: check that it is on and that the Seacraft app is closed, also on other phones. Switch the console off and on, then tap **Search again**.
- **A route failed**: the row says why. Damaged data or a console that stopped answering usually works the second time: tick the route and tap **Download** again. Its other routes are not affected.
- **The connection was lost**: tap **Search again** and connect once more. Routes already saved stay saved, and routes downloaded but not yet reviewed come back when you reconnect to the same console. Connecting a different console first asks you, because it drops those routes; they are still on the first console.
