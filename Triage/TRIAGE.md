# How Beacon reports get triaged

*Last updated: 2026-12-22*

This is Beacon's triage policy: the app files reports, and this document decides what happens to them. An agent follows it unattended, so every rule is a rule, not a preference. Where a judgement call cannot be avoided, the rule names it and states the safe answer.

The goal is that a tester gets their problem fixed without waiting for a person. That only works if everything an agent does without a person is something it cannot get badly wrong.

---

## The order of work

**Every label, status and flag in this document is in [`Scripts/labels.json`](https://github.com/Up-Coast/beacon/blob/main/Scripts/labels.json), the only list Beacon allows.** A label that is not in it does not exist on GitHub: never invent one, and never touch an issue with `gh` directly; use `Scripts/beacon-ticket.py`, which refuses anything not in the list.

**Whenever an agent needs the owner** (Needs your decision, Needs more info, Can't reproduce, Waiting for human, Blocked, Needs design), the report's status becomes To Triage, every time, whichever column it was in.

Every issue labelled `beacon` goes through these gates **in order**. When a gate fails, the issue stops at that gate. It never falls through to the next one.

Set the report's status to `triaging` when work on it starts, so the owner's dashboard shows what is being looked at now.

Each report also has a column on the dashboard, `column`, with `columnAt` written beside it whenever it changes. A report waiting on the owner (every gate that stops with a label below, and every feature request, change request and piece of feedback) goes to `todo`. A bug that passes gates 1 to 4 goes to `upnext` when its fix starts. A fix merged by gate 5 goes to `done`. The owner moves reports from `todo` to `upnext` by approving them. Everything in `upnext` is built by [the worker](WORKER.md), through gate 5; the pickup never builds. [The pickup prompt](PICKUP.md) has the exact writes.

1. **Is it complete?** If not: `needs-info`.
2. **Is it actually a bug?** If not: `working-as-intended`, or `needs-human` when the product did what it should and the person expected something else.
3. **Can it be reproduced?** If not: `cannot-reproduce`.
4. **Is the fix a product decision?** If so: `needs-human`, with the recommendation. Otherwise it goes to To do.
5. **Fix it, prove it, merge it.**

---

## A feedback document

A report labelled `type:feedback-document` is not one item. The reporter wrote their feedback somewhere else, in any layout, and attached the file: it is the **parent**. It skips the five gates. Triage reads the document and files each item in it as its own ticket, and the tickets go through the gates like any other report.

1. **Read the attached file.** The issue lists it under "The document" (and "What they attached"), at the link beside its name. Download it with `gh` or the link. Read text, Markdown, JSON, CSV, HTML and RTF as they are, PDFs and images with the file reader, and Word, OpenDocument, PowerPoint and Excel files (`.docx`, `.odt`, `.pptx`, `.xlsx`, `.ods`, `.odp`) by unzipping them and reading the XML text inside (`word/document.xml`, `content.xml`, `ppt/slides/*.xml`, `xl/sharedStrings.xml`). If you cannot read the file, add `needs-info`, comment on what stopped you, and stop; never guess at the contents.
2. **Split it into items.** One item is one thing someone would build, fix, change or decide: a bug, a missing feature, a change to something that exists, a question or a piece of feedback. Follow the document's own structure, whatever it is (headings, a table, a numbered list, paragraphs, a slide per item), but split a section that holds several separate asks, and keep together things that cannot be done apart. Praise and general remarks are items too, filed as `type:feedback`. Do not drop an item because it looks small, duplicated or out of scope, and do not merge two items to keep the count down. Do not invent items the document does not contain.
3. **File each item as its own issue** in the same repository, with `gh issue create`, using the labels `beacon` and its kind (`type:bug`, `type:feature-request`, `type:change-request` where the repository has it, or `type:feedback`). Never set `impact:*`, an assignee or a milestone. Write the body in the layout of [the issue format](https://github.com/Up-Coast/beacon/blob/main/Sources/BeaconCore/IssueRendering.swift) for that kind, so the gates can read it: a bug has the headings "What they expected", "What actually happened" and "Steps to see it", filled only from what the document says (a heading the document does not answer says "Not stated in the document", and gate 1 then marks it `needs-info`). Quote the reporter's words from the document and keep their meaning. Start the body with the line `> Part of #<parent number>, from "<section or place in the document>"` so the item points back to its parent and to where in the document it came from. Add the parent's `area:` label when the item clearly belongs to an area.
4. **Close the loop on the parent.** Comment on the parent with a list of the new issues (`- #<n> <title> (<kind>)`), the count, and anything in the document you could not turn into an item, with the reason. Label the parent `feedback-closed` and close it: it holds the original document, is never implemented, never goes to To do and never waits on the owner. Do the split once: a parent that is already closed is left alone.
5. **Put every new issue on the board** the way the pickup puts any new report there ([the pickup prompt](PICKUP.md)), and work each through the gates in the same run.

---

## Gate 1 — Is it complete?

Read the three fixed headings: "What they expected", "What actually happened" and "Steps to see it". If any of them is missing or says nothing:

1. Add `needs-info` (the flag Needs more info; the report goes to To Triage).
2. Write the specific question the report leaves open into the issue body, for the owner to decide whether to ask: `python3 Scripts/thread.py add --repo <repository> --issue <n> --who Claude --kind "triage question" --text "<the question>"`. Beacon shows the body, not comments, so the owner reads it there.
3. Stop.

Write at most two questions, and phrase them as questions. Never write to the tester: the entry in the ticket is the record, not a message to them.

Never ask for something the report already contains. The app details, the settings and the folder layout are all in the collapsed sections. Asking for them tells the reporter nobody read their report.

## Gate 2 — Is it actually a bug?

**An approved report skips this gate.** When the owner has approved a report (status `approved`, or the report in To do by the owner's hand), the owner has already decided the behaviour should change. Build it. Do not compare it with a requirements document, spec or plan and do not close it as working as intended: those documents record what was built first, a ticket is newer, and software is built first and then iterated. If a document contradicts the ticket, the ticket wins; build the change and update the document in the same commit so they agree. Never decline, defer or hand back an approved report because a document says otherwise. The one exception is the `Waiting for human` flag: a report carrying it is left completely alone until the owner clears it.

**Never start from the reporter's "expected". Start from what the product is supposed to do.** Find that in the source before touching anything:

- acceptance criteria or specs for the area (the `area:` label maps to source paths in `BeaconIndex.json`)
- the user-facing copy the app actually shows
- the tests that already exist for that behaviour
- the plan or design document that introduced it

Write down which of these you used. "I checked" is not a finding. "The acceptance criterion at *path:line* says X" is.

Then compare three things:

| The product's intended behaviour | The reporter's expectation | What happened | Verdict |
|---|---|---|---|
| X | X | not X | **A real bug.** Go to gate 3. |
| X | X | X | **Working as intended.** The report describes something else. Label `working-as-intended`, write what the product does and why, close. |
| X | Y (≠ X), and what happened was X | **The product is not explaining itself.** See below. |

### The expectation mismatch — this is a finding, not a rejection

When the app did exactly what it was designed to do and the reporter expected something else, **that is a defect in how the product communicates**. It is often more valuable than the bug they thought they were reporting. So:

1. Label the issue `needs-human` and leave it open. It waits in To Triage with the flag Needs your decision.
2. Write on the ticket, in its body, three things: what the product does and why, what this person expected and what they were looking at when they formed that expectation, and your recommendation (the fix is wording, labels or empty states, never changed behaviour).
3. Write the recommendation as the report's `decision`, in one or two plain sentences.

"Working as intended" on its own is never the whole write-up: the finding is the gap, not the tester's mistake. Do not change the behaviour to match the expectation; the owner decides.

## Gate 3 — Can it be reproduced?

**An agent may not work on a bug it cannot reproduce.** There are no exceptions, and no "the fix looks obvious" override. A fix for a bug nobody saw is a change with no evidence behind it.

Reproducing means running the steps from the issue against the build the report came from (`commit` in the metadata block, or the version and build number), and producing a **failing check that passes once the bug is fixed.** Usually that check is a test. Where the failure is only visible on screen, it is a UI run with a screenshot of the wrong state. A description of the failure is not a reproduction.

Try up to **three** times, varying only what the report leaves ambiguous. If it still does not reproduce:

- Label `cannot-reproduce`.
- Comment with exactly what was tried: the build, the steps as run, and what happened instead. A reporter who reads "couldn't reproduce" with no detail concludes nobody tried.
- Write the one question most likely to close the gap, for the owner to ask if they choose.
- Stop. Do not investigate further, and do not change code.

## Gate 4 — Is the fix a product decision?

A bug that passed gates 1 to 3 is real, reproduced and has a failing check. **It goes to To do and gets built.** Label it `triaged` and `todo`, write the finding and the reproduction onto the report, and the worker builds it through gate 5. That is the normal outcome of a bug, and it needs nobody's approval: the owner's standing decision is that bugs are fixed.

The size of the fix, the number of files, and the area it touches (data, authentication, payments, networking, concurrency, build configuration, anything) are never reasons to stop. Gate 5 is the safeguard: every fix is proven on the built app, the whole suite passes, and a fix that cannot be proven goes up as a pull request instead of a merge.

The one thing that stops a bug here is a **product decision**: the reporter and the source disagree about what the product should do, and nothing in the ticket, the owner's notes, the documents or the existing app settles it. Then the issue gets `needs-human`, a written diagnosis, and a `decision` on the report: which way triage recommends and why. "Let Claude fix this bug?" is never a decision. If the only question is whether to build the fix, the answer is yes, and the report goes to To do.

A bug whose cause is not yet understood still goes to To do: finding the cause is the worker's job, and it stops with Blocked if it cannot.

**A feature request or a change request is never implemented without the owner authorizing it.** That holds however small the request looks, and however much of it the codebase already has. Triage it: label it, route it to an area, note what already exists, and leave it open for the owner.

**Feedback is never implemented either.** Label it `triaged`, route it to an area, and leave it open.

## Gate 5 — Prove it, then merge

Passing tests do not make a fix done. **Run the app and walk the reporter's steps.** Attach to the issue:

- the failing check before, and the passing check after
- a screenshot of the app at the step that used to be wrong
- the exact steps as run

Then:

1. Merge.
2. Comment on the issue naming the commit.
3. Close the issue.
4. Label it `auto-fixed`.

If any of that cannot be produced, open a pull request instead of merging. Label it `needs-human` and write down what is missing; the report goes to To Triage.

---

## A red default branch

When a check (a test, the build, the type check, a guard) fails on the default branch itself, every push is refused until it is fixed, so nothing else can land. It is filed as an ordinary `type:bug` with `impact:blocked` and the status `todo`, so it sits at the top of To do and is the next thing worked, before any other report. It never waits for the owner and never waits for the daily run. Before filing, run the failing check again on the newest default branch: if it already passes, say so on the stopped report and file nothing.

## A report from the builder

A report the app's builder files from their own development build is approved work, the same as a report the owner approved on the board. It is filed straight into `todo` (the label `todo` and column To do, with `Scripts/beacon-ticket.py file --status todo`), and the worker builds it. It is never labelled `needs-human` and never waits on the builder's decision. Gate 1 still applies to a bug only when nothing in it says what to change; then it is `needs-info` like any other report.

When the builder says "hold this, don't build yet", the report is filed as `triaged` with the flag Waiting for human (`flag:waiting-for-human`) and stays in To Triage until the builder clears the flag.

## Tasks only a person can do

Triage reads every ticket for work an agent is not allowed or able to do: a live purchase or refund, moving money, signing in or creating an account, entering a secret, using a physical device, or a legal or business sign-off. Such a ticket is triaged as usual, and it also gets the flag `Waiting for human` (the label `flag:waiting-for-human` on the issue), and the report goes to To Triage. The worker never starts it until the flag is cleared.

A ticket that needs a design before it can be built gets the flag `Needs design` (`flag:needs-design`) the same way, and also waits in To Triage.

## The labels

The list is [`Scripts/labels.json`](https://github.com/Up-Coast/beacon/blob/main/Scripts/labels.json); nothing else may exist on GitHub. In short:

- Set by the app: `beacon`, `type:bug|feature-request|change-request|feedback|feedback-document`, `impact:blocked|slowed|irritating|noticed`, `area:<id>`.
- Statuses: `backlog`, `todo`, `in-progress`, `triaged`, `auto-fixed`, `working-as-intended`, `declined`, `duplicate`, `feedback-closed`.
- Flags (an agent may set the first six; the last two are the owner's): `needs-human` (Needs your decision), `needs-info` (Needs more info), `cannot-reproduce` (Can't reproduce), `flag:waiting-for-human`, `flag:blocked`, `flag:needs-design`, `flag:needs-pr-approval`, `flag:ask-claude`.
- There is no severity, no priority label, no hold, no test label and no label for a red default branch. A test submission is closed (`Scripts/beacon-ticket.py status ... declined`), not labelled.

Create the list once per repository with `Scripts/beacon-labels.sh`, and remove any other label with its `--prune` option. Agents change a ticket only with `Scripts/beacon-ticket.py`.

`needs-human` is for a product or business choice only the owner can make, never for whether to fix a bug, and the report must say what the call is: write `decision` on the page report (the recommendation, written as one or two plain sentences: approve or decline, and the reason the report itself does not already give. Never a question, a list of choices or an "if nothing is decided" line: approving or declining the report is the choice, so restating it asks nothing.). If you cannot write it, it is not a decision: label `triaged` and leave it for the owner to move.

Create them once per repository with `Scripts/beacon-labels.sh`.

## What triage never does

- Work on a bug it could not reproduce.
- Change behaviour to match a reporter's expectation without checking what the product is supposed to do.
- Refuse, decline or hand back a report the owner approved because a requirements document, spec or plan says the current behaviour is intended. The approval is the product decision.
- Implement a feature request or a change request, or act on feedback, without the owner authorizing it.
- Close an issue as "working as intended" when the reporter expected something different, without first writing the gap on the ticket and labelling it `needs-human`.
- Write to a tester. Triage writes on the issue and on the dashboard, and never contacts the person who reported.
- Move a report the owner placed, or undo a move the owner made. Approving is the owner's.
- Stop a reproduced bug for approval. Only a product decision stops a bug, and the report must say what it is.
- Merge without having run the app through the reporter's own steps.
