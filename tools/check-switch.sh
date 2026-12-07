#!/usr/bin/env bash
# End-to-end check of the offer switch in Docker. A dev tool on the Mac (.dockerignore keeps tools/
# out of the image). Tests COMMITTED code: commit first.
#
#   tools/check-switch.sh [ref] [base-ref]
#     ref       what to test (default HEAD); built exactly as Coolify builds it, from `git archive`
#     base-ref  optional: the live commit (e.g. origin/main). Its pages are served side by side and
#               the HTML diff is printed, to show what changes for a visitor when no promo runs.
#   KEEP=1 tools/check-switch.sh ...  leaves the containers up for a look in a browser (the script
#     prints the URLs and the preview tokens); stop them with: docker rm -f offers-prod offers-test offers-base
#
# What it runs:
#   prod  the production image, real clock: today's pages, the A/B split, the 404s, no preview.
#   test  the same files plus test-only edits that never reach the repo: the clock is read from an
#         X-Test-Clock header instead of the server's clock, three random preview tokens, and a
#         dummy promo "zz9" (1 Jan 2030, HK time) added the way a real promo is added, as content
#         only: its window, its strip in the offer slot, a price pair on screen 1, an offers entry
#         in hmg2.js, its CSS lines. It proves a new promo needs no code change.
set -euo pipefail

REF=${1:-HEAD}
BASE=${2:-}
ROOT=$(git rev-parse --show-toplevel)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/offers-check.XXXXXX")
TOK=$(python3 -c 'import secrets; print(secrets.token_hex(8))')   # random, this run only
P_PROD=18091; P_TEST=18092; P_BASE=18093
FAIL=0; PASS=0

