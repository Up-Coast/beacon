# The dashboard

*Last updated: 2026-12-02*

The dashboard is where the owner reads every report from every app on the Beacon page, and what happened to each. One page serves all your apps: each app has its own tab, with its own counts. The pickup writes the outcomes. The one thing you write is your decision on work that waits on a person.

## Open it

Open your Beacon page link. The page opens on the dashboard:

```text
https://claude.ai/code/artifact/…
```

The bar at the top of the page switches between three views:

| View | What it is |
|---|---|
| **Reports** | The dashboard. |
| **Send a report** | The report form testers fill in. |
| **Apps** | The list of apps the page collects reports for. See [Add and change apps](#add-and-change-apps). |

The switch works inside the page, so it works however the link was opened. A link from the Beacon button inside an app opens the form instead, because it carries the app's name and details. To send someone straight to the form from a plain link, add `?view=form`. `?view=board` opens the dashboard, as the plain link does.

The dashboard updates live, newest report first, and loads the latest 1,000. A long list or column shows 25 cards (50 rows in the list layout) and a **Show more** button for the next page; changing the app, a filter or the search starts over.

![The dashboard showing all apps: a tab per app, four counts, the filters, and the reports that wait on a decision listed first](assets/page-dashboard.png)

The dashboard, the Apps view and the form in these pictures show made-up sample apps and reports.

## Set up the dashboard from scratch

1. **Publish the page.** In Claude Code, in your Beacon checkout, ask Claude to publish `Inbox/index.html` as an artifact with the `db` and `artifact` capabilities. Keep the link. [Setup: the Claude-only path](setup-claude-only.md) step 2 has the exact request.
2. **Open the link.** The page opens on the dashboard. With no apps yet, it shows **No apps yet**.
3. **Add your first app.** Click **Add your first app**, fill in the name, platform and where its reports are worked, and click **Save the app**. The fields are under [Add and change apps](#add-and-change-apps).
4. **Share the page** with each tester, with edit access, from the page's share menu.
5. **Point the app at the page.** Put the Beacon button in the app with the page link ([Quickstart](quickstart.md) steps 1 to 3). The button opens the page's form with the app chosen and its version, build and device filled in.
6. **Send a test report** from the app, then click **Reports**. The report is on the dashboard under the app's tab.

Where each way of reporting sends people:

| How the tester reports | Where they go | Where the report lands |
|---|---|---|
| The Beacon button in a Mac or iPhone app (`BeaconInboxButton`) | This page's form, with the app chosen | This page. The pickup works it here, or files it as a GitHub issue when the app's reports are worked as GitHub issues. Either way it stays on the dashboard with its outcome. |
| The in-app report sheet (`BeaconSheet`) | A sheet inside the app | A GitHub issue in the app's repository, directly or through the [relay](setup-relay.md). It does not reach this page. |
| The web sheet on a website | A sheet on the site | A GitHub issue through the relay ([Setup: a website](setup-web.md)). It does not reach this page. |
| The page link, opened plainly | The dashboard. **Send a report** opens the form, where the tester picks the app. | This page. |

## Run several projects on one dashboard

One page serves every app. There is no page per project.

1. Add each app in the **Apps** view: one entry per app, each with its own short id. A Mac app and its iPhone version can be one app or two; two gives each its own tab.
2. Use the same page link in every app's Beacon button. The link from each app names the app, so its reports land under its own tab.
3. Choose, per app, where its reports are worked:
    - **On this page.** The pickup works the report on the page. The dashboard is the whole record.
    - **As GitHub issues.** The pickup files each page report as an issue in the app's repository, then writes the outcome back onto the report, so it shows on the dashboard like any other. Reports that the in-app or web sheet files straight to GitHub stay in GitHub; the app's tab says so and links to its issues.
4. Read everything under **All apps**, or one app at a time with its tab. Each tab shows that app's open reports and how many wait on your decision, and the four counts follow the tab you choose.

The pickup reads the same app list, so it knows each app's repository, folder and where its reports are worked. Adding an app needs no republish and no change to the pickup.

## List, board or triage

The **List**, **Board** and **Triage** switch beside the filters changes how the dashboard lays out the reports. The page remembers the choice on this browser. The tabs, counts and filters work the same in both.

- **List**: reports waiting on your decision first, then everything else, newest first or highest priority first.
- **Board**: one column per stage, left to right: Backlog, To Triage, To do, In progress, Done and Deployed. The board has no Inbox column; Inbox reports show in the List. Within a column, the highest priority comes first (worst impact, then what waits on your decision), then the oldest.
- **Triage**: for working through what Claude has triaged. [The Triage view](#the-triage-view) says how.

![The dashboard's board layout: the Backlog, To Triage, To do, In progress, Done and Deployed columns, each card with its impact icon, status and a Move to menu](assets/page-kanban.png)

| Column | What is in it |
|---|---|
| **Inbox** | Received, not triaged yet. |
| **To Triage** | Triage read it and it is not going to To do. A flag can say why: needs more info, can't reproduce, needs your decision, waiting for human, blocked or needs design. Whenever Claude sets one of these, the report comes back here, every time. Feature and change requests and feedback wait here until you move them. A feedback document stays here as the parent of the reports triage split it into; each of them is its own card. |
| **Backlog** | Kept open, not being worked on now. You park a card here; moving it out puts it back where it was. |
| **To do** | Queued for the next run: bugs triage will fix on its own, and anything you approved. |
| **In progress** | Being worked on now. |
| **Done** | Fixed and merged to the main branch. |
| **Deployed** | The fix is live for the people using the app. |

Closed reports have no column. A report is closed for one of four reasons: works as designed, canceled, duplicate or feedback. They are under **Closed**, below the board, folded away until you open it.

Click a card's title to open the whole report, the same detail a list row shows, with Your changes.

![A card opened from the board: the report's detail in a panel over the board, with Your changes](assets/page-kanban-card.png)

### Move a card

With a mouse, drag the card itself. With a finger, drag it by its grip, the dotted square at its foot, so a swipe anywhere else still scrolls. Or choose a column from its **Move to** menu, which works from the keyboard. Only people who can edit the page see the grip and the menu. Every card moves to every column, closed cards included.

| Where it lands | What it does |
|---|---|
| To do | Approves it, exactly as choosing **To do** in the Status menu does, unless it is already approved or being worked. The next pickup works it. Feedback can go here too: the pickup acts on it. |
| Out of To do, before work starts | Withdraws your approval and puts back the status it had. |
| Closed: canceled, Closed: duplicate, or Closed: feedback | Closes it, with the reason. The next run closes the issue and says why. These are in the **Move to** menu and; they are not columns. |
| Any other column | Moves the card and nothing else. The pickup leaves a card where you put it; the only cards it moves are the ones it triages out of Inbox (into To Triage for you, or To do for bugs it fixes) and the ones it finishes (into Done). |
| Back from Closed | Reopens it as triaged, in the column you chose. |

## Choose an app

The tabs under the heading are **All apps**, then one tab per app in the app list, with its platform: macOS, iOS, Web or Other. The grey number on a tab counts that app's open reports (not Done, Deployed or Closed), and the orange number counts those waiting on your decision. The page remembers the tab you chose on this browser. A link with `?app=<id or name>` and nothing else opens on that app's tab.

A report whose app is not in the app list still shows, under a tab with a dashed border named after the app on the report. This happens when an app is removed from the list, or when a report names an app the list never had. That tab offers **Add this app**, which opens the Apps view with the name, id, platform and repository filled in from the report.

An app whose reports are worked as GitHub issues sends nothing to this page from its in-app sheet or website. Its tab says so and links to its issues.

## Read the counts

Four counts sit under the tabs, for the selected app or for all apps:

| Count | Reports counted |
|---|---|
| **Waiting on you** | Reports that wait on you: the pickup stopped on them for your decision, or the worker flagged them **Blocked**. Feedback is never counted here. |
| **Received** | Sent, not yet picked up. |
| **In progress** | Filed, being looked at, or approved and waiting for the next run. |
| **Fixed** | Fixed, proven and merged. |

Click a count to show only those reports. Click it again to show everything.

## The Triage view

The third layout, **Triage**, is for working through what Claude has triaged: read a ticket, then drag it to where it goes.

- **To Triage, on the left.** The To Triage column takes the left 60% of the page. One ticket is open at a time, shown with its whole report and triage's recommendation, outlined in blue. The top ticket is open when the page loads. Click another ticket's title to open it; the first closes, and the page scrolls the new one to the top. The rest are collapsed to a title, its status and the recommendation.
- **Your changes, on the right.** The editor sits under the last status bar and always applies to the open ticket. A note you are typing is kept while other reports arrive, and starts again when you open a different ticket. Approving and cancelling are statuses, so the Status menu does both.
- **Status bars, on the right.** Every other status is a bar that shows its count: Backlog and To do on a row each, then In progress, Done and Deployed together, then Closed: canceled, Closed: duplicate and Closed: feedback together. The board's Inbox column is not here.
- **Drag a ticket onto a bar** to move it. A small tag with the ticket's title follows the pointer and says where it would land ("Move to Done"), and the bar under the pointer turns blue. Drop it and the bar's count goes up; the next ticket opens. The ticket's **Move to** menu does the same from the keyboard.
- **Look inside a status.** Click a bar to open it: it shows its five most recently moved tickets, newest first, and **Show 10 more** adds ten at a time. An opened bar takes the whole row. Each ticket is a list row, so opening one shows Your changes inline, as in the List. Several bars can be open at once.

![The Triage view: the To Triage column on the left with one ticket open, and on the right the status bars with their counts and Your changes underneath](assets/page-triage.png)

![The To do bar opened in the Triage view, showing its most recent ticket](assets/page-triage-zone.png)

The drop targets and counts follow the app tab you chose; the counts on the bars ignore the filters.

## Closed: feedback

**Closed: feedback** is one of the four reasons a report is closed, next to works as designed, canceled and duplicate. Use it for feedback you have read and need nothing more from. It is a Status choice, a **Move to** option and a bar in the Triage view. The pickup closes the issue as completed, labelled `feedback-closed`, and does no work.

## Attach images to a report

Under your note in Your changes, **Add images** attaches screenshots or mockups of your own. They show as thumbnails under the note, save as soon as you add them, and have an × to remove one. Up to six per report, each shrunk to fit. Click any thumbnail, yours or the reporter's, to see it full size; click again or press Escape to close. They are kept apart from the reporter's images, in the report's `ownerAttachments`, and the pickup reads them with your note.

## Ticket numbers

Every report with a GitHub issue shows as the app's prefix and the issue number, such as `UCP-163`. The prefix is two or three capital letters: the initials of the app's name (Up Coast platform is `UCP`), or its first three letters when the name is one word (Neori is `NEO`). The number is the issue number, so it runs in order within each app. A report the pickup has not yet filed shows its `BN-` reference until it has an issue.

## Reports from the builder

A report you filed from your own development build is filed straight into To do and the worker builds it, without waiting for you. One you marked "Hold this, don't build yet" carries the flag Waiting for human and waits in To Triage until you clear it. See [Reports from the builder](options.md#reports-from-the-builder).

## Waiting for human

Tick **Waiting for human** in Your changes to keep a report in To do without the worker building it, for example when it needs design work first. The worker skips it until you untick the box. The flag shows as a chip on the card and in the Any flag filter, and also as the label `flag:waiting-for-human` on the issue.

Triage also sets it by itself on a ticket that only a person can do, such as a live purchase and refund, a sign-in or a physical device, so you can move that ticket to Backlog or To do without ticking the box.

## Branches and pull requests move a report by themselves

No one has to move a card for work that exists on GitHub. A branch named `beacon/<issue number>-<words>`, or an open pull request that names the issue (in its branch, or as `Closes #<number>` in its title or body), moves the report to **In progress** and shows the pull request link at the top of the report. A merged pull request moves it to **Done** with the merge commit. A report flagged **Blocked** or **Waiting for human** keeps its status and only gets the link.

A script does this (`Scripts/mirror-board.py`), with no AI judgement. It writes to the dashboard when each worker run starts (twice a day), so a card moves at the next run. The page cannot read GitHub itself.

An open issue labelled `todo` goes straight to **To do**, approved: the owner filed it already approved, so it skips triage and the worker builds it on its next run.

## Ask Claude

Write a question in your note and tick **Ask Claude** when you want an answer without a build. The next run of the worker (twice a day) reads the ticket, your note and the code, and answers in the ticket itself, under **Conversation on the Beacon board** at the end of the description, and under **Claude's reply** at the top of the report. It builds nothing. It then unticks **Ask Claude** and ticks **Waiting for human**, so the report is back with you. Untick **Waiting for human** when you want the worker to build it.

## Needs PR approval

Tick **Needs PR approval** in Your changes when you want to check the work before it merges. The worker still does the work, but it opens a pull request instead of merging, and the pull request link shows at the top of the report. You merge it, and the report moves to Done by itself. A line in your note or a comment on the issue saying not to merge has the same effect.

## Safari bugs

A bug that shows only in Safari can be proved only in Safari. The worker can drive Safari on your Mac when you have run `safaridriver --enable` once (it asks for your Mac password) and the worker prompt says `SAFARI = yes`. It then reproduces the bug and takes a screenshot before and after the fix, in a visible Safari window. Without it, the worker builds the fix from the code and says Safari could not be checked.

## Blocked

The worker flags a report **Blocked** when it started the work and cannot finish it: it needs a decision, the fix did not stop the problem, the bug would not reproduce, or it needs something only you can do. [The worker prompt](../Triage/WORKER.md#why-the-worker-stops) lists every reason.

- The card stays in To do, with an orange **Blocked** chip and a line saying why. It counts in **Needs your decision** only when the worker needs something from you: a decision, something only you can do, or a ticket it can't read one way. A failing check, a conflict or a fix that didn't take is the worker's to solve, so it doesn't count, and neither does a Blocked flag you set yourself.
- The report shows **Why the work stopped**: what the worker needs from you, what it tried, and the branch where it kept its work.
- The issue has a comment in the same words and the label `flag:blocked`.

To send it back, write your answer in your note (or comment on the issue). The next run of the worker sees that you have touched the report since it stopped and reads your note: if it is a question, the worker answers it under **Claude's reply** and leaves **Blocked** on; if it is an answer, the worker removes **Blocked** itself and tries again. You can still untick **Blocked** yourself.

## Read a row

The list groups reports by the same stages as the board, in the same order: Backlog, Inbox, To Triage, To do, In progress, Done, Deployed, and Closed. A stage with nothing in it is left out. Only a report that truly needs your call has the flag **Needs your decision**. A Done, Deployed or Closed report never counts as waiting on you, whatever flags it still carries.

Each row shows an impact icon, the report's title, its status, and one line with the reference, kind, app and version, who sent it, when, and how many images it has.

Open a row to see the whole report:

![A report that waits on a decision, opened: triage's recommendation and Your changes, then the facts and the tester's words](assets/page-decision.png)

| Part | What it shows |
|---|---|
| **Your changes** | Status, flags, your note and images, for a report you can change. Your decision, once made. |
| **Facts** | Impact, reporter, app with version and build, platform, commit, operating system and device, language and time zone, appearance and text size, area, when it was filed, repository, and the fixing commit. |
| **The tester's words** | For a bug: what they expected, what happened, the steps, and whether it happens again. For a request: what they want, what makes it hard, and their idea. For a change request: what to change, what instead, and why. For anything else: their message. |
| **Finding** | The verdict, what the product is supposed to do, and where in the source that is written down. |
| **Triage note** | Two to four sentences from the pickup, written for you: what it found and what happens next. |
| **Issue** | A link to the GitHub issue, once the report is filed. |
| **Images** | Loaded when you open the row. |

A part with nothing in it is left out. What each status means is in [How it works](how-it-works.md#statuses).

## Impact

Every report carries the tester's answer to "How much is this affecting you?". The dashboard shows it as an icon before the title, and again with its wording under **Impact** when the row is open. Each level has its own shape, so the icons differ without colour. Hover over an icon to read its wording.

| Icon | Impact | The tester's answer |
|---|---|---|
| A red stop sign | `blocked` | I can't do what I came to do |
| An amber warning triangle | `slowed` | I found a way around it, but it costs me time |
| An outlined circle with an exclamation mark | `irritating` | It bothers me, but I can keep working |
| A small open circle | `noticed` | I noticed it — it doesn't really affect me |

To see the worst first, choose **Highest priority first** in the order menu.

### Putting reports in your own order

You can place reports yourself in the Triage, List and Board views: the To Triage list, the Backlog and To do bars and columns, and every other column or stage. Drag a card or row by its grip (the six dots) and drop it where you want it; a line shows the spot. On a card or row, the up arrow sends it to the top of its list and the down arrow sends it to the bottom, with no question asked. The first time you place one, the order menu changes to **My order** in all three views, and every view then shows the same sequence. A report you have not placed yet, such as a new arrival, sits at the top of its list until you place it. Your order is saved on the report as `sortOrder`, so it is the same on every browser. Dragging a card onto a different column still changes its status, as before. To see one level only, choose it in the impact menu.

## Approve or cancel

A report that needs your call shows triage's **Recommendation** under its title: approve or decline, and why. You decide with the **Status** menu in Your changes, with a drag, or with **Move to**; there are no separate buttons.

- **To do** approves it: the next pickup builds it, merges it and writes the commit onto the report. Dragging the card to To do is the same approval. What you wrote in the note is the instruction for the work.
- **Closed: canceled** closes the issue as not planned at the next run, with your note.
- **Closed: duplicate** closes it as a duplicate. Name the original in the note if you want it linked.
- **Closed: feedback** closes it as completed, for feedback you have read.

## Changes reach GitHub at the next run

Everything you change on the dashboard (a status, a flag, a move, a note, an approval, a cancel) is copied to the GitHub issue by the pickup, which runs daily: the labels for the status and the flags, and open or closed. The page cannot call GitHub itself, so it is not instant. Pressing **Run now** on the pickup's scheduled task applies it at once. The other direction, GitHub to the board, is the same run: issues closed or labelled outside the dashboard show up here.

## Coming soon: changes reach GitHub straight away

The page could update the issue the moment you change something, through a GitHub connector added to your claude.ai account. The documentation says a page can use such a connector. It has not been tried with Beacon yet. It is tracked in [Up-Coast/beacon issue 2](https://github.com/Up-Coast/beacon/issues/2). Until then, the daily run does it.

## Change a report's status and flags

Every opened report has **Your changes** (for people who can edit the page): the status, the flags, your note, and **Save changes**. Pick the status, tick the flags, add any of your own separated by commas, write a note, and **Save changes**. The note is on every report and is the instruction for the work once you choose To do. Choosing To do approves it; Closed: canceled, Closed: duplicate, Closed: feedback and Closed: works as designed close its issue on the next run. Everything you change on the board is copied to the GitHub issue by the daily check (`Scripts/push-edits.py`): the labels for the status and flags, open or closed, and your note, which is written into the issue description under **Conversation on the Beacon board** with your name and the time (an edited note is added as a new entry, so nothing is overwritten). Claude's replies and triage's questions go into the same place, each with its speaker and time, so the ticket carries the whole conversation. A report you have changed by hand keeps its status and column, so GitHub's labels never put it back. Its title and description still follow the GitHub issue when it was written there, since you only add your note on the board.

## Filter

| Filter | Choices |
|---|---|
| App | The tabs. |
| Status | Every status, or one status. |
| Flag | Any flag, or one: Needs your decision, Needs more info, Can't reproduce, Waiting for human, Blocked, Needs design, Needs PR approval, Ask Claude. A small computer icon marks the flags Claude may set; Needs PR approval and Ask Claude are yours only. Hover a flag to read what it means. |
| Kind | Every kind, Bugs, Requests, Change requests, Feedback or Feedback documents. |
| Impact | Every impact, or one level. |
| Who sent it | Everyone, **User submitted** (everyone except you: every reporter whose name does not start with abbey or Claude), or one reporter, with how many reports each has sent in the selected app. The numbers follow your other filters, including Hide done, so each is what picking that person would show. A report that came through the website or an app's sheet is listed under the name and address the reporter gave. An issue a Claude session filed is listed as **Claude**: the app's `agentAccounts` names Claude's GitHub account, and `ownerAccounts` names yours, so a session that filed under your sign-in is still shown as Claude. An app that files reports under an account id (so the issue holds no email) can name a lookup on its own system in its `reporterLookup` setting; the board then shows that person's name and address, which never go into the issue. |
| Order | Newest first, oldest first, highest priority first (worst impact first, then what waits on your decision, then oldest), or **My order**. The list starts on newest first and the board on highest priority first; each remembers the choice on this browser. |
| Hide done | A switch beside the search box. On, it hides everything finished: the Done and Deployed columns, and everything under Closed (canceled, duplicate, works as designed). The page remembers it on this browser. |
| Search words | Matches the title, the tester's words, the reporter, the area and the reference. |

A test submission can be hidden: set `hidden` to `true` on its report, and label its issue `test` so the mirror script never brings it back. It stays in the database and is shown nowhere.

The count beside the search box shows how many reports match, out of the selected app's total.

## Add and change apps

The **Apps** view lists every app the page collects reports for, and how many reports each has on the page. No database editing and no republish is needed.

![The Apps view: one card per app with Change and Remove, a dashed card for an app that is not in the list with Add this app, and the Add an app button](assets/page-apps.png)

1. Click **Apps** in the bar at the top, then **Add an app**.
2. Fill in the fields and click **Save the app**.

| Field | What it is |
|---|---|
| **Name** | What testers see in the app picker. Required. |
| **Short id** | Lowercase letters, numbers and single hyphens, such as `harbour`. Filled in from the name. Reports carry it, and the link's `app` key can name it. It cannot be changed once the app is saved. |
| **Platform** | macOS, iOS, Web or Other. |
| **Where reports are worked** | **On this page**: the pickup works each report on the page, and the dashboard is the whole tracker. **As GitHub issues**: the pickup files each report as an issue in the repository. |
| **Repository** | `owner/name`. Required when reports are worked as GitHub issues. |
| **Folder** | Where the app's source is, relative to the code folder the pickup works in. Optional. |

**Change** opens the same fields for an app. **Remove** asks first, and says how many reports the app has. Removing an app never deletes its reports: they stay on the dashboard under the app's name, and testers can no longer pick it.

When the page has no apps yet, the dashboard says so and offers **Add your first app**.

![The dashboard before any app is added: No apps yet, and the Add your first app button](assets/page-first-run.png)

Only people who can edit the page can add, change or remove apps. Anyone else sees the list without the buttons.

## Who can see it

Anyone who can open your Beacon page can open the dashboard and see every report. The form never shows other people's reports.

## Apps tracked on the dashboard only

An app whose reports are worked on this page has no GitHub repository behind it. Its reports are never filed anywhere else. The pickup works each one on the page and writes the outcome here, so the dashboard is the whole tracker. In the app list this is `tracker: "board"`. [Options](options.md#the-app-list-on-the-page) describes every field.
