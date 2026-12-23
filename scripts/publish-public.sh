#!/bin/bash
# Zet een gebouwde versie in de openbare repository kinsmencollective/typesetter-releases,
# waar de app naar updates zoekt.
#   scripts/publish-public.sh <tag> "<notities>" [pad naar de clone van typesetter-releases]
# De tag (bijv. v0.6.0-build.34) moet als release in de privé-repository staan.
# Resultaat: Typesetter.zip (altijd de nieuwste) en latest.json (versie, download-adres, notities).
set -euo pipefail
TAG="$1"
NOTES="${2:-}"
REPO="${3:-$(cd "$(dirname "$0")/../.." && pwd)/typesetter-releases}"
PRIVATE=kinsmencollective/typesetter
PUBLIC=kinsmencollective/typesetter-releases

VERSION=${TAG#v}; VERSION=${VERSION%%-*}
ASSET=$(gh api "repos/$PRIVATE/releases/tags/$TAG" --jq '.assets[] | select(.name | endswith(".zip")) | .id')
git -C "$REPO" pull -q --ff-only origin main
gh api -H "Accept: application/octet-stream" "repos/$PRIVATE/releases/assets/$ASSET" > "$REPO/Typesetter.zip"
test -s "$REPO/Typesetter.zip"
git -C "$REPO" add Typesetter.zip
git -C "$REPO" commit -q -m "Typesetter $VERSION"
SHA=$(git -C "$REPO" rev-parse HEAD)
python3 - "$REPO/latest.json" "$VERSION" "$TAG" "$SHA" "$NOTES" "$PUBLIC" <<'PY'
import json, sys
path, version, tag, sha, notes, repo = sys.argv[1:]
json.dump({"version": version, "tag": tag, "notes": notes,
           "url": f"https://raw.githubusercontent.com/{repo}/{sha}/Typesetter.zip"},
          open(path, "w"), ensure_ascii=False, indent=2)
open(path, "a").write("\n")
PY
git -C "$REPO" add latest.json
git -C "$REPO" commit -q -m "latest.json: $VERSION"
git -C "$REPO" push -q origin main
echo "gepubliceerd: $VERSION ($SHA)"
