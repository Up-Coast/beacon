#!/usr/bin/env python3
"""Tests for reading the board's saved files and preparing its writes.

    python3 -m unittest Scripts/test_board_files.py
"""
import contextlib
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import board_files

_spec = importlib.util.spec_from_file_location("mirror_board", os.path.join(HERE, "mirror-board.py"))
mirror = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(mirror)


class BoardFiles(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = self.tmp.name

    def tearDown(self):
        self.tmp.cleanup()

    def test_reads_every_page_with_versions(self):
        pages = []
        for n in (1, 2):
            pages.append(os.path.join(self.dir, "page%d.txt" % n))
            with open(pages[-1], "w") as fh:
                fh.write("a notice\n" + json.dumps({"id": "GH-app-%d" % n, "data": {"status": "filed"}, "version": n + 4}) + "\n")
        docs, versions = board_files.load(pages)
        self.assertEqual(docs, {"GH-app-1": {"status": "filed"}, "GH-app-2": {"status": "filed"}})
        self.assertEqual(versions, {"GH-app-1": 5, "GH-app-2": 6})

    def test_reads_a_directory(self):
        with open(os.path.join(self.dir, "GH-app-1.json"), "w") as fh:
            json.dump({"status": "filed"}, fh)
        self.assertEqual(board_files.load(self.dir), ({"GH-app-1": {"status": "filed"}}, {}))

    def test_status_changes_go_first_and_each_document_has_a_file(self):
        writes = [
            {"op": "update", "collection": "reports", "doc_id": "text", "data": {"title": "t"}, "if_version": 3},
            {"op": "update", "collection": "reports", "doc_id": "moved", "data": {"status": "triaged"}, "if_version": 2},
            {"op": "set", "collection": "reports", "doc_id": "new", "data": {"title": "n"}},
        ]
        self.assertEqual(board_files.save(writes, self.dir, 2), 2)
        with open(os.path.join(self.dir, "batch-01.json")) as fh:
            first = json.load(fh)["files"]
        self.assertEqual([f["path"] for f in first], ["reports/moved", "reports/new"])
        self.assertEqual(first[0]["ifVersion"], 2)
        self.assertNotIn("ifVersion", first[1])
        with open(first[1]["file_path"]) as fh:
            self.assertEqual(json.load(fh), {"title": "n"})

    def test_a_report_without_its_app_is_completed_not_created_again(self):
        def page(name, row):
            path = os.path.join(self.dir, name)
            with open(path, "w") as fh:
                fh.write(json.dumps(row) + "\n")
            return path

        reports = page("reports.txt", {"id": "GH-app-7", "version": 3, "data": {
            "reference": "GH-app-7", "issueNumber": 7, "status": "filed", "title": "Kept"}})
        apps = page("apps.txt", {"id": "app", "version": 1, "data": {
            "name": "App", "platform": "iOS", "repository": "owner/app", "tracker": "github"}})
        issue = {"number": 7, "title": "From GitHub", "body": "Words", "state": "OPEN", "stateReason": None,
                 "labels": [{"name": "beacon"}, {"name": "triaged"}], "createdAt": "2026-01-01T00:00:00Z",
                 "url": "https://github.com/owner/app/issues/7", "author": {"login": "someone"}, "comments": []}
        argv = ["mirror-board.py", "--reports", reports, "--apps", apps, "--out", self.dir]
        with mock.patch.object(mirror, "gh_issues", return_value=[issue]), \
                mock.patch.object(mirror, "gh_work", return_value={}), \
                mock.patch.object(sys, "argv", argv), contextlib.redirect_stdout(io.StringIO()):
            mirror.main()
        with open(os.path.join(self.dir, "batch-01.json")) as fh:
            entry = json.load(fh)["files"][0]
        self.assertEqual((entry["path"], entry["ifVersion"]), ("reports/GH-app-7", 3))
        with open(entry["file_path"]) as fh:
            doc = json.load(fh)
        self.assertEqual((doc["title"], doc["app"]["id"]), ("Kept", "app"))


if __name__ == "__main__":
    unittest.main()
