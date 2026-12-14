#!/usr/bin/env bash
# Create Beacon's labels in a repository, from Scripts/labels.json (the only
# list of GitHub labels Beacon allows).
#
# Run once per repository that receives reports. Safe to re-run: existing
# labels are updated rather than duplicated. Needs the `gh` CLI, signed in
# with access to the repo.
#
#   ./Scripts/beacon-labels.sh your-org/your-app            create or update
#   ./Scripts/beacon-labels.sh your-org/your-app --prune    also delete every label not in the list
#
# `area:<id>` labels are created as reports arrive; they are the one prefix the
# list allows.

set -euo pipefail

REPO="${1:-}"
PRUNE="${2:-}"
if [ -z "$REPO" ]; then
  echo "usage: beacon-labels.sh <owner/repo> [--prune]" >&2
  exit 2
fi

HERE="$(dirname "$0")"

echo "Creating Beacon labels on $REPO"
while IFS=$'\t' read -r name color description; do
  gh label create "$name" --repo "$REPO" --color "$color" --description "$description" --force >/dev/null
  echo "  $name"
done < <(python3 "$HERE/labels.py")

if [ "$PRUNE" = "--prune" ]; then
  echo "Removing labels that are not in the list"
  while IFS= read -r name; do
    if ! python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import labels; sys.exit(0 if labels.allowed(sys.argv[2]) else 1)' "$HERE" "$name"; then
      gh label delete "$name" --repo "$REPO" --yes >/dev/null
      echo "  removed $name"
    fi
  done < <(gh label list --repo "$REPO" --limit 500 --json name --jq '.[].name')
fi

echo
echo "Done."
