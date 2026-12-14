#!/usr/bin/env python3
"""Read Scripts/labels.json, the only list of GitHub labels Beacon allows.

Every Beacon script imports this module instead of naming labels itself.

    python3 Scripts/labels.py            print "name<TAB>color<TAB>description" per label
"""
import json
import os
import sys

PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "labels.json")


def load(path=PATH):
    with open(path) as fh:
        return json.load(fh)


LIST = load()
LABELS = LIST["labels"]
BY_NAME = {l["name"]: l for l in LABELS}
PREFIXES = LIST.get("prefixes", [])


def group(name):
    return [l for l in LABELS if l["group"] == name]


def allowed(name):
    return name in BY_NAME or any(name.startswith(p["prefix"]) and len(name) > len(p["prefix"]) for p in PREFIXES)


def agent_may_set(name):
    if name in BY_NAME:
        return BY_NAME[name]["agent"]
    return any(name.startswith(p["prefix"]) and p.get("agent") for p in PREFIXES)


def flags():
    return group("flag")


def flag_label(board_word):
    """The label for a flag as the board words it; None for a word Beacon does not have."""
    for f in flags():
        if f["board"] == board_word:
            return f["name"]
    if board_word == "Confusing to users":  # old data: the flag is gone, its meaning is the owner's decision
        return "needs-human"
    return None


def status_labels(status):
    """The labels a board status carries (none for Inbox). None for an unknown status."""
    if status in ("new", "filed"):
        return []
    for l in LABELS:
        if status in l.get("boardStatus", ()):
            if l["group"] == "flag":  # an old status that is now a flag: To Triage plus the flag
                return ["triaged", l["name"]]
            return [l["name"]] + list(l.get("also", []))
    return None


def close_reason(status):
    for l in group("status"):
        if status in l.get("boardStatus", ()):
            return l.get("closes")
    return None


def managed():
    """Every label the board's status and flags own (push-edits adds and removes these)."""
    return {l["name"] for l in LABELS if l["group"] in ("status", "flag")}


def open_label_results():
    """[(label, (status, column))] in the order the mirror tries them."""
    out = [(l["openRank"], l["name"], (l["mirrorStatus"], l["mirrorColumn"])) for l in LABELS if "mirrorStatus" in l]
    return [(n, r) for _, n, r in sorted(out)]


def label_value(names, prefix):
    for n in names:
        if n.startswith(prefix):
            return n[len(prefix):]
    return ""


if __name__ == "__main__":
    for l in LABELS:
        print("\t".join((l["name"], l["color"], l["description"])))
    sys.exit(0)
