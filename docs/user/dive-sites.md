# Dive Sites

Build your personal database of the places you dive, with GPS coordinates, depth ranges, hazards, access notes and attachments, and let the map tie everything together.

> [!NOTE]
> **Where to find it:** Tap or click **Sites** in the navigation rail (desktop) or the bottom bar (phone). On a phone it is one of the default bottom-bar slots; if you have moved it, it is under **More**.

<!-- screenshot: images/dive-sites/site-list.png: site list view showing sites with dive counts and ratings -->

## Adding a site

Tap the **Add Site** button (the floating button on a phone; on desktop the same button sits in the top-right area of the detail pane). You can also create a site while picking one for a dive: the name you searched for is filled in for you.

The new site opens on its own page, unlocked, with a card for each part of the site. Open a card with its pencil, fill it in and tap **Done**; **Add** along the top brings in a card the site does not show yet. Only the **Name**, in the site's header, is required; everything else is optional and can be filled in later. **Save** creates the site and shows it, locked. **Cancel** on a new site you have not touched closes it without asking.

The sections below list what each card holds.

### Identity

| Field | Notes |
|-------|-------|
| **Name** | Required. As you type, autocomplete suggests names from your existing sites. A similarity hint appears if your new name is close to one you already have, which catches duplicates before they happen. |
| **Description** | Free-text overview of the site. |
| **Country** | Autocomplete draws from the countries already in your site list. |
| **Region** | Autocomplete suggests regions already used for the same country; fuzzy matching is enabled so partial names surface near-matches. |
| **City**, **Island**, **Body of Water** | More location detail, all optional. |

**Look up from coordinates**, under Body of Water, finds the country, region, city and body of water for the site's coordinates. One press fills whatever is blank and offers to replace any value that differs, such as a name in another language. Nothing is stored until you save the site. It also looks for the site's water type, see below. The button needs coordinates, which you add in the Location section below.

**Water type** gets a suggestion when it is empty and the site has coordinates, such as **Suggested: Fresh Water** under the choices. Tap it to take it, or pick another. Nothing changes until you do, and a water type you have set is never replaced. The suggestion comes from:

- the sea the site lies in, which also works offline. The Baltic Sea, the Black Sea and the Sea of Azov count as brackish; where brackish and ocean water meet, as in the Kattegat, nothing is suggested;
- the lake or river on OpenStreetMap, if it is marked there as salt or fresh. This needs **Look up from coordinates** or a newly set position, and can replace the sea's suggestion a moment after the place names appear, for a lake by the coast;
- the site type: a lake, quarry or river is suggested as fresh water.

A cenote, spring or pool gets no suggestion, since its water can be anything.

### Location (GPS coordinates)

Three quick-capture buttons are provided:

