# Changelog

*Last updated: 2026-12-22*

Each entry is the text of that version's GitHub release.

## Unreleased

### Fixed

- **`beacon-index` writes a generic view's name whole.** A view with a generic clause, such as `FilterChip<Content: View>: View`, went into the app map as `FilterChip<Content`. The map now holds `FilterChip`.

## 0.23.0

An app that has no report flow can take Report a problem out of its Developer menu.

### Added

- **`offersReport` on `DeveloperMenuConfiguration`.** The Developer menu always had a Report a problem row, so an app that removed every other way into the report sheet still had one. Pass `offersReport: false` to leave the row out. It is `true` by default.

### Fixed

- **The feedback email's device line reads "iOS 26.1 (Build 23B85)".** It read "iOS Version 26.1 (Build 23B85)", because the system's own wording starts with the word Version.

### Upgrading

Raise the Beacon version. No other changes are needed.

## 0.22.0

Feedback from an app's own button is now an email the person sends, not a ticket.

### Added

- **`feedbackEmailAddress` on `BeaconConfiguration`.** The address feedback email goes to. An app whose users only need to tell you something can take it in a mailbox, with no relay, no token and no ticket.
- **`FeedbackEmail`.** The draft: your address, a subject naming the app, and one line with the app's version and build, the device model and the system version.

### Changed

- **`.beaconFeedbackSheet(isPresented:)` opens an email.** It opens Apple Mail's compose sheet where the device has an account in Mail, and otherwise the app that handles `mailto:` links. A device with no mail app shows the address to copy. It no longer sends through your `transport`.
- **`FeedbackReport.impact` is not optional again.** Every report asks how much it affects the person.

### Removed

- **`BeaconFeedbackForm` and `FeedbackSession.sendFeedback(_:)`.** The one-screen form that filed a feedback ticket is gone. The report sheet still files feedback as a ticket.
- **`FeedbackFormNotice`.** No form shows it.

### Upgrading

