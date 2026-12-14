# Developer guide

*Last updated: 2026-12-02*

The technical reference for changing Beacon itself: the Swift package, the page, the pickup and the workflows. To add Beacon to an app, read [the options reference](../docs/options.md) and [GitHub setup](../docs/setup-github.md) instead. What Beacon collects is in [What is collected](../docs/what-is-collected.md), and testers have [their own page](../docs/for-testers.md). What is proven and what is not is in [STATUS.md](STATUS.md).

Beacon has two ways into one queue of reports. The **page** is a web form published as a Claude artifact; the app opens it with the machine's details in the link. The **native sheet** is a SwiftUI flow inside the app that collects diagnostics, captures the screen and files a GitHub issue through a transport. A Claude session, the **pickup**, turns page reports into GitHub issues and works every report by `Triage/TRIAGE.md`.

## Parts

| Part | What it does | Where it lives |
|---|---|---|
| `BeaconCore` | Report values, completeness rules, issue rendering, secret sweep, consent, the transport protocol, the app map, the inbox link, seeding, `PlatformWording`, `ReporterWords`. No UI, no platform APIs | `Sources/BeaconCore` |
| `BeaconDiagnostics` | The log ring, environment probe, folder scan, context collector, report archive | `Sources/BeaconDiagnostics` |
| `BeaconIntelligence` | The on-device completeness check on Foundation Models | `Sources/BeaconIntelligence` |
| `BeaconCapture` | Screenshots, screen recording, frames from video, picked photos and videos | `Sources/BeaconCapture` |
| `BeaconGitHub` | `GitHubClient`, device flow, keychain token store, the four transports | `Sources/BeaconGitHub` |
| `BeaconUI` | `BeaconSheet`, `FormSteps`, `FeedbackSession`, `BeaconWalkthrough` | `Sources/BeaconUI` |
| `Beacon` | What a host imports: `Beacon.configure`, the view modifiers, `BeaconReportButton`, `BeaconInboxButton` | `Sources/Beacon` |
| `beacon-index` | CLI that writes the app map, `BeaconIndex.json` | `Sources/beacon-index` |
| The page | Tester form and the board, in one file | `Inbox/index.html` |
| The policy and pickup prompt | Rule documents an agent follows | `Triage/TRIAGE.md`, `Triage/PICKUP.md` |
| Skills | `beacon-setup` and `beacon-triage` | `.claude/skills/` |
| Plugin | `plugin.json`, whose `skills` points at `./.claude/skills`, and `marketplace.json`, pinned to the release tag | `.claude-plugin/` |
| Workflows | `ci.yml` for this repository; `beacon-triage.yml` and `beacon-reproduce.yml` to copy into an app repository | `.github/workflows/` |
| Issue forms | Bug and feature forms for people filing by hand | `.github/ISSUE_TEMPLATE/` |
| Scripts | `beacon-labels.sh` creates the labels; `beacon-adopt-github.sh` copies the GitHub pieces into an app repository and runs it | `Scripts/` |
| The reference relay | A Supabase Edge Function in TypeScript that files `RelayTransport` reports with a GitHub App | `Relay/supabase-edge` |
| Example app | The smallest host, for iPhone, iPad and Mac, built from `project.yml` with xcodegen. Reports go to `LocalBundleTransport` | `Examples/BeaconExample` |
| Tests | Five targets, one per library target except `BeaconUI` and `Beacon` | `Tests/` |

`Package.swift` uses Swift tools 6.2 and targets macOS 26 and iOS 26. Products: `Beacon` and `BeaconCore` (libraries) and `beacon-index` (executable).

Each target imports only the targets above it in the table. `BeaconDiagnostics`, `BeaconIntelligence`, `BeaconCapture` and `BeaconGitHub` depend only on `BeaconCore`. `BeaconUI` depends on all five, and `Beacon` depends on `BeaconUI`. `Beacon` re-exports `BeaconCore`, `BeaconDiagnostics` and `BeaconGitHub`, so `import Beacon` is the only import a configuration call needs.

## Contents

