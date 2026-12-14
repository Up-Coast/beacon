#!/usr/bin/env python3
"""The one way a session touches a Beacon ticket.

Sessions never use GitHub issues directly. This command files, comments on,
flags and moves a ticket, and it refuses anything Beacon does not have: a label,
status or flag that is not in Scripts/labels.json cannot be set through it. It
uses the GitHub REST API (`gh api`), so it works in a cloud session where
GraphQL is blocked, and runs as the `upcoastai` account when that account is
signed in on the machine (the default account otherwise).

    beacon-ticket.py file    --repo <key> --kind <kind> --title <t> --body-file <f>
                             [--impact blocked|slowed|irritating|noticed]
                             [--flag <flag> ...] [--status backlog|todo|triaged]
    beacon-ticket.py comment --repo <key> --issue <n> --body-file <f>
    beacon-ticket.py flag    --repo <key> --issue <n> <flag>
    beacon-ticket.py unflag  --repo <key> --issue <n> <flag>
    beacon-ticket.py status  --repo <key> --issue <n> <status>
    beacon-ticket.py show    --repo <key> --issue <n>

Repo keys: up-coast-portal, coast, neori, keto-tracker, lighter-brighter-steady,
beacon (all in the Up-Coast organisation). A flag is its board word ("Needs
design") or its label ("flag:needs-design"). Setting a flag an agent may set
always puts the ticket back in To Triage. After it writes GitHub, the command
prints the board document to write (the reference is GH-<board key>-<n>); the
session writes that document to the board. `--dry-run` prints the GitHub calls
and writes nothing.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import labels

OWNER = "Up-Coast"
REPOS = {
    "up-coast-portal": "up-coast-portal", "coast": "coast", "neori": "neori",
    "keto-tracker": "keto-tracker", "lighter-brighter-steady": "lighter-brighter-steady", "beacon": "beacon",
}
# The board's key for a repo where it differs from the repo's name.
BOARD_KEY = {"up-coast-portal": "ccm-replacement"}
KINDS = ["bug", "feature-request", "change-request", "feedback", "feedback-document"]
IMPACTS = ["blocked", "slowed", "irritating", "noticed"]
FILE_STATUSES = ["backlog", "todo", "triaged"]
BUG_HEADINGS = ["What they expected", "What actually happened", "Steps to see it"]
MIN_BODY = 200


class Refused(Exception):
    pass


# ---- validation (pure, unit-tested) ----

def looks_like_path(text):
    t = text.strip()
    return bool(t) and "\n" not in t and " " not in t and ("/" in t or t.startswith("~") or os.path.exists(t))


def check_body(body, kind=None, minimum=MIN_BODY):
    text = (body or "").strip()
    if not text:
        raise Refused("The body is empty. Put everything a reader needs in the ticket itself.")
    if looks_like_path(text):
        raise Refused("The body is only a file path. Put the content in the ticket, not a pointer to it.")
    if len(text) < minimum:
        raise Refused("The body is %d characters; a ticket needs at least %d so a later session can act on it without asking." % (len(text), minimum))
    if kind == "bug":
        missing = [h for h in BUG_HEADINGS if h.lower() not in text.lower()]
        if missing:
            raise Refused("A bug needs the headings: " + ", ".join(BUG_HEADINGS) + ". Missing: " + ", ".join(missing) + ".")
    return text


def flag_entry(word):
    """The list's entry for a flag given as a board word or a label; refuses anything else."""
    for f in labels.flags():
        if word in (f["name"], f["board"]) or word.lower() == f["board"].lower():
            return f
    raise Refused("%r is not a Beacon flag. The flags are: %s." % (word, ", ".join(f["board"] for f in labels.flags())))


def agent_flag_entry(word):
    f = flag_entry(word)
    if not f["agent"]:
        raise Refused("%s is the owner's flag; a session may not set it." % f["board"])
    return f


def status_entry(word):
    for l in labels.group("status"):
        if word == l["name"]:
            return l
    raise Refused("%r is not a Beacon status. The statuses are: %s." % (word, ", ".join(l["name"] for l in labels.group("status"))))


def resolve_repo(key):
    if key not in REPOS:
        raise Refused("%r is not a Beacon repo key. Use one of: %s." % (key, ", ".join(sorted(REPOS))))
    return "%s/%s" % (OWNER, REPOS[key])


