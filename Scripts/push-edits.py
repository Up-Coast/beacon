#!/usr/bin/env python3
"""Push the owner's changes on the Beacon board to the GitHub issues.

The board is where the owner changes a report: its status, its flags, a move to
another column, a cancel. GitHub's page cannot hear the board, so this script
does it. It reads the board documents (saved with the ArtifactData tool's `list`
and `out_dir`), and for every report the owner has touched (`editedAt`) it makes
the issue say the same thing: the labels for the status and the flags, and open
or closed.

    python3 Scripts/push-edits.py --reports <dir> [--dry-run]

It is safe to run again: every step sets a state, it never toggles. It posts no
comments (the pickup comments when it acts on an approval or a cancel). It
never edits an issue the owner has not touched on the board. The owner's note
is written into the issue body under "Conversation on the Beacon board", with
who and when (Scripts/thread.py); a note is added once, and an edited note is
a new entry.

Which label each board status and flag means is in Scripts/labels.json, the
only list of labels Beacon allows (read through Scripts/labels.py). A flag the
list does not have is ignored: no label is ever made up. Done and Deployed close
the issue as completed; Closed: canceled as not planned; Closed: duplicate as a
duplicate; the other closed reasons as completed.
"""
import argparse
import glob
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import thread

import labels

MANAGED = labels.managed()


def gh(*args, check=True):
    return subprocess.run(["gh", *args], check=check, capture_output=True, text=True).stdout


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--reports", required=True)
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()

    done = {"checked": 0, "noted": 0, "labelled": 0, "closed": 0, "reopened": 0, "skipped": 0}
    made = {}  # repo -> labels created this run
    for f in sorted(glob.glob(os.path.join(a.reports, "*.json"))):
        d = json.load(open(f))
        repo = (d.get("app") or {}).get("repository")
        number = d.get("issueNumber")
        if not d.get("editedAt") or not repo or not number or d.get("hidden"):
            continue
        done["checked"] += 1
        # The owner's note goes into the issue body, with who and when, so the
        # ticket carries it where Beacon and later sessions read it.
        note = (d.get("ownerNote") or "").strip()
        if note:
            try:
                if thread.add(repo, number, "Abbey", "note", note, d.get("editedAt"), a.dry_run):
                    done["noted"] += 1
            except subprocess.CalledProcessError:
                done["skipped"] += 1
        status = d.get("duplicateOf") and "duplicate" or d.get("status")
        status_labels = labels.status_labels(status)
        if status_labels is None:
            done["skipped"] += 1
            continue
        want = set(status_labels) | {x for x in (labels.flag_label(f) for f in (d.get("flags") or [])) if x}
        try:
            cur = json.loads(gh("issue", "view", str(number), "--repo", repo, "--json", "labels,state"))
        except subprocess.CalledProcessError:
            done["skipped"] += 1
            continue
        have = {l["name"] for l in cur["labels"]}
        add = sorted(want - have)
        # The status and flag labels are the board's own, so a cleared flag loses its label.
        remove = sorted((have & MANAGED) - want)
        if add or remove:
            if not a.dry_run:
                for label in add:
                    if label not in made.setdefault(repo, set()):
                        gh("label", "create", label, "--repo", repo, "--color", labels.BY_NAME[label]["color"],
                           "--description", labels.BY_NAME[label]["description"], "--force", check=False)
                        made[repo].add(label)
                args = ["issue", "edit", str(number), "--repo", repo]
                for label in add:
                    args += ["--add-label", label]
                for label in remove:
                    args += ["--remove-label", label]
                gh(*args)
            done["labelled"] += 1
        closing = labels.close_reason(status)
        is_open = cur["state"].upper() == "OPEN"
        if closing and is_open:
            if not a.dry_run:
                gh("issue", "close", str(number), "--repo", repo, "--reason", closing)
            done["closed"] += 1
        elif not closing and not is_open:
            if not a.dry_run:
                gh("issue", "reopen", str(number), "--repo", repo)
            done["reopened"] += 1
    print(json.dumps(done))
    return 0


if __name__ == "__main__":
    sys.exit(main())
