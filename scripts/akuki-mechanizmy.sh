#!/usr/bin/env bash
# Panel mechanizmow Akukiego: przewidywania (M2), zaufanie domenowe (M4) i percepcja.
# Pobiera dane z VPS-a i otwiera strone lokalnie, tak jak scripts/akuki-tokeny.sh.
#
#   scripts/akuki-mechanizmy.sh                    pobiera dane i otwiera panel w przegladarce
#   scripts/akuki-mechanizmy.sh --bez-otwierania   tylko pobiera dane
#
# Strona (panel/mechanizmy.html) jest statyczna i laduje dane jako zwykly <script>,
# bo strona otwarta z file:// nie moze czytac innych plikow przez fetch.
#
# Zrodla na VPS-ie, tylko do odczytu:
#   - borg.db tenanta, otwarta w trybie ro: prediction_events (oczekiwania
#     i rozliczenia), social_trust_domains (posterior Beta na osobe i dziedzine),
#     social_profiles (skalar zaufania wyliczany z dziedzin) i entities (nazwy);
#   - pliki strumienia stream/*.jsonl: wpisy kind=perception, jeden na ture.
# Uwaga: w odroznieniu od panelu tokenow do data/mechanizmy/ trafia tez TRESC
# oczekiwan i rozliczen (bez niej pary nie da sie ocenic) oraz nazwy osob.
# data/ nie wchodzi do repozytorium; nie wysylaj tego pliku dalej.
set -euo pipefail

VPS_USER=ubuntu
VPS_ADDR=${AKUKI_VPS_ADDR:-100.124.237.35}
VPS_KEY=${AKUKI_VPS_KEY:-$HOME/.ssh/akuki_oci}

KATALOG=$(cd "$(dirname "$0")/.." && pwd)
CEL="$KATALOG/data/mechanizmy/dane.js"
mkdir -p "$(dirname "$CEL")"

# Pobranie do pliku tymczasowego i podmiana na koncu: przerwane polaczenie
# zostawia poprzednie dane, a nie pusty plik.
TYMCZASOWY=$(mktemp "$CEL.XXXXXX")
trap 'rm -f "$TYMCZASOWY"' EXIT

ssh -C -o BatchMode=yes -o ConnectTimeout=15 -i "$VPS_KEY" "$VPS_USER@$VPS_ADDR" \
  'sudo -n python3 -' > "$TYMCZASOWY" <<'PY'
import datetime
import glob
import json
import sqlite3
import sys

env = {}
with open("/etc/akuki/akuki.env") as f:
    for line in f:
        line = line.strip()
        if "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            env[key] = value

data_dir = env.get("BORG_DATA_DIR") or env.get("AKUKI_DATA_DIR") or "/var/lib/akuki/data/akuki"


def index(table, key):
    if key not in table:
        table[key] = len(table)
    return table[key]


# Names repeat on every row, so they are sent once and rows carry an index.
people = {}
db = sqlite3.connect(f"file:{data_dir}/borg.db?mode=ro", uri=True)
try:
    names = dict(db.execute("SELECT id, canonical_name FROM entities"))

    def person(entity_id):
        if entity_id is None:
            return None
        return index(people, names.get(entity_id, entity_id))

    # One row per logical prediction: the expectation joined with its
    # reconciliation, if any. prediction_id equals the expectation row's id.
    expectations, reconciliations = [], {}
    for pid, kind, ts, about, about_entity, content, error, turn in db.execute(
        "SELECT prediction_id, kind, created_ts, about, about_entity_id, content,"
        " error_magnitude, formed_turn_counter FROM prediction_events ORDER BY created_ts"
    ):
        if kind == "expectation":
            expectations.append((pid, ts, about, about_entity, content, turn))
        else:
            reconciliations[pid] = (ts, error, content)
    expectation_ids = {e[0] for e in expectations}
    orphans = sum(1 for pid in reconciliations if pid not in expectation_ids)
    predictions = []
    for pid, ts, about, about_entity, content, turn in expectations:
        rec = reconciliations.get(pid)
        predictions.append([
            ts,
            person(about_entity),
            about,
            content,
            rec[0] if rec else None,
            rec[1] if rec else None,
            rec[2] if rec else None,
            turn,
        ])

    trust_rows = db.execute(
        "SELECT entity_id, domain, alpha, beta, created_at, updated_at"
        " FROM social_trust_domains ORDER BY updated_at"
    ).fetchall()
    trust = [[person(r[0]), *r[1:]] for r in trust_rows]
    # The scalar trust is a projection of the domains, so only people with domains.
    with_domains = {r[0] for r in trust_rows}
    profiles = [
        [person(entity_id), value]
        for entity_id, value in db.execute("SELECT entity_id, trust FROM social_profiles")
        if entity_id in with_domains
    ]
finally:
    db.close()

# Perception: one stream entry per turn, written at turn opening.
modes, emotions, audiences = {}, {}, {}
perception, skipped = [], 0
for path in sorted(glob.glob(f"{data_dir}/stream/*.jsonl")):
    with open(path) as f:
        for line in f:
            if '"perception"' not in line:
                continue
            try:
                r = json.loads(line)
                if r.get("kind") != "perception":
                    continue
                p = r["content"]
                signal = p.get("affectiveSignal") or {}
                audience = r.get("audience") or "?"
                # Every Arena thread gets its own id; the panel only needs "Arena".
                if audience.startswith("botarena_thread:"):
                    audience = "arena"
                perception.append([
                    r["timestamp"],
                    index(modes, p.get("mode") or "?"),
                    index(audiences, audience),
                    signal.get("valence"),
                    signal.get("arousal"),
                    index(emotions, signal.get("dominant_emotion") or "?"),
                    1 if p.get("affectiveSignalDegraded") else 0,
                    len(p.get("entities") or []),
                    0 if p.get("temporalCue") is None else 1,
                ])
            except (ValueError, KeyError, TypeError, AttributeError):
                # A line still being appended when the file was read, or a malformed one.
                skipped += 1
perception.sort(key=lambda r: r[0])

out = {
    "pobrano": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    "osoby": list(people),
    "przewidywania": predictions,
    "rozliczeniaBezOczekiwania": orphans,
    "zaufanie": trust,
    "profile": profiles,
    "tryby": list(modes),
    "emocje": list(emotions),
    "odbiorcy": list(audiences),
    "percepcja": perception,
    "pominieteLinie": skipped,
}
print("window.AKUKI_MECHANIZMY = " + json.dumps(out, ensure_ascii=False, separators=(",", ":")) + ";")

# Terminal summary on stderr, so it does not land in dane.js.
resolved = [p for p in predictions if p[4] is not None]
scored = [p[5] for p in resolved if p[5] is not None]
mean = f"{sum(scored) / len(scored):.3f}" if scored else "-"
sys.stderr.write(
    f"przewidywania: {len(predictions)} (rozliczone {len(resolved)}, sredni blad {mean})\n"
    f"zaufanie: {len(trust)} dziedzin u {len(with_domains)} osob\n"
    f"percepcja: {len(perception)} tur\n"
)
PY

mv "$TYMCZASOWY" "$CEL"
trap - EXIT
echo "dane: $CEL ($(wc -c < "$CEL") B)"

if [ "${1:-}" != "--bez-otwierania" ]; then
  STRONA="$KATALOG/panel/mechanizmy.html"
  if command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$STRONA" >/dev/null 2>&1 &
  else
    echo "otworz w przegladarce: file://$STRONA"
  fi
fi