def file_labels(kind, impact=None, flags=(), status=None):
    if kind not in KINDS:
        raise Refused("%r is not a ticket kind. Use one of: %s." % (kind, ", ".join(KINDS)))
    names = ["beacon", "type:" + kind]
    if impact:
        if impact not in IMPACTS:
            raise Refused("%r is not an impact. Use one of: %s." % (impact, ", ".join(IMPACTS)))
        names.append("impact:" + impact)
    if status:
        if status not in FILE_STATUSES:
            raise Refused("A new ticket may start as: %s." % ", ".join(FILE_STATUSES))
        names.append(status)
    flag_names = [agent_flag_entry(f)["name"] for f in flags]
    if flag_names and "todo" in names:
        raise Refused("A ticket that needs a person cannot be filed into To do; a flag puts it in To Triage.")
    names += flag_names
    if flag_names and "triaged" not in names:
        names.append("triaged")
    return names


def status_change(current, new):
    """(labels to add, labels to remove, state) for moving a ticket to a status."""
    entry = status_entry(new)
    own = {l["name"] for l in labels.group("status")}
    add = [entry["name"]] + [a for a in entry.get("also", [])]
    remove = sorted((set(current) & own) - set(add))
    return add, remove, ("closed" if entry.get("closes") else "open"), entry.get("closes")


def board_document(repo_key, number, title, kind, current_labels, state):
    """What the session writes to the board: the ticket as the board shows it."""
    names = set(current_labels)
    status, column = "filed", "reported"
    for l in labels.group("status"):
        if l["name"] in names:
            status = l.get("mirrorStatus") or l["boardStatus"][0]
            column = l.get("column")
    flags = [f["board"] for f in labels.flags() if f["name"] in names]
    if state == "open" and any(f["agent"] and f["board"] in flags for f in labels.flags()):
        status, column = "triaged", "todo"
    doc = {"reference": "GH-%s-%d" % (BOARD_KEY.get(repo_key, repo_key), number), "issueNumber": number,
           "title": title, "kind": kind, "status": status, "flags": flags}
    if column:
        doc["column"] = column
    return doc


# ---- GitHub ----

_token = [None]


def gh_env():
    if _token[0] is None:
        out = subprocess.run(["gh", "auth", "token", "-u", "upcoastai"], capture_output=True, text=True)
        _token[0] = out.stdout.strip() if out.returncode == 0 and out.stdout.strip() else ""
    env = dict(os.environ)
    if _token[0]:
        env["GH_TOKEN"] = _token[0]
    return env


def api(method, path, payload=None, dry=False, allow=()):
    if dry:
        print(json.dumps({"call": method + " " + path, "payload": payload}))
        return {}
    cmd = ["gh", "api", "-X", method, path]
    if payload is not None:
        cmd += ["--input", "-"]
    out = subprocess.run(cmd, input=json.dumps(payload) if payload is not None else None,
                         capture_output=True, text=True, env=gh_env())
    if out.returncode != 0:
        if any(a in out.stderr for a in allow):
            return {}
        raise Refused("GitHub refused %s %s: %s" % (method, path, out.stderr.strip()[:300]))
    return json.loads(out.stdout) if out.stdout.strip() else {}


def label_exists(repo, name):
    """True when the repo already has the label (a read any account may do)."""
    try:
        api("GET", "repos/%s/labels/%s" % (repo, urllib.parse.quote(name, safe="")))
        return True
    except Refused:
        return False


def ensure_labels(repo, names, dry):
    for n in names:
        l = labels.BY_NAME.get(n)
        if l is None:
            if not labels.allowed(n):
                raise Refused("%r is not in Scripts/labels.json." % n)
            continue
        # The upcoastai account has triage access: it may apply labels but not
        # create them (GitHub answers 404). Create only a label the repo lacks.
        if not dry and label_exists(repo, n):
            continue
        api("POST", "repos/%s/labels" % repo, {"name": n, "color": l["color"], "description": l["description"]}, dry, allow=("already_exists",))


def read_body(path):
    try:
        with open(path) as fh:
            return fh.read()
    except OSError as e:
        raise Refused("Cannot read the body file: %s" % e)


def issue_labels(issue):
    return [l["name"] for l in issue.get("labels", [])]


def finish(key, issue, dry):
    names = issue_labels(issue)
    print(json.dumps({"board": board_document(key, issue["number"], issue.get("title", ""),
                                              labels.label_value(names, "type:") or "feedback", names,
                                              "closed" if issue.get("state") == "closed" else "open"),
                      "url": issue.get("html_url", "")}, indent=1))


