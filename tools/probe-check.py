#!/usr/bin/env python3
"""Reads a page's --dump-dom from stdin, takes the probe's JSON (tools/page-probe.js) and checks it
against expectations given as key=value (used by tools/check-switch.sh):
  offer=<id|->  mode=<price_mode>  variant=<a|b>  strips=<comma list of shown strips>
  plans=<visible prices, comma>  buy=<value>  buy6=<value after picking 6樽>  six=<6樽 link value>
Always checked too: GA4 config, the begin_checkout tap, Meta's BuyTap and Clarity all carry the
same price_mode, and a buy button's visible HK$ price equals the basket value it reports."""
import html, json, re, sys

name, exp = sys.argv[1], dict(a.split("=", 1) for a in sys.argv[2:])
found = re.findall(r'<pre id="probe">(\{.*?\})</pre>', sys.stdin.read(), re.S)
if not found:
    print(f"    {name}: no probe output"); sys.exit(1)
d = json.loads(html.unescape(found[-1]))
errs = []
def want(label, got, expected):
    if str(got) != str(expected):
        errs.append(f"{label}: got {got!r}, want {expected!r}")
num = lambda s: re.sub(r"\D", "", s or "")

want("data-offer", d["offer"] or "-", exp["offer"])
mode = exp["mode"]
want("GA4 config price_mode", (d["config"] or {}).get("price_mode"), mode)
want("Clarity price_mode", d["clarity"], mode)
if "variant" in exp:
    want("GA4 config hmg_variant", (d["config"] or {}).get("hmg_variant"), exp["variant"])
shown = sorted(k for k, v in d["strips"].items() if v)
want("strips shown", ",".join(shown), exp.get("strips", ""))
if "plans" in exp:
    got = [num(p) for p in d["plans"]][:len(exp["plans"].split(","))]
    want("plan prices", ",".join(got), exp["plans"])
if "buy" in exp:
    want("buy value", d["buy"]["value"], exp["buy"])
for key in ("buy", "buy6"):
    b = d.get(key)
    if b and "HK$" in (b["text"] or ""):
        price = num(re.search(r"HK\$([\d,]+)", b["text"]).group(1))
        if price != b["value"]:
            errs.append(f"{key}: button shows HK${price} but reports {b['value']}")
if "buy6" in exp:
    want("buy value after 6樽", (d.get("buy6") or {}).get("value"), exp["buy6"])
    want("GA4 begin_checkout value", (d["ga"] or {}).get("value"), exp["buy6"])
    want("Meta BuyTap value", (d["fb"] or {}).get("value"), exp["buy6"])
if "six" in exp:
    want("6樽 link value", (d.get("six") or {}).get("value"), exp["six"])
if d["ga"]:
    want("GA4 begin_checkout price_mode", d["ga"]["price_mode"], mode)
if d["fb"]:
    want("Meta BuyTap price_mode", d["fb"]["price_mode"], mode)
for e in errs:
    print(f"    {name}: {e}")
if not errs:
    print(f"    {name}: offer={d['offer']} mode={mode} buy={d['buy']} buy6={d.get('buy6')} ga={d['ga']} fb={d['fb']}")
sys.exit(1 if errs else 0)
