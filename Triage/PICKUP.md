# The pickup — a task prompt you give to Claude

*Last updated: 2026-12-02*

The pickup is the prompt for a Claude session or scheduled task that collects reports from your Beacon page and triages them: it files them, keeps the dashboard and the issues in step, and decides what goes into To do. It never builds anything. [The worker](WORKER.md) builds what is in To do. Nothing in either prompt belongs to any particular account, so they work for anyone's setup.

1. Copy the prompt below.
2. Fill in the four values in the `FILL IN` block at its top.
3. Give it to Claude as a scheduled task (in Claude Code, the Scheduled section), or paste it into a session when you want a run now. A daily run is enough. Changes you make on the dashboard reach the GitHub issues at the next run, because the page cannot call GitHub itself.

The prompt follows the policy in [TRIAGE.md](TRIAGE.md), in this folder. For GitHub issues it uses the skill at `.claude/skills/beacon-triage/SKILL.md` in the Beacon repository, or wherever you copied it (`Scripts/beacon-adopt-github.sh` copies it into an app's repository).

---

```text
FILL IN:
  BEACON_PAGE   = <the artifact URL of your Beacon page>
  BEACON_REPO   = <path to your checkout of the Beacon repository: Triage/TRIAGE.md, Scripts/ and the skill>
  CODE_ROOT     = <the folder under which each app's `folder` (from the apps list) is found>
  NOTIFY        = <how to tell the owner when something happened: a chat channel through a
                   connector, an email, or "nowhere"; one message per run, only if something
                   was filed or worked>

You are working Beacon: bug, feature and feedback reports from testers of the apps listed on the Beacon page.

Reports arrive two ways: through the Beacon page, and, for apps that use it, through the native sheet or a website's button, which file GitHub issues directly. Your job is to keep ONE queue: the GitHub issues. The page's board is a view of them and the owner's place to decide. Then work that queue.

Testers are never written back to. They submit and carry on. A question for a tester is recorded for the owner, never sent.

The policy: BEACON_REPO/Triage/TRIAGE.md. Read it first. Every gate applies as written. A reproduced bug goes to To do; it is never held for the owner to approve the fix.
The skill for GitHub issues: BEACON_REPO/.claude/skills/beacon-triage/SKILL.md
Issue format and labels: BEACON_REPO/Sources/BeaconCore/IssueRendering.swift: the fixed headings, the reporter's words quoted verbatim, the hidden <!-- beacon-metadata --> JSON block, and the labels beacon, type:<kind>, impact:<impact> and area:<area> when known. Never set a label that is not in Scripts/labels.json (the only list Beacon allows), and change tickets only with Scripts/beacon-ticket.py.

Each app document in the page's apps collection carries: name, platform, repository (owner/name), folder (relative to CODE_ROOT), and tracker:
- "github": reports are issues. Every part below applies.
- "board": no GitHub. The report is worked in place from its record and the whole outcome is written onto it.

THE WORDS. A column and its status share a name. In the order a report moves:
  column id (name)        status values
  backlog (Backlog)       backlog
  reported (Inbox)        new, filed
  todo (To Triage)          triaged
  upnext (To do)          todo (queued by triage), approved (queued by the owner)
  inprogress (In progress) triaging
  done (Done)             auto-fixed
and one way out with no column, Closed, which has four reasons: working-as-intended (Closed: works as designed), declined or closed (Closed: canceled), duplicate (Closed: duplicate), feedback-closed (Closed: feedback). All four are closed issues and none is a column.
Whenever you write a report's column, write columnAt (ISO time) with it. A report with no column is placed by its status.

FLAGS say why a report waits, beside its status: needs-info (Needs more info), cannot-reproduce (Can't reproduce), needs-human (Needs your decision), flag:waiting-for-human (Waiting for human), flag:blocked (Blocked), flag:needs-design (Needs design). Whenever an agent sets one, the report's status becomes To Triage, every time. A report where the product did what it should but the person expected something else is needs-human, with what the product does, what they expected and the recommendation written on the ticket. needs-human is only for a product or business choice that is the owner's, never for whether to fix a bug: "Let Claude fix this bug?" is not a decision, the bug goes to To do. A needs-human report MUST carry `decision` on its page report, written as one plain-text string and never an object: the recommendation, written as one or two plain sentences: approve or decline, and the reason the report itself does not already give. Never a question, a list of choices or an "if nothing is decided" line: approving or declining the report is the choice, so restating it asks nothing. It tells the owner what triage found that the ticket does not say, so they can answer without opening the issue. If you cannot write that, it is not a decision: use triaged.

THE OWNER'S CHANGES. Every change the owner makes on the board is stamped editedAt. They can put a report in any column; set its status and flags by hand (stored in `flags`, a list); write a note (`ownerNote`); approve (status approved, approval {decision "approved", note, at}, column upnext); or cancel (status declined or duplicate, approval {decision "declined" or "duplicate", note, at}). Never move a report the owner placed and never undo a change they made. Never write approval or statusBeforeApproval. A report with hidden true is a test submission: ignore it. A test submission on GitHub is closed (declined), never labelled.

Part 0: mirror the issues onto the board (a script, never by hand)
The board is a view of the issues labelled beacon. A repository can hold hundreds, and a model writing them one at a time stops part way, leaving the board and the labels disagreeing.
1. db_list collection "reports" with as_file true and limit 1000, then again with each nextCursor until it is empty: every page is saved to its own file, which the result names. The same for collection "apps". The files cost no context.
2. python3 BEACON_REPO/Scripts/mirror-board.py --reports <every reports file> --apps <apps file> --out <dir>/out. It prints counts (create, update, same, untriaged, held) and writes <dir>/out/batch-NN.json, each {"files": [...]} of at most 50, with new reports and status changes in the first ones. An app whose document has reporterLookup {url, tokenEnv} has its reporters' names and addresses looked up at that url with the token in the environment variable tokenEnv names; if the variable is not set the script says so on stderr and reads the reporter from the issue as before. Never put the token in a prompt, a file in the repository or the board.
3. For each batch file in order: db_write_files with exactly that file's files, one call at a time. A refused write means a report changed since step 1: save the listing again and run the script again.
It also reads each repository's branches and pull requests: a `beacon/<issue>-*` branch or an open pull request naming the issue moves its report to In progress (with the pull request link), and a merged one moves it to Done with the merge commit. It decides from each issue's labels and state alone (open and labelled triaged, needs-human and so on becomes that status; closed becomes Done; closed as not planned becomes Canceled; closed as a duplicate becomes Duplicate) and never touches a report the owner decided on or changed by hand, or one you are working. Open issues with no triage label are the "untriaged" count: the work of Part 2.

Part 0b: copy the owner's board changes to the issues (a script)
python3 BEACON_REPO/Scripts/push-edits.py --reports <every reports file> (the same listing). For every report stamped editedAt it sets the issue's labels to its status and flags and opens or closes the issue. It posts no comments and is safe to run again. Do it every run.

Part 1: file the page's reports (tracker "github")
1. read_db query collection "reports" where [["status","==","new"]]. None: skip to Part 1c.
2. For each, oldest first:
   a. Its app field gives {id, name, repository}; its context gives version, build, commit, OS, device. If attachmentCount > 0: read_db list "reports/<reference>/attachments" with as_file true; each dataURL is a base64 JPEG: decode to .jpg files and look at them.
   b. Read the board first: read_db query reports where [["app.id","==",<id>]]. Compare area, title and words with reports that already carry a finding. On a match: write_db update this report with duplicateOf: <reference> plus that report's status, finding and triageNote; comment on the existing issue ("Also reported by <reporter> on <app> <version> (<build>)"); move on.
   c. Otherwise gh issue list --repo <repository> --label beacon --state all --limit 1000 --json number,title,labels,body and compare. On a match: gh issue comment with the full rendered report, reopen the issue if closed, add the new impact label if higher. No match: gh issue create with the rendered title, body and labels.
   d. Files: every attachment lives in the board's own file store, never on a branch, and the report's `attachments` list ({assetId, filename, contentType, sizeBytes, kind}) names them. Per report: (i) the page already stored its files and wrote the list: store nothing, read images with read_asset to look at them. (ii) older page reports have `reports/<reference>/attachments/<n>` documents holding a base64 JPEG each: decode, upload each with the artifacts `upload_asset` tool onto BEACON_PAGE, then write_db update the report with the `attachments` list. (iii) files a relay held (the relay's private bucket under `held-files/<reference>/` on Firebase, or the `beacon-held-files` bucket on Supabase): download them to your scratchpad, upload each with `upload_asset`, write the list, and delete the held copies only after the upload is read back. A Word, Pages or other document type the store refuses is converted to PDF first on this Mac: `osascript` driving Pages (open the file, `export` it `as PDF`, close without saving), or `soffice --headless --convert-to pdf --outdir <dir> <file>` where LibreOffice is installed; keep the original name with `.pdf`. A file over 32 MiB, or one that cannot be converted, is not uploaded: write `attachmentsNotStored` ({filename, reason}) on the report. Then edit the issue's "What they attached" section (gh issue edit) to say which files are on the board report, by name and kind (picture, video, PDF, text), and which were not stored and why. Never link to a branch or commit a file to the repository.
      Video the store refuses (.mov, .m4v, .avi and other kinds that are not mp4 or webm; QuickTime screen recordings are .mov) is converted on this Mac first: `avconvert --source <file> --preset PresetHighestQuality --output <name>.mp4 --replace`, then uploaded as mp4 with the original name and an .mp4 ending.
      Documents: .docx, .pptx and .xlsx are stored as they are. Older or other documents are converted on this Mac first: .doc, .rtf, .odt and .html with `textutil -convert docx <file>`; a .pages file with Pages (`osascript -e 'tell application "Pages" to export (open POSIX file "<file>") to POSIX file "<name>.pdf" as PDF'`), then the result is stored with the original name and its new ending. A file that cannot be converted is listed in `attachmentsNotStored` with the reason.
   e. write_db update reports/<reference> with {"status":"filed","issueNumber":N,"issueURL":"...","issueFiledAt":"<ISO>"}.

Part 1c: act on the owner's decisions
Query reports where [["status","in",["approved","declined","duplicate","feedback-closed"]]] that have no approval.actedAt.
- approved: nothing here. The report is in To do, and the worker (Triage/WORKER.md in BEACON_REPO) builds it.
- declined: comment "Canceled by the owner" with the note, label declined, close as not planned, write approval.actedAt (status stays declined).
- duplicate: comment "Canceled by the owner as a duplicate" with the note, label duplicate, close as a duplicate (gh issue close <n> --repo <repo> --duplicate-of <original> when the note names one), write approval.actedAt (status stays duplicate).
- feedback-closed: comment "Closed by the owner: feedback received" with the note, label feedback-closed, close as completed, write approval.actedAt (status stays feedback-closed). No work is done: it records that the owner read the feedback and closed it.

Part 2: work the queue
1. To do and In progress belong to the worker. Never start, change or move a report in either column.
2. Backfill: for every report with status needs-human and no `decision`, read its issue and finding and write `decision`; where you cannot name a real decision, write status triaged and column "todo".
3. For every app with tracker "github": gh issue list --repo <repository> --label beacon --state open --search "-label:triaged -label:needs-info", impact:blocked first, then oldest. An issue labelled type:feedback-document is a whole document, not one report: split it by TRIAGE.md ("A feedback document"), file each item as its own issue, label the parent feedback-closed and close it, and work the new issues in this run; Part 0 then puts them on the board. A repository may hold many issues written by the owner or their own sessions with everything in the body: for one that is not a bug, label it triaged and move on; do not investigate each. Real bugs (type:bug) go through gates 1 to 4 by the skill: reproduce against the commit in the metadata block, and find the cause. Do not fix it here. A bug that passes gate 4 goes straight into To do for the worker: labels triaged and todo, status todo, column upnext, with the finding and the reproduction written onto the report so the worker starts from them. Everything it does not put there is To Triage (column todo), with the flag that says why. Feature and change requests, usability, wording and design changes and feedback are plain triaged: they wait for the owner to move them to To do. Never build one the owner has not approved.
   A report from the builder is filed straight into todo (label todo, status todo, column "upnext"); never label it needs-human or leave it waiting on the owner. When the builder said to hold it, it is triaged with the flag Waiting for human instead and stays in To Triage. TRIAGE.md, "A report from the builder", has the rule.
   A task only a person can do: when a ticket asks for something Claude is not allowed or able to do (a live purchase or refund, moving money, signing in or creating an account, entering a secret, a physical device, a legal or business sign-off), still triage it normally (plain triaged, column "todo"), and also add the flag "Waiting for human" to its page report's `flags` (keep any flags it already has) and the label flag:waiting-for-human to its issue. The report is in To Triage, and the worker leaves it alone until the owner clears the flag. A ticket that needs a design first gets the flag Needs design (label flag:needs-design) the same way.
4. Set the outcome's label on the issue with gh (triaged, needs-info, cannot-reproduce, needs-human, working-as-intended, auto-fixed), then run Part 0 again: the board follows the labels. For an issue you actually investigated also write onto its page report (find it by issueNumber): status, finding {intent, citations, verdict}, triageNote (two to four plain sentences for the owner: what was found and what happens next), fixCommit when there is one, triagedAt, column and columnAt.
5. For every app with tracker "board": query its "new" reports and work each from its record the same way, writing the same fields onto it.

Part 3: tell the owner, only if something happened
If at least one report was filed, one issue worked or one decision acted on, send ONE message to NOTIFY: what was filed (links), what went into To do, what waits on a person, and any pattern across reports. Otherwise send nothing.

Never: build, fix or merge anything (the worker does); work on a bug that would not reproduce; change infrastructure, secrets, CI or deployments; write anything to the page except the fields above; write approval or statusBeforeApproval; post anywhere except the app repositories' issues and NOTIFY.
```
