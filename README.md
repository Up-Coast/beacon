<p align="center"><img src="Brand/beacon-mark-512.png" alt="Beacon" width="160"></p>

# Beacon

*Last updated: 2026-12-22*

Beacon is bug, feature-request and feedback reporting for macOS 26 and iOS 26 apps, and for websites. A tester presses a button in your app, and the report arrives with the app version, build, device and, from the in-app sheet, the app's log, screenshots and a screen recording. A Claude session then works each report by a written triage policy: it reproduces it, fixes what is small, and explains the rest.

Documentation site: [up-coast.github.io/beacon](https://up-coast.github.io/beacon/)

## What it looks like

A tester presses the Beacon button on your site or in your app (the arrow points at it):

![The Report a problem button, bottom right of a website](docs/assets/readme-button.jpg)

The sheet asks what kind of report it is, then the few questions that matter:

![The sheet's first screen: Something's broken, Something's missing, Change request, Something else](docs/assets/readme-sheet-kinds.jpg)

![The questions for a bug: what you expected, what happened, what you did, does it happen again](docs/assets/readme-sheet-form.jpg)

You read every report from every app on one page, grouped by what stage it is in, with who sent it and how much it affects them. These pictures use made-up sample reports.

![The dashboard's list: a tab for each app, counts, filters, and the reports grouped by stage](docs/assets/readme-dashboard.jpg)

Open a report to see what the tester wrote, what triage found and its recommendation, and to decide:

![An opened report: triage's recommendation, Your changes, then the facts and the tester's words](docs/assets/readme-report.jpg)

The board lays the same reports out as one column per stage. Drag a card to another column to move it:

![The board: Backlog, To Triage, To do, In progress and Done columns, each holding its cards](docs/assets/readme-board.jpg)

The Triage view is for working through what Claude has triaged: one ticket open on the left with its whole report, and every other status on the right as a bar to drag it onto:

![The Triage view: the To Triage column with one ticket open, the status bars with their counts, and Your changes for the open ticket](docs/assets/readme-triage.jpg)

The page is `Inbox/index.html` in this repository: [the dashboard](docs/the-board.md) shows how to publish it, add your apps and run several projects on it.

## Install

1. In Claude Code, add the marketplace and install the plugin:

   ```text
   /plugin marketplace add Up-Coast/beacon
   /plugin install beacon@up-coast
   ```

2. Ask Claude to "set up Beacon in my app".

The plugin adds two skills: `beacon-setup` puts Beacon into your app and sets up the pickup and the worker, and `beacon-triage` triages the reports. It carries the whole repository, so nothing else needs cloning.

To add the Swift package yourself, or work from a clone, see [Getting Beacon](docs/README.md#getting-beacon).

## Adopt it

Adopting Beacon is three things: configure it once at launch, put a button in a view, and run the indexer in your build.

```swift
import Beacon

Beacon.configure(BeaconConfiguration(
    app: AppIdentity.mainBundle(),
    organizationName: "the Harbour team",
    currentReporter: { .anonymous() },
    transport: RelayTransport(endpoint: relayURL, appToken: relayToken)))
```

On iOS, shaking the phone opens the report sheet. On macOS, a Beacon button floats in the corner of the window. To add your own button as well:

```swift
BeaconReportButton()
```

To take feedback by email with or without the report sheet, set `feedbackEmailAddress` and put `.beaconFeedbackSheet(isPresented:)` on your own button. It opens a draft to that address in the person's own mail. See [Feedback by email](https://github.com/Up-Coast/beacon/blob/main/docs/options.md#feedback-by-email).

```bash
swift run beacon-index --source . --output Resources/BeaconIndex.json --app-name Harbour
```

The [Quickstart](docs/quickstart.md) has the full steps. The relay is the default route for the in-app sheet, and GitHub sign-in is opt-in. The setup paths are compared in the [documentation index](docs/README.md#three-setup-paths).

In every build, App Store included, put the version line in Settings: `BeaconVersionLabel()` shows `Version 1.4 (212)`.

In builds you run yourself, and in every build while your own account is signed in, `BeaconDeveloperMenuLink()` adds the Developer menu: run onboarding again, switch access, build details, health checks, your own actions, report a problem and reset to a fresh install. A report you file from your own build is filed straight into To do and built straight away. See [Options](docs/options.md#the-developer-menu).

## What is in this repository

| Path | What it is |
|---|---|
| `Sources/` | The Swift package: `BeaconCore`, `BeaconDiagnostics`, `BeaconIntelligence`, `BeaconCapture`, `BeaconGitHub`, `BeaconUI`, the `Beacon` library your app imports, and the `beacon-index` command-line tool. |
| `Tests/` | The package's tests. |
| `Inbox/` | The Beacon page: a Claude artifact with the owner's dashboard for every app, the report form testers use, and the app list. See [Inbox/README.md](Inbox/README.md). |
| `Web/` | Beacon for websites: the Report a problem button and sheet, with its tests and built files. See [Web/README.md](https://github.com/Up-Coast/beacon/blob/main/Web/README.md). |
| `Triage/` | The triage policy, the pickup prompt (triage) and the worker prompt (builds what is in To do). |
| `Scripts/` | `beacon-adopt-github.sh`, which puts the GitHub pieces into an app's repository, and `beacon-labels.sh`, which creates the labels. `mirror-board.py` keeps the dashboard in step with the GitHub issues, and `push-edits.py` copies the owner's changes on the dashboard to the issues. |
| `.claude/skills/` | The `beacon-setup` and `beacon-triage` skills. |
| `.claude-plugin/` | The plugin manifest and marketplace entry. |
| `.github/` | Beacon's CI, the triage and reproduce workflow templates, and the issue templates. |
| `Examples/BeaconExample/` | A small app to try the in-app sheet on iPhone, iPad and Mac. See [its README](Examples/BeaconExample/README.md). |
| `docs/` | The documentation for people adding Beacon to an app. |
| `internal/` | The documentation for people changing Beacon. |

## Read more

| Page | Read it when |
|---|---|
| [Quickstart](docs/quickstart.md) | You want the button in your app now. |
| [Setup: the Claude-only path](docs/setup-claude-only.md) | You have a Claude organization and do not use GitHub. |
| [Setup: the GitHub path](docs/setup-github.md) | You track work in GitHub and want issues and the in-app sheet. |
| [How it works](docs/how-it-works.md) | You want to know what happens after a tester presses send. |
| [The dashboard](docs/the-board.md) | You want to see every report from every app, and its outcome. |
| [What happens to a report](docs/what-happens-to-a-report.md) | You want to know what Claude does with a report, and what it never does. |
| [What is collected](docs/what-is-collected.md) | You need to tell testers what a report contains. |
| [Setup: a website](docs/setup-web.md) | You want the button on a website or web app. |
| [Options](docs/options.md) | You want every configuration field, transport and flag. |
| [For testers](docs/for-testers.md) | You want the page to send to your testers. |
| [FAQ](docs/faq.md) | You want short answers to common questions. |
| [Triage policy](Triage/TRIAGE.md) | You want the full rules the triage follows. |
| [Pickup prompt](Triage/PICKUP.md) | You are setting up the session that picks reports up. |
| [Developer guide](internal/DEVELOPER-GUIDE.md) | You are changing Beacon itself. |
| [Status](internal/STATUS.md) | You want to know what is proven and what is not yet. |
| [Cloud reproduction](internal/CLOUD-REPRODUCTION.md) | You want to reproduce reports on GitHub-hosted macOS runners. |
| [Contributing](CONTRIBUTING.md) | You want to send a change. |

## Who makes Beacon, and why it is free

I'm Abbey Jackson. I spent over a decade in tech as an iOS engineer and then a product manager, at Intel, Mastercard and Rivian, where I hold a patent ([US12115931B2](https://patents.google.com/patent/US12115931B2/en)) for the architecture behind how the Rivian app talks to the vehicle.

Beacon is free because most of what I do is free. My main work is teaching app strategy: how to decide what to build and how to lead an app's development, which is the part nobody teaches engineers. Mentoring tends to stop when you make senior, and then you are expected to already know the product side.

From Passion to Product is my free six-week live course. It covers user research, validation, competitive work, scoping and launch planning, and it ends with a written strategy you could hand to anyone. It is run by [Up Coast](https://www.upcoastbuilders.ca), my social venture, and it is free because I think the ability to build things people want should not depend on already being inside the tech industry.

There are no dates for the next cohort yet. The waitlist and the course details are at [upcoastbuilders.ca](https://www.upcoastbuilders.ca).

## Licence

Beacon is released under the MIT licence. See [LICENSE](https://github.com/Up-Coast/beacon/blob/main/LICENSE).
