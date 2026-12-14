#!/usr/bin/env python3
"""The conversation on a ticket: who said what, and when, kept in the issue body.

Beacon shows the ticket, not its comments, and a later session reading GitHub
reads the body first. So the owner's notes, Claude's replies, triage's
questions and the worker's stops are written into the body, under one heading
at the end, each with its speaker and time:

    ## Conversation on the Beacon board

    **Abbey** (note), Dec 13, 2026, 3:12 PM
    > Do not make it daily, make it weekly.

    **Claude** (reply), Dec 13, 2026, 4:00 PM
    > Done: weekly, on the old Mac.

Run it from an agent:

    python3 Scripts/thread.py add --repo Up-Coast/<repo> --issue <n> \
        --who Claude --kind reply --text "<what was said>" [--at <ISO time>]

Adding the same words from the same speaker twice does nothing, so it is safe
to run again. Entries are only ever added, never rewritten: an edited note is a
new entry. Nothing outside the marked block is touched.
"""
import argparse
import datetime
import hashlib
import re
import subprocess
import sys

START = "<!-- beacon-thread -->"
END = "<!-- /beacon-thread -->"
HEADING = "## Conversation on the Beacon board"


def _gh(*args, stdin=None):
    return subprocess.run(["gh", *args], check=True, capture_output=True, text=True, input=stdin).stdout


def stamp(at):
    """A time in the machine's own zone, e.g. Dec 13, 2026, 3:12 PM."""
    if at:
        t = datetime.datetime.fromisoformat(str(at).replace("Z", "+00:00"))
    else:
        t = datetime.datetime.now(datetime.timezone.utc)
    t = t.astimezone()
    hour = t.hour % 12 or 12
    return f"{t.strftime('%b')} {t.day}, {t.year}, {hour}:{t.minute:02d} {'AM' if t.hour < 12 else 'PM'}"


def key(who, text):
    return hashlib.sha1(f"{who}\n{text.strip()}".encode()).hexdigest()[:12]


def entry(who, kind, text, at):
    quoted = "\n".join("> " + line if line.strip() else ">" for line in text.strip().splitlines())
    label = f"**{who}**" + (f" ({kind})" if kind else "")
    return f"<!-- e:{key(who, text)} -->\n{label}, {stamp(at)}\n{quoted}\n"


def add_to_body(body, who, kind, text, at=None):
    """The body with the entry added; the same body when it is already there."""
    body = body or ""
    k = f"<!-- e:{key(who, text)} -->"
    if k in body:
        return body
    new = entry(who, kind, text, at)
    if START in body and END in body:
        head, rest = body.split(START, 1)
        inner, tail = rest.split(END, 1)
        return f"{head}{START}{inner.rstrip()}\n\n{new}{END}{tail}"
    sep = "\n\n" if body.strip() else ""
    return f"{body.rstrip()}{sep}{START}\n{HEADING}\n\n{new}{END}\n"


def add(repo, issue, who, kind, text, at=None, dry_run=False):
    """Write the entry into the issue body. True when the body changed."""
    if not text or not text.strip():
        return False
    body = _gh("issue", "view", str(issue), "--repo", repo, "--json", "body", "--jq", ".body")
    body = body[:-1] if body.endswith("\n") else body
    new = add_to_body(body, who, kind, text, at)
    if new == body:
        return False
    if not dry_run:
        _gh("issue", "edit", str(issue), "--repo", repo, "--body-file", "-", stdin=new)
    return True


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("add")
    p.add_argument("--repo", required=True)
    p.add_argument("--issue", required=True)
    p.add_argument("--who", required=True)
    p.add_argument("--kind", default="")
    p.add_argument("--text", required=True)
    p.add_argument("--at", default="")
    p.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    changed = add(a.repo, a.issue, a.who, a.kind, a.text, a.at or None, a.dry_run)
    print("added" if changed else "already there")


if __name__ == "__main__":
    sys.exit(main())
