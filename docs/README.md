# Beacon documentation

*Last updated: 2026-12-02*

Beacon puts a report button in your macOS or iOS app. Testers use it to send bugs, feature requests and feedback, and a Claude session works each report by a written triage policy.

## Getting Beacon

Pick one of three ways.

- **The plugin.** In Claude Code, run the two commands below, then ask Claude to "set up Beacon in my app". The `beacon-setup` skill walks one of the setup paths with you, and `beacon-triage` works the reports. The plugin carries the whole repository.

  ```text
  /plugin marketplace add Up-Coast/beacon
  /plugin install beacon@up-coast
  ```

- **The Swift package.** Add `https://github.com/Up-Coast/beacon.git` from version `0.6.0`. The [Quickstart](quickstart.md) shows the code. You still need a setup path so reports go somewhere.
- **A clone.** The setup pages assume the repository is at `~/beacon`.

  ```bash
  git clone https://github.com/Up-Coast/beacon.git ~/beacon
  ```

## Three setup paths

Choose one per app. Every account, token and page involved is yours.

| | Claude-only path | Relay | GitHub path |
|---|---|---|---|
| **Fits** | A team with a Claude organization that does not use GitHub | A team that tracks work in GitHub, hearing from an app's users | A team that tracks work in GitHub, with testers who have GitHub accounts |
| **Reports go to** | Your Beacon page, a Claude artifact | Labelled issues in your private repository, filed by a relay you run | Labelled issues in your repository |
| **Testers report from** | The Beacon page, opened by the button in your app | The in-app sheet | The in-app sheet, the Beacon page, or both |
| **Testers need** | Access to your Beacon page | Nothing. They never see GitHub | For the sheet, a GitHub account with access to the repository. For the page, access to the page. |
| **A report carries** | App and device details from the link, plus what the tester writes and the images they add | The same as the sheet on the GitHub path, and a way to reach the tester if they leave one | From the sheet, also the app's log, settings, folder layout, screenshots, a screen recording and files |
| **The dashboard** | Included | Optional | Optional |
| **Setup** | [Setup: the Claude-only path](setup-claude-only.md) | [Setup: the relay](setup-relay.md) | [Setup: the GitHub path](setup-github.md) |

For the in-app sheet, the relay is the default route. GitHub sign-in in the sheet is opt-in. [Options](options.md#choose-how-reports-reach-you) compares the two in more detail.

On every path a Claude session picks reports up, works them by [the triage policy](../Triage/TRIAGE.md), and records an outcome on every report. [What is collected](what-is-collected.md) lists everything a report carries.

## Set up a new app

1. Set up a path: [Claude-only](setup-claude-only.md), [the relay](setup-relay.md) or [GitHub](setup-github.md).
2. Put the button in your app: [Quickstart](quickstart.md).
3. Send the testers [For testers](for-testers.md).
4. Watch reports arrive on [the dashboard](the-board.md). One dashboard serves every app.

## Pages

| Page | Read it when |
|---|---|
| [Quickstart](quickstart.md) | You want the button in your app now. |
| [Setup: the Claude-only path](setup-claude-only.md) | You have a Claude organization and do not use GitHub. |
| [Setup: the GitHub path](setup-github.md) | You track work in GitHub and want issues and the in-app sheet. |
| [Setup: the relay](setup-relay.md) | You track work in GitHub, and the people reporting have no GitHub account. |
| [Setup: private delivery](setup-private.md) | Your app should send details about problems on its own, to a store only you can read. Off unless you turn it on. |
| [Setup: a website](setup-web.md) | You want the Report a problem button on a website or web app. |
| [How it works](how-it-works.md) | You want to know what happens after a tester presses send. |
| [The dashboard](the-board.md) | You want to see every report from every app, and its outcome, or add an app. |
| [What happens to a report](what-happens-to-a-report.md) | You want to know what Claude does with a report, and what it never does. |
| [What is collected](what-is-collected.md) | You need to tell testers what a report contains. |
| [Options](options.md) | You want every configuration field, transport and flag. |
| [For testers](for-testers.md) | You want the page to send to your testers. |
| [FAQ](faq.md) | You want short answers to common questions. |

## Requirements

- An app for macOS 26 or iOS 26 or later.
- Xcode with the macOS 26 and iOS 26 SDKs, and Swift 6.2 or later.
- Claude Code, to run the pickup and the worker and, on the Claude-only path, to publish the page.
- On the GitHub path: a GitHub repository you administer, and the `gh` command-line tool signed in with access to it.
