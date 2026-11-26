#!/usr/bin/env bash
# TASK-062, faza 2: przelaczenie ukladu promptu finalizera na zywo. TO ZMIENIA TO, CO AKUKI
# WIDZI (kolejnosc i postac sekcji promptu odpowiedzi), wiec uruchamia sie dopiero po
# osobnej zgodzie Zosi na faze 2, nigdy razem z faza 0.
#
#   scripts/akuki-compact-przelacz.sh compact   wlacza uklad compact (cztery poziomy cache'u)
#   scripts/akuki-compact-przelacz.sh legacy    wylacznik: powrot do dotychczasowego ukladu
#
# W kalendarium zmian obie linie z godzina restartu.
set -euo pipefail
KEY="$HOME/.ssh/akuki_oci"
VPS=ubuntu@100.124.237.35

case "${1:-}" in
  compact|legacy) WARIANT=$1 ;;
  *) echo "uzycie: $0 compact|legacy" >&2; exit 2 ;;
esac

echo "== config: finalizerSurfaceVariant=$WARIANT"
ssh -o BatchMode=yes -i "$KEY" "$VPS" "sudo -n env WARIANT=$WARIANT bash -s" <<'REMOTE'
set -e
C=/var/lib/akuki/data/akuki/config.json
cp -a "$C" "$C.bak-$(date +%Y%m%d-%H%M)-wariant"
python3 - "$C" "$WARIANT" <<'PY'
import json, sys
p, wariant = sys.argv[1], sys.argv[2]
d = json.load(open(p))
delib = d.setdefault("deliberation", {})
# "legacy" to wartosc domyslna borga, wiec przy powrocie klucz znika zamiast zostac
# jawnie ustawiony: config wyglada wtedy tak samo jak przed eksperymentem.
if wariant == "legacy":
    delib.pop("finalizerSurfaceVariant", None)
else:
    delib["finalizerSurfaceVariant"] = wariant
json.dump(d, open(p, "w"), indent=2)
print(json.dumps(delib))
PY
chown akuki:akuki "$C"
REMOTE

echo "== restart"
"$(dirname "$0")/akuki-serwis.sh" restart
