import Testing
@testable import Beacon

private struct FakeMark: ICloudOwnerCheck.Source {
    var account: Result<String, any Error> = .success("_me")
    var marked: Result<[String], any Error> = .success([])

    func thisUserRecordName() async throws -> String { try account.get() }
    func markedRecordNames() async throws -> [String] { try marked.get() }
}

private struct Boom: Error {}

@Suite("The iCloud owner check")
struct ICloudOwnerCheckTests {

    /// Criterion: an account listed on the mark is the owner.
    @Test func aListedAccountIsTheOwner() async {
        let check = ICloudOwnerCheck(source: FakeMark(marked: .success(["_other", "_me"])))
        #expect(await check.isOwner())
    }

    /// Criterion: an account not on the mark is not the owner.
    @Test func anUnlistedAccountIsNotTheOwner() async {
        let check = ICloudOwnerCheck(source: FakeMark(marked: .success(["_other"])))
        #expect(await check.isOwner() == false)
    }

    /// Criterion: an empty mark means not the owner.
    @Test func anEmptyMarkMeansNotTheOwner() async {
        let check = ICloudOwnerCheck(source: FakeMark(marked: .success([])))
        #expect(await check.isOwner() == false)
    }

    /// Criterion: a mark that cannot be read (no record, no network) means
    /// not the owner.
    @Test func anUnreadableMarkMeansNotTheOwner() async {
        let check = ICloudOwnerCheck(source: FakeMark(marked: .failure(Boom())))
        #expect(await check.isOwner() == false)
    }

    /// Criterion: no iCloud account means not the owner.
    @Test func noICloudAccountMeansNotTheOwner() async {
        let check = ICloudOwnerCheck(source: FakeMark(account: .failure(Boom()), marked: .success(["_me"])))
        #expect(await check.isOwner() == false)
    }

    /// Criterion: before the check has read it, there is no user record name
    /// to show.
    @Test func theUserRecordNameIsNilBeforeItIsRead() {
        #expect(ICloudOwnerCheck.userRecordName(containerIdentifier: "iCloud.test.never-read") == nil)
    }
}
