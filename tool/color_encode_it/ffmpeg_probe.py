#!/usr/bin/env python3
"""Stands in for ffmpeg: before a 10-bit SDR colour encode, runs it several
ways and prints what band 2 comes to, frame by frame."""
import csv, os, struct, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

REAL = os.environ['REAL_FFMPEG']
args = sys.argv[1:]
LOG = os.environ['PROBE_LOG']


def say(*words):
    with open(LOG, 'a') as f:
        print(*words, file=f)


def run(command):
    done = subprocess.run([REAL, *command], stdin=subprocess.DEVNULL, capture_output=True)
    if done.returncode:
        say('  failed', done.returncode, done.stderr.decode()[-300:])
    return done.stdout


def series(path):
    data = run(['-v', 'error', '-i', path, '-an', '-f', 'rawvideo', '-pix_fmt', 'yuv420p10le', '-'])
    w, h = 320, 240
    n = w * h * 3 // 2
    v = struct.unpack('<%dH' % (len(data) // 2), data)
    at = (120 * w + 266, w * h + 60 * (w // 2) + 133, w * h * 5 // 4 + 60 * (w // 2) + 133)
    return [tuple(v[i * n + a] for a in at) for i in range(len(v) // n)]


FRAMES = (0, 1, 2, 5, 10, 15, 20, 30, 45, 60, 74)


def show(name, got, want=None, qps='', frames=FRAMES):
    if not got:
        return say(name, 'nothing')
    if want is None:
        return say('%-22s' % name, len(got), ' '.join('%d:%s' % (f, got[f]) for f in frames if f < len(got)))
    off = [tuple(a - b for a, b in zip(x, y)) for x, y in zip(got, want)]
    say('%-22s' % name, len(got), 'worst', [max(abs(o[c]) for o in off) for c in range(3)],
        ' '.join('%d:%s' % (f, off[f]) for f in frames if f < len(off)))
    say('    qp', qps)


if '-filter_complex' in args and 'hevc_sdr_10-bit' in args[-1]:
    tmp = os.environ['PROBE_TMP']
    say(subprocess.run([REAL, '-version'], capture_output=True, text=True).stdout.splitlines()[0])
    source = args[args.index('-i') + 1]
    show('source', series(source))
    first = args.index('-c:v')
    last = args.index('-b:v')
    base = args[:-1]
    exact = os.path.join(tmp, 'exact.mkv')
    # The filters' own output, encoded losslessly.
    cut = args.index('-map') + 2
    run([*args[:cut], '-c:v', 'ffv1', *args[args.index('-enc_time_base'):args.index('-video_track_timescale')], '-f', 'matroska', exact])
    want = series(exact)
    show('filters', want)

    def x265(case):
        name, extra, preset, command = case
        key = name.replace(' ', '_')
        out, log = os.path.join(tmp, key + '.mp4'), os.path.join(tmp, key + '.csv')
        a = list(command or base)
        k = a.index('-x265-params') + 1
        a[k] += ':csv=%s:csv-log-level=1' % log + (':' + extra if extra else '')
        a[a.index('-preset') + 1] = preset
        run([*a, out])
        qps = ''
        if os.path.exists(log):
            rows = [{k.strip(): (v or '').strip() for k, v in r.items() if k} for r in csv.DictReader(open(log))]
            qps = ' '.join('%s%s:%s' % (r.get('POC', '?'), r.get('Type', '?')[:1], r.get('QP', '?')) for r in rows[:26])
        return name, series(out), qps

    plain = ['-y', '-v', 'error', '-i', exact, *args[first:args.index('-enc_time_base')], '-f', 'mp4']
    fast = 'veryfast'
    cases = [
        ('as is', '', fast, None),
        ('as is, again', '', fast, None),
        ('from the exact file', '', fast, plain),
        ('one thread', 'pools=1:frame-threads=1', fast, plain),
        ('no assembly', 'asm=0', fast, plain),
        ('no early skip', 'early-skip=0:rskip=0', fast, plain),
        ('no cutree', 'cutree=0', fast, plain),
        ('no aq', 'aq-mode=0', fast, plain),
        ('no psy', 'psy-rd=0', fast, plain),
        ('no sao', 'sao=0', fast, plain),
        ('no signhide', 'signhide=0', fast, plain),
        ('no weightp', 'weightp=0', fast, plain),
        ('rd 3', 'rd=3', fast, plain),
        ('no b frames', 'bframes=0', fast, plain),
        ('no vbv', 'vbv-maxrate=0:vbv-bufsize=0', fast, plain),
        ('qpmax 20', 'qpmax=20', fast, plain),
        ('medium', '', 'medium', plain),
        ('ultrafast', '', 'ultrafast', plain),
    ]
    with ThreadPoolExecutor(3) as pool:
        for name, got, qps in pool.map(x265, cases):
            show(name, got, want, qps)

os.execv(REAL, [REAL, *args])
