# Equipment

Track your gear, log its service history, and see at a glance what needs
attention before your next dive.

> [!NOTE]
> **Where to find it:** select **Equipment** in the navigation. A toggle at the
> top switches between **Equipment** (individual items) and **Sets** (named
> collections).

<!-- screenshot: images/equipment/item-detail.png: equipment item detail showing service clocks -->

## Adding gear

Tap **Add Equipment** to create an item. It opens on its own page, unlocked:
fill in its cards and tap **Save**. Only **Type** and **Name** are required.

To change an item later, open it and tap the lock (in the top bar on a phone,
in the pane's header on desktop), open the cards you want with their pencils,
then tap **Save**. Everything done on the item's page, logging a service and
moving it included, waits for that **Save** and adds one entry to its
**History**. **Cancel** discards it all.

| Field | Notes |
|-------|-------|
| **Type** | The kind of item (see the list below). The type decides which other fields and service clocks the item gets. Tapping the field opens a picker with the types grouped by topic (life support, buoyancy and trim, exposure protection, and so on). Type in its search field to find a type by its name, its English name or a common term such as "SPG", "cam band" or "scooter". If nothing fits, the picker offers **Can't find a fit? Suggest a category**. |
| **Status** | Where the item stands (see the statuses below) |
| **Installed in** | For an O2 cell or a battery, the item it is fitted to |
| **Name** | Your label, for example "My Primary Regulator" |
| **Brand** / **Model** | Manufacturer and product. Both suggest names as you type, from your own gear and the built-in equipment catalogue (see below). |
| Type-specific fields | For example a cylinder's volume, working pressure and material, or a suit's thickness. Some types also have a colour, used when the gear is drawn on the diver figure. A cylinder's **Worn as** (back mount, sidemount left or right, or stage) puts it there on the figure. |
| **Position on figure** | For gear the figure can draw in more than one place, where to draw it: for example a light in the left hand or clipped to the chest. **Automatic** lets the figure choose. |
| **Serial Number** | For warranty and service records |
| **Purchase Information** | **Purchase Date**, **Purchase Price** and **Currency** |
| **Notes** | Anything else |
| **Tags** | Your own labels, for filtering the list |
| **Location** | Where the item is kept (new items only; an existing item changes place with **Move**) |
| **Advanced** | **Custom fields**: any key and value you want to keep with the item |
| **Notifications (Optional)** | Per-item reminder settings (see [Service reminders](#service-reminders)) |

### The built-in equipment catalogue

Submersion ships a catalogue of gear models: every dive computer
libdivecomputer can download, plus regulators, gauges and compasses, BCDs,
wings, plates and harnesses, suits and exposure gear, fins, masks and
snorkels, lights and underwater camera gear, rebreathers, scooters,
transmitters, SMBs, reels and tanks from the main makers of each. For each
model it knows the type, the facts the maker publishes for the whole model
(such as a light's output or a first stage's ports), and links to the
maker's product, manual and support pages, with the page each fact was read
from. A fact that differs by size or version, such as a wetsuit's weight in
one size, is left out rather than guessed.

- As you type a **Brand**, the field suggests your own brands first, then
  the catalogue's makers. With a brand typed, **Model** suggests that
  maker's models of the item's type. When no name contains what you typed,
  the fields suggest the ones closest to it in spelling, so "Shearwatr"
  still finds Shearwater. Picking a name only fills in the spelling; you can
  always type your own.
- When the brand and model are a catalogue model, a line under them says
  the catalogue has details for it. Tap **Review** to see them beside your
  own values. A field you have left empty is ticked; a field where your
  value differs is shown unticked, so it changes only if you tick it.
  **Apply** fills in what you ticked and links the item to the model.
  **Not this model** hides the suggestion for this item.
- Nothing is saved until you tap **Save**; **Cancel** drops it all. Fields
  you left unticked while they were empty are not offered again.
- A linked item shows a **From the manufacturer** card on its page with the
  maker's links. They come from the catalogue, not your item, so a
  corrected link reaches you with the next catalogue update. **Unlink from
  catalogue**, in the card's menu, removes the link and keeps your values.
  Changing a linked item's brand or model to another model also unlinks it
  at **Save**. Extra words keep the link: an item linked to the MTX-R stays
  linked as "MTX-R 2nd stage". So does a small typo in a longer word, such
  as "Perdx 2" for the Perdix 2. A name that is exactly another catalogue
  model is that model, so an item linked to the XTX50 Nitrox and renamed
  "XTX50" is unlinked. So is one renamed to a typo of another model, such as
  "BZ420X Heatd" for an item linked to the BZ420X.
- Under an empty **Dry weight** or **Buoyancy**, the editor may offer an
  estimate: "About 2 kg, like the Apeks WTX-D40", from the closest catalogue
  model of the same type (same maker first, then the most matching specs).
  Tap **Use** to take it. It shows as "about 2 kg" with the model it came
  from until you type your own value. An estimate counts in assembly totals
  (which then read "about") and, more weakly than a figure you typed, in
  the weight planner's buoyancy model. No estimate is offered when nothing
  in the catalogue shares the maker or a spec with your item.
- The app downloads newer catalogue releases at most once a day, sending
  nothing about you or your gear. Turn this off in **Settings > Manage >
  Download equipment catalogue updates**; the copy that came with the app
  still works. The web app uses the copy it was deployed with.

### Linking gear you already have

Gear you logged before the catalogue, or brought in from another app, can
be checked against it all at once.

- Open **Check gear against equipment catalogue** from the Gear list's
  menu. While the catalogue has details for gear you have not looked at
  yet, a line above the Gear list says so; **Review** opens the same page,
  and the close button hides the line until something new turns up (after
  a catalogue update, for example). The line is hidden while a filter is
  on.
- **Same model** lists items whose brand and model are a catalogue model
  (by name or a known alternative spelling). They arrive ticked.
- **Check these** lists near misses, unticked: a model with extra words
  ("MTX-R 2nd stage" for the MTX-R), a brand or model with a small typo
  ("Shearwatr Perdx 2" for the Shearwater Perdix 2), or an item with no
  brand whose model, or name when it has no model, is exactly one catalogue
  model of its type. A typo is looked for before extra words. When two models fit equally well, nothing is offered:
  to link it, type the model in the item's editor as the catalogue spells
  it (the **Model** field suggests the names). Only words of four letters or
  more may hold a typo: a different number, short code or Roman numeral
  ("MXT-R", "Mark II") may be another model, so it is never matched.
- Each row shows your item, the catalogue model when its name differs from
  yours, what applying corrects and what it adds. Tick a section's title to tick or untick
  every row in it.
- **Apply** links each ticked item and fills its empty fields (and any
  weight or buoyancy that is only an estimate). For an item with a typo it
  also corrects the brand or model, as the row's **Corrects** line says; to
  keep your own spelling and still link the item, tap the row and untick it.
  It replaces no other value you entered and never touches the name or
  notes. The whole batch is one
  change in the change log. A row you leave unticked stays for next time.
- Tap a row to see its details side by side, as in the editor. There you
  can tick a field where your value differs. **Apply** applies that row
  alone; **Not this model** removes it and is remembered for that item.
  Apply skips an item that was linked, unlinked or answered on another
  device since the list was built (the newer choice wins), and one whose
  link its names would not show (an item with no brand whose brand you
  left unticked).
- An item already linked to a model comes back only when the catalogue
  learns something it has empty. Its review offers **No thanks**, which
  turns those fields down so they are not offered again.
- Several items may link to the same model, such as two identical first
  stages. Your answers and links sync like the rest of the item.

#### Corrections from the catalogue

When a catalogue update corrects a model's value that one of your linked
items holds (a dry weight, say, or a renamed model), the item is listed
under **Updated in the catalogue**, between Same model and Check these. Its
row reads, for example, "Changed: Dry weight 0.25 kg (yours 0.20 kg)", in
your units, and the item's editor says the catalogue has updated details
for the model.

- A correction arrives ticked when your value is the one the catalogue said
  before, so you most likely took it from the catalogue. It arrives
  unticked when you typed your own.
- In the review, an update shows your value beside the catalogue's, with
  what the catalogue said before ("was 0.20 kg"). Tick it to take the new
  value; leave it unticked to keep yours. Either way the same change is not
  offered again until the catalogue changes that value once more.
  **No thanks** keeps your values for every update.
- The list's **Apply** takes only the corrections that arrive ticked. One
  that arrives unticked stays on the list until you answer it in the
  item's review.
- Nothing changes without a tick and **Apply**. Only a change the catalogue
  makes after you linked the item, or after this version of Submersion was
  installed, is offered: a difference you already had is left alone. A
  value the catalogue stops giving never clears yours.

### Equipment types

Submersion has 48 equipment types:

- **Breathing:** Regulator, First Stage, Second Stage, Hose, Cylinder, Rebreather,
  O2 cell
- **Buoyancy and rig:** BCD, Backplate, Wing, Harness, Cylinder Band, Weight
  Pocket, Gear Pocket, Weights
- **Exposure protection:** Wetsuit, Drysuit, Undersuit, Base Layer, Rash Guard,
  Hood, Gloves, Boots
- **Basics:** Fins, Mask, Snorkel
- **Instruments:** Dive Computer, Transmitter, Instrument / Gauge, Compass
- **Lights and camera:** Light, Camera, Lens, Port, Housing, Tray / Handle,
  Arm / Clamp, Strobe, Video Light, Float Arm / Float
- **Safety and tools:** SMB, Reel, Knife, Tool
- **Other:** DPV, Bag, Battery, Other

### Statuses

| Status | Meaning |
|--------|---------|
| **Active** | In use |
| **Spare** | Usable but on the shelf, such as a spare hose. Serviced and reminded like active gear, but left out of the pickers when you add gear to a dive. |
| **Not owned** | Gear you dive but don't own: rented, borrowed or tried. It has no service clocks or reminders, no location and no purchase details, and it is left out of the inventory, cost and service reports. See [Gear you do not own](#gear-you-do-not-own). |
| **Needs Service** | Marked by you as due for service |
| **In Service** | At the shop or being repaired |
| **Retired** | No longer in use; kept for its history |
| **Sold** | No longer yours; kept for its history |
| **Loaned Out** | Lent to someone |
| **Lost** | Cannot be found |
| **Wanted** | Gear you plan to buy. It has an **Expected Price** instead of a purchase price, and no serial number, service clocks or reminders. **Mark as purchased** turns it into active gear. |

Retired, sold and wanted items stay out of the dive pickers, sets and
statistics.

Setting an item to **Not owned** deletes nothing. Its service clocks, service
history, location and purchase details are kept and come back if you later
change the status, for example when you buy a suit you used to rent.

When you set an item to **Retired**, **Sold** or **Lost**, a date appears
under the status: **Retired on**, **Sold on** or **Lost on**. It starts at
today; change it to the day the item really left you, or clear it. How long
you owned the item then runs from the purchase date to that day. An item that
is gone but has no date shows no ownership time at all, rather than counting
up to today. Setting the item back to a status such as Active clears the date.
Gear imported from divelogs.de brings its discard date along.

A **Sold** item can also record the sale, in the fields below its date:

- **Sale Price** and its currency, which starts as the one you bought the item
  in. Enter 0 for gear you gave away.
- **Buyer:** a buddy, one of your dive centres, or a name you type.

The item's page then shows a **Sale** group in its **Details** card. If the
buyer is a buddy or a dive centre, tap the name to open their page, where the
item is listed under **Sold to** their name, or **Sold here** for a dive centre.

A sale belongs only to a sold item. If you change the status and save, its
price and buyer are removed; until you save, setting it back to **Sold** brings
them back.

### Gear you do not own

Rented, borrowed and tried gear all has the status **Not owned**. The switch
**Keep with my gear**, under the status, says how much of it you see:

- **On**, for gear you dive again and again, such as the suit you rent every
  season: it is in your Equipment list, the pickers, sets and trips, with a
  **Not owned** badge.
- **Off**, for a rental BCD on one trip or a mask from a test event: only a
  dive's gear picker offers it, in a section of its own.

To add such gear from a dive:

1. On the dive's page, unlock it (**Unlock to edit**), open the **Equipment**
   card and tap **Add**.
2. Tap **Add gear you don't own**.
3. Choose a type and enter a name. **From** (who it belongs to) and **Notes**
   are optional.
4. Tap **Add to dive**.

Gear added this way starts with the switch off. Gear you set to **Not owned** on
its own page starts with it on. Turning the switch off removes nothing: sets and
trips that name the item skip it until you turn it on again.

Gear you do not own has no **Retired** status, because it was never yours to
retire. In the Equipment list, **Retire Equipment** turns the switch off for the
items you select and **Reactivate** turns it on. Both leave them **Not owned**.

The dive lists the item with a **Not owned** badge and where it came from. You
can check it in like your own gear, to note how it fitted or what was wrong with
it. A regulator you do not own can also be chosen on a cylinder.

Next time, pick it again from the same picker. Its **Not owned** section lists
the gear you used most recently first.

Whichever way the switch is set, gear you do not own counts where the question
is what you dived with: the dive's exposure protection, the suit statistics and
dive filters. It is always left out of what is about owning or looking after
gear: service clocks and reminders, value, and the reports. To see all of it,
filter the Equipment list by the **Not owned** status.

If you buy the item, open its page, unlock it (**Unlock to edit**), open the
header and tap **I own it now**. It becomes active gear, bought today unless you
set another **Purchase Date**. It keeps the dives you already used it on, and its
service clocks start from the purchase date.

## The item page

Open an item to see everything about it. The page shows only the cards that
apply to the item's type.

At the top, with the item's name, are its figures: the number of **Dives** and
**Trips** it was used on (tap either to see them), the **Dive Time** of those
dives, and how long you have owned it (**Owned For**). Neither count includes
planned dives, and those lists leave them out too. Trips counts the trips its
list shows, so a dive on a side trip counts both the side trip and its parent,
and trips you have hidden are left out.

On a wide window the cards sit in two columns: the longer ones on one side and
the shorter ones (**Location**, the passport, **Service clocks**, **Exposure**
and the like) in a narrower column beside them. A narrower window, and a phone,
show them in one column. To reorder or hide cards, open
**Settings > Appearance > Equipment > Section Order & Visibility**; on a wide
window that order applies within each column.

- **Details:** what the item is, in up to four groups. **About** has its
  status, brand, model and serial number, and when a retired or lost item left
  you. **Specification** has its measurements and any fields of your own.
  **Purchase** has when you bought it, what it cost and who sold it. **Sale**
  has when you sold it, for how much and to whom.
- **Location:** where the item is now. **Move** sends it somewhere else.
- **Cylinder passport:** for a cylinder. See [Cylinder Passports](cylinder-passports.md).
- **Gear passport:** for any other item. See [Gear Tags](gear-tags.md).
- **Service clocks:** what maintenance is due, and when.
- **Exposure:** how hard the item has been used.
- **Condition findings:** trends worth a look, when there are any.
- **Check-ins:** notes on how the item behaved.
- **Components** and **Installed parts:** what the item is assembled from.
- **Documents:** invoices, receipts and warranty paperwork.
- **History:** who used and shared the item (with more than one diver profile).
- **Service History:** every service record.

To hide cards for one type of gear only, such as the service cards on a mask,
open an item of that type and choose **Sections for Mask** from its menu. The
choice applies to every item of that type and comes before the shared one; the
order stays the same for all types. Hiding a card deletes nothing:

- The page ends with a line saying that sections are hidden. **Show** brings
  them back until you leave the page.
- A service that falls due still shows at the top of the item, and a condition
  finding that calls for attention still shows on the page.

In the choice itself:

- **Follow shared selection** drops the type's own choice.
- **Apply to other types** adds it to the types you tick. What those types
  already set for other cards stays, also what you added earlier.

**Exceptions by Type**, on the **Section Order & Visibility** page, lists the
types that differ from the shared choice.

## Service clocks

A service clock tracks one kind of maintenance on one item, such as a
regulator's annual service or a cylinder's hydrostatic test. New gear gets the
clocks its type needs automatically, and you can add more with **Add clock**.

A clock can count calendar days, dives, or hours underwater, and some also
count exposure: cold dives, salt-water hours or high-O2 hours. Whichever limit
comes first makes the clock due. A clock reads as due soon inside your reminder
window (see [Service reminders](#service-reminders)) or in the last 10% of any
other limit (dives, hours, or an exposure such as cold dives), and as overdue
once a limit is passed. The item's icon in
the list turns red when any clock is overdue.

Only dives that happened count. Gear linked to a planned dive picks up no dives,
hours or exposure until you log that dive, while a dive you excluded from
statistics still counts, because it still wore the gear.

A clock counts from the last service you logged for it. Until then it counts
from its **Baseline date**, which you can set in **Edit intervals**. From a
clock's menu you can **Log service**, **Edit intervals** for this item only,
**Pause** it, or **Remove** it.

### Service types

Clocks come from service types. These are built in:

| Service type | Applies to | Interval |
|--------------|-----------|----------|
| Hydrostatic test | Cylinder | 5 years |
| Visual inspection (VIP) | Cylinder | 1 year |
| O2 clean | Cylinder, Regulator, First Stage, Second Stage (added by hand) | 1 year or 50 high-O2 hours |
| Regulator service | Regulator, First Stage, Second Stage | 1 year, 100 dives or 50 cold dives |
| Computer battery | Dive Computer, Battery | 2 years |
| Transmitter battery | Transmitter, Battery | 1 year or 250 hours |
| BCD/wing inspection | BCD | 1 year |
| Drysuit seals | Drysuit (added by hand) | 2 years or 200 salt-water hours |
| Scrubber repack | Rebreather | 3 hours |
| O2 cell replacement | Rebreather, O2 cell | 1 year |
| Rebreather annual service | Rebreather | 1 year |
| General service | Any type (added by hand) | None set |

These intervals are starting points, not manufacturer figures; set your own per
item with **Edit intervals**. To create your own service types, or change the
defaults, go to **Settings > Manage > Service types**. A service type can have
day, dive and hour intervals, a default price and category, the equipment types
it **Applies to**, and whether to **Attach automatically to new gear**. Tap
**Applies to** to tick types in the same grouped, searchable picker; with none
ticked, the service type applies to **Any type**.

### Logging a service

Tap **Log service** on a clock, or **Add** in **Service History**. A service
record holds:

| Field | Notes |
|-------|-------|
| **Service type** | The clock this service resets |
| **Category** | Annual Service, Repair, Inspection, Overhaul, Part Replacement, Cleaning, Calibration, Warranty Service, Recall/Safety or Other; used for filtering and export |
| **Service Date** | When the work was done |
| **Provider/Shop** | Who did it |
| **Cost** and **Currency** | What you paid |
| **Next Service Due** | A specific next date, when you know one |
| **Notes** | What was done, parts replaced |

**Service History** lists every record with filters for task, category and
year. **Export maintenance log** exports the records.

### Service reminders

On iOS and Android, Submersion can notify you before service is due. The
defaults are in **Settings > Notifications**:

| Setting | Default |
|---------|---------|
| **Enable Service Reminders** | On |
| **Reminder Schedule** | 7, 14 and 30 days before service is due; choose any of the three |
| **Reminder Time** | 09:00 |
| **Trip service lead time** | 14 days: warns this long before a trip about gear that falls due before the trip ends |

The longest day in the reminder schedule is also how early a date-based clock
reads as due soon.

To change reminders for one item, unlock it and open its **Service clocks**
card: **Use Custom Reminders** sets different days for this item, and
**Disable Reminders** turns its reminders off.

## Exposure and condition

The **Exposure** card totals how the item has been used: dives, hours
underwater, salt-water hours, cold dives, high-O2 hours, deep dives and, for
batteries, battery cycles. A dive counts as cold below 10 °C, as deep at or
beyond 30 m, and as high-O2 above 40% oxygen. Change these lines in
**Settings > Safety > Equipment condition**.

**Condition findings** point out trends, with the dives behind them: declining
or uneven rebreather cell output, rising transmitter dropouts, an issue that
keeps recurring, or issues that cluster on cold or deep dives. Dismiss a
finding you have dealt with, and **Restore** it later from the dismissed list.
**Condition findings**, and each rule, can be switched off in the same
**Equipment condition** settings.

**Check-ins** are your own notes on how an item behaved, on a dive or on the
bench. Tap **Add check-in**, tag what happened, and add a note. Check-ins feed
the recurring-issue findings. When a fault became a near-miss, choose **Log
near-miss** on the issue to link the two (see
[Linking a report to a gear check-in](safety.md#linking-a-report-to-a-gear-check-in)).

## Reports

**Insights > Equipment** shows what your gear has cost and how much you use it:

- **Most used gear** ranks items by dives and hours, and follows the Insights
  filter, so a date range or a trip gives usage for that period.
- **Cost of ownership** adds purchase prices and service costs, with spending by
  year and a list by cost per dive, per hour or in total. Each currency stands
  alone, and a part's cost counts toward its assembly.
- **Idle gear** lists gear you own and have not dived in 6 months, 1 year or 2
  years, including gear never dived.

For a document to hand to someone, use the **Equipment Inventory** and **Service
Report** PDFs in [Import & Export](import-export.md#supported-export-formats).

## Parts and assemblies

Gear can be built from other gear. A regulator can list its first stage, second
stages and hoses under **Components**, and a rebreather or a light can list its
cells or batteries under **Installed parts**. Each part is an item of its own
with its own service clocks. A component's page shows what it is **Part of**,
and an installed cell or battery shows what it is **Installed in**. **Replace**
retires an installed part and puts a new one in the same slot.

A regulator with a first stage under **Components** takes its connection, DIN
thread, ports, cold-water rating and environmental seal from that first stage.
Its **Details** show them under **From first stage**, one block for each first
stage; tap the heading to open that item and change them there. Filters and the
equipment catalogue use the first stage's values too.

If the regulator still holds such values of its own, **Details** lists them with
**Move to first stage**. Where the two differ, you choose which value to keep.
Nothing changes until you tap **Save**.

## Locations

Record where your gear is: in storage, left at a dive center, at a service
shop, or with a person you lent it to. Add places in **Settings > Manage >
Locations**, then tap **Move** on an item's **Location** card. A move can take
the item's parts with it, and offers to update its status: **In Service** at a
shop, **Loaned Out** with a person, and back to **Active** when it returns to
storage or a dive center. Loaned Out gear moved to **No location** or an Other
place is offered **Active** too. Every move is kept, so **Show all** lists where
the item has been.

A dive center place can link to one of your saved dive centers. Choose it under
**Saved dive center** when you add or edit the place, or leave it empty and just
type a name. That center's page then lists your gear left there under **Your
gear here**. Deleting a saved dive center keeps the place and its history; only
the link goes.

### Lending gear to a buddy

To lend an item, tap **Move** on its **Location** card, choose **Lend to a
buddy**, and pick the buddy or add a new one. To lend several items at once, open
the buddy's page and choose **Lend gear** from its menu. Either way, Submersion
uses that buddy's Person place, or creates one the first time.

The item's **Location** card then reads **With** and the buddy's name, and tapping
it opens the buddy. The buddy's page lists everything they have under **Gear
with** their name. When gear comes back, tap **Returned** there, or **All
returned** for a whole kit. Each item goes back to where it was before the loan,
and Loaned Out gear is offered **Active**. To send it somewhere else, use **Move**
instead.

Gear a family member always uses works the same way: lend it to them and answer
**Keep status** when asked about **Loaned Out**. It stays Active and still shows
on their page.

An existing Person place can be linked by hand: choose the buddy under **Buddy**
when you edit the place. Deleting a buddy keeps the place and its history; only
the link goes.

## Equipment sets

<!-- screenshot: images/equipment/equipment-sets.png: equipment sets showing named sets -->

A set is a named collection of items, such as "Tropical" or "Cold water
drysuit", that you can add to a dive in one step.

### Creating a set

1. In **Equipment**, switch to **Sets** and tap **Add Set**.
2. Enter a **Set Name** and an optional **Description**.
3. Under **Select Equipment**, tap the items to include.
4. Tap **Create Set**.

Optional settings on a set:

- **Default set:** added automatically to new dives that have no equipment
  yet. You can also choose **Set as default** from a set's page.
- **Apply when this set's computer is imported:** if the set includes a dive
  computer, the whole set is added to dives downloaded or imported from it.
- **Geofences:** suggest the set for dives near chosen places. Center a
  geofence on a dive site, a dropped pin or a tap on the editor's map, and set
  its radius from 500 m to 500 km with the slider or by dragging the handle on
  the circle's edge. The set's page shows every geofence on one map. When a
  dive is inside more than one geofence, the smallest wins, so a fence around
  one dive site takes precedence over a regional fence around it.
- **Show diver figure:** draw the set's gear on a diver. This is on by default.
  Cylinders are drawn at your sides when the set has a sidemount BCD or a cylinder
  worn as sidemount. On a dive, a cylinder's role (for example Sidemount Left or
  Stage) decides where it is drawn, ahead of its **Worn as**. A **Position on
  figure** you chose for the item wins over both.

### Using a set on a dive

On the dive's page, unlock it (**Unlock to edit**), open the **Equipment**
card, tap **Use Set** and choose a set. All of
its items are added to the dive, and you can still add or remove items after.
**Save as Set** turns a dive's current equipment into a new set, leaving out
gear you do not own unless you keep it with your gear. See
[Logging Dives](dive-logging.md).

Gear added through a set remembers the set it came from. That is what
removing a set goes by: it takes off what the set brought, with any parts
attached to it, and leaves the rest. An item you added by hand counts as
the set's once the set is used on that dive, so removing the set takes it
too.

### Sets on many dives at once

- **Bulk edit:** select dives, choose **Edit Selected**, and under
  **Equipment** tap **Use Set** to put a set's items on every selected dive,
  or **Remove Set** to take a set off them.
- **Rules:** in **Settings > Manage > Rules**, a dive rule can **Add
  equipment sets** or **Remove equipment sets**. The rule uses the set as it
  is when the rule runs, so items you add to the set later come along. A
  rule naming a deleted set skips that action and says so.

> [!NOTE]
> A Cylinder item in a set is added to the dive's equipment only; it does not add a
> cylinder to the dive's **Cylinders** list, so it brings no gas data. For a cylinder
> you own, open a cylinder on the dive and tap **Fill from my cylinders**: the cylinder
> takes the cylinder's size and latest fill, and the cylinder joins the dive's
> equipment.

## Cylinder presets

Presets hold a cylinder's water volume, working pressure and material, so you
do not type them for every cylinder.

| Preset | Volume | Working pressure | Material | Rated capacity |
|--------|--------|-----------------|----------|----------------|
| **AL100** | 13.1 L | 228 bar (3300 psi) | Aluminum | 100 cu ft |
| **AL80** | 11.1 L | 207 bar (3000 psi) | Aluminum | 77.4 cu ft |
| **AL63** | 9.0 L | 207 bar (3000 psi) | Aluminum | 63 cu ft |
| **AL40** | 5.7 L | 207 bar (3000 psi) | Aluminum | 40 cu ft |
| **HP120** | 15.3 L | 237 bar (3442 psi) | Steel | 120 cu ft |
| **HP100** | 12.9 L | 237 bar (3442 psi) | Steel | 100 cu ft |
| **HP80** | 10.2 L | 237 bar (3442 psi) | Steel | 80 cu ft |
| **LP85** | 13.0 L | 182 bar (2640 psi) | Steel | 85 cu ft |
| **Steel 15L** | 15.0 L | 200 bar | Steel | |
| **Steel 12L** | 12.0 L | 200 bar | Steel | |
| **Steel 10L** | 10.0 L | 200 bar | Steel | |
| **AL40 Stage** | 5.7 L | 207 bar (3000 psi) | Aluminum | 40 cu ft |
| **AL30 Stage** | 4.3 L | 207 bar (3000 psi) | Aluminum | 30 cu ft |

Manage presets in **Settings > Manage > Cylinder Presets**, or from the
**Cylinder Preset** field on a dive: its last entry, **Manage presets**, opens
the same page over the dive you are editing, and the field lists your changes
when you come back.

- **Default Cylinder:** star a preset to use it for every new cylinder you log. The
  default is AL80, and deleting the starred preset resets it to AL80.
- **Also apply to imported dives:** fill in missing cylinder data on imported dives
  from the default preset. Values a dive already has are kept.
- **Default start pressure:** the start pressure filled in on every new cylinder,
  and on imported cylinders with none when **Also apply to imported dives** is on.
  Enter it in your pressure unit; the default is 200 bar (about 2900 psi).
- **Show in cylinder pickers:** switch off the built-in presets you never use. The
  default preset is always shown.
- **Add cylinder preset:** create your own.
- **Duplicate:** the copy button on a built-in preset opens a new preset filled
  from it, named with "(copy)", for when your cylinder differs a little from
  the standard one. A second copy of the same preset is named "(copy 2)", and
  so on, so every preset keeps its own name. The copy keeps the built-in's rated capacity (AL80 reads
  77.4 cu ft) until you change its volume or working pressure; then its
  capacity is worked out from the new size.

## Finding and organising gear

The Equipment list can be searched by name, brand, model or serial number,
filtered by status, type, tags, location and owner, and sorted. On a wide screen, the
panel beside the list shows an overview while no item is selected: total items,
active items, items with service due, the total value of your gear and of your
wanted gear, and your most recent items.

Select several items to act on them together: **Retire Equipment** or
**Reactivate**, **Edit tags**, **Move to location**, **Print labels** (tag
labels for any gear you own), or **Delete**.

### Sharing gear between diver profiles

With more than one diver profile, **Share with...** lets other profiles add an
item to their dives and log its servicing, while only the owner can delete it.
**Transfer to...** makes another profile the owner; past dives keep the gear.
See [Diver Profile & Multi-Diver](diver-profile.md).

## See also

- [Cylinder Passports](cylinder-passports.md): spec, fills and tags for your cylinders
- [Gear Tags](gear-tags.md): QR labels and NFC tags for the rest of your gear
- [Logging Dives](dive-logging.md): cylinders and equipment on a dive
- [Trips](trips.md): the gear you pack for a trip
- [Weight Planner](weight-planner.md): how your gear feeds the weight estimate
- [Settings](settings.md): notifications and the rest of the settings
