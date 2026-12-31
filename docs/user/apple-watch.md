# Apple Watch

Submersion has an app for Apple Watch. It shows your surface interval and
no-fly time between dives, marks when and where you enter and leave the
water, and gives you a compass with a bearing to hold. It installs with
Submersion on your iPhone.

> [!WARNING]
> The watch app is a navigation aid, not a dive computer. It does not track
> depth, decompression or gas. Always dive with a dive computer, and carry a
> compass.

## Setting it up

1. On your iPhone, open **Settings > Apple HealthKit** in Submersion.
2. Under **Use with Apple Watch**, turn the switch on. The section appears
   when an Apple Watch is paired with the iPhone.
3. If it says to install the app, open the Watch app on your iPhone and
   install Submersion.

The watch belongs to the diver who turned the switch on, shown as
**For: (name)**. It shows that diver's surface interval, no-fly time, units
and sites, and the dives it marks go to that diver, even when another diver
is the active one on the phone. To hand the watch to another diver, switch to
that diver and turn the switch off and on.

Until the switch is on, the watch shows **Not set up**. Its compass works
either way.

## Between dives

The first screen shows:

- **Surface interval**, counting up from when you last surfaced. During a
  dive it shows **In the water** and the time since you went in.
- **No-fly**, counting down to when it is fine to fly, then **OK to fly**.
  This is the same guideline the phone shows, not a dive computer's
  calculation.
- One button: **Entered water**, or **Surfaced** during a dive. A dive you
  started from your iPhone counts too: the watch shows it and its button
  closes it.

The watch keeps counting with your iPhone out of reach. After a dive you
marked on the watch, the no-fly time is marked **Estimated** until your
iPhone answers: the watch counts 24 hours (48 on the strict setting), as the
phone does for any dive whose computer has not been downloaded yet.

## Marking a dive

Tap **Entered water** before you descend and **Surfaced** when you are back
up. Each pair makes a draft dive in your logbook, with the times and the
watch's own GPS position at each end, the same draft the phone's buttons
make; see [Log GPS Tracks on Your Phone](how-to-gps-track-logging.md).
Downloading your dive computer later fills the draft in.

- The marks reach your iPhone the next time Submersion is opened there. They
  are kept on the watch until then, however long that is.
- **Surfaced** is sent at once. The watch then waits up to a minute for a GPS
  position, since GPS needs a moment after being underwater, and sends it
  after the mark when it has one.
- If your dive computer was downloaded before the marks arrived, no draft is
  made: the marks give that dive its entry and exit positions if it has
  none.
- If you forget to tap **Surfaced**, your iPhone asks when you surfaced, as
  it does for a dive marked there. Once your iPhone has the end of that
  dive, from your answer or from your dive computer, the watch's button goes
  back to **Entered water**.
- A mark keeps the time zone it was made in, so a dive marked on a trip is
  logged at its local time even if you open Submersion after flying home.

## The compass

Swipe up from the first screen. The compass shows the direction the top of
the watch points, in magnetic degrees, so it matches the compass on your
console.

- **Set a bearing** by turning the Digital Crown, or tap **Use current
  heading**. The first turn starts from the way you are pointing, one degree
  a click. The screen then shows how many degrees left or right of the
  bearing you are, and the **Return** heading for the way back.
- **Compass unreliable** means the watch cannot trust its reading. A torch, a
  scooter motor or a dive computer on the same arm can cause it. Move the
  watch away from them.

## Targets

On the surface, the next screen lists places to steer for, nearest first,
with the bearing and distance to each:

- **Entry point**: where you last tapped **Entered water**.
- Your dive sites that have a position, each followed by its **Bearing to
  shore** if you set one (see [Dive Sites](dive-sites.md)) and by the points
  placed on its map, such as a mooring or a wreck.

Open one to see an arrow that points at it as you turn, then tap **Hold this
bearing** to set it on the compass. On a watch with no compass a place is
listed with its distance only: the watch cannot work out a magnetic bearing
to it. Targets need GPS, which works on the
surface only: underwater, the compass holds a bearing you set beforehand and
cannot tell where you are.

## Underwater mode (experimental)

On the watch's last screen, **Underwater mode** is off unless you turn it on.
With it on, **Entered water** also:

- keeps the app running for the whole dive, with one screen showing the
  heading, how far off your bearing you are, the return heading and the time
  in the water;
- turns on Water Lock where the watch allows, so the water is not read as
  taps (unlock it to tap **Surfaced**);
- records the watch's motion and compass, for a later version of Submersion
  that estimates the path you swam. Recordings stay on the watch.

It has not yet been tested at depth, which is why it is off. If another app
on the watch starts a workout during the dive, Submersion's session ends and
the dive stays open.

Only Apple Watch Ultra is rated for scuba diving. Other models are rated for
shallow water; the watch says so once, the first time you tap **Entered
water** on one or when you turn underwater mode on.
