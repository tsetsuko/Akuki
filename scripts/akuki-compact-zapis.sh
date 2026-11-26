#!/usr/bin/env bash
# TASK-062, faza 0: zapis kontekstow finalizera, zeby policzyc cache wariantu compact
# bez zmiany tego, co Akuki widzi.
#
#   scripts/akuki-compact-zapis.sh            wlacza zapis (kazda tura), restart uslugi
#   scripts/akuki-compact-zapis.sh --wylacz   wylacza zapis, restart uslugi; pliki zostaja
#
# Co robi zapis: przy kazdym wywolaniu finalizera borg sklada prompt DWA razy, w ukladzie
# legacy (ten idzie do modelu, jak dotad) i compact (tylko do pliku), i dopisuje oba do
# <tenant>/captures/finalizer-contexts.jsonl. Model dostaje dokladnie ten sam prompt co
# bez zapisu, wiec w kalendarium to jest zmiana "(tylko pomiar)".
#
# Uwaga: plik zawiera PELNE prompty, czyli tresc rozmow i pamieci. Lezy obok borg.db,
# w tym samym katalogu tenanta i z tymi samymi prawami, i nie jest pobierany na laptopa.
# Raport (akuki-compact-raport.sh) wyciaga z niego same liczby.
set -euo pipefail
KEY="$HOME/.ssh/akuki_oci"
VPS=ubuntu@100.124.237.35

if [ "${1:-}" = "--wylacz" ]; then
  RATE=0
elif [ -z "${1:-}" ]; then
  RATE=1
else
  echo "uzycie: $0 [--wylacz]" >&2
  exit 2
fi

echo "== config: finalizerContextCaptureSampleRate=$RATE"
ssh -o BatchMode=yes -i "$KEY" "$VPS" "sudo -n env RATE=$RATE bash -s" <<'REMOTE'
set -e
C=/var/lib/akuki/data/akuki/config.json
cp -a "$C" "$C.bak-$(date +%Y%m%d-%H%M)-capture"
python3 - "$C" "$RATE" <<'PY'
import json, sys
p, rate = sys.argv[1], float(sys.argv[2])
d = json.load(open(p))
delib = d.setdefault("deliberation", {})
delib["finalizerContextCaptureSampleRate"] = rate
# 300 MB na plik, potem rotacja wedlug contextCaptureRotationKeep. Jeden zapis to oba
# uklady promptu plus kopia zadania, na oko 2-3 MB (szacunek z dlugosci promptu, nie
# pomiar), wiec plik miesci okolo 100 wywolan finalizera.
delib["finalizerContextCaptureMaxFileBytes"] = 300 * 1024 * 1024
json.dump(d, open(p, "w"), indent=2)
print(json.dumps(delib))
PY
chown akuki:akuki "$C"
REMOTE

echo "== restart"
"$(dirname "$0")/akuki-serwis.sh" restart
