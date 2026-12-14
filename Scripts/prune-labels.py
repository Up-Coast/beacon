#!/usr/bin/env python3
"""Delete every GitHub label that is not in Scripts/labels.json, the one list.

Runs on a schedule, so a label a session invents never lasts more than a day.
Needs only Python's standard library and a token in GITHUB_TOKEN with write
access to the repositories' issues (no `gh`, so it runs on a machine without it).

    GITHUB_TOKEN=... python3 Scripts/prune-labels.py Up-Coast/app Up-Coast/other
    python3 Scripts/prune-labels.py --dry-run Up-Coast/app

Deleting a label takes it off every issue that carried it. It prints one line per
label it deletes and exits 1 if a repository could not be read or changed."""

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import labels  # noqa: E402

API = "https://api.github.com"


def call(method, url, token):
    request = urllib.request.Request(url, method=method, headers={
        "Authorization": "Bearer " + token,
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    })
    with urllib.request.urlopen(request, timeout=30) as response:
        body = response.read()
        return json.loads(body) if body else None


def repo_labels(repo, token):
    names, page = [], 1
    while True:
        batch = call("GET", f"{API}/repos/{repo}/labels?per_page=100&page={page}", token)
        names += [l["name"] for l in batch]
        if len(batch) < 100:
            return names
        page += 1


def strays(names):
    return sorted(n for n in names if not labels.allowed(n))


def main(argv):
    dry = "--dry-run" in argv
    repos = [a for a in argv if not a.startswith("--")]
    token = os.environ.get("GITHUB_TOKEN", "")
    if not repos or not token:
        sys.stderr.write(__doc__)
        return 2
    failed = False
    for repo in repos:
        try:
            for name in strays(repo_labels(repo, token)):
                print(f"{repo}: {'would delete' if dry else 'deleted'} {name}")
                if not dry:
                    call("DELETE", f"{API}/repos/{repo}/labels/{urllib.parse.quote(name, safe='')}", token)
        except urllib.error.URLError as error:
            print(f"{repo}: FAILED {error}", file=sys.stderr)
            failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