- **Use My Location** reads the device GPS and fills in latitude and longitude. On mobile, if permission is denied, a snackbar links directly to app settings. When the device returns a location, country and region are reverse-geocoded and pre-filled if those fields are still blank.
- **Pick from Map** opens a full-screen interactive map where you tap to drop a pin. Country and region are reverse-geocoded from the pin position and pre-filled if still blank.
- **From SSI** fills the site from its page on [scubago.com](https://www.scubago.com/en/search?area=Divesite), SSI's dive site locator. Paste a link to the site's page there, or the number at the end of that link, and tap **Fill**. The site's name, coordinates and **Website** are filled in where they are still blank, and the place names are then looked up from those coordinates. Nothing you have typed is replaced: a site that already has coordinates keeps them. A message says how many details were filled, with **Undo**. SSI's description and photos are not copied. This button is not in the web app.

You can also type decimal latitude and longitude directly. Coordinates are validated on save (latitude −90 to 90, longitude −180 to 180).

**Weather of the dives there.** The weather of a dive is looked up at its site's position, so a change of the coordinates can matter for the dives there:

- When a site without coordinates gets some, a message after saving says how many of its dives are missing conditions, with **Fetch conditions**. Only empty fields are filled. Dives with a GPS position of their own are not counted.
- When you move a site far, saving is followed by the question **Update the weather?**, once for all its dives with weather that was fetched for the old position, also those where you wrote a description of your own. **Replace** fetches it for the new position; **Keep** changes nothing. Wind, sky and humidity you entered yourself on these dives are replaced too, because the log cannot tell them from the fetched values. Your own description, air temperature and surface pressure are kept, and dives whose weather you entered entirely yourself are left alone. If the weather service could not be reached, or you cancelled, the summary offers **Retry** for the dives that are left. Use it before you close the summary: the question is not asked again until you move the site again.
- A small correction leaves the weather as it is. What counts as far follows **Auto site matching** in **Settings > Data > Advanced > Import options**: more than 500 m for **Strict**, 1,000 m for **Balanced** and 2,000 m for **Relaxed**.

> [!TIP]
> You do not need to be at the dive site to add it. Use **Pick From Map** to place a pin anywhere in the world, or type in coordinates you have from a GPS device or chart.

### Altitude

Record the site's altitude above sea level in metres (or feet if you use imperial). When you enter a non-zero altitude, the Altitude card shows an **altitude group indicator**: a color-coded badge (informational, caution, warning, or severe) that signals how altitude affects decompression calculations. This matters for inland and high-altitude lake diving.

### Dive info

| Field | Notes |
|-------|-------|
| **Min depth** | Shallowest point of the site, in your unit preference. |
| **Max depth** | Deepest point. |
| **Difficulty** | Choice chip: Beginner, Intermediate, Advanced, or Technical. |
| **Rating** | Your 1 to 5 star rating. Tap a star to set; a **Clear** link removes it. |
| **Water Type** | Salt, fresh, or brackish. |

### Access and safety

| Field | Notes |
|-------|-------|
| **Access Notes** | Entry and exit points, how to reach the site. |
| **Mooring Number** | Mooring buoy identifier for boat dives. |
| **Parking Information** | Parking availability, fees and tips. |
| **Entry Method** / **Exit Method** | How you usually get in and out (shore, boat, back roll, and so on). |
| **Bearing to Shore** | The compass bearing from the water back to shore, from 0 to 360. Enter it as you read it on your compass (magnetic), so you can set your compass from it before you reach the water. Shown as three digits and a compass point, such as 275° West, and offered as a target on [Apple Watch](apple-watch.md). |
| **Hazards** | Currents, boat traffic, marine life warnings, or other hazards. |

### Site types and tags

**Site types** describe the kind of site: reef, wreck, cave, and so on. They are edited in the site's header, with its name, water type and **Shared with** (see [Sharing a site with other profiles](#sharing-a-site-with-other-profiles)). Pick one or more from the built-in types or your own; **Manage types** (also **Settings > Manage > Site Types**) adds, renames or hides them. **Tags** have a card of their own and work as they do for dives (see [Logging Dives](dive-logging.md#tags-and-dive-types)).

### Life and notes

- **Expected Species**: link species you expect to encounter at this site. These appear on the site detail and feed into marine life tracking. (See [Marine Life and Photos](marine-life-and-photos.md).)
- **Notes**: any other free-text information.

<!-- screenshot: images/dive-sites/site-detail.png: site detail page showing all fields -->

## Changing a site

Open the site and tap the lock (in the top bar on a phone, in the pane's header on desktop). Each card shows its pencil: open the ones you want, change them and tap **Done**, then **Save** at the top. One Save writes every card you changed and adds one entry to the site's **History** (in the menu), from which you can put them all back at once. **Cancel**, or leaving the site with unsaved changes, asks before discarding them. **Delete**, **Remove from my profile** and the menu's other actions on the whole site need it unlocked first.

## On the site's page

Besides everything you entered, the site's detail page shows:

- **Dives at this Site**: how many dives your logbook holds there, statistics from the dives that count toward them, and the dives themselves:
  - **A profile chart** draws every dive's depth over time as a faint line, so the lines build into a band that shows your usual dive at the site, and unusual dives stand apart. One dive is highlighted over the band: the newest when the page opens, or one you tap (on desktop, hovering its row in the list also highlights it). Its button under the chart opens it. The chart leaves out dives excluded from statistics, planned dives, drafts and dives with no recorded samples, and draws at most the newest 200 ("Newest 200 of 412" says how many there are).
  - **The dives**, newest first, as the Dives list's cards with their mini profiles. **Show all** lists 50 at a time, **Show more** adds 50, **Show less** goes back to five, and **Open in Dives** opens the Dives tab filtered to the site, for sorting and bulk changes.
- **Media from dives**: the photos and videos from the dives logged at the site, with **Show all** for the rest.
- **Weather**, for a site with coordinates: the weather now and a five-day forecast, to help you pick a day. Each day shows the sky, the high and low, the strongest wind and the highest waves between 06:00 and 19:00 at the site; tap a day for its morning, midday and afternoon, with gusts, wind direction, wave period and chance of rain. The card gives figures only and does not say whether a day is fit to dive. At a site in the sea or on a Great Lake the wind is the forecast over the water, which is often stronger than on land, so a sheltered shore can be calmer. Waves are an estimate for open water, so a sheltered or exposed shore can differ, and a fresh-water site shows them only where the forecast covers the lake, as it does the Great Lakes. One with the site type quarry, river, spring, cenote or pool never shows waves, even beside such a lake, and a lake, quarry, cenote or pool with salt or brackish water does not show the sea's either. A cenote, lake or quarry counts as fresh water by its site type when no water type is set. The last forecast is kept on the device: with no signal the card still shows it, with when it was fetched and **Could not update**. The forecast comes from Open-Meteo, which receives the site's rounded coordinates when you open the page. Hide the card to send nothing.
- **Tides**, with no API key needed: from the nearest NOAA tide station when one is close, otherwise an ocean-model estimate (shown with its grid resolution and a caveat for complex coastlines). Times are in the site's local time.
- **Attachments**: photos, site maps, PDFs and other files for the site. Give each one a category (**Access and entry**, **Anchorage and mooring**, **Parking**, **Site map**, **Underwater**, or **General**) and they are grouped under those headings. An attachment shown Large (by default, everything but Underwater and uncategorized attachments) takes two rows' height at the start of its group, with the other attachments beside it; on a narrow screen where nothing fits beside it, it fills the width. An attachment's details change its category and display size; its file name stays as it is, because that is how your other devices find the file.

Below the map and the site's name, the cards start in a planning-first order: what the site is and whether it suits you (description, depth, difficulty and rating, hazards and access), then how to get in and when (location, weather, tides), then what is down there (seascape, features, species, ecosystem, media), then your own history and records (dive statistics, notes, tags, altitude, documents). **Settings > Appearance > Sites > Section Order & Visibility** (under **Site Details**) reorders and hides them. An order you have already saved is kept; **Reset to Default** on that page switches to this one.

## The map

<!-- screenshot: images/dive-sites/site-map.png: clustered site map with heat map overlay -->

The Sites map is an interactive world map backed by OpenStreetMap tiles. Toggle to it with the map icon in the app bar (on mobile it opens a dedicated map page; on desktop the map appears in the right pane alongside the list).

### Marker clusters

When multiple sites are close together the map groups them into a numbered cluster bubble. Tapping a cluster animates the map to zoom in and spread the markers apart. Individual site markers are color-coded:

- **Rating-based color** (if the site has a rating): dark green for 4.5 and up, green from 4.0, blue from 3, orange from 2, red below 2.
- **Dive-count color** (no rating set): purple for 10 or more dives, shades of blue for fewer, grey for unvisited sites.

The map scrolls continuously across the 180th meridian, so sites around Fiji or the wider Pacific stay in one piece instead of splitting across the map's edges.

A selected marker enlarges and highlights. Tapping it a second time deselects it.

### Info card

Tapping any marker shows an info card with the site name, location string, dive count, and rating. Tapping **Details** on the card opens the full site detail page.

### Density heat map

The heat map layer shows where your diving activity is concentrated. Toggle it with the heat-map button in the map toolbar (top-right of the map pane). The overlay renders a density-colorized gradient directly over the tile layer: cooler colors for sparse visits, warmer colors where many dives are recorded.

### Built-in sites on the map

The map also draws sites from the built-in catalogue, beneath your own, so you can look around a place before you dive it. They come in two layers, chosen from the globe button in the map's controls (**Built-in sites on the map**):

- **Built-in dive sites**, shown as hollow grey pins. This layer is on unless you turn it off.
- **Charted wrecks and reefs**, shown as grey anchors. This layer starts off, because there are far more of them than dive sites: around Britain or Florida they alone would fill the map.

Tick or untick either layer in the menu; it stays open so you can change both. Your choice is remembered on this device, and each device keeps its own. With both layers off the map shows only your own sites.

The map marks the built-in sites in view, and reads them again when you move or zoom it. Zoomed far out, a view can hold more than it marks (1,500): dive sites are marked first, then the charted wrecks and reefs nearest the middle, and a note says **Zoom in to see every built-in site**. A built-in site you have already added is drawn as your own, and one that sits within 150 m (490 ft) of a site you created yourself is not drawn.

Tap a pin for a card about the site. **Add to my sites** keeps it, and **Details** opens the site's own page.

### Built-in site pages

Every site in the built-in catalogue has a page you can read without adding the site. Open it with **Details** on a pin's card, or by tapping a site in the [site catalogue](#site-catalogue). It shows:

- A map of the position, with depth contours when that switch is on. The button in its corner opens a map you can move and zoom.
- The site's name, where it is, and whether it is a **Built-in dive site**, a **Charted wreck** or a **Charted reef**. **Not in your sites** says the page is the catalogue's and not one of yours.
- **About**: site types, entry, depth and description, when the catalogue has them. Many dive sites in the catalogue are no more than a name and a position, and the page then leaves this out.
- **Hazards**, including any restriction or protection a wreck register notes.
- **Location**: country, region, island, sea and GPS coordinates. To copy the coordinates, use the copy button beside them or hold the row.
- **Weather**, **Tides** and **Ecosystem** for the position, as on your own sites. If you have hidden **Weather** on your own sites, it is hidden here too. A fresh-water site has no tides, and a position with no tide data (an inland lake or quarry, say) has no Tides card at all.
- **Nearby**: your own sites within 10 km (6 mi), then other built-in sites, each with its distance. Tap one to open it.
- **Source**: where the record came from, who to credit, and its licence, with links to the source and to the site's website. For a charted wreck or reef it adds that the record is a charted position and not a dive guide.

If one of the sites you created yourself sits on the same spot, the page says so (**Your site ... is ... from here**) and opens it.

**Add to my sites** adds the site with everything the catalogue holds for it and opens your own new site's page in its place. A built-in site you have already added has no page of its own any more: wherever you open it, you get your site.

### Map / list split pane (desktop)

On a window at least 1100 px wide the Sites screen uses a split-pane layout: the list occupies the left column and the interactive map fills the right. Selecting a site in the list animates the map to center on that site's marker; tapping a marker highlights the matching row in the list and shows the info card.

### Fit all sites

The crosshairs icon in the map toolbar zooms and pans so that all your sites with valid coordinates are visible at once.

### Map layers and charts

The layers button in the corner of every map you can move opens one menu for the basemap and the chart overlays. Your choices are saved for your diver profile, sync to your other devices, and match the switches in **Settings > Appearance**.

**Basemap**: one of **Street Map**, **Topographic**, **Satellite** or **Nautical**. Nautical is Esri's ocean basemap: water shaded by depth, with place and feature names. Its detail ends at zoom 13; zoomed in further, the map enlarges that level.

**Chart overlays**, any combination:

| Overlay | What it shows | Where |
|---------|---------------|-------|
| **Seamarks** | Buoys, lights, wrecks, moorings and restricted areas from OpenSeaMap | Worldwide, from zoom 9 |
| **NOAA charts** | Official US nautical charts with soundings, in your depth unit | US waters only; elsewhere it draws nothing |
| **Depth contours** | Depth shading and contour lines from the app's bathymetry, with the depth written along each line | Anywhere data exists, from zoom 12 |

Depth contours use one colour scale on every map: 0 to 60 m (200 ft), or the ramp range you set for the 3D seascape. Deeper water takes the darkest colour, and contour lines continue below the end of the scale; deeper than five times the scale (300 m by default) only every 25th line is drawn, so a deep wall stays readable. Contour levels follow the 3D seascape's setting (Auto or your own list). Each view loads up to 16 squares of depth, about 7 km across each, nearest the middle first; on a wide desktop window at zoom 12 the edges may stay blank until you zoom in.

With NOAA charts and depth contours both on, the chart is drawn see-through so the depth shading and contour lines show beneath it; with depth contours off, the chart is solid.

Small maps that do not move, such as list thumbnails, show the basemap only. The map on a site's page shows depth contours when that switch is on.

None of these layers is fit for navigation.

### Offline tile caching

Map tiles are cached locally after the first load, so the map remains usable in areas with limited connectivity. Cached tiles update automatically when a connection is available.

A downloaded region saves the basemap (Nautical saves its labels too), NOAA charts when that overlay is on, and depth contours when that switch is on. Depth for a region is kept until you delete the region, up to 400 squares (about 160 by 160 km); for a larger region it covers the middle, and the download dialog says so. The depth is saved after the tiles, and the download card shows how many squares are done. Seamarks are never downloaded: OpenSeaMap allows no bulk downloads, so they are shown only where you have browsed with a connection.

## 3D seascape overlays

The buttons below a 3D seascape show or hide the **Dive paths**, **Markers**, **Contours**, **Steep walls** and **Features**. Everything but the steep walls is on at first. Your choice is remembered for your diver profile and applies to every 3D seascape, whether you open it from a site, a dive or an underwater track, to the [terrain at sea](#terrain-at-sea-in-3d), and to the lake map, which has no dive paths or features to switch. A dive or an underwater track opened in a lake or on the terrain at sea always shows its own path, so its buttons there leave out **Dive paths**.

The grip above the buttons folds them away, so the terrain gets their room: tap it, or swipe it down. Tap it again or swipe it up to bring them back; in the card on a site's page only the tap works, since a swipe scrolls the page. On a phone they start folded. Each device remembers this on its own.

The sliders button opens the **3D view settings** in every 3D terrain view: the terrain's appearance, and under **Controls** three switches that reverse the drag directions, also for the lake map.

## Lake map

For lakes in the app's lake data (the Swiss lakes from swisstopo's swissBATHY3D, and many more), the **lake map** lets you fly freely over the lake bed and its shore. The web version does not have it.

**Opening it:**

- In the [site catalogue](#site-catalogue), choose **Lakes**, then a country, then a lake.
- From zoom 10, each lake on the dive sites map is outlined. Tap the water to get a **Lake map of <lake>** button. The info button in the lower corner of the map names the surveys the lakes in view come from.
- On a site in such a lake, the site's 3D seascape is drawn from the same data. You can fly over the whole lake from there, and the home button, **Back to the start view**, brings you back to the site.
- A dive without a site opens its **3D Seascape** in the lake map too, when its GPS entry point, or the start of its linked underwater track, lies in such a lake. An underwater track without a site does the same from its start point.

**On a device whose graphics cannot draw it** (an Intel Mac, for example):

- The site catalogue still lists the lakes, so you can download them, but a lake does not open a map. The dive sites map shows no lake outlines.
- A site in such a lake keeps the 3D seascape.
- The lake map itself, if you reach it another way, says "This device cannot draw the lake map."
- Lakes downloaded from the site catalogue still serve the 3D seascape and the depth contours.

**Moving around:** one finger looks around, a pinch zooms towards the fingers, two fingers drag the map and turning two fingers turns it. With a mouse, the left button looks around, the wheel zooms towards the pointer and the middle button drags the map; W, A, S, D, Q and E fly, Shift flies faster. The sliders button opens the 3D view settings, which explain this under **Controls** and can reverse the drag directions. The home button goes back to the start view.

**Chart view:** where a site, a dive or an underwater track is drawn from the lake data, or as [terrain at sea](#terrain-at-sea-in-3d), the grid button shows the same terrain straight from above, with north up. A drag moves the map, a pinch or the mouse wheel zooms it around the fingers or the pointer, and a scale bar shows distances in your unit. The mountain button goes back to the 3D view, at the spot you were looking at. On a device that cannot draw the lake, the chart is the simple one of the 3D seascape.

**Depth at a spot:** tap the terrain to see the depth and the coordinates there, in your units and coordinate format; on land it is the height above the water. A dot marks the spot, and the display stays with it while you move the view. Tap another spot to move it, or the cross to close it. With a mouse, the depth also shows under the pointer. From far away the terrain is drawn coarsely, so the depth becomes more exact as you zoom in.

**Measuring:** in the depth display, tap **Measure from here** to start at that spot. Every further tap on the terrain adds a point, as many as you like; a tap on a marker measures to it instead of opening it. Moving and turning the view adds none. Drag a point to move it, also by the small ring at the height of the triangle's upper edge. Below the terrain you see the horizontal distance and the distance along the bottom, both also for each section, the greatest depth, the heading of each section, the straight line between the points and a cross-section. Headings are given from true north, not from the magnetic north your compass shows. For two points the cross-section draws the triangle of horizontal distance, depth difference and straight line; for more points it draws the straight line from each point to the next, and a dashed line from the level one down to each point. The same lines stand on the terrain. Each section carries its horizontal distance on the level line, its straight distance on the slanted one, and how much deeper (↓) or shallower (↑) the point is than point 1; a number that has no room is left out. With more than two points that last number stands beside its point and names both: `1–3: ↑ 4.0m` means point 3 is 4 m shallower than point 1. The way along the bottom is drawn in amber. In the cross-section, height and width have different scales; move along the cross-section to see that spot on the terrain. To take out a single point, tap its number above the cross-section and choose **Remove point**; where points are so close together that not every number fits, the number shown offers the hidden ones as well. The buttons beside the distances fold the cross-section away (the distances, the greatest depth and the headings stay), remove the last point or all of them, and **Done** ends measuring. A gap in the cross-section means there is no depth data there. Measurements are not saved.

**Compass:** the rose in the lower corner lies level like the water, so it turns and tilts with the view; the red point is north. Tap it to turn the view to the north; the spot in the middle of the view stays where it is. In the chart view north is always up.

**Your dive sites** in the lake are shown as markers; tap one to open the site. The place button in the toolbar lists them by name, and picking one flies the camera there.

**What the ground shows** follows the 3D seascape's appearance settings:

| Surface | Lake bed | Shore |
|---------|----------|-------|
| **Depth** | Depth colours | Land colours |
| **Imagery** | The map | The map |
| **Blend** | Depth colours | The map |

The map is your basemap (Street Map, Topographic or Satellite). Steep slopes keep their depth and land colours, since a map seen from above would be stretched into streaks there. Nautical has no data inland, so with it the lake keeps its depth colours. Offline, or where a map tile cannot be loaded, the ground shows depth colours there and tries again later. Contour lines, the depth ramp and your own contour levels come from the same settings; the legend shows the depth scale in your depth unit, and the credits below name the depth data and the map.

**Offline:** download a lake from its row in the site catalogue's **Lakes** section to view it without a connection. **Settings > Data > Offline maps** has a **Lake maps** section that lists the lakes on this device: update or remove an offline copy there, resume or remove a download that stopped, and delete the lake tiles kept from viewing. **Find lakes to download** at the end of the list opens the catalogue's lakes. The map imagery is not part of an offline lake.

## Terrain at sea in 3D

A site with depth data that lies outside the app's lake data (at sea, or in a lake the lake data does not have) is drawn in the same view as a lake. You fly freely over the sea floor and the coast, switch to the chart view, read the depth at a spot, measure, and turn to north with the compass, all as described under [Lake map](#lake-map). The web version does not have it.

**What opens in it:**

- A site's 3D view, in the card on its page and full screen.
- The **3D Seascape** of a dive at such a site, and of an underwater track there.
- A dive without a site, when its GPS entry point, or the start of its linked underwater track, has depth data. An underwater track without a site does the same from its start point.

**What you see:**

- The view opens close to the site, on the 8 km square of depth data around it.
- When you move and then stop, the squares around the spot you are looking at load, and the ones you left are let go. A small spinner beside the legend shows while they load. You can fly about 30 km from the site.
- Close to the site, a sharper patch loads where a finer survey covers it (the NOAA coastal elevation models for the United States, swissBATHY3D, or the app's lake data): zoom in to within a few kilometres of the site, and then to within one.
- Depths are drawn at true scale, so the sea floor looks flatter than in the older 3D seascape. **Vertical exaggeration** in the 3D view settings raises it for a site.
- **Your dive sites** within about 30 km are shown as markers; tap one to open the site.
- The credit below the terrain names the surveys of the depth data in view (GMRT, EMODnet, NOAA and others). Tap it for their licences.

**Offline:** the depth data a view loaded is kept on the device until the depth cache fills, so a site you have opened before opens without a connection. The depth of a downloaded map region serves the squares around such a site as you fly, but it does not by itself open a site you have never opened. A square that cannot be loaded is tried again later; the terrain you already have stays in place.

**A site keeps the simpler 3D seascape** when:

- it has no depth data, or its depth data could not be loaded;
- the device's graphics cannot draw the lake map (an Intel Mac, for example), or the view could not start;
- it lies within about 70 km of the 180 degree meridian, or beyond about 84 degrees of latitude.

## List, table, and filter views

The site list supports three display modes, **Detailed**, **Compact**, and **Table**, selectable from the overflow menu (three-dot icon in the app bar). **Group by** **Country & region** gathers the list under collapsible country and region headings. Table mode shows a customizable column grid; tap the column-settings icon to add, remove, reorder, or pin columns from the full set of site fields.

Use the filter icon to narrow the list by:

- Country and region
- Difficulty level
- Maximum depth range
- Altitude range, in your altitude unit (below sea level is a negative number)
- Site type
- Tags
- Minimum rating
- Has GPS coordinates (yes / no)
- Has logged dives (yes / no)

The filter also takes a written query: `gps is blank` lists the sites with no GPS location.

The search field searches your own sites. While you type plain words in it, a row beneath offers **Search the site catalogue for** what you typed: tap it to run the same search in the [site catalogue](#site-catalogue), over every built-in site, wreck and lake. It is how you look up a site you do not have yet.

Use the sort icon to order by name, rating, difficulty, max depth, dive count, or when you last dived there.

## Site catalogue

The site catalogue is everything built into the app, to look through without a map: about 4,000 dive sites, 17,000 charted wrecks and reefs, and the lakes that have a [lake map](#lake-map). Open it with **Site catalogue** in the overflow menu on the Sites list, from the same button on an empty Sites list or the Sites overview, or from the last row of the built-in layers menu on the dive sites map.

It has three sections, each with its number of entries: **Dive sites**, **Wrecks and reefs** and **Lakes**. The web version has no **Lakes** section.

**Browsing:** choose a section to list its countries, each with its count. A country with more than 50 entries in more than one region lists its regions first (the states of the United States, for example); any other lists its entries straight away. Entries with no country, and those of a country with no region, are under **Other**. In a list of entries, the field at the top narrows it as you type: to the entries with every word in their name, their locality, their island or their sea. A region's name narrows only a list of a whole country, and the country's name narrows nothing, since every entry of the list has it.

**Searching:** type in the field at the top of the catalogue to search all three sections at once. Dive sites and wrecks match on their name and their place (a country in any language, a region, an island or a sea). A lake matches when every word is in its name or its country's name, in any order, so "lac gerardmer" finds Lac de Gérardmer; a country's name alone, in any language, lists all of its lakes. Each section shows up to 50 results, with a note when it has more. Lakes are searched once the app has its lake data, which it loads the first time you open **Lakes** or a view that draws a lake; a search itself loads nothing.

**A dive site or a wreck** shows its place and its maximum depth, in your depth unit, when the catalogue knows them. Tap it to open its [built-in page](#built-in-site-pages), where **Add to my sites** adds it. One you have already added is marked **In my sites**, and tapping it opens your own site. On a wide window the page opens beside the list.

A site you add arrives with everything the catalogue holds for it: name, description, country, region, island, body of water, GPS coordinates, depth, site types, entry method, and hazards. You can edit any field afterwards.

**A lake** opens its lake map. Its row says how many of your own sites lie in it, shows the size of its download, and has the button that downloads it for use without a connection. A lake on a border is listed under each of its countries.

The overflow menu on the Sites list also offers **Fill in missing location details** (looks up the place names and water type of sites that have coordinates but miss any of them; a water type is only filled in when OpenStreetMap confirms that the site lies in the sea, or in a lake marked as salt or fresh) and **Refresh place names** (looks them up again, in your chosen place-name language).

## Picking a site for a dive

Wherever you choose a site (on a dive, a planned dive, or a trip day), the same sheet opens: a search bar that matches every location field, a **Nearby** section when your location is known, and your sites grouped under collapsible country and region headings.

### Built-in sites in the picker

When you choose a site for a dive, the sheet also offers sites from the built-in catalogue, so a site you have not logged before rarely needs typing in:

- **More sites nearby** lists built-in dive sites within 50 km (31 mi) of the dive. It shows the first five, with **Show all** for the rest.
- **Wrecks and reefs nearby** sits below it when charted wrecks or artificial reefs lie within the same distance. It starts closed, as one row with a count (**Show charted wrecks and reefs**); tap the row to list them. Ones you have already added, or already have a site on, are left off the list. There can be hundreds near a busy harbour, so it lists the nearest 200 and you search for the rest.
- Typing two or more characters adds a **Built-in sites** section with matches from the whole catalogue. The search matches a site's name, its country, region or island, and its sea ("Red Sea"). A country can be typed in any language: "Thaïlande" and "Ägypten" find the sites of Thailand and Egypt. Sites whose own name matches come first, then sites matched by place or sea; within each, those in the dive's area lead.

Tap a built-in site to add it to your sites and select it in one step. It arrives with the catalogue's details, and the dive takes the site's entry method and water type as it does for any site. Tap the **Site details** button on a row to read about a site before you pick it.

A built-in site you have already added is no longer offered, and neither is one that sits within 150 m (490 ft) of a site you created yourself.

When a dive's GPS position is within auto-match distance of both a built-in dive site and a charted wreck, the dive site is the one selected; the wreck is still on the list to choose. A charted wreck is never selected on its own while a dive site lies close behind it: you choose between them. Further out the list runs nearest first, whichever kind is nearest.

### Area memory

Most dive computers record no GPS position, so a downloaded dive often has no location of its own. Submersion then takes the dive's area from the dives around it: the site of the nearest dive on the same trip, or of a dive within three days. The section reads **More sites near** followed by the place (for example, **More sites near Bonaire**), and lists that area's sites by name.

In practice you name the first dive of a trip by searching, and the rest of the trip's dives open with that area's sites ready to tap. If no nearby dive has a site yet, the sheet uses your device's location.

### Where the built-in sites come from

The built-in catalogue holds two kinds of record:

- **Dive sites**: places people dive, from OpenStreetMap, the Florida Keys National Marine Sanctuary's mooring buoys, Wikidata, and sites researched for Submersion from published sources.
- **Charted wrecks and artificial reefs**: records from registers of what lies on the seabed. Wrecks come from the UK Hydrographic Office, NOAA, Ireland's National Monuments Service, OpenStreetMap and Wikidata; reefs from the reef programs of Florida, New Jersey, North Carolina and other US states.

A register record is a charted position, not a dive guide: its position and depth are the register's own, and nothing says the wreck is worth diving or open to divers. A wreck is included only with a position its register stands behind, and never when its register says it shows above water, lies deeper than 60 m (197 ft), or is closed to divers. Not every register states a depth, so a record with no depth can lie deeper. Wrecks from OpenStreetMap and Wikidata are also left out when they lie on dry land (a crashed aircraft on a hillside, a hull in a museum). Where a register notes a restriction or a protection, it is shown as the site's hazards; check before you dive.

A site researched for Submersion is marked **Not verified** wherever you can choose it: in the picker, on its card and its page, in the review of your own sites and in GPS match review. Its facts were read from published sources (local dive operators, marine parks, survey records, dive guides, a wreck register, an encyclopedia), and nobody checked them on site. The first researched sites each rest on a single page. Every later one is named by at least two independent pages, and its position is either written on a page or read off a page's own map; the Submersion source repository cites each page. A position read off a map can be up to 2 km (1.2 mi) out, so GPS matching offers such a site for a dive up to 2 km away. GPS matching never selects a researched site for you. Once you add it, it is a site of yours like any other.

If a researched site turns out to be wrong, a later version of the app withdraws it. A site you added from it stays as it is, and its page says **Built-in record withdrawn** and why, with a link to the corrected site when there is one.

The catalogue contains information from OpenStreetMap, which is made available under the Open Database License (ODbL). Every source and its licence is on the licenses page (**Settings > About > Open Source Licenses**, under **Dive site data**), and a site you added from the catalogue shows its source at the top of its page. The data is not for navigation.

## Filling in sites you already have

A site you typed in yourself, brought in from another logbook, or added before Submersion kept a link to the catalogue can take the built-in catalogue's details too. Submersion looks for the catalogue record that is the same place as each of your sites and lists what it found for you to review. Nothing changes until you say so.

Open the list from the Sites page's overflow menu (**Check sites against built-in catalogue**). When there is something to review, a line above your site list says so (**Built-in details are available for your sites**) with a **Review** button; close it with the X and it returns only when something new turns up. A site that has a match also says so at the top of its own page.

The list (**Built-in details for your sites**) has two parts:

- **Same site**: sites Submersion is sure about, already ticked. These carry the same name as a catalogue record and sit within 150 m (490 ft) of it, or are already linked to it and the catalogue has since learned more.
- **Check these**: sites for you to decide, not ticked. A site within 150 m (490 ft) of a record under a different name (your "Thistlegorm", the catalogue's "SS Thistlegorm"); a site with no position whose name matches exactly one record, where the record's position is part of what it offers; and any match that would give a site a position.

Each row says what it would add. Tap **Apply** to act on the ticked rows. A row you leave unticked stays on the list for next time.

Only empty fields are filled. A depth, a description or a position you already have is never replaced, however different the catalogue's is, and your site's name, notes and rating are never touched. A site that is not yet linked gains its link to the record, which shows the source at the top of its page and stops the catalogue offering you that site again.

Tap a row to compare your site with the record field by field. Untick any detail you do not want, then tap **Fill in**; a detail you turn down is not offered again from that record. With every detail unticked, **Link only** links the site and fills nothing. Close the comparison without applying and the row keeps your choice: it names only the details still ticked, and **Apply** fills only those. Two answers take a match off the list for good:

- **Not the same site**, when the record is a different place. The record stays in the catalogue, where you can still find it by name.
- **No thanks**, on a site already linked, when you want none of the new details.

Your answers are saved with the site and sync to your other devices. For a site in a shared site library, the details you fill in go to the whole library, while the link and your answers stay with your own profile.

### Corrections from the catalogue

When a newer catalogue corrects a detail that one of your linked sites already holds (a depth, a region, the entry methods), the site is listed under **Updated in the catalogue**, between Same site and Check these, and its page says the built-in catalogue has updated details for it. The row reads, for example, "Changed: Depth Range 30m (yours 28m)", in your units.

- A correction arrives ticked when your value is the one the catalogue gave before and the record has been checked against a traceable source. It arrives unticked when you typed your own value, or when the record is not verified.
- In the comparison, a correction shows your site's value beside the record's, with what the record said before ("was 25m"). Tick it to take the new value; leave it unticked to keep yours. Either way the same change is not offered again until the catalogue changes that detail once more. **No thanks** keeps your values for every correction.
- The list's **Apply** takes only the corrections that arrive ticked; one that arrives unticked stays on the list until you answer it in the comparison.
- For site types, only the types the catalogue gave count: taking a correction adds the record's new types and removes only the ones it dropped. A type you added yourself always stays.
- Nothing changes without a tick and **Apply**. A position is never offered as a correction. Only a change the catalogue makes after you linked the site, or after this version of Submersion was installed, is offered: a difference you already had is left alone, and a detail the catalogue stops giving never clears yours.

## Merging duplicate sites

If you end up with more than one entry for the same place, choose **Select items** from the list's overflow menu, select them, and tap **Merge Selected**. The **Merge Sites** page opens with every section expanded and pre-filled from the first site. For every field that differs between the two sites, a cycle button (two-arrow icon) appears so you can step through the values from each source and keep the one you want. Coordinates, difficulty, and rating each have their own cycle control. Confirm to combine them into one site and relink every dive that was associated with any of them; **Undo** is offered right after. If the sites you merge were added from two different built-in records, the merged site stands for both, so neither record is offered to you again.

## GPS auto-matching of dives to sites

When you download dives from a dive computer that records GPS entry or exit positions, Submersion can automatically match each dive to a nearby site, or surface candidates for you to review.

### How matching works

For each dive with a recorded GPS position, the matcher:

1. Ranks every candidate site (your existing sites plus the bundled database) by great-circle distance from the dive's GPS position, nearest first.
2. Applies a two-radius confidence rule:
   - If any **existing** site falls within the **inner radius**, only existing sites compete: an existing site always takes precedence over creating a new entry from the bundled database.
   - The nearest candidate in the winning pool is an **auto-match** when it is the only one in the pool, or when the next nearest is at least the **separation margin** farther away.
   - If no candidate falls inside the inner radius but some fall within the outer radius, the dive is marked **Suggested** and queued for the review screen.
   - No candidates within the outer radius means **No Match**.
3. Every dive then goes to the review screen: auto-matches arrive already selected, suggestions wait for your choice, and dives with no match are listed so you can create a site for them.

### Linking a download to your nearest site

A dive computer download goes one step further on its own: each new dive without a site is linked straight away to the nearest of **your own** sites within the preset's **inner radius**, however close the next site is. No review is needed; the import summary lists what it linked and offers **Undo**.

- **Position.** The dive computer's exit fix, else its entry fix. A computer without GPS leaves the phone's location while you download: it counts only for the newest dive of the download, only when that dive ended at most 3 hours before, and only when the phone's accuracy is within the inner radius. When the computer sent a dive without its date and time, no dive uses it, because the newest one cannot be told. Older dives in the same download, such as an earlier dive of the day at another site, keep no position from the phone.
- **Own sites only.** A site from the built-in database is never linked on its own. When none of your sites lies close enough, the dive goes to the review screen, where the built-in sites around the dive's position (the phone's included) are suggested; confirming one adds it to your sites.
- **Nothing is overwritten.** A dive that already has a site, from a planned dive or a logbook rule, is left as it is.
- **Weather.** With the automatic link on, the weather is then fetched in the background for each new dive with a known place: its site's coordinates, or the dive computer's GPS position when no site of yours is near. Only empty fields are filled, and **Undo** keeps the weather. Without an internet connection the import is not affected, and the summary offers **Fetch conditions** instead.
- **Downloads only.** File and cloud imports keep the review screen. A Garmin watch read by cable with **Import from Garmin Device** counts as a download; `.fit` files you choose yourself do not.
- **Several profiles.** Dives that go to another profile follow that profile's own settings: whether to link, whether to use the phone's location, and the matching distance. While the dives download, the phone's location is looked up only when the active profile has both switches on.

The phone's location is never saved on the dive. Turn the automatic link off with **Assign dive site automatically**, or keep it for dive computer GPS only by turning off **Use phone location** (shown on Android and iOS), both in **Settings > Data > Advanced > Import options**.

### Sensitivity presets

Three presets control the inner radius, outer radius, and separation margin:

| Preset | Inner radius | Outer radius | Separation |
|--------|-------------|-------------|------------|
| **Strict** (default) | 100 m (330 ft) | 500 m (1640 ft) | 100 m (330 ft) |
| **Balanced** | 150 m (490 ft) | 1000 m (3280 ft) | 75 m (245 ft) |
| **Relaxed** | 300 m (985 ft) | 2000 m (6560 ft) | 50 m (165 ft) |

Change the preset with **Auto site matching** in **Settings > Data > Advanced > Import options**; each preset shows its inner radius in your distance unit. Strict is the default for a new profile; a profile that already had a preset keeps it.

> [!TIP]
> **Strict** works well when your sites have precise GPS marks and your dive computer records accurate surface positions. **Relaxed** is better when you surface well away from the entry point, or when GPS accuracy on your computer is limited.

### Reviewing matches

After an import, the summary offers **Match N dives to sites**, which opens the review screen; you can also reach it from the overflow menu on the Dives list (**Match Dives to Sites**). It shows each dive that needs a decision alongside a map panel centered on the dive's GPS position. For each dive:

- A list of nearby candidate sites appears (your existing sites and bundled database sites), each showing its distance from the dive position, depth range, location, rating, and difficulty.
- Tap a candidate card to assign it. The card highlights and the dive row shows a check.
- On wide screens, the map panel and candidate cards appear on the right while the dive list is on the left. On narrow screens, the map and cards expand inline below the focused dive row.

A dive with no candidate within range shows **No nearby site**, with **Create site here** to make a new site at its GPS position.

Nothing is linked until you tap **Confirm N matches**, which writes every selected match at once, auto-matches included. Deselect any you disagree with first.

## Sharing a site with other profiles

Sites are shared the way trips are (see [Sharing a trip with other profiles](trips.md#sharing-a-trip-with-other-profiles)):

- Unlock the site, open its header with the pencil and tap **Shared with** to choose **Everyone** or only the profiles you tick. To share several sites, select them in the list and choose **Share with...**; **Settings > Shared data > Share all my sites...** shares every site you own. Bulk sharing only ever adds profiles.
- Only the profile that created the site can delete it, merge it away or change who it is shared with. Any other profile that sees it can edit its details, log its own dives there, or choose **Remove from my profile** to hide it for itself only.
- When the owner unticks a profile, that profile's dives keep their site; the site just leaves its site list.
- Merging sites keeps the profiles each site was shared with: the site that is kept is shared with all of them.

## See also

- [Dive Logging](dive-logging.md): record a dive and link it to a site
- [Trips](trips.md): group dives from the same location or voyage
- [Marine Life and Photos](marine-life-and-photos.md): attach species and photos to a site
- [Import / Export](import-export.md): import dive data from a computer or file
