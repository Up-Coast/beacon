#!/usr/bin/env python3
"""Tests for the one list of labels and the command that enforces it.

    python3 -m unittest Scripts/test_labels.py
"""
import importlib.util
import os
import re
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import labels


def read(path):
    with open(path) as fh:
        return fh.read()


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, file))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


ticket = load("beacon_ticket", "beacon-ticket.py")
BUG = ("### What they expected\nThe export finishes and the file opens.\n\n### What actually happened\n"
       "The export stops at 90 percent and shows no error, and the file is empty when opened afterwards.\n\n"
       "### Steps to see it\n1. Open a project with more than 200 notes.\n2. Choose Export.\n3. Wait for the bar.\n")
GONE = ["severity:", "expectation-mismatch", "red-main", "from-builder", "wontfix", "hold", "test", "split"]


class TheList(unittest.TestCase):
    def test_exactly_the_allowed_labels(self):
        want = {"beacon", "type:bug", "type:feature-request", "type:change-request", "type:feedback", "type:feedback-document",
                "impact:blocked", "impact:slowed", "impact:irritating", "impact:noticed",
                "backlog", "todo", "in-progress", "triaged", "auto-fixed", "deployed", "working-as-intended", "declined",
                "duplicate", "feedback-closed",
                "needs-human", "needs-info", "cannot-reproduce", "flag:waiting-for-human", "flag:blocked",
                "flag:needs-pr-approval", "flag:ask-claude", "flag:needs-design"}
        self.assertEqual(set(labels.BY_NAME), want)

    def test_gone_labels_are_not_allowed(self):
        for name in GONE + ["severity:high", "flag:other"]:
            self.assertFalse(labels.allowed(name), name)

    def test_every_entry_is_complete(self):
        for l in labels.LABELS:
            for key in ("name", "color", "description", "group", "board", "agent"):
                self.assertIn(key, l, l["name"])

    def test_agent_flags_are_the_six(self):
        agent = {f["board"] for f in labels.flags() if f["agent"]}
        self.assertEqual(agent, {"Needs your decision", "Needs more info", "Can't reproduce", "Waiting for human", "Blocked", "Needs design"})

    def test_board_shows_the_same_flags_and_tips(self):
        html = read(os.path.join(ROOT, "Inbox", "index.html"))
        block = html[html.index("const FLAG_INFO = {"):html.index("const FLAGS = ")]
        found = {m[0]: (m[1] == "true", m[2]) for m in re.findall(r'"([^"]+)": \{ agent: (true|false), tip: "([^"]+)" \}', block)}
        want = {f["board"]: (f["agent"], f["tip"]) for f in labels.flags()}
        self.assertEqual(found, want)
        self.assertNotIn('"Confusing to users", "Needs', html.replace(" ", ""))

    def test_no_script_or_doc_names_a_gone_label(self):
        pattern = re.compile(r"severity:|expectation-mismatch|red-main|from-builder|wontfix")
        for rel in ("Scripts/mirror-board.py", "Scripts/push-edits.py", "Scripts/beacon-labels.sh", "Scripts/beacon-ticket.py",
                    "Triage/TRIAGE.md", "Triage/WORKER.md", "Triage/PICKUP.md"):
            text = read(os.path.join(ROOT, rel))
            for line in text.splitlines():
                if pattern.search(line) and "expectation-mismatch" in line and ("old" in line or "legacy" in line):
                    continue
                self.assertIsNone(pattern.search(line), "%s: %s" % (rel, line[:80]))


class Mapping(unittest.TestCase):
    def test_status_labels(self):
        self.assertEqual(labels.status_labels("todo"), ["todo"])
        self.assertEqual(labels.status_labels("approved"), ["todo"])
        self.assertEqual(labels.status_labels("deployed"), ["deployed", "auto-fixed"])
        self.assertEqual(labels.status_labels("closed"), ["declined"])
        self.assertEqual(labels.status_labels("filed"), [])
        self.assertEqual(labels.status_labels("expectation-mismatch"), ["triaged", "needs-human"])
        self.assertIsNone(labels.status_labels("nonsense"))

    def test_flag_labels(self):
        self.assertEqual(labels.flag_label("Needs design"), "flag:needs-design")
        self.assertEqual(labels.flag_label("Confusing to users"), "needs-human")
        self.assertIsNone(labels.flag_label("Made up"))

    def test_close_reasons(self):
        self.assertEqual(labels.close_reason("declined"), "not planned")
        self.assertEqual(labels.close_reason("duplicate"), "duplicate")
        self.assertEqual(labels.close_reason("auto-fixed"), "completed")
        self.assertIsNone(labels.close_reason("todo"))

    def test_mirror_reads_the_list(self):
        mirror = load("mirror_board", "mirror-board.py")
        self.assertEqual(mirror.OPEN_LABELS[0][0], "needs-human")
        self.assertIn(("triaged", ("triaged", "todo")), mirror.OPEN_LABELS)
        issue = {"labels": [{"name": "flag:blocked"}, {"name": "flag:needs-design"}, {"name": "flag:ask-claude"}]}
        self.assertEqual(mirror.flags_on(issue), ["Blocked", "Needs design", "Ask Claude"])


