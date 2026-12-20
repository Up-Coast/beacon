// A ready-made `isOwner` for an app with no server of its own.
//
// The owner's mark is one record in the app's CloudKit public database,
// which only the builder can write (in CloudKit Console). The phone reads
// its own iCloud user record name and looks for it on that record. An app
// that has a server keeps the mark there instead and passes its own
// `isOwner` closure.

import CloudKit
import Foundation
import os

/// Answers whether the iCloud account on this device is the builder's own,
/// from a mark in the app's CloudKit public database.
///
/// The mark is one record of type `AppOwner` named `owner`, with a String
/// List field `userRecordNames` holding each owner account's CloudKit user
/// record name. Set it by hand in CloudKit Console, in both the Development
/// and Production environments.
///
/// ```swift
/// DeveloperMenuConfiguration(
///     isOwner: ICloudOwnerCheck(containerIdentifier: "iCloud.com.example.app").isOwner)
/// ```
///
/// Every failure answers false: no iCloud account, no network, no record.
public struct ICloudOwnerCheck: Sendable {
    public static let recordType = "AppOwner"
    public static let recordName = "owner"
    public static let field = "userRecordNames"

    /// Where the check reads the two names it compares. The real source is
    /// CloudKit; tests pass a fake.
    protocol Source: Sendable {
        /// The record name of the iCloud account signed in on this device.
        func thisUserRecordName() async throws -> String
        /// The record names listed on the owner's mark.
        func markedRecordNames() async throws -> [String]
    }

    let source: any Source

    /// - Parameter containerIdentifier: the app's CloudKit container, for
    ///   example `iCloud.com.example.app`. The app needs the CloudKit
    ///   service and this container in its iCloud entitlements.
    public init(containerIdentifier: String) {
        source = CloudKitSource(containerIdentifier: containerIdentifier)
    }

    init(source: any Source) {
        self.source = source
    }

    public func isOwner() async -> Bool {
        do {
            let account = try await source.thisUserRecordName()
            return try await source.markedRecordNames().contains(account)
        } catch {
            return false
        }
    }

    /// This device's CloudKit user record name for the container, once the
    /// check has read it this launch. Nil before that, or with no iCloud
    /// account. Put it in `hostNotes`, so a report shows the ID to add to
    /// the mark.
    public static func userRecordName(containerIdentifier: String) -> String? {
        CloudKitSource.cache.withLock { $0[containerIdentifier] }
    }
}

/// The CloudKit source: the container's public database.
struct CloudKitSource: ICloudOwnerCheck.Source {
    let containerIdentifier: String

    /// Each container's user record name, read once per launch.
    static let cache = OSAllocatedUnfairLock<[String: String]>(initialState: [:])

    private var container: CKContainer { CKContainer(identifier: containerIdentifier) }

    func thisUserRecordName() async throws -> String {
        if let known = Self.cache.withLock({ $0[containerIdentifier] }) { return known }
        // Without an iCloud account there is nothing to read, and a process
        // without the CloudKit entitlement (a test host) traps when it opens
        // a container.
        guard FileManager.default.ubiquityIdentityToken != nil else { throw CKError(.notAuthenticated) }
        let name = try await container.userRecordID().recordName
        Self.cache.withLock { $0[containerIdentifier] = name }
        return name
    }

    func markedRecordNames() async throws -> [String] {
        let id = CKRecord.ID(recordName: ICloudOwnerCheck.recordName)
        let record = try await container.publicCloudDatabase.record(for: id)
        return record[ICloudOwnerCheck.field] as? [String] ?? []
    }
}