Raise the Beacon version. If you call `.beaconFeedbackSheet(isPresented:)`, pass `feedbackEmailAddress` to `BeaconConfiguration`. Remove any use of `BeaconFeedbackForm`. See [Feedback by email](https://github.com/Up-Coast/beacon/blob/main/docs/options.md#feedback-by-email).

## 0.21.0

An app can offer a one-screen feedback form without the report flow.

### Added

- **`.beaconFeedbackSheet(isPresented:)`.** A text box and Send, for an app whose users should be able to say something without picking a kind, attaching anything or reviewing a report. Your own button opens it, in any build you choose; the `audience` setting does not apply to it. The message goes through your transport as feedback, with the app's version and the device's details and without the log, your settings or any file. See [The feedback form](https://github.com/Up-Coast/beacon/blob/main/docs/options.md#the-feedback-form).

### Changed

- **`FeedbackReport.impact` is optional.** It is `nil` for feedback from the one-screen form, where the person is not asked. Code that reads `report.impact` now handles `nil`.

### Fixed

- **The label test reads the label list.** `theLabelScriptCreatesEveryKindsLabel` looked for label names in `Scripts/beacon-labels.sh`, which now takes them from `Scripts/labels.json`.
- **Five links that failed the docs build** now use full addresses.

### Upgrading

Raise the Beacon version. If your code reads `FeedbackReport.impact`, handle `nil`.

## 0.20.0

An app with no server can mark the builder's account in CloudKit.

### Added

- **`ICloudOwnerCheck`.** A ready-made `isOwner` for an app with no server of its own. Pass your CloudKit container (`isOwner: ICloudOwnerCheck(containerIdentifier: "iCloud.com.example.app").isOwner`) and Beacon reads the iCloud account on the device and looks for it on an `AppOwner` record named `owner` in the container's public database. `ICloudOwnerCheck.userRecordName(containerIdentifier:)` gives the account's ID for your build details, so you can copy it onto the record. See "The owner's account" in the options page.

## 0.19.0

An app can wait for the owner check before showing a paywall.

### Added

- **`Beacon.isDeveloperAccessSettled`.** True once Beacon knows whether the Developer menu is offered: the build's channel is known and no `isOwner` check is running. Until then `developerEntitlementOverride` is nil only because the answer has not arrived, so wait for it before showing a paywall or a subscription gate. Otherwise the builder's own account sees the paywall for a moment in TestFlight and App Store builds.

## 0.18.0

The builder's own account opens the Developer menu in every build.

### Added

- **`isOwner` on `DeveloperMenuConfiguration`.** Give it a closure that answers whether the account signed in to your app is your own. While it answers true, the Developer menu is offered in every build, TestFlight and the App Store included, and the access picked in it is in force there too. Call `Beacon.refreshDeveloperMenuOwner()` after a sign-in or a sign-out. `.never` still turns the menu off everywhere.

### Changed

- **The plan picker is titled Access.** It works as before.

## 0.17.0

The Developer menu takes your own tap-to-run actions.

### Added

- **Actions in the Developer menu.** `actions: [DeveloperAction(...)]` on `DeveloperMenuConfiguration` adds an Actions section with one row for each. An action runs only when its row is tapped and shows a sentence saying what happened. Use it for anything a health check must not do by itself, such as resetting a test account's daily limit.

## 0.16.1

Release builds installed on an iPhone from the Mac count as the builder's builds.

### Fixed

- **A build installed from the Mac is a development build on iOS.** Beacon now reads the provisioning profile such builds carry before it asks the App Store record, which is not guaranteed to say "Xcode" for a Release build installed with `devicectl`. Without the fix, those builds hid the Developer menu, its paid plan and the builder's label.

## 0.16.0

A shared Developer menu and version line, shake to report on iOS, a one-card walkthrough, a plainer choice about who a report is from, and reports from the builder's own build that are built straight away.

### Added

- **Version line.** `BeaconVersionLabel()` shows `Version 1.4 (212)` from the app's bundle. Put it in Settings in every build, App Store included. `AppIdentity.versionLine` is the same text.
- **Developer menu.** `BeaconDeveloperMenuLink()` and `BeaconDeveloperMenu` give every app the same menu: run onboarding again, a plan switcher, build details, health checks, report a problem, and reset to a fresh install. You fill `developerMenu: DeveloperMenuConfiguration(...)` on `BeaconConfiguration`.
- **When the Developer menu is offered.** `Beacon.isDeveloperMenuOffered` is true only in builds run from Xcode or installed straight from the Mac. `developerMenu.availability` can be `.automatic`, `.always` or `.never`.
- **Plan override.** `Beacon.developerEntitlementOverride` and `Beacon.developerPlan` let your subscription code act on the plan picked in the menu. The plan marked `isDefaultForDevelopment` applies until the builder picks another. Both are nil in TestFlight and App Store builds.
- **Shake to report.** On iOS, shaking the phone opens the report sheet. `opensReportOnShake` turns it off.
- **Reports from the builder.** A report filed from a development build carries the label `from-builder` and is built straight away. The sheet's "Hold this, don't build yet" adds `hold`, and the report waits. `buildsBuilderReportsImmediately` is on by default; set it to `false` to triage those reports like any tester's. The relay passes both labels on, and `Scripts/beacon-labels.sh` creates them.
- **A signed-in account is named.** When `currentReporter` returns a signed-in account, the sheet says the team will see it, and the report lists it under Signed in as.
- `Beacon.resetBeaconSettings()` clears every setting Beacon keeps on the device.

### Changed

- **The walkthrough is one card.** It floats over the app with the app dimmed behind it, carries Beacon's name, mark and blue, says how to report in this app, and links to what is collected. Show it with `.beaconWalkthrough(isPresented:)` or `.beaconWalkthroughOnFirstRun()`. `.beaconWalkthroughSheet(isPresented:)` still works and is deprecated.
- **No floating button on iOS by default.** `showsFloatingButton` now defaults to `false` on iOS, where a shake opens the sheet. It stays `true` on macOS.
- **One contact checkbox.** "You can contact me for more information" replaces "Send without my name" and the "How can we reach you?" field. It starts unchecked. Checked, the name and email fields appear and go in the report. The name, email and choice are saved on the device and filled in next time.
- **GitHub sign-in is opt-in.** It was already offered only when you pass a `GitHubAccount`; the docs now say so and lead with the relay.
- A signed-in reporter who did not check the box is written on the issue as not asking to be contacted.

### Upgrading

- On iOS, if you want the floating button back, pass `showsFloatingButton: true`.
- Put `.beaconWalkthroughOnFirstRun()` on your root view, so the card floats over the whole app.
- Run `Scripts/beacon-labels.sh <owner/repo>` again to create `from-builder` and `hold`.
- Redeploy the relay from `Relay/` when you next update it, so it passes `from-builder` and `hold` on. Until then it drops them, and those reports are triaged like any tester's.
- `ReporterWords.contactLabel`, `contactHint`, `withoutNameButton`, `withoutNameNote` and `addNameButton` are gone, with `FeedbackSession.sendsWithoutName`, `chooseToSendWithoutName()`, `chooseToAddName()` and `asksForIdentity`.