class Command(unittest.TestCase):
    def test_body_refusals(self):
        for bad in ("", "   \n", "/Users/someone/notes/ticket.md", "~/tickets/one.md", "too short"):
            with self.assertRaises(ticket.Refused, msg=bad):
                ticket.check_body(bad)
        self.assertEqual(ticket.check_body(BUG, "bug"), BUG.strip())

    def test_bug_needs_the_three_headings(self):
        for heading in ticket.BUG_HEADINGS:
            with self.assertRaises(ticket.Refused):
                ticket.check_body(BUG.replace(heading, "Something else"), "bug")
        ticket.check_body("x" * 250, "feature-request")

    def test_only_listed_values(self):
        with self.assertRaises(ticket.Refused):
            ticket.flag_entry("Confusing to users")
        with self.assertRaises(ticket.Refused):
            ticket.agent_flag_entry("Ask Claude")
        with self.assertRaises(ticket.Refused):
            ticket.status_entry("wontfix")
        with self.assertRaises(ticket.Refused):
            ticket.resolve_repo("some-other-repo")
        with self.assertRaises(ticket.Refused):
            ticket.file_labels("bug", impact="severe")
        with self.assertRaises(ticket.Refused):
            ticket.file_labels("task")
        self.assertEqual(ticket.resolve_repo("neori"), "Up-Coast/neori")

    def test_file_labels(self):
        self.assertEqual(ticket.file_labels("bug", "blocked", status="todo"), ["beacon", "type:bug", "impact:blocked", "todo"])
        self.assertEqual(ticket.file_labels("feedback", flags=["Needs design"]),
                         ["beacon", "type:feedback", "flag:needs-design", "triaged"])
        with self.assertRaises(ticket.Refused):
            ticket.file_labels("bug", flags=["Blocked"], status="todo")

    def test_status_change(self):
        add, remove, state, reason = ticket.status_change(["beacon", "todo", "in-progress", "needs-human"], "auto-fixed")
        self.assertEqual((add, remove, state, reason), (["auto-fixed"], ["in-progress", "todo"], "closed", "completed"))
        add, remove, state, _ = ticket.status_change(["auto-fixed", "deployed"], "triaged")
        self.assertEqual((add, state), (["triaged"], "open"))
        self.assertEqual(remove, ["auto-fixed", "deployed"])

    def test_board_document(self):
        doc = ticket.board_document("up-coast-portal", 7, "T", "bug", ["beacon", "type:bug", "todo", "flag:blocked"], "open")
        self.assertEqual(doc["reference"], "GH-ccm-replacement-7")
        self.assertEqual((doc["status"], doc["column"], doc["flags"]), ("triaged", "todo", ["Blocked"]))
        doc = ticket.board_document("neori", 3, "T", "bug", ["beacon", "type:bug", "todo"], "open")
        self.assertEqual((doc["reference"], doc["status"], doc["column"]), ("GH-neori-3", "approved", "upnext"))

    def test_command_refuses_before_calling_github(self):
        import tempfile
        with tempfile.NamedTemporaryFile("w", suffix=".md", delete=False) as fh:
            fh.write("short")
        try:
            code = ticket.main(["--dry-run", "file", "--repo", "neori", "--kind", "bug", "--title", "T", "--body-file", fh.name])
        finally:
            os.unlink(fh.name)
        self.assertEqual(code, 2)
        self.assertEqual(ticket.main(["--dry-run", "status", "--repo", "neori", "--issue", "1", "wontfix"]), 2)


if __name__ == "__main__":
    unittest.main()
