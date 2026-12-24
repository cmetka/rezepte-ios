#!/usr/bin/env bash
#
# ci-activate.sh — einmaliger Anstoß von außen
#
# Zweck: Dieses Skript wird genutzt, sobald der eingesetzte Personal-Access-
# Token für `cmetka/rezepte-ios` mit Schreibrechten versehen wurde
# (GitHub › Settings › Developer settings › Fine-grained tokens:
# Repository access um `rezepte-ios` erweitern + Permissions
# „Contents: Read/Write“ und optional „Administration“).
#
# Ablauf:
#   1. Token wird ausschließlich im Speicher aus dem Origin-Remote des
#      vorhandenen ha-rezepte-Klons gelesen (niemals geloggt).
#   2. Commit + Push auf `main`  → löst den Build-Workflow aus.
#   3. Polling auf den Run, bis `completed` erreicht ist (max. 45 Min).
#   4. Bei Erfolg: Herunterladen des IPA-Artifacts nach ./download/.
#
# Nutzung:  ./ci-activate.sh [COMMIT_MSG]
set -euo pipefail

REF_REPO="${HA_REF_REPO:-/opt/data/cache/scratch/ha-rezepte}"
REMOTE_URL="$(git -C "$REF_REPO" remote get-url origin)"

TOKEN="$(printf '%s' "$REMOTE_URL" | sed -E 's|^https://x-access-token:||; s|@github\.com.*$||')"
if [ -z "$TOKEN" ]; then
  echo "Konnte keinen Token aus $REF_REPO/origin extrahieren." >&2
  exit 2
fi

cd "$(dirname "$0")"

git add -A
if ! git diff --cached --quiet; then
  git -c user.name='cmetka' -c user.email='126262978+cmetka@users.noreply.github.com' \
    commit -m "${1:-Automatisierter Rezepte-Commit}"
fi

PUSH_URL="https://${TOKEN}@github.com/cmetka/rezepte-ios.git"
echo ">> Push auf main ..."
git push "$PUSH_URL" main

# Letzten Run des Workflows abwarten
RUN_ID=""
for _ in $(seq 1 90); do
  sleep 30
  RUN_ID="$(curl -s -H "Authorization: Bearer $TOKEN" \
    -H 'Accept: application/vnd.github+json' \
    'https://api.github.com/repos/cmetka/rezepte-ios/actions/runs?per_page=1' |
    python3 -c 'import json,sys;r=json.load(sys.stdin)["workflow_runs"];print(r[0]["id"] if r else "")')"
  [ -n "$RUN_ID" ] && break
done
[ -z "$RUN_ID" ] && { echo "Kein Run erzeugt?" >&2; exit 3; }

echo ">> Warte auf Run $RUN_ID ..."
for _ in $(seq 1 90); do
  sleep 30
  STATUS="$(curl -s -H "Authorization: Bearer $TOKEN" \
    'https://api.github.com/repos/cmetka/rezepte-ios/actions/runs/'"$RUN_ID" |
    python3 -c 'import json,sys;r=json.load(sys.stdin);print(r["status"])')"
  echo "   Status: $STATUS"
  [ "$STATUS" = "completed" ] && break
done

RESULT="$(curl -s -H "Authorization: Bearer $TOKEN" \
  'https://api.github.com/repos/cmetka/rezepte-ios/actions/runs/'"$RUN_ID" |
  python3 -c 'import json,sys;print(json.load(sys.stdin)["conclusion"])')"
echo ">> Run-Konklusion: $RESULT"

if [ "$RESULT" = "success" ]; then
  ART="$(curl -s -H "Authorization: Bearer $TOKEN" \
    'https://api.github.com/repos/cmetka/rezepte-ios/actions/runs/'"$RUN_ID"'/artifacts' |
    python3 -c 'import json,sys;a=json.load(sys.stdin)["artifacts"][0];print(a["archive_download_url"])')"
  mkdir -p download
  curl -sL -H "Authorization: Bearer $TOKEN" -o download/artifact.zip "$ART"
  unzip -o download/artifact.zip -d download/
  echo ">> IPA: $(ls download/*.ipa)"
  echo ">> MD5: $(md5 -q download/*.ipa)"
else
  curl -s -H "Authorization: Bearer $TOKEN" \
    'https://api.github.com/repos/cmetka/rezepte-ios/actions/runs/'"$RUN_ID"'&per_page=1/jobs' |
    python3 -c 'import json,sys;print([(s["name"],s["conclusion"]) for s in json.load(sys.stdin)["jobs"]])'
  exit 1
fi
