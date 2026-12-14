import Foundation
import IO

public enum WriteMutationPayloadPolicy: String, Sendable, Codable, Hashable, CaseIterable {
    case inline
    case external_content
    case metadata_only
}

public struct WriteMutationPayloadRecord: Sendable, Codable, Hashable {
    public let mutationID: UUID
    public let before: WriteStorageLocation?
    public let after: WriteStorageLocation?
    public let diff: WriteStorageLocation?
    public let rollback: WriteStorageLocation?
    public let policy: WriteMutationPayloadPolicy
    public let metadata: [String: String]

    public init(
        mutationID: UUID,
        before: WriteStorageLocation? = nil,
        after: WriteStorageLocation? = nil,
        diff: WriteStorageLocation? = nil,
        rollback: WriteStorageLocation? = nil,
        policy: WriteMutationPayloadPolicy,
        metadata: [String: String] = [:]
    ) {
        self.mutationID = mutationID
        self.before = before
        self.after = after
        self.diff = diff
        self.rollback = rollback
        self.policy = policy
        self.metadata = metadata
    }
}

public extension StandardMutationRecordStore {
    struct Payloads: Sendable {
        public let directoryURL: URL

        public init(
            directoryURL: URL
        ) {
            self.directoryURL = directoryURL
        }

        public func store(
            _ record: WriteMutationRecord,
            policy: WriteMutationPayloadPolicy = .external_content
        ) throws -> WriteMutationPayloadRecord {
            guard policy == .external_content else {
                return .init(
                    mutationID: record.id,
                    policy: policy
                )
            }

            let before = try storeContent(
                record.before?.content,
                mutationID: record.id,
                name: "before.txt"
            )

            let after = try storeContent(
                record.after?.content,
                mutationID: record.id,
                name: "after.txt"
            )

            let rollback = try storeRollback(
                record.rollbackOperations,
                mutationID: record.id
            )

            return .init(
                mutationID: record.id,
                before: before,
                after: after,
                rollback: rollback,
                policy: policy,
                metadata: record.metadata
            )
        }

        public func storeContent(
            _ content: String?,
            mutationID: UUID,
            name: String
        ) throws -> WriteStorageLocation? {
            guard let content else {
                return nil
            }

            let url = payloadURL(
                mutationID: mutationID,
                name: name
            )

            try Self.writePrivate(
                Data(
                    content.utf8
                ),
                to: url
            )

            return .local(
                url
            )
        }

        public func storeRollback(
            _ operations: [StandardEditOperation],
            mutationID: UUID
        ) throws -> WriteStorageLocation? {
            guard !operations.isEmpty else {
                return nil
            }

            let url = payloadURL(
                mutationID: mutationID,
                name: "rollback.json"
            )

            let encoder = JSONEncoder()
            encoder.outputFormatting = [
                .prettyPrinted,
                .sortedKeys,
            ]

            let data = try encoder.encode(
                operations
            )

            try Self.writePrivate(
                data,
                to: url
            )

            return .local(
                url
            )
        }

        /// Payloads hold whole files, secrets included: the file is created 0600
        /// and its mutation and `payloads` directories 0700, whatever the umask.
        /// Atomic, through the same commit path as every Writers write.
        static func writePrivate(
            _ data: Data,
            to url: URL
        ) throws {
            let fileSystem = FileSystem.default
            let directory = url.deletingLastPathComponent()

            for private_ in [directory.deletingLastPathComponent(), directory] {
                if !fileSystem.exists(private_) {
                    try fileSystem.directory.create(
                        private_
                    )
                    try fileSystem.setPermissions(
                        private_,
                        0o700
                    )
                }
            }

            let existed = fileSystem.exists(
                url
            )

            try FileWriteCommit.write(
                data,
                to: url,
                replacingExisting: existed,
                atomic: true,
                durable: false,
                newFilePermissions: 0o600
            )

            if existed {
                // A record written before this change keeps its old mode
                // through `replace`; tighten it.
                try fileSystem.setPermissions(
                    url,
                    0o600
                )
            }
        }

        private func payloadURL(
            mutationID: UUID,
            name: String
        ) -> URL {
            directoryURL
                .appendingPathComponent(
                    mutationID.uuidString.lowercased(),
                    isDirectory: true
                )
                .appendingPathComponent(
                    name,
                    isDirectory: false
                )
        }
    }

    var payloads: Payloads {
        .init(
            directoryURL: directoryURL.appendingPathComponent(
                "payloads",
                isDirectory: true
            )
        )
    }
}