1. [The report](#the-report)
2. [Completeness rules](#completeness-rules)
3. [Issue rendering and labels](#issue-rendering-and-labels)
4. [Secret sweep](#secret-sweep)
5. [The page](#the-page)
6. [The pickup](#the-pickup)
7. [The native sheet](#the-native-sheet)
8. [Transports](#transports)
9. [GitHub calls](#github-calls)
10. [Diagnostics](#diagnostics)
11. [Capture](#capture)
12. [On-device check](#on-device-check)
13. [Consent](#consent)
14. [The indexer](#the-indexer)
15. [Seeding and reproduction](#seeding-and-reproduction)
16. [Operating the page](#operating-the-page)
17. [Tests](#tests)
18. [Conventions](#conventions)
19. [Decisions](#decisions)

## The report

`FeedbackReport` in `BeaconCore/Report.swift` is the one shape every stage works on.

```
FeedbackReport
  id: UUID                 reference = "BN-" + first 6 characters of id, uppercased
  startedAt: Date          when the session started, not when the reporter sent
  reporter: Reporter       accountID (required; "anonymous-<install id>" when anonymous), displayName?, contact?
  title: String            blank means the renderer derives one
  body: ReportBody         .bug(BugBody) | .feature(FeatureBody) | .change(ChangeBody) | .feedback(FeedbackBody)
  impact: Impact           blocked | slowed | irritating | noticed   (rank 0..3, 0 is worst)
  areaID: String?          an area id from BeaconIndex, or "not-sure" / "something-new"
  attachments: [Attachment]
  context: ReportContext   app, environment, settings, fileTrees, log, hostNotes
  consentVersion: String   the ConsentNotice version the reporter accepted
  review: CompletenessReview?

BugBody       whatHappened, expected, steps [String], reproducibility (every-time | sometimes | once | unknown)
FeatureBody   whatIWant, why, areaID?, isNewArea, idea
ChangeBody    whatToChange, instead, why
FeedbackBody  message, areaID?
FeedbackKind  bug | feature-request | change-request | feedback | feedback-document
Severity      critical | high | medium | low   (set by triage only)
```

`impact` defaults to `slowed`. `Reporter.accountID` is required. `Reporter.anonymous(deviceID:)` fills it with `anonymous-` and a random UUID kept in `UserDefaults` under `beacon.anonymous-device-id`, so an app with no accounts can still tell installs apart. `contact` is the email the sheet carries when the reporter checks "You can contact me for more information", and the renderer writes it into the body.

## Completeness rules

`CompletenessRules` in `Completeness.swift` is the deterministic gate. A blocking issue stops a send. A non-blocking issue is shown and the reporter can still send.

| Kind | Field | Rule | Blocks |
|---|---|---|---|
| Bug | `whatHappened` | Not empty, not a placeholder, at least 12 characters | Yes |
| Bug | `expected` | Not empty, not a placeholder, at least 12 characters | Yes |
| Bug | `steps` | At least one non-blank step; a single step is at least 12 characters; not every step a placeholder | Yes |
| Bug | `reproducibility` | `unknown` gets a nudge to try again | No |
| Feature | `whatIWant` | Not empty, not a placeholder, at least 12 characters | Yes |
| Feature | `why` | Empty or a placeholder gets a prompt | No |
| Feature | area | An area is picked, or `isNewArea` is set | Yes |
| Change request | `whatToChange` | Not empty, not a placeholder, at least 12 characters | Yes |
| Change request | `instead` | Not empty, not a placeholder, at least 12 characters | Yes |
| Feedback | `message` | Not empty, not a placeholder, at least 12 characters | Yes |

A feedback document (`DocumentBody`: an optional `note`) must have an attached `userFile`; the screenshot and recording buttons are not shown for it, it asks no impact question, the issue carries no `impact:*` label, and the on-device check is skipped. A feature request's `idea`, and a change request's `why` and area, are optional and never block.

`minimumMeaningfulCharacters` is 12. A placeholder is an answer such as "n/a", "idk", "asdf" or "it broke", matched whole and case-insensitively after trimming punctuation. The full list is `CompletenessRules.placeholders`.

The page carries a copy of these rules and their messages in JavaScript. Change `Completeness.swift` first, then `Inbox/index.html`, and keep the messages identical. The page also requires a reporter name of at least 3 characters and a chosen app. It has no area rule for feature requests. The page offers change requests; it does not yet offer the idea box, which only the in-app sheet has. It does not offer the feedback document either: only the in-app sheet and the website widget do. The board shows a feedback document filed that way.

## Issue rendering and labels

`IssueRenderer.render` in `IssueRendering.swift` turns a report into `IssueDraft {title, body, labels}`.

**Title.** The reporter's title, or the first sentence of `whatHappened`, `whatIWant` or `message`, cut on a word boundary at 72 characters. A real area adds a `[Area name] ` prefix.

**Body**, in order:

1. A quoted line naming the reporter and saying they agreed to be contacted.
2. The kind's sections. Bug: `## What they expected`, `## What actually happened`, `## Steps to see it`, `## Does it happen again?`. Feature: `## What they want to be able to do`, a `## Why` section when `why` is set, `## Where it belongs` (with the area's source paths). Change request: `## What they would like changed`, `## What they would like instead`, `## Why it matters to them` when `why` is set, `## Where it is` when an area is named. Feedback: `## What they said`. Feedback document: `## The document` (saying the attached file is to be split) and `## Their note` when set; triage splits it by `Triage/TRIAGE.md`, "A feedback document". A feature request adds `## Their idea` when `idea` is set.
3. `## How much this affects them`.
4. `## What they attached`, when there are attachments.
5. Collapsed `<details>` blocks: app, machine and settings; one per folder listing; the log tail.
6. `## Checked before sending`, when the on-device check ran and asked questions.
7. A hidden `<!-- beacon-metadata {...} -->` JSON block that triage parses.

The reporter's words are quoted verbatim, every line prefixed with `> `.

Metadata keys: `beacon_schema` (`"1"`), `report_id`, `reference`, `kind`, `impact`, `area`, `account`, `app_version`, `app_build`, `consent_version`, `started_at`, plus `commit`, `reproducibility`, `step_count` and `review_source` when they apply. Every value is a string.

**Labels** set by the app: `beacon`, `type:<kind>`, `impact:<impact>`, and `area:<id>` unless the area is `not-sure`.

The one list of labels is `Scripts/labels.json` (see [The one list of labels](#the-one-list-of-labels)). `Scripts/beacon-labels.sh <owner/repo>` creates all of them except `area:*` on a repository.

## Secret sweep

`Redactor` in `Redaction.swift` replaces each match with `[removed by Beacon]` and returns a `RedactionFinding` naming what it looked like and where.

- **Patterns**: 13 credential shapes, including Anthropic, OpenAI-style, GitHub, AWS, Google, Slack and Stripe keys, private key blocks, bearer tokens, JSON web tokens, `password=`-style settings and URLs with a password.
- **Host secrets**: strings from `BeaconConfiguration.hostSecrets`. Values shorter than 8 characters are ignored.
- **Text attachments**: files whose extension is in `AcceptedFormats.textExtensions` are swept. Images, PDFs and video pass through unchanged.
- **Paths**: `Redactor.redactHome` turns the home directory into `~`.

The sheet sweeps attachments first, then the rendered issue body. The done screen lists the findings.

## The page

`Inbox/index.html` is one file published as a Claude artifact with the `db` and `artifact` capabilities. What a tester sees is in [the testers' page](../docs/for-testers.md), and the board is described in [The board](../docs/the-board.md).

### Views

The page has three views, switched in the page by the bar at the top (`showView`), with no reliance on the outer URL:

- **Dashboard** (`board`, the default): every report, newest first. One tab per app in `apps`, plus a dashed tab for each `app.id` that reports carry and `apps` does not (`boardApps()`), each with the count of reports waiting on the owner. Four counts for the selected tab (`GROUPS`: waiting on the owner, received, in progress, fixed), each a filter when clicked. Filters for status, kind and impact, an order (newest or highest priority first), and a text search. Reports where `waitsOnOwner(r)` is true (status in `DECIDABLE`, no `approval`, not feedback) are listed first. Each report expands to the full record; open rows stay open across live updates. Images load the first time a report is opened. The document title is "Beacon reports". The selected tab is kept in `localStorage` under `beacon.page.app`.
  The dashboard has two layouts, **List** and **Board**, kept in `localStorage` under `beacon.page.layout`. The board layout (`renderKanban`) has one column per entry in `COLUMNS`: `backlog`, `reported`, `todo`, `upnext`, `inprogress`, `done`, `deployed`. The ids are older than the names: `reported` shows as Inbox, `todo` as Triaged and `upnext` as To do. `columnOf(r)` places a report: `declined`, `closed`, `duplicate` and `working-as-intended` go to the folded Closed area; `triaging` is `inprogress` (an older `upnext` is ignored); otherwise the stored `column` wins; with none, `auto-fixed` (or `triaged` with a `fixCommit`) is `done`, `backlog` is `backlog`, `approved` and `todo` are `upnext`, a report waiting on the owner is `todo`, else `reported` for `new` and `filed`, else `todo`. Within a column cards sort by `IMPACT_RANK`, then `filedAt` ascending. A card's title opens the same `renderDetail` in a `<dialog>`, re-rendered when that report changes. `movesFor(r)` lists the moves a card offers, and both the drag and the card's **Move to** `<select>` apply them: Triaged to Up next writes `approveFields` (the Approve button's write); Up next to Triaged, while the status is `approved`, writes `approval: null`, the status from `statusBeforeApproval` (else `triaged`), `statusBeforeApproval: null` and `column: "todo"`; an unapproved Up next card not yet `triaging` moves to Triaged with `column` alone, and back; Done and Deployed swap `column`. Every move writes `columnAt`. Dragging uses pointer events: a mouse or pen drags from anywhere on the card (not its select), a finger only from the grip (`touch-action: none` there), so a finger elsewhere still scrolls. Moves are tracked on `window` without pointer capture, so a press that never moves stays a click and a card's title still opens it; a finished drag swallows the click that follows. Escape cancels. The grip and the menu show only when `canMove()`: `db` and `canEdit`.
- **Form** (`form`): the form, then a receipt with the reference. It never shows other reports. The document title is "Beacon".
- **Apps** (`apps`): the app list, with add, change and remove. The document title is "Beacon apps".

Which view a link opens: `view=form` or `view=board` decide outright. Otherwise a link with `app` plus any of `version`, `build`, `bundle`, `commit`, `repo`, `os`, `osVersion`, `device` or `arch` (`APP_DETAIL_KEYS`) opens the form, because `BeaconInbox.url` always adds some of those. Every other link opens the dashboard; `app` alone selects that app's tab. A receipt kept in `sessionStorage` across the doorbell's reload reopens the form unless the link says `view=board`.

The reports subscription starts the first time the dashboard or Apps view is shown, so a tester who only uses the form never loads every report.

**The app list.** Saving writes `apps/<id>` with `set`, keeping any field the page does not know from the existing document, and leaves out an empty `repository` or `folder`. The id is checked against `^[a-z0-9]+(?:-[a-z0-9]+)*$` (at most 40 characters) and must be unused; it cannot change after the first save. `repository` must look like `owner/name` and is required when `tracker` is `github`; `folder` may not start with `/` or contain `..`. Removing deletes `apps/<id>` only, after an inline confirmation that counts the app's reports; the reports are never touched. The add, change and remove controls show only when `claude.use("user")` resolves and `canEdit()` is true; when the namespace is `null`, the page leaves the decision to the store's own rules, as it does for Approve and Decline.

**Impact.** Each row and the opened report show an inline SVG per impact level (`IMPACT_ICON`): a filled stop sign for `blocked`, a filled triangle for `slowed`, an outlined circle with a bar for `irritating`, a small open circle for `noticed`. Each is a `role="img"` span whose `aria-label` and `title` are the impact wording.

### Query keys

The page reads these keys from the link, and `BeaconInbox.Key` in `InboxLink.swift` is the Swift side of the same list:

`app` `bundle` `version` `build` `commit` `repo` `os` `osVersion` `device` `arch` `locale` `tz` `appearance` `textSize` `reporter` `area`

They fill the page's `ctx` object, except `app`, which picks the app, and `reporter` and `area`, which fill form fields. A missing `locale` falls back to the browser language and a missing `tz` to the browser time zone. `view` is read only by the page. `BeaconInbox.url` leaves out empty values and keeps any query the page URL already had. `InboxLinkTests.everyKeyIsOneThePageReads` compares `BeaconInbox.Key` against a list copied from the page, so add a new key to the page, the enum and that list together.

`app` matches an app by id or by name, case-insensitively. When the link also carries `version`, the app picker is locked.

### Screenshots of the page

The pictures of the page in the documentation (`docs/assets/page-*.png`) are taken from `Inbox/index.html` with made-up sample data. To retake them after a visible change:

```bash
Scripts/page-screenshots/take.sh
```

It needs Google Chrome in `/Applications` and `python3`. It copies the page into a temporary folder behind `Scripts/page-screenshots/stand-in.js`, serves it on `127.0.0.1:8737`, and saves each view with headless Chrome in light mode. `stand-in.js` answers `claude.use("db")`, `use("artifact")` and `use("user")` from memory, with sample apps and reports whose names and words are invented. Its `?shot=` parameter picks the state: `dashboard`, `decision` (a report waiting on a decision, opened), `kanban` (the board layout), `card` (a card opened from the board), `apps`, `first-run` and `form`. The stand-in is never part of the published page. Sample data stays made up: no real people, apps or report text.

### Storage

The artifact's database holds JSON documents at slash paths. A document is at most 256 KiB. Writes are last-writer-wins.

```
apps/<id>                          seeded with write_db; the page never writes it
  name, platform, repository, folder, tracker ("github" | "board"), prefix (optional),
  agentAccounts, ownerAccounts (optional): GitHub logins. An issue by an agentAccounts login shows as Claude; a GH- issue by an ownerAccounts login with no Beacon metadata (an agent session filing through the owner's own sign-in) also shows as Claude, in the mirror and on the page.
  reporterLookup (optional): {url, tokenEnv}. The mirror POSTs {"accounts": [...]} to url
  with "Authorization: Bearer <$tokenEnv>" and expects {"reporters": {account: {name, email}}};
  the answer becomes the report's reporter on the board only, never the issue

reports/<BN-reference>             written by the page on send
  reference, kind, filedAt (ISO 8601), status ("new"), title, reporter (string),
  impact, area, attachmentCount, userAgent, source ("beacon-inbox"),
  app {id, name, repository, platform},
  body   bug: {kind, whatHappened, expected, steps[], reproducibility}
         feature-request: {kind, whatIWant, why, idea}
         change-request: {kind, whatToChange, instead, why}
         feedback: {kind, message}
  context {app, bundle, version, build, commit, repository, os, osVersion, device,
           architecture, locale, timeZone, appearance, textSize}   strings, "" when unknown
  written by the pickup:
  status, issueNumber, issueURL, issueFiledAt, finding {intent, citations[], verdict},
  triageNote, fixCommit, triagedAt, duplicateOf, column, columnAt
  written by the page for the owner:
  Approve, or dragging a card to To do: status "approved",
    approval {decision "approved", note, at}, statusBeforeApproval, column "upnext", columnAt
  Cancel: status "declined" or "duplicate", approval {decision, note, at}, statusBeforeApproval
  Withdrawing (To do to Triaged): status <statusBeforeApproval or "triaged">, approval null,
    statusBeforeApproval null, column "todo", columnAt
  Any other move: status for the column (Backlog backlog, Inbox filed, Triaged triaged,
    In progress triaging, Done auto-fixed, Deployed deployed), column, columnAt
  written by mirror-board.py: ticket ("UCP-163", the app's prefix and the issue number),
    pullRequest {number, url, state "draft"|"open"|"merged"}, fixCommit, and status/column when a
    beacon/<issue>-* branch or open PR (triaging, inprogress) or a merged PR (auto-fixed, done) names the issue
  written by the worker (Triage/WORKER.md): work {by "beacon-worker", startedAt, branch, attempts, statusBefore, finishedAt},
    blocked {reason, note, tried, branch, at, commentURL} with the flag "Blocked" in flags,
    claudeReply {text, at} when answering the flag "Ask Claude"
  Change status and flags: the status in its plain form, flags [..], ownerNote
  Every owner write also sets editedAt (mirror-board.py leaves its status and
    column alone but still copies title and body from a GH-* issue;
    push-edits.py copies it to the issue).
  column is one of "backlog", "reported", "todo", "upnext", "inprogress", "done", "deployed"

reports/<BN-reference>/attachments/<n>    one document per image, n from 1
  filename, contentType ("image/jpeg"), dataURL, byteCount, width, height,
  originalByteCount, reference, order
```

The page reads `name`, `repository`, `platform` and `tracker` from `apps`, and writes all five fields from its Apps view. The pickup reads `folder` and `tracker`. The page's reference is `BN-` plus 3 random bytes in uppercase hex, so it has the same form as the sheet's reference.

The page knows these status values (its `STATUS` map): `new`, `filed`, `triaging`, `auto-fixed`, `needs-human`, `approved`, `declined`, `needs-info`, `cannot-reproduce`, `working-as-intended`, `triaged`. The old `expectation-mismatch` still renders, as Needs your decision. Any other value renders as a grey pill showing the raw value. The board wording for each is in [How it works](../docs/how-it-works.md).

**Images.** The browser shrinks each image with `createImageBitmap` and a canvas to at most 1600 px on the long edge (`IMAGE_MAX_EDGE`). It encodes JPEG at quality 0.85, 0.75, 0.65, 0.55 then 0.45 until the result is at most 180 KiB (`IMAGE_TARGET_BYTES`), and refuses the image if it is still larger. A report holds at most six images (`IMAGE_MAX_COUNT`). Images come from the file picker (`accept="image/*"`) or a paste. Each image is its own document so the board can list reports without loading pictures.

### The doorbell

After the report and its images are written, the page calls:

```js
artifact.publish({ "data/doorbell.json": JSON.stringify({ reference, filedAt }) })
```

This is the files form of `publish`. It mints a new artifact version and leaves the sending view running. A Claude Code session watching the artifact is told about new versions; database writes alone are not new versions.

If the publish is refused (`not_writer`, `capability_disabled` or another code), the report is already in the database and a scheduled pickup finds it. The page logs the code to the console and shows the tester the normal receipt.

### Runtime facts

- `claude.use("db")` and `claude.use("artifact")` resolve after the script's first run, or to `null`. The page renders without them. When `db` is `null`, it shows the "can't reach the inbox" line.
- An artifact that declares `db` is organization-internal. Every reader and writer is a signed-in member of the owner's Claude organization, and it cannot be shared publicly.
- By default only viewers with "Can interact" or higher write shared documents. A view-only viewer cannot send a report.
- Publishing a version needs "Can edit". A tester with "Can interact" can send, but the doorbell is refused with `not_writer`.
- The dashboard subscribes with `onSnapshot` to `reports`, ordered by `filedAt` descending, limit `REPORT_LIMIT` (1000). A report with `hidden: true` is dropped when the snapshot arrives. The reporter filter lists the names on the selected app's reports (`renderReporters()`); the orders are in `ORDERS` and every list and column sorts with `sortBy()`. **My order** (`ORDERS.custom`) sorts by `sortOrder`, a number the page writes on a report (never `editedAt`, so the mirror and `push-edits.py` ignore it); a report with none sorts above the numbered ones. Every list on screen (`board:<column>`, `stage:<stage>`, `zone:<zone>`, `triage:todo`) carries `data-list` and is kept whole in `lists` during `renderBoard`. A drop or an arrow calls `placeAfter(list, report, previousRef)`: it writes one number between the neighbours' when both have numbers, else numbers the whole list in steps of 1000 (only changed reports are written). Placing anything switches all three layouts' remembered order to `custom`. Each column and list shows a page at a time through `capped()`, and `safely()` turns a report the page cannot draw into a plain line instead of a blank board. `Scripts/mirror-board.py` keeps the board in step with the GitHub issues (Triage/PICKUP.md, Part 0). The page subscribes to `apps`, ordered by `name`, in every view.
- `claude.use("user")` is asked for `canEdit()` only; nothing is declared for it.

## The pickup

The pickup is a Claude session that follows `Triage/PICKUP.md`. The prompt has four values to fill in: `BEACON_PAGE`, `BEACON_REPO`, `CODE_ROOT` and `NOTIFY`.

| Runner | When it runs | Local files and tools |
|---|---|---|
| An interactive Claude Code session watching the artifact | When the doorbell publishes a new version | Yes |
| A Desktop scheduled task | On its schedule, minimum interval 1 minute, while the machine is on | Yes |
| A cloud routine | On its schedule, minimum interval 1 hour | No: a fresh clone of the repository |

The database calls go through `read_db` and `write_db` (in Claude Code, the `ArtifactData` tool):

```
read_db   query  collection=reports  where=[["status","==","new"]]
read_db   list   collection=reports/<ref>/attachments  out_dir=<scratch>   (decode each dataURL)
read_db   query  collection=reports  where=[["app.id","==",<id>]]          (earlier findings for duplicates)
write_db  update collection=reports  doc_id=<ref>  data={status, issueNumber, issueURL, issueFiledAt, ...}
write_db  set    collection=apps     doc_id=<id>   data={name, platform, repository, folder, tracker}
```

The GitHub calls, for apps with `tracker: "github"`:

```bash
gh issue list --repo <owner/name> --label beacon --state all --limit 100 --json number,title,labels,body
gh issue create --repo <owner/name> --title ... --label beacon --label type:<kind> --label impact:<impact> --body ...
gh issue comment <n> --repo <owner/name> --body ...
gh issue list --repo <owner/name> --label beacon --state open --search "-label:triaged -label:needs-info"
```

Order of work, as the prompt states it:

1. Query reports with status `new`. For each, oldest first, read its images and its app.
2. Compare it with earlier reports for the same app that carry a finding. On a match, set `duplicateOf`, copy the status, finding and note, and comment on the existing issue.
3. Otherwise search the repository's `beacon` issues. On a match, comment and reopen if closed. With no match, create the issue.  Attachments go into the board's file store (`upload_asset`), never onto a branch, and the issue says which files are on the board report.
4. Write `status: "filed"`, `issueNumber`, `issueURL` and `issueFiledAt` back to the report.
5. Triage the open `beacon` issues by the triage skill (gates 1 to 4), `impact:blocked` first, and queue passing bugs in To do. Write every outcome back to the page report: status, finding, triageNote, triagedAt, column. Building is the worker's.
6. For apps with `tracker: "board"`, skip GitHub and work each new report from its record.
7. Send one line to `NOTIFY` with counts only when new user reports were triaged.

The worker (`Triage/WORKER.md`, an hourly scheduled task) is a second prompt. Per run: link branches and pull requests (`mirror-board.py`), answer reports flagged Ask Claude, then work reports in column `upnext` (status todo or approved, not flagged Waiting for human or Blocked), at most `MAX_PER_RUN`. It claims a report with a pinned write (`work`), builds on `beacon/<issue>-<slug>`, merges or opens a pull request (flag Needs PR approval), and on failure writes `blocked`. It messages the owner only when it is stuck itself, tracked in a local state file.

## The native sheet

`FeedbackSession` in `BeaconUI/FeedbackSession.swift` owns one report from start to finish. Its steps: `consent`, `pickKind`, `form`, `review`, `questions`, `sending`, `done`, and `noReporter` when `currentReporter` returns `nil`.

Every sentence that depends on where reports go comes from `ReporterWords` in `BeaconCore/ReporterWords.swift`, chosen by the transport's `destination`. `.gitHub`, returned only by `GitHubIssueTransport` and `SignedInGitHubIssueTransport`, keeps the GitHub wording and the link to the issue. `.team`, the protocol's default, says "the team", shows no link except a folder on the device, asks for an optional contact, and picks the team privacy notice. `FallbackTransport` takes its primary's destination. `ReporterWords.everySentence()` lists the team sentences for the test that holds them free of "GitHub", "issue", "repository" and "label".
On send, the session:

1. Runs the on-device check once, if it is available. If it returns questions, it shows them. Answers are appended to the matching field, never replacing it.
2. Sweeps every attachment for secrets.
3. Renders the issue, then sweeps its body.
4. Saves the report with `ReportArchive.save` to `reportArchiveDirectory`.
5. Calls the transport. On success, writes the receipt beside the saved copy as `receipt.json` with `ReportArchive.recordReceipt`, which is where a relay's issue number and link are kept. On an error, the receipt says the report is saved and where, with `isFiled: false`.

`admit(_:)` applies the size limits to every attachment, whatever produced it: 25 MiB per file (`AcceptedFormats.maximumFileBytes`) and 60 MiB in total (`maximumTotalBytes`). The session stops a recording itself at `maximumRecordingSeconds` (default 180). A recording failure is kept on the session as `recordingProblem`, because on iOS the view that pressed stop is gone by the time the answer arrives.

On iOS, while recording, the sheet shrinks to `BeaconSheet.recordingDetent` (112 points high). It sets `presentationBackgroundInteraction(.enabled)` so the app is usable behind it, and `interactiveDismissDisabled` so a swipe cannot lose the recording.

## Transports

`ReportTransport` (in `BeaconCore`) has `destinationDescription`, shown on the review screen, `destination` (`.gitHub` or `.team`, default `.team`), and `submit(ReportSubmission) async throws -> SubmissionReceipt`. `ReportSubmission` carries the report, the rendered `IssueDraft` and the swept attachments. `SubmissionReceipt` carries `summary`, `issueNumber?`, `url?` and `isFiled`.

| Transport | Needs | Does |
|---|---|---|
| `GitHubIssueTransport(client:)` | A GitHub token for the repository; the device flow asks for the `repo` scope | Creates the issue. It carries no files: GitHub's API cannot attach one, and a phone sending straight to GitHub has no way into the board's file store, so the issue lists the files and says they were kept on the device. Apps whose reporters attach files use the relay |
| `SignedInGitHubIssueTransport(owner:repository:account:)` | A `GitHubAccount` somebody has signed in to | Reads the token from the keychain at submit time, then does what `GitHubIssueTransport` does. A `401` signs the account out, so the next report offers sign-in rather than failing again |
| `RelayTransport(endpoint:appToken:destinationName:maximumEncodedBytes:)` | A relay you run, such as `Relay/supabase-edge` | Checks the base64 size of the attachments against `maximumEncodedBytes` (30 MiB), then `POST`s JSON `{title, body, labels, reference, account, anonymous, app, contact?, attachments: [{filename, base64}]}` with `Authorization: Bearer <appToken>` when set. `app` is the bundle identifier. Reads `issue_number` and `html_url` into the receipt without showing them. On failure it shows `ReporterWords.refusal(status:)` or `notReachable`, never the relay's `error` or the system's message. Its destination is `.team` |
| `LocalBundleTransport(folderProvider:handoverInstruction:)` | Nothing | Returns the folder from `folderProvider` with `isFiled: false` |
| `FallbackTransport(primary:fallback:onFallback:)` | Two transports | Tries `primary`. On an error, calls `onFallback`, submits to `fallback` and prefixes the receipt summary with why |

The archive folder is `<yyyy-MM-dd-HHmmss>-<reference>` inside `reportArchiveDirectory`. It holds `report.json` (without attachment bytes), `issue.md` (title, labels and body) and `attachments/` with each file under a flattened name. The default directory is `Application Support/<app name>/Beacon/reports`.

## GitHub calls

`GitHubClient` in `GitHubClient.swift` calls `https://api.github.com` with `Authorization: Bearer <token>`, `Accept: application/vnd.github+json` and `X-GitHub-Api-Version: 2022-11-28`. It uses only published endpoints.

| Method | Path | Used by |
|---|---|---|
| `POST` | `repos/{owner}/{repo}/issues` with `{title, body, labels}` | `createIssue`, returns `number` and `html_url` |
| `GET` | `user` | `currentLogin` |
| `PUT` | `repos/{owner}/{repo}/contents/{path}` with `{message, content (base64), branch}` | `putFile`, returns `content.html_url` |
| `GET` | `repos/{owner}/{repo}/git/ref/heads/{branch}` | `ensureBranch`: does the branch exist, and the default branch's head |
| `GET` | `repos/{owner}/{repo}` | `ensureBranch`: the default branch name |
| `POST` | `repos/{owner}/{repo}/git/refs` with `{ref, sha}` | `ensureBranch`: create the branch from the default branch's head |

`GitHubClient.explain(status, message)` turns a failed status into a sentence a reporter can act on:

| Status | Meaning given |
|---|---|
| 401 | The sign-in expired |
| 403 with "rate limit" in the message | Rate-limited, the report is saved, try again in a few minutes |
| 403 | The account cannot file into that repository |
| 404 | The repository cannot be found or seen |
| 410 | Issues are switched off on that repository |
| 422 | GitHub refused the report as written, with its message |
| Other | GitHub's own message |

## Device flow

`GitHubDeviceFlow(clientID:scopes:)` in `DeviceFlow.swift` signs a reporter in without a client secret. `scopes` defaults to `["repo"]`.

- `begin()` posts to `https://github.com/login/device/code` and returns `Challenge {userCode, verificationURL, deviceCode, expiresAt, pollInterval}`. Missing values default to 900 seconds to expire and a 5-second interval.
- `awaitToken(_:)` polls `https://github.com/login/oauth/access_token`. `authorization_pending` keeps polling, `slow_down` adds 5 seconds to the interval, `access_denied` throws `declined`, and `expired_token` throws `expired`.
- `begin()` explains a refusal through `explainRefusal(_:)`. GitHub answers an unregistered client id with `{"error": "Not Found"}` and no description, so that case names the Client ID rather than blaming the network.
- `GitHubTokenStore.save`, `read` and `delete` keep the token in the keychain as a generic password, service `beacon.github`, accessible after first unlock. `write(_:account:service:)` returns the `OSStatus` instead of a Bool, and `explain(_:)` turns it into a sentence: `errSecMissingEntitlement` means the build is unsigned and has no keychain.
- `GitHubAccount(clientID:service:)` is what a host uses. `login` and `token` read the keychain, `reporter` is what `currentReporter` returns, `connect(token:)` asks GitHub whose token it is and keeps both items, and `signOut()` removes them. Two items live under the service: the token under the login, and the login under `.signed-in-login`, a name no GitHub login can take.
- `BeaconSheet` shows `GitHubSignInView` in place of "you'll need to be signed in" when the host passed a `gitHubAccount`. Signing in rebuilds the session, so the reporter lands on consent or the kind picker with nothing retyped.

The adopter registers the OAuth app under their own account. The steps are in [GitHub setup](../docs/setup-github.md).

## Diagnostics

- **`BeaconLog.shared`**: an in-memory ring, default capacity 2000 lines (minimum 50), default minimum level `info`. Each line also goes to the system log under its category. `category("sync")` returns a writer for one category. The last `logTailLineCount` lines (default 400) ride on every report.
- **`EnvironmentProbe.snapshot()`**: OS name and version, device model, architecture, locale, time zone, memory, free disk, and whether `SystemLanguageModel.default` is available, read as state without running the model. On macOS it adds appearance and reduced motion, and on iOS also text size. The model is `hw.model` on macOS, and `hw.machine` on iOS. In the iOS Simulator it is `SIMULATOR_MODEL_IDENTIFIER` plus ` (Simulator)`.
- **`FileTreeScanner.scan`**: calls `contentsOfDirectory` and `resourceValues` only and never opens a file. It walks breadth-first, bounded by `maximumDepth` (default 4) and `maximumEntries` (default 800). Directories in `FileTreeRoot.defaultSkips` are listed as `(skipped)` and not walked. It sets `truncated` when it stops early and redacts the root path.
- **`ContextCollector(configuration:log:).collect()`**: assembles `ReportContext`, with the folder scan off the main actor.
- **`ReportArchive(directory:)`**: `save(_:)` returns `SavedReport {folder, reportJSON, issueMarkdown, attachments}`. `saved()` lists saved folders, newest first.

## Capture

`MacCapture.swift` and `IOSCapture.swift` present the same three names, so `FeedbackSession` has one code path: `ScreenPermission.ensure()`, `ScreenCapturer().screenshot()`, and `ScreenRecording.start(maximumSeconds:)` with `finish()` and `cancel()`.

| | macOS | iOS |
|---|---|---|
| Screenshot | ScreenCaptureKit, `SCShareableContent.currentProcess`, the largest on-screen window over 80 points in each direction | `UIGraphicsImageRenderer` over the key window's root view controller's view with `drawHierarchy`. A presented sheet sits beside that view, so the picture shows the app and not the form |
| Recording | `SCRecordingOutput` to `.mp4`, 12 frames per second, cursor shown, `capturesAudio = false` | `RPScreenRecorder.shared()` with microphone and camera off, stopped with `stopRecording(withOutput:)` to `.mov` |
| Permission | `ensure()` checks `CGPreflightScreenCaptureAccess`, then asks with `CGRequestScreenCaptureAccess` | No preflight. `ensure()` returns `isAvailable`. Declining the system prompt becomes `CaptureError.permissionDenied` |

`Capture.swift` holds the shared parts:

- `CaptureError`, whose sentences name the platform through `PlatformWording`.
- `RecordingFrames.extract(from:count:)`: `AVAssetImageGenerator` pulls `count` PNG frames (default 6, at least 2), evenly spaced from 0.05 seconds in to 0.05 seconds before the end, long edge at most 1600 px. A recording always attaches the video, then its frames.
- `PickedMedia.attachments(data:type:)`: a photo or video from the library. Photos are re-encoded from their pixels so location and camera metadata are dropped. Videos get frames like a recording. Formats outside `AcceptedFormats` are refused.

`AcceptedFormats` accepts text and source files, images (`png`, `jpg`, `jpeg`, `heic`, `heif`, `gif`, `webp`, `tiff`, `bmp`), `pdf`, and video (`mov`, `mp4`, `m4v`). The full lists are in `Attachment.swift`.

## On-device check

`CompletenessReviewers.standard()` returns `OnDeviceCompletenessReviewer` where Foundation Models can be imported, and `NoReviewer` otherwise.

- `OnDeviceCompletenessReviewer` runs a `LanguageModelSession` with greedy sampling. The model answers in a `@Generable` `Verdict`: `readsAsComplete` and at most three questions, each with a `field`, `question` and `reason`.
- Questions decide the result: any question means `readsAsComplete` is `false`. Blank questions are dropped. An unknown field name falls back to `what-happened`.
- The check gives up after 20 seconds (`timeout`), or on any error, and the report goes as written with `source: .skipped`.
- `NoReviewer` returns `CompletenessReview.notReviewed`, with `source: .unavailable`, so a report says it was not reviewed.
- `availability()` reads `SystemLanguageModel.default.availability` without starting a session.

## Consent

`ConsentNotice` holds three versioned notices: `current` (`2026-09-07.1`) for the GitHub account transports, `team` (`2026-10-06.team.1`) for a signed-in reporter on any other transport, and `teamAnonymous` (`2026-10-07.anonymous.2`) for an anonymous one. They share their last three points. `BeaconConfiguration.consentNotice(for:)` picks one through `ReporterWords.notice(for:organizationName:)`. `naming(_:)` replaces `$ORG` with `organizationName`. Acceptance is stored per version and per account through `ConsentStoring`. The default `UserDefaultsConsentStore` uses keys `beacon.consent.<accountID>`. Changing any wording means changing the version, and every reporter is asked again.

An anonymous reporter's name and email live in `ReporterIdentity` (`BeaconCore/ReporterIdentity.swift`), kept through `ReporterIdentityStoring` (default `UserDefaultsReporterIdentityStore`, key `beacon.reporter-identity`). `Reporter.carrying(_:)` applies it, and only when `acceptsRememberedIdentity` is true: a host reporter with its own name or contact wins. `FeedbackSession` loads it at the start and saves it on consent and on send; `IdentityBlock` in `BeaconUI` is the one view that edits it. Files added by choosing or dropping both go through `FeedbackSession.addFiles`, and the size limits are `AcceptedFormats.sizeRefusal`.

## The indexer

```bash
swift run beacon-index --source <dir> --output <file> [--app-name <name>] [--overrides <file>] [--commit <sha>] [--quiet]
```

`--output` defaults to `<source>/BeaconIndex.json`. The flags are documented in [the options reference](../docs/options.md).

How it builds the map:

1. **Build units.** The folders under `Sources/` when it exists, otherwise the top-level folders. Common build, dependency and test folders (including `Tests`) are ignored.
2. **Screens.** In each `.swift`, `.m` or `.mm` file: a `// beacon:screen Name` comment, or a type that conforms to `View`, `NSViewController`, `UIViewController`, `NSWindowController` or `Scene`. `// beacon:ignore` on the line skips it. Names are split from camel case with the `View`, `ViewController`, `WindowController`, `Screen` or `Scene` suffix dropped, so `ProjectSettingsView` reads "Project Settings".
3. **Overrides.** A JSON file with `areas` keyed by generated id (`name`, `blurb`, `hidden`, `absorbs`), `extraAreas`, and `ignore` (folder names). `absorbs` is applied first.
4. **Output.** `BeaconIndex.json` with `schemaVersion` 1, sorted by name.

`BeaconIndex.decode` refuses a map with a newer `schemaVersion`. `loadFromBundle(_:)` reads `BeaconIndex.json` from a bundle. `hiddenFromReporters` areas stay routable but are not offered on the picker. CI runs the indexer on this package and fails if the output file is empty.

## Seeding and reproduction

`BeaconSeed.applyIfRequested(into:)` replaces the host's data directory with a seed folder at launch. It acts only when `BEACON_SEED_ENABLE` is `1` and `BEACON_SEED_DIRECTORY` names an existing folder. Every outcome returns `Result {applied, explanation}`. `isReproductionRun()` is true when `BEACON_SEED_ENABLE` is `1`.

| Workflow | Trigger | Runner | What it does |
|---|---|---|---|
| `beacon-reproduce.yml` | `workflow_dispatch` with `issue` (required), `commit`, `seed` (default `default`) | `macos-26`, 30-minute limit | Checks out the commit, runs `swift build`, sets both seed variables to `Triage/seeds/<seed>`, then fails on purpose at the run step until it is pointed at the app's UI test scheme. Uploads `.xcresult` bundles and screenshots |
| `beacon-triage.yml` | Weekdays at 08:00 UTC, or `workflow_dispatch` with an optional `issue` | `ubuntu-latest`, 45-minute limit | Runs `anthropics/claude-code-action@v1` with `/beacon-triage`, using the `CLAUDE_CODE_OAUTH_TOKEN` secret |
| `ci.yml` | Push to `main`, pull requests | `macos-26`, 20-minute limit | `swift build`, `swift test`, and the indexer on this package |

`beacon-triage.yml` does not start `beacon-reproduce.yml`; each is run on its own. Runner facts and costs are in [CLOUD-REPRODUCTION.md](CLOUD-REPRODUCTION.md). `Scripts/beacon-adopt-github.sh` creates `Triage/seeds/` in the app repository.

## Operating the page

- **Republish** after any change to `Inbox/index.html`: call the Artifact tool with `file_path` set to the file and `url` set to the artifact. Omit `capabilities` so `db` and `artifact` carry forward, and omit `favicon` so it keeps its icon.
- **Add an app**: the page's **Apps** view. From a Claude session, the same write is one `write_db` set on `apps/<id>` with `name`, `platform`, `repository`, `folder` and `tracker`. No republish is needed; the page reads `apps` live.
- **Move an app off GitHub**: **Change** in the Apps view, then **On this page**. From a Claude session, `write_db` update `apps/<id>` with `tracker: "board"`.
- **Create labels** on a repository: `Scripts/beacon-labels.sh <owner/repo>`, with `gh` signed in.
- **Give a tester access**: share the artifact with "Can edit" so the doorbell publishes. "Can interact" can send, and a scheduled pickup finds the report.
- **Inspect the store** from a session: `read_db` list `reports`, get `reports/<ref>`, or list `reports/<ref>/attachments` with an `out_dir`.

Before republishing, check the script parses, for example with `node -e "new Function(<script body>)"`. That check does not catch errors that happen at load, so open the page and send a report.

## Tests

Run the tests on the Mac:

```bash
swift test
```

Run the same suites on the iOS Simulator:

```bash
xcodebuild test -scheme Beacon-Package -destination 'platform=iOS Simulator,name=iPhone Air'
```

The source declares 132 tests. On the Mac, `swift test` runs 131 in 31 suites: one test in `DiagnosticsTests` builds only for iOS. `LiveTransportTests` is skipped unless `BEACON_LIVE_GITHUB_REPO` and `BEACON_LIVE_GITHUB_TOKEN` are both set. It files a real issue, so close it afterwards.

| Target | Covers |
|---|---|
| `BeaconCoreTests` | Completeness rules, issue rendering, the secret sweep, accepted formats, consent, the app map, seeding, the inbox link, platform wording |
| `BeaconDiagnosticsTests` | The log ring, the folder scan (a known string written into a scanned file is asserted absent), the archive, the environment probe |
| `BeaconGitHubTests` | The transports, GitHub's status codes as sentences, the relay's size limit, payload and receipt, the guard that no team sentence names GitHub, and the live test |
| `BeaconIntelligenceTests` | Honest unavailability, the prompt's fields, and how a verdict becomes a review |
| `BeaconCaptureTests` | Frame offsets and extraction, picked photos and videos, metadata removal, refused formats, platform sentences |

The reference relay has its own tests, with no network: run `deno test supabase/functions/beacon-relay/` in `Relay/supabase-edge`.

`BeaconUI`, `Beacon` and the page have no automated tests. A change to the sheet is walked in `Examples/BeaconExample` on each platform it touches.

## Conventions

- Every documentation page has `*Last updated: YYYY-MM-DD*` under its title. Change the date when you change the page.
- Kinds, impacts, statuses and labels are defined once, in `IssueRenderer.Labels` and the page's `STATUS` map. A copy elsewhere needs a test that holds it equal.
- Deployment facts (the page URL, a repository, a folder, a branch) come from configuration or from the system, never from a literal at the point of use.
- Anything a reporter reads that names the device goes through `PlatformWording`.
- Platform differences live behind one shared name. Use `#if` in a view body only when a platform lacks the control, as in `exclusiveChoiceStyle()` and `FlowingButtons`.
- Build a change to `BeaconUI`, `BeaconCapture` or `BeaconDiagnostics` for the iOS Simulator as well as the Mac, because CI builds only on macOS:

```bash
xcodebuild build -scheme Beacon -destination 'generic/platform=iOS Simulator'
```

- On a release, bump the version in `plugin.json` and `marketplace.json` and the tag together.

## Decisions

**A bug cannot be filed without what was expected, what happened and the steps.** Only the reporter knows them, and they cannot be recovered later. The rule is deterministic, so it holds on every device with or without a model, and placeholder answers are refused too.

**The on-device check asks and never blocks.** It is a model's opinion about prose, so it asks at most three questions, once, never rewrites the reporter's words, and the reporter can always send.

**The check runs on the device or not at all.** A report is someone's unredacted description of their work, so it never goes to Private Cloud Compute or a server.

**Beacon reads about files, never inside them.** The folder scan lists names and sizes because the layout answers most questions. Files the reporter attaches are the only files read.

**The reporter is told first who a report comes from.** A report that cannot be followed up is rarely fixed, so a signed-in reporter's report goes with their account. An app whose users have no accounts reports anonymously instead, and asks for a way to reach them that they may leave blank. The consent wording is versioned, and the version accepted is recorded on each report.

**A reporter with no GitHub account never sees GitHub.** On the relay the repository is private and the reporter cannot open it, so naming it, or linking to it, only tells them where their words went. The words for both routes sit in one file, and a test reads every team sentence.

**The secret sweep runs last and shows what it found.** Running last means nothing is added after it. Silent scrubbing would hide a leak in the host app's logging.

**Only formats the triaging agent can read are accepted.** An attachment nobody can read adds nothing. A recording always carries still frames, because an agent cannot watch video.

**Only the host app is captured.** On macOS the capture asks only for this process's windows, and on iOS the screenshot is drawn from the app's own views. The reporter does not have to trust that nothing else is recorded.

**Beacon has no severity.** The reporter says what it costs them (`impact:`); nothing else ranks a ticket.

**A report is saved to disk before it is sent.** The network is the one part nobody controls, so a failed send never loses a report.

**Attachments go to the board's file store, never to a branch.** The issue API cannot take a file and the browser uploader is not a published endpoint, so no GitHub route carries files. The Beacon page stores files itself (the `assets` capability: 32 MiB each, pictures, video, PDF, text; the report keeps `attachments` ids). A relay holds the files it receives in its own private bucket until the pickup moves them to the store with `upload_asset`; the direct GitHub transports send the words only.

**The reproduction workflow fails until it is wired.** A half-configured workflow that passes would report a green run that proved nothing.

## The one list of labels

`Scripts/labels.json` is the only list of GitHub labels Beacon allows. If a label, status, flag or priority is not in it, it does not exist on GitHub. Each entry has its `name`, `color`, `description`, the `board` word it maps to, whether an `agent` may set it, and, for a status, the board statuses it stands for (`boardStatus`), the column it puts the ticket in and the reason it closes the issue. A flag also has a one-sentence `tip`. `area:` is the one allowed prefix, set by the app from its index.

Four scripts read it, through `Scripts/labels.py`, and none holds a second copy: `beacon-labels.sh` (creates the labels in a repository; `--prune` deletes every other label), `mirror-board.py`, `push-edits.py` and `beacon-ticket.py`. The board page cannot read the file, so it carries the flag words and tips as `FLAG_INFO`; `Scripts/test_labels.py` fails when the two differ.

Whenever an agent sets a flag it may set (Needs your decision, Needs more info, Can't reproduce, Waiting for human, Blocked, Needs design), the report's status becomes To Triage. The mirror and the board both do it, so it holds whichever runs first.

### The Beacon command

`Scripts/beacon-ticket.py` is the one way a session touches a ticket. Sessions never use GitHub issues directly.

```
python3 Scripts/beacon-ticket.py file    --repo neori --kind bug --title "..." --body-file body.md [--impact blocked] [--flag "Needs design"] [--status todo]
python3 Scripts/beacon-ticket.py comment --repo neori --issue 12 --body-file note.md
python3 Scripts/beacon-ticket.py flag    --repo neori --issue 12 "Needs design"
python3 Scripts/beacon-ticket.py unflag  --repo neori --issue 12 "Needs design"
python3 Scripts/beacon-ticket.py status  --repo neori --issue 12 declined
python3 Scripts/beacon-ticket.py show    --repo neori --issue 12
```

Put `--dry-run` before the subcommand to print the GitHub calls and write nothing. Repo keys: `up-coast-portal`, `coast`, `neori`, `keto-tracker`, `lighter-brighter-steady`, `beacon`. It refuses any value not in the list, a body that is empty, under 200 characters or only a file path, and a bug without the headings "What they expected", "What actually happened" and "Steps to see it". It uses the REST API through `gh api`, so it works where GraphQL is blocked, and runs as the `upcoastai` account when that account is signed in, the default account otherwise. A new ticket may start as `backlog`, `todo` (approved work) or `triaged`; filing with a flag puts it in To Triage.

After it writes GitHub it prints the board document to write: its `reference` is `GH-<board key>-<number>` (the board's key for `up-coast-portal` is `ccm-replacement`), with the status, column and flags. The session writes that document to the board. Test it with `python3 Scripts/test_labels.py`.
