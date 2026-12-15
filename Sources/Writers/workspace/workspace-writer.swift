import Foundation
import IO
import Path

public struct WorkspaceWriter: Sendable {
    public let access: PathAccessController
    public let writer: MutationWriter

    public init(
        access: PathAccessController,
        writer: MutationWriter = .init()
    ) {
        self.access = access
        self.writer = writer
    }

    public init(
        root: URL,
        policy: PathAccessPolicy = .defaults.workspace,
        rootIdentifier: PathAccessRootIdentifier = .project,
        label: String = "Project",
        details: String? = nil,
        writer: MutationWriter = .init()
    ) throws {
        try self.init(
            access: .project(
                scope: .init(
                    root: root,
                    policy: policy
                ),
                identifier: rootIdentifier,
                label: label,
                details: details
            ),
            writer: writer
        )
    }

    public var mutations: WorkspaceMutationAPI {
        .init(
            workspace: self
        )
    }

    public var rollbacks: MutationRollbackAPI {
        writer.rollbacks
    }

    public func authorize(
        _ rawPath: String,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        type: PathSegmentType? = .file
    ) throws -> AuthorizedPath {
        try access.authorize(
            rawPath,
            rootIdentifier: rootIdentifier,
            type: type
        )
    }

    public func authorize(
        _ path: StandardPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        type: PathSegmentType? = nil
    ) throws -> AuthorizedPath {
        try access.authorize(
            path,
            rootIdentifier: rootIdentifier,
            type: type
        )
    }

    public func authorize(
        _ path: DescendantPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        type: PathSegmentType? = nil
    ) throws -> AuthorizedPath {
        try access.authorize(
            path,
            rootIdentifier: rootIdentifier,
            type: type
        )
    }

    /// Authorizes every path `entry` touches against the tree as it is now,
    /// under the root that contains it (the innermost governs, as always).
    /// Confines filesystem operations to this workspace's roots, and checks
    /// each physical path an operation acts on against the policy, as seen
    /// under its configured root. Links inside it were followed already, so
    /// only the policy and containment remain to check.
    ///
    /// Nil under `symlinks: .anywhere`, which opts out of link checks.
    public var confinement: FileSystemConfinement? {
        guard access.symlinks != .anywhere else {
            return nil
        }

        let access = access

        return FileSystemConfinement(
            roots: access.roots.values.map {
                $0.scope.rootURL
            },
            followsLinks: access.symlinks != .never
        ) { _, logical, _ in
            do {
                try WorkspaceWriter(
                    access: access
                ).reauthorize(
                    logical
                )
            } catch let error as PathSandboxError {
                // Each hop is checked as it is taken; a link error from
                // looking further ahead does not apply here.
                switch error {
                case .symlinkEscapesRoots, .symlinkNotFollowed, .symlinkLoop:
                    return
                default:
                    throw error
                }
            }
        }
    }

    public func reauthorize(
        _ entry: StandardMutationEntry
    ) throws {
        let type: PathSegmentType?
        switch entry {
        case .create_text, .replace_text, .edit_text:
            type = .file
        case .copy, .move, .delete:
            type = nil
        }

        for url in entry.targets {
            try reauthorize(
                url,
                type: type
            )
        }
    }

    public func reauthorize(
        _ url: URL,
        type: PathSegmentType? = nil
    ) throws {
        let path = url.standardizedFileURL.path
        let containing = access.roots.values
            .filter {
                let root = $0.scope.rootURL.standardizedFileURL.path
                return path == root || path.hasPrefix(root == "/" ? "/" : root + "/")
            }
            .max {
                $0.scope.rootURL.path.count < $1.scope.rootURL.path.count
            }

        guard let containing else {
            throw WorkspaceWriterError.outsideRoots(
                url
            )
        }

        _ = try access.authorize(
            url,
            rootIdentifier: containing.id,
            type: type
        )
    }

    public func file(
        _ rawPath: String,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        type: PathSegmentType? = .file
    ) throws -> FileWriter {
        let authorized = try authorize(
            rawPath,
            rootIdentifier: rootIdentifier,
            type: type
        )

        return writer.file(
            authorized.absoluteURL
        )
    }

    public func file(
        _ path: StandardPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        type: PathSegmentType? = nil
    ) throws -> FileWriter {
        let authorized = try authorize(
            path,
            rootIdentifier: rootIdentifier,
            type: type
        )

        return writer.file(
            authorized.absoluteURL
        )
    }

    public func file(
        _ path: DescendantPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        type: PathSegmentType? = nil
    ) throws -> FileWriter {
        let authorized = try authorize(
            path,
            rootIdentifier: rootIdentifier,
            type: type
        )

        return writer.file(
            authorized.absoluteURL
        )
    }
}

public enum WorkspaceWriterError: Error, Sendable, LocalizedError, Hashable {
    /// A planned path is under none of the workspace's roots.
    case outsideRoots(URL)
    /// A move would carry an installed root, and its rules, away from its path.
    case movesRoot(source: URL, root: String)

    public var errorDescription: String? {
        switch self {
        case .outsideRoots(let url):
            return "Path is outside every workspace root: \(url.path)"
        case .movesRoot(let source, let root):
            return "Moving \(source.path) would move access root '\(root)'; move its contents instead"
        }
    }
}
