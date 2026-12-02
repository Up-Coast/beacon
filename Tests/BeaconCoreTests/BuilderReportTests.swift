import Testing
@testable import BeaconCore

@Suite("A report from the builder's own build")
struct BuilderReportTests {
    let bug = BugBody(whatHappened: "The window went white.", expected: "It should have saved.",
                      steps: ["Click Save"], reproducibility: .everyTime)

    func labels(_ mark: BuilderReport?) -> [String] {
        IssueRenderer.render(FeedbackReport(reporter: Reporter(accountID: "builder"), body: .bug(bug),
                                            fromBuilder: mark), index: nil).labels
    }

    /// Criterion: a builder's report carries `from-builder` and says to build it now.
    @Test func aBuildersReportIsMarkedFromTheBuilder() {
        #expect(labels(.buildNow).contains("from-builder"))
        #expect(!labels(.buildNow).contains("hold"))
        let body = IssueRenderer.render(FeedbackReport(reporter: Reporter(accountID: "b"), body: .bug(bug),
                                                       fromBuilder: .buildNow), index: nil).body
        #expect(body.contains("approved work, build it now"))
    }

    /// Criterion: "Hold this, don't build yet" adds the `hold` label.
    @Test func holdAddsTheHoldLabel() {
        #expect(labels(.hold).contains("from-builder"))
        #expect(labels(.hold).contains("hold"))
    }

    /// Criterion: neither label appears on a TestFlight or App Store report.
    @Test func aTestersReportCarriesNeither() {
        #expect(!labels(nil).contains("from-builder"))
        #expect(!labels(nil).contains("hold"))
    }

    /// The setting's default is on.
    @Test func buildingTheBuildersReportsAtOnceIsOnByDefault() {
        struct None: ReportTransport {
            var destinationDescription: String { "" }
            func submit(_ s: ReportSubmission) async throws -> SubmissionReceipt { SubmissionReceipt(summary: "") }
        }
        let configuration = BeaconConfiguration(app: AppIdentity(), organizationName: "t",
                                                currentReporter: { nil }, transport: None())
        #expect(configuration.buildsBuilderReportsImmediately)
    }
}