cleanup() {
  if [ "${KEEP:-0}" != 1 ]; then
    docker rm -f offers-prod offers-test offers-base >/dev/null 2>&1 || true
    docker rmi -f offers-prod:check offers-test:check offers-base:check >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

ok()  { PASS=$((PASS + 1)); printf '  ok    %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; }
# the <html ...> tag a page is served with
html_tag() { curl -s "${@:2}" "$1" | grep -o '<html[^>]*>' | head -1; }
# expect_offer <url> <expected promo or ""> [curl args...]
expect_offer() {
  local url=$1 want=$2; shift 2
  local tag; tag=$(html_tag "$url" "$@")
  local want_tag='<html lang="zh-Hant-HK" dir="ltr">'
  [ -n "$want" ] && want_tag="<html lang=\"zh-Hant-HK\" dir=\"ltr\" data-offer=\"$want\">"
  if [ "$tag" = "$want_tag" ]; then ok "${want:-no promo}  $url $*"; else bad "$url $* -> $tag (want ${want:-no promo})"; fi
}

echo "== build from git archive $REF ($(git rev-parse --short "$REF"))"
mkdir -p "$WORK/prod" "$WORK/test"
git -C "$ROOT" archive "$REF" | tar -x -C "$WORK/prod"
git -C "$ROOT" archive "$REF" | tar -x -C "$WORK/test"
python3 "$WORK/prod/tools/offers.py" verify "$WORK/prod/nginx-offers.conf"

# --- test-only edits (never committed) ---
python3 - "$WORK/test" "$TOK" <<'PY'
import subprocess, sys
from pathlib import Path
root, tok = Path(sys.argv[1]), sys.argv[2]
def edit(rel, old, new, count=1):
    p = root / rel
    s = p.read_text(encoding="utf-8")
    assert s.count(old) == count, f"{rel}: expected {count}x {old[:60]!r}, found {s.count(old)}"
    p.write_text(s.replace(old, new), encoding="utf-8")
conf = "nginx-offers.conf"
# the clock comes from a request header, so any moment can be asked for
edit(conf, "map $time_iso8601 $offer_clock {", "map $http_x_test_clock $offer_clock {")
# random preview tokens
edit(conf, "map $arg_offer $offer_preview {\n    default \"\";\n",
     "map $arg_offer $offer_preview {\n    default \"\";\n"
     f"    {tok}d11  d11;\n    {tok}zz9  zz9;\n    {tok}off  none;\n")
# a dummy promo, added the way a real one is: its window, made by the tool
block = subprocess.run([sys.executable, str(root / "tools/offers.py"), "window", "zz9",
                        "2030-01-01 00:00", "2030-01-02 00:00"], capture_output=True, text=True, check=True).stdout
edit(conf, "    # next promo:", block + "\n    # next promo:")
# its strip in the offer slot, screen 1 of version A
edit("promo/hmg/index.html", '          <div class="d11-coupon" hidden>',
     '          <div class="zz9-strip" hidden><b>ZZ9 TEST</b> 測試優惠 · 6樽 HK$2,999</div>\n'
     '          <div class="d11-coupon" hidden>')
# a price pair on screen 1 (6樽) and the pack's offers entry in hmg2.js
edit("promo/hmg/index.html",
     '<b><span class="d11-n">HK$3,000</span><span class="d11-y" hidden>HK$2,778</span></b>',
     '<b><span class="d11-n zz9-n">HK$3,000</span><span class="d11-y" hidden>HK$2,778</span><span class="zz9-y" hidden>HK$2,999</span></b>',
     count=2)
edit("promo/hmg/hmg2.js",
     "             d11: { value: 2778, label: '購買完整療程 · HK$2,778', price: 'HK$2,778 · 每日 HK$15.4' } } },",
     "             d11: { value: 2778, label: '購買完整療程 · HK$2,778', price: 'HK$2,778 · 每日 HK$15.4' },\n"
     "             zz9: { value: 2999, label: '購買完整療程 · HK$2,999', price: 'HK$2,999 · ZZ9' } } },")
# its CSS lines (a real promo keeps them in css/<id>.css), on both versions: /promo/hmg/ serves
# A and B, and hmg2.js gives both the promo's basket value
for page in ("promo/hmg/index.html", "promo/hmg/b.html"):
    edit(page, "</head>",
         '<style>html[data-offer="zz9"] .zz9-n{display:none} html[data-offer="zz9"] .zz9-y[hidden]{display:inline}'
         ' html[data-offer="zz9"] .zz9-strip[hidden]{display:block;margin:0 0 16px;padding:10px 14px;border-radius:8px;'
         'background:#1B6B63;color:#fff;font-weight:700}</style>\n</head>')
# trackers off in the test image: the scripts load nothing, so a test visit in any browser never
# reaches the real GA4 / Meta / Clarity reports (their inline stubs still record every call)
for page in ("index.html", "imuglo/index.html", "tiger-milk-king/index.html", "promo/hmg/index.html", "promo/hmg/b.html"):
    edit(page, 'src="https://www.googletagmanager.com/gtag/js?id=G-GYFB8NWCDH"', 'src="data:text/javascript,"')
    edit(page, "'https://connect.facebook.net/en_US/fbevents.js'", "'data:text/javascript,'")
    edit(page, 't.src="https://www.clarity.ms/tag/"+i;', 't.src="data:text/javascript,//"+i;')
# the page probe (tools/page-probe.js) on the five switched pages, test image only
probe = (root / "tools/page-probe.js").read_text(encoding="utf-8")
for page in ("index.html", "imuglo/index.html", "tiger-milk-king/index.html", "promo/hmg/index.html", "promo/hmg/b.html"):
    edit(page, "</body>", "<script>\n" + probe + "</script>\n</body>")
PY
python3 "$WORK/test/tools/offers.py" verify "$WORK/test/nginx-offers.conf" | head -1

echo "== docker build + nginx -t"
docker build -q -t offers-prod:check "$WORK/prod" >/dev/null
docker build -q -t offers-test:check "$WORK/test" >/dev/null
for img in offers-prod offers-test; do
  if out=$(docker run --rm "$img:check" nginx -t 2>&1); then ok "$img: $(echo "$out" | tail -1)"; else bad "$img nginx -t: $out"; fi
done
docker rm -f offers-prod offers-test offers-base >/dev/null 2>&1 || true
docker run -d --name offers-prod -p 127.0.0.1:$P_PROD:80 offers-prod:check >/dev/null
docker run -d --name offers-test -p 127.0.0.1:$P_TEST:80 offers-test:check >/dev/null
if [ -n "$BASE" ]; then
  mkdir -p "$WORK/base"
  git -C "$ROOT" archive "$BASE" | tar -x -C "$WORK/base"
  docker build -q -t offers-base:check "$WORK/base" >/dev/null
  docker run -d --name offers-base -p 127.0.0.1:$P_BASE:80 offers-base:check >/dev/null
fi
sleep 1
PR=http://127.0.0.1:$P_PROD; TE=http://127.0.0.1:$P_TEST
BRAND="/ /index.html /imuglo/ /tiger-milk-king/"
PROMO_A="/promo/hmg/index.html"

echo "== prod, real clock ($(date -u +%FT%TZ)): no promo anywhere, today's pages"
for p in $BRAND $PROMO_A; do expect_offer "$PR$p" ""; done
expect_offer "$PR/promo/hmg/" "" -H "Cookie: hmgv=a"
expect_offer "$PR/promo/hmg/" "" -H "Cookie: hmgv=b"
expect_offer "$PR/promo/hmg/?offer=${TOK}d11" "" -H "Cookie: hmgv=a"
expect_offer "$PR/?offer=none" ""

echo "== prod: the A/B split and cookie, unchanged"
v=$(curl -s -H "Cookie: hmgv=a" "$PR/promo/hmg/" | grep -o 'name="hmg-variant" content="[ab]"' | grep -o '[ab]"$')
[ "$v" = 'a"' ] && ok "hmgv=a serves version a" || bad "hmgv=a serves $v"
v=$(curl -s -H "Cookie: hmgv=b" "$PR/promo/hmg/" | grep -o 'name="hmg-variant" content="[ab]"' | grep -o '[ab]"$')
[ "$v" = 'b"' ] && ok "hmgv=b serves version b" || bad "hmgv=b serves $v"
v=$(curl -s "$PR/promo/hmg/?v=b" | grep -o 'name="hmg-variant" content="[ab]"' | grep -o '[ab]"$')
[ "$v" = 'b"' ] && ok "?v=b serves version b" || bad "?v=b serves $v"
c=$(curl -sI "$PR/promo/hmg/" | tr -d '\r' | grep -i '^set-cookie: hmgv=' || true)
echo "$c" | grep -q 'hmgv=[ab]; Path=/promo/hmg/; Max-Age=2592000; SameSite=Lax; Secure' && ok "new visitor gets the 30-day hmgv cookie" || bad "cookie: $c"
n=0; for i in $(seq 1 40); do v=$(curl -s "$PR/promo/hmg/" | grep -o 'content="[ab]"' | head -1); [ "$v" = 'content="a"' ] && n=$((n+1)); done
[ $n -gt 5 ] && [ $n -lt 35 ] && ok "40 new visitors: $n got a, $((40-n)) got b" || bad "split looks off: $n of 40 got a"
l=$(curl -sI "$PR/promo/hmg/b.html?utm_source=x" | tr -d '\r' | grep -i '^location:' || true)
[ "$l" = "Location: /promo/hmg/?v=b&utm_source=x" ] && ok "b.html -> /promo/hmg/?v=b, tags kept" || bad "b.html redirect: $l"

echo "== prod: build files and tools are never served"
for p in /Dockerfile /nginx.conf /nginx-offers.conf /offers.conf /nginx-d11.conf /d11.conf; do
  s=$(curl -s -o /dev/null -w '%{http_code}' "$PR$p"); [ "$s" = 404 ] && ok "404 $p" || bad "$p -> $s"
done
if curl -s "$PR/tools/offers.py" | grep -q 'def main'; then bad "/tools/offers.py is served"; else ok "/tools/offers.py not in the image"; fi
docker exec offers-prod sh -c 'test ! -e /usr/share/nginx/html/tools && test ! -e /usr/share/nginx/html/nginx-offers.conf && test -f /etc/nginx/offers.conf' \
  && ok "web root holds no tools/ or offers file; /etc/nginx/offers.conf in place" || bad "image layout"

echo "== test image: 雙11's own dates still reproduce (both clock forms)"
for t in "2026-10-25T15:59:59+00:00|" "2026-10-25T16:00:00+00:00|d11" "2026-11-05T12:00:00+00:00|d11" \
         "2026-11-16T15:59:59+00:00|d11" "2026-11-16T16:00:00+00:00|" \
         "2026-10-25T23:59:59+08:00|" "2026-10-26T00:00:00+08:00|d11" "2026-11-16T23:59:59+08:00|d11" "2026-11-17T00:00:00+08:00|" \
         "2026-12-07T04:00:00+00:00|"; do
  clock=${t%|*}; want=${t#*|}
  expect_offer "$TE/promo/hmg/" "$want" -H "Cookie: hmgv=a" -H "X-Test-Clock: $clock"
  expect_offer "$TE/promo/hmg/" "$want" -H "Cookie: hmgv=b" -H "X-Test-Clock: $clock"
  for p in $BRAND $PROMO_A; do expect_offer "$TE$p" "$want" -H "X-Test-Clock: $clock"; done
done

echo "== test image: dummy promo zz9 (1 Jan 2030 HKT): /promo/hmg/ only, brand pages untouched"
for t in "2029-12-31T15:59:59+00:00|" "2029-12-31T16:00:00+00:00|zz9" "2030-01-01T15:59:59+00:00|zz9" "2030-01-01T16:00:00+00:00|" \
         "2030-01-01T00:00:00+08:00|zz9" "2030-01-01T23:59:59+08:00|zz9" "2030-01-02T00:00:00+08:00|"; do
  clock=${t%|*}; want=${t#*|}
  expect_offer "$TE/promo/hmg/" "$want" -H "Cookie: hmgv=a" -H "X-Test-Clock: $clock"
  expect_offer "$TE$PROMO_A" "$want" -H "X-Test-Clock: $clock"
  for p in $BRAND; do expect_offer "$TE$p" "" -H "X-Test-Clock: $clock"; done
done

echo "== test image: preview forced on / forced off / wrong token"
expect_offer "$TE/promo/hmg/?offer=${TOK}d11" "d11" -H "Cookie: hmgv=a"
expect_offer "$TE/?offer=${TOK}d11" "d11"
expect_offer "$TE/promo/hmg/?offer=${TOK}zz9&utm_source=fb" "zz9" -H "Cookie: hmgv=a"
expect_offer "$TE/imuglo/?offer=${TOK}zz9" ""
expect_offer "$TE/promo/hmg/?offer=${TOK}off" "" -H "Cookie: hmgv=a" -H "X-Test-Clock: 2026-11-01T00:00:00+08:00"
expect_offer "$TE/?offer=${TOK}off" "" -H "X-Test-Clock: 2026-11-01T00:00:00+08:00"
expect_offer "$TE/promo/hmg/?offer=wrong" "d11" -H "Cookie: hmgv=a" -H "X-Test-Clock: 2026-11-01T00:00:00+08:00"
expect_offer "$TE/promo/hmg/?offer=d11" "" -H "Cookie: hmgv=a"
expect_offer "$TE/promo/hmg/?offer=zz9" "" -H "Cookie: hmgv=a"

echo "== caching headers on the switched pages, unchanged"
h=$(curl -sI -H "Cookie: hmgv=a" "$PR/promo/hmg/" | tr -d '\r')
echo "$h" | grep -qi '^cache-control: private, no-store' && echo "$h" | grep -qi '^vary: cookie' && ! echo "$h" | grep -qi '^etag' \
  && ok "/promo/hmg/: private, no-store, Vary: Cookie, no ETag" || bad "/promo/hmg/ headers"
h=$(curl -sI "$PR/" | tr -d '\r')
echo "$h" | grep -qi '^cache-control: no-cache' && ! echo "$h" | grep -qi '^etag' && ok "/: no-cache, no ETag" || bad "/ headers"

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
SHOTS=${SHOTS:-$WORK/shots}
if [ -x "$CHROME" ]; then
  mkdir -p "$SHOTS"
  # GA4, Meta and Clarity never load (their hosts don't resolve), so no test visit reaches the
  # real reports; the pages' inline stubs still record every call for the probe
  CHROME_ARGS=(--headless=new --disable-gpu --hide-scrollbars --no-first-run --window-size=375,812
    "--user-data-dir=$WORK/chrome" --virtual-time-budget=9000
    "--host-resolver-rules=MAP www.googletagmanager.com ~NOTFOUND, MAP *.google-analytics.com ~NOTFOUND, MAP connect.facebook.net ~NOTFOUND, MAP www.facebook.com ~NOTFOUND, MAP *.clarity.ms ~NOTFOUND")
  dom()  { "$CHROME" "${CHROME_ARGS[@]}" --dump-dom "$1" 2>/dev/null; }
  shot() { "$CHROME" "${CHROME_ARGS[@]}" "--screenshot=$SHOTS/$2.png" "$1" >/dev/null 2>&1 || true; }
  # probe <name> <url> <expected promo or -> <expected price_mode> <expectations...>
  probe() {
    local name=$1 url=$2; shift 2
    if dom "$url" | python3 "$WORK/prod/tools/probe-check.py" "$name" "$@"; then ok "page $name"; else bad "page $name"; fi
  }
  echo "== pages in headless Chrome (500 px wide, its narrowest; test image; trackers off)"
  TA=$TE/promo/hmg/index.html; TB="$TE/promo/hmg/?v=b"
  probe "A no promo"   "$TA"                       offer=- mode=normal  variant=a strips=  plans=3000,1650,700 buy=1650 buy6=3000 six=3000
  probe "A 雙11"       "$TA?offer=${TOK}d11"       offer=d11 mode=d11   variant=a strips=d11 plans=2778,1539,700 buy=1539 buy6=2778 six=2778
  probe "A zz9"        "$TA?offer=${TOK}zz9"       offer=zz9 mode=zz9   variant=a strips=zz9 plans=2999,1650,700 buy=1650 buy6=2999 six=3000
  probe "A forced off" "$TA?offer=${TOK}off"       offer=- mode=normal  variant=a strips=  plans=3000,1650,700 buy=1650 buy6=3000
  probe "B no promo"   "$TB"                       offer=- mode=normal  variant=b strips=  buy=1650 buy6=3000
  probe "B 雙11"       "$TB&offer=${TOK}d11"       offer=d11 mode=d11   variant=b strips=d11 buy=1539 buy6=2778
  probe "B zz9"        "$TB&offer=${TOK}zz9"       offer=zz9 mode=zz9   variant=b strips= buy=1650 buy6=2999
  probe "home no promo" "$TE/"                     offer=- mode=normal  strips= plans=700,1650,3000 buy=1650
  probe "home 雙11"    "$TE/?offer=${TOK}d11"      offer=d11 mode=d11   strips=d11bar plans=700,1539,2778 buy=1539
  probe "home zz9"     "$TE/?offer=${TOK}zz9"      offer=- mode=normal  strips= plans=700,1650,3000 buy=1650
  probe "imuglo 雙11"  "$TE/imuglo/?offer=${TOK}d11" offer=d11 mode=d11 strips=d11bar plans=700,1539,2778 buy=1539
  probe "TML no promo" "$TE/tiger-milk-king/"      offer=- mode=normal  strips= plans=700,1650,3000 buy=1650
  # headless Chrome lays out at 500 px at the least, so these pictures are for spotting a
  # difference, not the 375 px phone check (do that in a browser's phone view on the test image)
  shot "$PR/promo/hmg/index.html" a-prod-today
  shot "$TA?offer=${TOK}d11" a-test-d11
  shot "$TA?offer=${TOK}zz9" a-test-zz9
  shot "$PR/" home-prod-today
  shot "$TE/?offer=${TOK}d11" home-test-d11
  if [ -n "$BASE" ]; then
    BA=http://127.0.0.1:$P_BASE
    shot "$BA/promo/hmg/index.html" a-base-today
    shot "$BA/" home-base-today
    echo "== rendered pages after their scripts ran, $BASE vs $REF (no promo): differing lines"
    for p in /promo/hmg/index.html "/promo/hmg/?v=b" / /imuglo/ /tiger-milk-king/; do
      # one Chrome at a time: two at once on the same profile folder leave one dump empty
      dom "$BA$p" | perl -pe 's/></>\n</g' > "$WORK/base.dom"
      dom "$PR$p" | perl -pe 's/></>\n</g' > "$WORK/prod.dom"
      if [ ! -s "$WORK/base.dom" ] || [ ! -s "$WORK/prod.dom" ]; then bad "empty page dump for $p"; continue; fi
      d=$(diff "$WORK/base.dom" "$WORK/prod.dom" || true)
      echo "--- $p: $(echo "$d" | grep -c '^[<>]') line(s) of $(wc -l < "$WORK/prod.dom")"
      echo "$d" | grep '^[<>]' | cut -c1-170
    done
  fi
  echo "   screenshots: $SHOTS"
fi

if [ -n "$BASE" ]; then
  echo "== what a visitor gets today: served HTML, $BASE vs $REF (no promo)"
  BA=http://127.0.0.1:$P_BASE
  for p in / /imuglo/ /tiger-milk-king/ /promo/hmg/index.html "/promo/hmg/?v=b"; do
    d=$(diff <(curl -s "$BA$p") <(curl -s "$PR$p") || true)
    echo "--- $p: $(echo "$d" | grep -c '^[<>]') changed line(s)"
    echo "$d" | grep '^[<>]' | cut -c1-170
  done
fi

echo
echo "== $PASS ok, $FAIL failed"
if [ "${KEEP:-0}" = 1 ]; then
  echo "Containers left up: prod $PR  test $TE${BASE:+  base http://127.0.0.1:$P_BASE}"
  echo "Preview tokens (test image only): ?offer=${TOK}d11  ?offer=${TOK}zz9  ?offer=${TOK}off"
fi
[ $FAIL = 0 ]
