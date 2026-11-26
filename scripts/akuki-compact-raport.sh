#!/usr/bin/env bash
# TASK-062, faza 0: liczby z zapisanych kontekstow finalizera, bez tresci.
#
#   scripts/akuki-compact-raport.sh
#
# Na VPS-ie, tylko odczyt: kopiuje plik zapisu do katalogu tymczasowego (zeby liczyc na
# zamrozonej kopii, a nie na pliku, do ktorego usluga wlasnie dopisuje), liczy i kasuje
# kopie. Na laptop, do data/experiments/compact/, trafiaja:
#   - <czas>-pary.jsonl: jedna linia na pare kolejnych wywolan tej samej sciezki (S1 albo
#     S2): odstep w sekundach, dlugosci blokow w obu ukladach, wspolny prefiks kazdego
#     bloku compact i to, ktory poziom cache'u by trafil;
#   - <czas>-sekcje.txt: borgowy finalizer:cache-report --same-session, czyli ktora
#     sekcja (po nazwie znacznika) zmienila sie miedzy wywolaniami.
# Zadna linia nie zawiera tekstu promptu.
set -euo pipefail
KEY="$HOME/.ssh/akuki_oci"
VPS=ubuntu@100.124.237.35
KATALOG=$(cd "$(dirname "$0")/.." && pwd)
CEL="$KATALOG/data/experiments/compact"
CZAS=$(date +%Y%m%d-%H%M)
mkdir -p "$CEL"

ssh -o BatchMode=yes -i "$KEY" "$VPS" 'sudo -n bash -s' > "$CEL/$CZAS-pary.jsonl" <<'REMOTE'
set -e
ZRODLO=/var/lib/akuki/data/akuki/captures/finalizer-contexts.jsonl
[ -s "$ZRODLO" ] || { echo "brak zapisow w $ZRODLO" >&2; exit 1; }
KOPIA=$(mktemp -d /var/lib/akuki/compact-raport.XXXXXX)
trap 'rm -rf "$KOPIA"' EXIT
cp "$ZRODLO" "$KOPIA/f.jsonl"
chown -R akuki:akuki "$KOPIA"
python3 - "$KOPIA/f.jsonl" <<'PY'
import json, sys

# Poziomy compact w kolejnosci blokow i ich TTL (docs/finalizer-cache-tiers.md w borgu).
COMPACT_TTL = [3600, 3600, 300, 300]
# Legacy u Akukiego: blok 0 statyczny z ttl 1h, blok 1 bez cache'u
# (finalizerDynamicPromptCacheEnabled=false od 2026-09-29, TASK-043).
LEGACY_TTL = [3600]

def bloki(surface):
    s = surface["system"]
    if isinstance(s, str):
        return [s]
    return [b["text"] for b in s]

def wspolny_prefiks(a, b):
    a, b = a.encode(), b.encode()
    n = min(len(a), len(b))
    i = 0
    while i < n and a[i] == b[i]:
        i += 1
    return i

def trafienie(prev, cur, ttl, odstep):
    """Ile znakow przeczytaloby sie z cache'u: najglebszy breakpoint, do ktorego caly
    prefiks jest identyczny i ktorego wpis jeszcze zyje. Odczyt odnawia TTL, wiec liczy
    sie odstep od poprzedniego wywolania, nie od zapisu."""
    znaki, poziom = 0, -1
    for k, t in enumerate(ttl):
        if k >= len(prev) or k >= len(cur) or prev[k] != cur[k] or odstep > t:
            break
        znaki += len(cur[k])
        poziom = k
    return poziom, znaki

ostatnie = {}
for line in open(sys.argv[1]):
    r = json.loads(line)
    sc = r["surfaces"]
    leg, com = bloki(sc["legacy"]), bloki(sc["compact"])
    klucz = r["path"]
    rek = {
        "capture_id": r["capture_id"],
        "captured_at": r["captured_at"],
        "session": r["session_id"][-6:],
        "path": r["path"],
        "attempt": r["attempt_kind"],
        "origin": r.get("turn_origin"),
        "live": r["live_surface_variant"],
        "legacy_chars": [len(b) for b in leg],
        "compact_chars": [len(b) for b in com],
    }
    p = ostatnie.get(klucz)
    if p is not None:
        odstep = (r["captured_at"] - p["captured_at"]) / 1000
        rek["odstep_s"] = round(odstep, 1)
        rek["compact_prefiks_bajty"] = [
            wspolny_prefiks(a, b) for a, b in zip(p["com"], com)
        ]
        rek["compact_trafienie"] = trafienie(p["com"], com, COMPACT_TTL, odstep)
        rek["legacy_trafienie"] = trafienie(p["leg"], leg, LEGACY_TTL, odstep)
    ostatnie[klucz] = {"captured_at": r["captured_at"], "com": com, "leg": leg}
    print(json.dumps(rek))
PY
REMOTE

ssh -o BatchMode=yes -i "$KEY" "$VPS" 'sudo -n bash -s' > "$CEL/$CZAS-sekcje.txt" <<'REMOTE'
set -e
ZRODLO=/var/lib/akuki/data/akuki/captures/finalizer-contexts.jsonl
KOPIA=$(mktemp -d /var/lib/akuki/compact-raport.XXXXXX)
trap 'rm -rf "$KOPIA"' EXIT
cp "$ZRODLO" "$KOPIA/f.jsonl"
chown -R akuki:akuki "$KOPIA"
cd /opt/akuki/app
sudo -u akuki -H npm run --silent finalizer:cache-report -- "$KOPIA/f.jsonl" --same-session
REMOTE

echo "zapisane:"
wc -l "$CEL/$CZAS-pary.jsonl"
ls -la "$CEL/$CZAS-sekcje.txt"
