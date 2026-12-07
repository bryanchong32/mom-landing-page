#!/usr/bin/env python3
"""Offer switch helper for nginx-offers.conf. A dev tool on the Mac: .dockerignore keeps tools/
out of the image, so nothing here runs on the server.

Why it exists: nginx reads its clock in UTC (the nginx:alpine container runs on UTC), so a promo
that starts at 00:00 Hong Kong time starts at 16:00 the day before on the server's clock. Writing
those lines by hand is where mistakes creep in, so this tool writes them from Hong Kong times and
then proves them.

  python3 tools/offers.py window <id> "<from>" "<until>"
      Prints the block that turns promo <id> on from <from> until just before <until>, both in
      Hong Kong time as "YYYY-MM-DD HH:00". Paste it into the table (map ... $offer_clock) in
      nginx-offers.conf. Example, Christmas 14 Dec 00:00 to 31 Dec 23:59:59:
          python3 tools/offers.py window xmas26 "2026-12-14 00:00" "2027-01-01 00:00"

  python3 tools/offers.py verify [nginx-offers.conf]
      For every "# window <id> <from> -> <until>" line in the table, checks with the table's own
      lines (first match wins, as in nginx) that the promo is on for every hour inside its window
      and at its first and last second, and off a second before and at <until>, in both clock forms
      nginx can write (UTC "+00:00" and Hong Kong "+08:00"). Also fails on a line whose promo has
      no "# window" line, and on overlapping windows. Exit code 0 = all good.

A promo id is what GA4, Meta and Clarity record as price_mode and what the pages see in
<html data-offer="...">: lowercase letters and digits, starting with a letter (e.g. xmas26).
"""
import re
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

HKT = timezone(timedelta(hours=8))
FORMS = (("+00:00", timezone.utc), ("+08:00", HKT))   # the two ways nginx can write its clock
ID_RE = re.compile(r"^[a-z][a-z0-9]{0,19}$")
SPEC_RE = re.compile(r"^\s*# window (\S+)\s+(\d{4}-\d\d-\d\d \d\d:\d\d)\s+->\s+(\d{4}-\d\d-\d\d \d\d:\d\d)")
LINE_RE = re.compile(r'^\s*"(~[^"]+)"\s+(\S+);')
CONF = Path(__file__).resolve().parent.parent / "nginx-offers.conf"


def hk(s):
    t = datetime.strptime(s, "%Y-%m-%d %H:%M").replace(tzinfo=HKT)
    if t.minute:
        sys.exit(f"times are whole hours (HH:00), got {s!r}")
    return t


def window_lines(pid, start, until):
    """The regex lines for [start, until), one block per clock form."""
    out = []
    for suffix, tz in FORMS:
        hours = {}                       # local date -> hours of that date inside the window
        t = start.astimezone(tz)
        end = until.astimezone(tz)
        while t < end:
            hours.setdefault(t.date(), []).append(t.hour)
            t += timedelta(hours=1)
        esc = re.escape(suffix)
        full = [d for d, h in hours.items() if len(h) == 24]
        part = {d: h for d, h in hours.items() if len(h) < 24}
        lines = []
        for d, h in sorted(part.items()):
            hh = "|".join(f"{x:02d}" for x in h)
            lines.append((d, f'"~^{d.isoformat()}T({hh}):[0-9:]+{esc}$"'))
        months = {}
        for d in sorted(full):
            months.setdefault((d.year, d.month), []).append(d.day)
        for (y, m), days in months.items():
            dd = "|".join(f"{x:02d}" for x in days)
            lines.append((datetime(y, m, days[0]).date(), f'"~^{y}-{m:02d}-({dd})T[0-9:]+{esc}$"'))
        out += [l for _, l in sorted(lines)]
    return out


def cmd_window(pid, frm, until):
    if not ID_RE.match(pid):
        sys.exit(f"promo id {pid!r}: lowercase letters and digits, starting with a letter, max 20")
    start, end = hk(frm), hk(until)
    if end <= start:
        sys.exit("<until> must be after <from>")
    last = (end - timedelta(seconds=1)).strftime("%d %b %Y %H:%M:%S")
    print(f"    # window {pid}  {frm} -> {until}  (Hong Kong time; on through {last})")
    for line in window_lines(pid, start, end):
        print(f"    {line:<70} {pid};")


def read_table(conf):
    """(specs, lines) from the $offer_clock map: specs = [(id, start, until)], lines = [(regex, id)]."""
    text = Path(conf).read_text(encoding="utf-8")
    # the clock is $time_iso8601 on the server; the Docker check swaps in a request header
    m = re.search(r"map \$\w+ \$offer_clock \{(.*?)\n\}", text, re.S)
    if not m:
        sys.exit(f"{conf}: no 'map $time_iso8601 $offer_clock {{ ... }}' block")
    specs, lines = [], []
    for raw in m.group(1).splitlines():
        s = SPEC_RE.match(raw)
        if s:
            specs.append((s.group(1), hk(s.group(2)), hk(s.group(3))))
            continue
        l = LINE_RE.match(raw)
        if l:
            lines.append((re.compile(l.group(1)[1:]), l.group(2)))
    return specs, lines


def lookup(lines, clock):
    for rx, pid in lines:
        if rx.search(clock):
            return pid
    return ""


def cmd_verify(conf):
    specs, lines = read_table(conf)
    problems = []
    named = {pid for pid, _, _ in specs}
    for pid in sorted({pid for _, pid in lines} - named):
        problems.append(f"lines for {pid!r} have no '# window {pid} ...' line")
    for pid, _, _ in specs:
        if not ID_RE.match(pid):
            problems.append(f"promo id {pid!r} is not lowercase letters/digits")
    checks = 0
    for pid, start, until in specs:
        probes = []                                    # (moment, expected on?)
        t = start
        while t < until:                               # every hour inside
            probes.append((t, True))
            t += timedelta(hours=1)
        probes += [(start, True), (until - timedelta(seconds=1), True),
                   (start - timedelta(seconds=1), False), (until, False)]
        for k in range(1, 49):                         # two days either side, hourly
            probes += [(start - timedelta(hours=k), False), (until + timedelta(hours=k - 1), False)]
        for moment, want in probes:
            for suffix, tz in FORMS:
                clock = moment.astimezone(tz).strftime("%Y-%m-%dT%H:%M:%S") + suffix
                got = lookup(lines, clock)
                checks += 1
                if want and got != pid:
                    problems.append(f"{pid}: {clock} gives {got or 'no promo'!r}, expected {pid}")
                if not want and got == pid:
                    problems.append(f"{pid}: {clock} gives {pid}, expected off")
    for i, (a, a0, a1) in enumerate(specs):
        for b, b0, b1 in specs[i + 1:]:
            if a0 < b1 and b0 < a1:
                problems.append(f"windows overlap: {a} and {b}")
    for p in problems[:40]:
        print("FAIL", p)
    if problems:
        print(f"{len(problems)} problem(s) in {conf}")
        return 1
    print(f"OK  {len(specs)} window(s), {len(lines)} line(s), {checks} clock checks in {conf}")
    for pid, start, until in specs:
        print(f"    {pid:<8} {start:%Y-%m-%d %H:%M} -> {until:%Y-%m-%d %H:%M} HKT")
    return 0


def main(argv):
    if len(argv) == 5 and argv[1] == "window":
        cmd_window(argv[2], argv[3], argv[4])
        return 0
    if len(argv) in (2, 3) and argv[1] == "verify":
        return cmd_verify(argv[2] if len(argv) == 3 else CONF)
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
