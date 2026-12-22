#!/usr/bin/env python3
"""Generate test/dives/otu-repex-runs.uddf: synthetic dives for manually
checking the OTU limits over consecutive diving days (#5215).

Three runs, each its own story on the Oxygen Toxicity card:

- 2026-03-01 to 03-07: a liveaboard week, four EAN32 dives a day. The seventh
  day reads about a third of the REPEX limit for seven days.
- 2026-03-08 no dive, 03-09 one dive: the run starts again at one day.
- 2026-04-10 to 04-14: five days of two 55 m trimix dives with EAN50 and
  oxygen decompression, a run that climbs past half its REPEX limit.

Fully synthetic and deterministic: a placeholder diver, no sites, fixed
profiles, so re-running reproduces the file byte for byte.

    python3 scripts/testing/generate_otu_run_sample_dives.py
"""
import datetime as dt
import os

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(REPO, "test", "dives", "otu-repex-runs.uddf")
STEP = 20  # seconds between waypoints

MIXES = {
    "ean32": ("EAN32", 32, 0),
    "tx2135": ("Tx 21/35", 21, 35),
    "ean50": ("EAN50", 50, 0),
    "o2": ("Oxygen", 100, 0),
}


def legs_to_points(legs):
    """Waypoints from (duration s, end depth m, switch-to mix or None) legs,
    interpolating linearly from the depth the leg starts at."""
    points = [(0, 0.0, legs[0][2])]
    t, depth = 0, 0.0
    for duration, end, switch in legs:
        if switch and t > 0:
            points.append((t, depth, switch))
        steps = max(1, duration // STEP)
        for i in range(1, steps + 1):
            points.append((t + duration * i // steps, depth + (end - depth) * i / steps, None))
        t, depth = t + duration, end
    return points


def recreational(depth, bottom_min):
    """EAN32 multilevel: down, a bottom phase, up through two shallower
    levels, a safety stop."""
    mid = round(depth * 0.65, 1)
    shallow = round(max(8.0, depth * 0.4), 1)
    return legs_to_points([
        (int(depth / 18 * 60), depth, "ean32"),
        (bottom_min * 60, depth, None),
        (int((depth - mid) / 9 * 60), mid, None),
        (12 * 60, mid, None),
        (int((mid - shallow) / 9 * 60), shallow, None),
        (12 * 60, shallow, None),
        (int((shallow - 5) / 9 * 60), 5.0, None),
        (3 * 60, 5.0, None),
        (40, 0.0, None),
    ])


def trimix_deco():
    """55 m on Tx 21/35 for 25 min, EAN50 from 21 m, 30 min of oxygen at 6 m."""
    legs = [(180, 55.0, "tx2135"), (25 * 60, 55.0, None), (int(34 / 9 * 60), 21.0, None)]
    legs.append((60, 21.0, "ean50"))
    for stop, minutes in [(18, 1), (15, 2), (12, 3), (9, 5)]:
        legs += [(20, float(stop), None), (minutes * 60, float(stop), None)]
    legs += [(20, 6.0, None), (30 * 60, 6.0, "o2"), (60, 0.0, None)]
    return legs_to_points(legs)


def dives():
    out = []
    week = [(7, 0, 28.0, 25), (10, 30, 22.0, 30), (14, 0, 18.0, 35), (19, 30, 14.0, 35)]
    for day in range(7):
        date = dt.date(2026, 3, 1) + dt.timedelta(days=day)
        for i, (hour, minute, depth, bottom) in enumerate(week):
            # A little variety from day to day, the same every run.
            d = depth + (day % 3) - 1
            out.append((dt.datetime.combine(date, dt.time(hour, minute)),
                        recreational(d, bottom),
                        [("ean32", 12.0, 200, 70)]))
    out.append((dt.datetime(2026, 3, 9, 9, 0), recreational(24.0, 30),
                [("ean32", 12.0, 200, 80)]))
    for day in range(5):
        date = dt.date(2026, 4, 10) + dt.timedelta(days=day)
        for hour in (9, 15):
            out.append((dt.datetime.combine(date, dt.time(hour, 0)), trimix_deco(),
                        [("tx2135", 24.0, 220, 90), ("ean50", 11.0, 200, 120),
                         ("o2", 7.0, 200, 110)]))
    return out


def main():
    w = []
    w.append('<?xml version="1.0" encoding="UTF-8"?>')
    w.append('<uddf version="3.2.0">')
    w.append('<generator><name>synthetic OTU run test data</name><type>logbook</type>'
             '<datetime>2026-11-30T00:00:00</datetime></generator>')
    w.append('<diver><owner id="owner"><personal><firstname>Test</firstname>'
             '<lastname>Diver</lastname></personal></owner></diver>')
    w.append('<gasdefinitions>')
    for mid, (name, o2, he) in MIXES.items():
        w.append('<mix id="%s"><name>%s</name><o2>%.2f</o2><n2>%.2f</n2><he>%.2f</he></mix>'
                 % (mid, name, o2 / 100, (100 - o2 - he) / 100, he / 100))
    w.append('</gasdefinitions>')
    w.append('<profiledata><repetitiongroup id="rg1">')
    for num, (when, points, tanks) in enumerate(dives(), 1):
        runtime = points[-1][0]
        w.append('<dive id="dive_%03d">' % num)
        w.append('<informationbeforedive><datetime>%s</datetime>'
                 '<divenumber>%d</divenumber></informationbeforedive>'
                 % (when.strftime("%Y-%m-%dT%H:%M:%S"), num))
        for i, (mix, volume, begin, end) in enumerate(tanks):
            w.append('<tankdata id="tank_%03d_%d"><link ref="%s"/>'
                     '<tankvolume>%s</tankvolume>'
                     '<tankpressurebegin>%d</tankpressurebegin>'
                     '<tankpressureend>%d</tankpressureend></tankdata>'
                     % (num, i, mix, volume / 1000, begin * 100000, end * 100000))
        w.append('<samples>')
        for t, depth, switch in points:
            extra = '<switchmix ref="%s"/>' % switch if switch else ''
            w.append('<waypoint><divetime>%d</divetime><depth>%.1f</depth>%s</waypoint>'
                     % (t, depth, extra))
        w.append('</samples>')
        w.append('<informationafterdive><greatestdepth>%.1f</greatestdepth>'
                 '<diveduration>%d</diveduration></informationafterdive>'
                 % (max(p[1] for p in points), runtime))
        w.append('</dive>')
    w.append('</repetitiongroup></profiledata></uddf>')
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(w) + "\n")
    print("wrote", OUT, "dives", len(dives()))


if __name__ == "__main__":
    main()