def run(a):
    repo = resolve_repo(a.repo)
    dry = a.dry_run
    if a.cmd == "file":
        body = check_body(read_body(a.body_file), a.kind)
        if not a.title.strip():
            raise Refused("The title is empty.")
        names = file_labels(a.kind, a.impact, a.flag or [], a.status)
        ensure_labels(repo, names, dry)
        issue = api("POST", "repos/%s/issues" % repo, {"title": a.title.strip(), "body": body, "labels": names}, dry)
        if dry:
            issue = {"number": 0, "title": a.title, "labels": [{"name": n} for n in names], "state": "open"}
        finish(a.repo, issue, dry)
    elif a.cmd == "comment":
        text = check_body(read_body(a.body_file), minimum=1)
        api("POST", "repos/%s/issues/%d/comments" % (repo, a.issue), {"body": text}, dry)
    elif a.cmd in ("flag", "unflag"):
        entry = agent_flag_entry(a.name) if a.cmd == "flag" else flag_entry(a.name)
        ensure_labels(repo, [entry["name"], "triaged"], dry)
        if a.cmd == "flag":
            issue = api("GET", "repos/%s/issues/%d" % (repo, a.issue), None, dry)
            add, remove, _, _ = status_change(issue_labels(issue), "triaged")
            for r in remove:
                api("DELETE", "repos/%s/issues/%d/labels/%s" % (repo, a.issue, r.replace(":", "%3A")), None, dry, allow=("Label does not exist",))
            api("POST", "repos/%s/issues/%d/labels" % (repo, a.issue), {"labels": [entry["name"]] + add}, dry)
        else:
            api("DELETE", "repos/%s/issues/%d/labels/%s" % (repo, a.issue, entry["name"].replace(":", "%3A")), None, dry, allow=("Label does not exist",))
        if not dry:
            finish(a.repo, api("GET", "repos/%s/issues/%d" % (repo, a.issue)), dry)
    elif a.cmd == "status":
        entry = status_entry(a.name)
        ensure_labels(repo, [entry["name"]] + list(entry.get("also", [])), dry)
        issue = api("GET", "repos/%s/issues/%d" % (repo, a.issue), None, dry)
        add, remove, state, reason = status_change(issue_labels(issue), a.name)
        for r in remove:
            api("DELETE", "repos/%s/issues/%d/labels/%s" % (repo, a.issue, r), None, dry, allow=("Label does not exist",))
        api("POST", "repos/%s/issues/%d/labels" % (repo, a.issue), {"labels": add}, dry)
        payload = {"state": state}
        if reason:
            payload["state_reason"] = {"completed": "completed", "not planned": "not_planned", "duplicate": "duplicate"}[reason]
        api("PATCH", "repos/%s/issues/%d" % (repo, a.issue), payload, dry)
        if not dry:
            finish(a.repo, api("GET", "repos/%s/issues/%d" % (repo, a.issue)), dry)
    elif a.cmd == "show":
        issue = api("GET", "repos/%s/issues/%d" % (repo, a.issue))
        print("#%d %s [%s]" % (issue["number"], issue["title"], issue["state"]))
        print("labels: " + ", ".join(issue_labels(issue)))
        print(issue.get("body") or "")
        for c in api("GET", "repos/%s/issues/%d/comments" % (repo, a.issue)) or []:
            print("--- comment by %s" % c["user"]["login"])
            print(c["body"])
        finish(a.repo, issue, False)


def parser():
    ap = argparse.ArgumentParser(description="Touch a Beacon ticket. Refuses anything not in Scripts/labels.json.")
    ap.add_argument("--dry-run", action="store_true")
    sub = ap.add_subparsers(dest="cmd", required=True)
    f = sub.add_parser("file")
    f.add_argument("--repo", required=True)
    f.add_argument("--kind", required=True)
    f.add_argument("--title", required=True)
    f.add_argument("--body-file", required=True)
    f.add_argument("--impact")
    f.add_argument("--flag", action="append")
    f.add_argument("--status")
    for name in ("comment", "flag", "unflag", "status", "show"):
        s = sub.add_parser(name)
        s.add_argument("--repo", required=True)
        s.add_argument("--issue", type=int, required=True)
        if name == "comment":
            s.add_argument("--body-file", required=True)
        if name in ("flag", "unflag", "status"):
            s.add_argument("name")
    return ap


def main(argv=None):
    a = parser().parse_args(argv)
    try:
        run(a)
    except Refused as e:
        print("Refused: %s" % e, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
