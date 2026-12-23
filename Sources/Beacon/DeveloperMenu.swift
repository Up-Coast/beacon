// The Developer menu: the tools a builder needs while making the app, in
// one shared place. The host pushes it from its Settings, and only builds
// that offer it show the way in. What is in it comes from the
// configuration's `developerMenu`; the values live in BeaconCore.

import SwiftUI
import BeaconCore
import BeaconUI

/// A row for the host's Settings that pushes the Developer menu. Shows
/// nothing in a build that does not offer it. Put it inside a
/// NavigationStack.
public struct BeaconDeveloperMenuLink: View {
    public init() {}

    public var body: some View {
        if Beacon.isDeveloperMenuOffered {
            NavigationLink(BeaconDeveloperMenu.title) { BeaconDeveloperMenu() }
        }
    }
}

/// The Developer menu itself.
public struct BeaconDeveloperMenu: View {
    static let title = "Developer menu"
    static let realAnswerTitle = "Use the real RevenueCat answer"

    @State private var planID = ""
    @State private var outcomes: [String: DeveloperHealthCheck.Outcome] = [:]
    @State private var actionOutcomes: [String: DeveloperHealthCheck.Outcome] = [:]
    @State private var runningAction: String?
    @State private var confirmingReset = false
    @State private var resetResult: String?
    @State private var reporting = false

    public init() {}

    private var menu: DeveloperMenuConfiguration { Beacon.configuration.developerMenu }

    public var body: some View {
        Form {
            if let runOnboardingAgain = menu.runOnboardingAgain {
                Section {
                    Button("Run onboarding again", action: runOnboardingAgain)
                }
            }
            if !menu.plans.isEmpty { planSection }
            buildDetailsSection
            if !menu.healthChecks.isEmpty { healthSection }
            if !menu.actions.isEmpty { actionsSection }
            if menu.offersReport {
                Section {
                    Button("Report a problem") { reporting = true }
                        .beaconReportSheet(isPresented: $reporting)
                }
            }
            if menu.resetToFreshInstall != nil { resetSection }
        }
        .formStyle(.grouped)
        .navigationTitle(Self.title)
        .task { await runChecks() }
        .onAppear { planID = DeveloperPlanStore().plan(from: menu.plans)?.id ?? "" }
    }

    // MARK: Plan

    private var planSection: some View {
        Section {
            Picker("Access", selection: $planID) {
                ForEach(menu.plans) { plan in Text(plan.title).tag(plan.id) }
                Text(Self.realAnswerTitle).tag("")
            }
            .onChange(of: planID) { _, id in
                DeveloperPlanStore().choose(menu.plans.first { $0.id == id })
            }
        } header: {
            Text("Access")
        } footer: {
            Text("What the app treats you as. Only a copy that offers this menu "
                 + "uses the choice; everyone else always gets the real answer.")
        }
    }

    // MARK: Build details

    private var buildRows: [SettingEntry] {
        let app = Beacon.configuration.app
        var rows = [SettingEntry(name: "Version", value: app.versionAndBuild)]
        if let commit = app.commit { rows.append(SettingEntry(name: "Commit", value: commit)) }
        return rows + Beacon.configuration.hostNotes()
    }

    private var buildDetailsSection: some View {
        let rows = buildRows
        return Section {
            ForEach(rows) { row in
                LabeledContent(row.name) {
                    Text(row.value).textSelection(.enabled)
                }
            }
            Button("Copy build details") {
                BeaconClipboard.copy(rows.map { "\($0.name): \($0.value)" }.joined(separator: "\n"))
            }
        } header: {
            Text("Build details")
        } footer: {
            Text("Every report carries these.")
        }
    }

    // MARK: Health checks

    private var healthSection: some View {
        Section("Health checks") {
            ForEach(menu.healthChecks) { check in
                HealthCheckRow(name: check.name, outcome: outcomes[check.name])
            }
            Button("Run again") { Task { await runChecks() } }
        }
    }

    private func runChecks() async {
        outcomes = [:]
        await withTaskGroup(of: (String, DeveloperHealthCheck.Outcome).self) { group in
            for check in menu.healthChecks {
                group.addTask { (check.name, await check.run()) }
            }
            for await (name, outcome) in group { outcomes[name] = outcome }
        }
    }

    // MARK: Actions

    private var actionsSection: some View {
        Section("Actions") {
            ForEach(menu.actions) { action in
                Button(action.name) { Task { await run(action) } }
                    .disabled(runningAction != nil)
                if runningAction == action.name {
                    ProgressView()
                } else if let outcome = actionOutcomes[action.name] {
                    HealthCheckRow(name: action.name, outcome: outcome)
                }
            }
        }
    }

    private func run(_ action: DeveloperAction) async {
        runningAction = action.name
        actionOutcomes[action.name] = await action.run()
        runningAction = nil
    }

    // MARK: Reset

    private var resetSection: some View {
        Section {
            Button("Reset to a fresh install", role: .destructive) { confirmingReset = true }
            if let resetResult { Text(resetResult) }
        }
        .alert("Reset to a fresh install?", isPresented: $confirmingReset) {
            Button("Erase", role: .destructive) { Task { await reset() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This erases \(menu.resetErases), and Beacon's own settings, "
                 + "on this device. It cannot be undone.")
        }
    }

    private func reset() async {
        do {
            try await menu.resetToFreshInstall?()
            Beacon.resetBeaconSettings()
            resetResult = "Done. Close the app and open it again to start as a fresh install."
        } catch {
            resetResult = "The reset stopped part way: \(error.localizedDescription)"
        }
    }
}

private struct HealthCheckRow: View {
    let name: String
    let outcome: DeveloperHealthCheck.Outcome?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch outcome {
            case nil:
                LabeledContent(name) { ProgressView() }
            case .ok(let sentence)?:
                Label(name, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Text(sentence).font(.footnote).foregroundStyle(.secondary)
            case .failed(let sentence)?:
                Label(name, systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                Text(sentence).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .textSelection(.enabled)
    }
}
