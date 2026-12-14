import Foundation
import IO
import Path

public enum WorkspaceMutationEntry: Sendable {
    case create_text(WorkspaceCreateText)
    case replace_text(WorkspaceReplaceText)
    case edit_text(WorkspaceEditText)
    case copy(WorkspaceCopyResource)
    case move(WorkspaceMoveResource)
    case delete(WorkspaceDeleteResource)

    public func standardEntry(
        in workspace: WorkspaceWriter
    ) throws -> StandardMutationEntry {
        switch self {
        case .create_text(let entry):
            return try entry.standardEntry(
                in: workspace
            )

        case .replace_text(let entry):
            return try entry.standardEntry(
                in: workspace
            )

        case .edit_text(let entry):
            return try entry.standardEntry(
                in: workspace
            )

        case .copy(let entry):
            return try entry.standardEntry(
                in: workspace
            )

        case .move(let entry):
            return try entry.standardEntry(
                in: workspace
            )

        case .delete(let entry):
            return try entry.standardEntry(
                in: workspace
            )
        }
    }
}

public struct WorkspaceCreateText: Sendable {
    public var target: WorkspaceMutationPath
    public var rootIdentifier: PathAccessRootIdentifier?
    public var content: String
    public var encoding: String.Encoding
    public var options: SafeWriteOptions

    public init(
        target: WorkspaceMutationPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        content: String,
        encoding: String.Encoding = .utf8,
        options: SafeWriteOptions = .init()
    ) {
        self.target = target
        self.rootIdentifier = rootIdentifier
        self.content = content
        self.encoding = encoding
        self.options = options
    }

    public func standardEntry(
        in workspace: WorkspaceWriter
    ) throws -> StandardMutationEntry {
        let authorized = try target.authorize(
            in: workspace,
            rootIdentifier: rootIdentifier,
            type: .file
        )

        return .createText(
            at: authorized.absoluteURL,
            content: content,
            encoding: encoding,
            options: options
        )
    }
}

public struct WorkspaceReplaceText: Sendable {
    public var target: WorkspaceMutationPath
    public var rootIdentifier: PathAccessRootIdentifier?
    public var content: String
    public var policy: StandardReplacePolicy
    public var encoding: String.Encoding
    public var options: SafeWriteOptions

    public init(
        target: WorkspaceMutationPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        content: String,
        policy: StandardReplacePolicy = .existing,
        encoding: String.Encoding = .utf8,
        options: SafeWriteOptions = .overwrite
    ) {
        self.target = target
        self.rootIdentifier = rootIdentifier
        self.content = content
        self.policy = policy
        self.encoding = encoding
        self.options = options
    }

    public func standardEntry(
        in workspace: WorkspaceWriter
    ) throws -> StandardMutationEntry {
        let authorized = try target.authorize(
            in: workspace,
            rootIdentifier: rootIdentifier,
            type: .file
        )

        return .replaceText(
            at: authorized.absoluteURL,
            content: content,
            policy: policy,
            encoding: encoding,
            options: options
        )
    }
}

public struct WorkspaceEditText: Sendable {
    public var target: WorkspaceMutationPath
    public var rootIdentifier: PathAccessRootIdentifier?
    public var operations: [StandardEditOperation]
    public var mode: StandardEditMode
    public var constraint: StandardEditConstraint
    public var options: StandardEditApplyOptions

    public init(
        target: WorkspaceMutationPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        operations: [StandardEditOperation],
        mode: StandardEditMode = .sequential,
        constraint: StandardEditConstraint = .unrestricted,
        options: StandardEditApplyOptions = .init()
    ) {
        self.target = target
        self.rootIdentifier = rootIdentifier
        self.operations = operations
        self.mode = mode
        self.constraint = constraint
        self.options = options
    }

    public func standardEntry(
        in workspace: WorkspaceWriter
    ) throws -> StandardMutationEntry {
        let authorized = try target.authorize(
            in: workspace,
            rootIdentifier: rootIdentifier,
            type: .file
        )

        return .editText(
            at: authorized.absoluteURL,
            operations: operations,
            mode: mode,
            constraint: constraint,
            options: options
        )
    }
}


public struct WorkspaceCopyResource: Sendable {
    public var source: WorkspaceMutationPath
    public var destination: WorkspaceMutationPath
    public var rootIdentifier: PathAccessRootIdentifier?
    public var createParentDirectories: Bool

    public init(
        source: WorkspaceMutationPath,
        destination: WorkspaceMutationPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        createParentDirectories: Bool = true
    ) {
        self.source = source
        self.destination = destination
        self.rootIdentifier = rootIdentifier
        self.createParentDirectories = createParentDirectories
    }

    public func standardEntry(
        in workspace: WorkspaceWriter
    ) throws -> StandardMutationEntry {
        let authorizedSource = try source.authorize(
            in: workspace,
            rootIdentifier: rootIdentifier,
            type: nil
        )
        let authorizedDestination = try destination.authorize(
            in: workspace,
            rootIdentifier: rootIdentifier,
            type: nil
        )

        try workspace.requireTreeAllowed(
            from: authorizedSource.absoluteURL,
            to: authorizedDestination.absoluteURL
        )

        return .copy(
            from: authorizedSource.absoluteURL,
            to: authorizedDestination.absoluteURL,
            createParentDirectories: createParentDirectories
        )
    }
}


public struct WorkspaceMoveResource: Sendable {
    public var source: WorkspaceMutationPath
    public var destination: WorkspaceMutationPath
    public var rootIdentifier: PathAccessRootIdentifier?
    public var createParentDirectories: Bool

    public init(
        source: WorkspaceMutationPath,
        destination: WorkspaceMutationPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        createParentDirectories: Bool = true
    ) {
        self.source = source
        self.destination = destination
        self.rootIdentifier = rootIdentifier
        self.createParentDirectories = createParentDirectories
    }

    public func standardEntry(
        in workspace: WorkspaceWriter
    ) throws -> StandardMutationEntry {
        let authorizedSource = try source.authorize(
            in: workspace,
            rootIdentifier: rootIdentifier,
            type: nil
        )
        let authorizedDestination = try destination.authorize(
            in: workspace,
            rootIdentifier: rootIdentifier,
            type: nil
        )

        try workspace.requireTreeAllowed(
            from: authorizedSource.absoluteURL,
            to: authorizedDestination.absoluteURL
        )
        try workspace.requireNoRootMoved(
            authorizedSource.absoluteURL
        )

        return .move(
            from: authorizedSource.absoluteURL,
            to: authorizedDestination.absoluteURL,
            createParentDirectories: createParentDirectories
        )
    }
}

public struct WorkspaceDeleteResource: Sendable {
    public var target: WorkspaceMutationPath
    public var rootIdentifier: PathAccessRootIdentifier?
    public var policy: StandardDeletePolicy
    public var type: PathSegmentType?

    public init(
        target: WorkspaceMutationPath,
        rootIdentifier: PathAccessRootIdentifier? = nil,
        policy: StandardDeletePolicy = .existing,
        type: PathSegmentType? = .file
    ) {
        self.target = target
        self.rootIdentifier = rootIdentifier
        self.policy = policy
        self.type = type
    }

    public func standardEntry(
        in workspace: WorkspaceWriter
    ) throws -> StandardMutationEntry {
        let authorized = try target.authorize(
            in: workspace,
            rootIdentifier: rootIdentifier,
            type: type
        )

        return .delete(
            at: authorized.absoluteURL,
            policy: policy
        )
    }
}

extension WorkspaceWriter {
    /// A directory copy or move carries its whole tree, but only its top was
    /// authorized. A deny rule anchored below it (`config/credentials.json`,
    /// `.github/workflows/**`) would match neither the source nor the
    /// destination, so every descendant is checked at both places: where it is
    /// and where it lands.
    ///
    /// Links inside the tree are moved or copied as links, never followed, so
    /// only the policy applies to them, not where they lead.
    ///
    /// Cost: one walk of the source tree, only when the source is a directory.
    func requireTreeAllowed(
        from source: URL,
        to destination: URL
    ) throws {
        guard try FileInspector(
            source
        ).inspect().kind == .directory else {
            return
        }

        let base = source.standardizedFileURL.path

        for entry in try FileSystem.default.directory.entries(
            source,
            recursive: true
        ) {
            let path = entry.url.standardizedFileURL.path
            guard path.hasPrefix(base + "/") else {
                continue
            }

            let relative = String(
                path.dropFirst(base.count + 1)
            )
            let type: PathSegmentType? = entry.kind == .directory
                ? .directory
                : .file

            for url in [
                source.appendingPathComponent(relative),
                destination.appendingPathComponent(relative),
            ] {
                do {
                    try reauthorize(
                        url,
                        type: type
                    )
                } catch let error as PathSandboxError {
                    // The policy check runs before links are followed, so a
                    // link error means the policy allowed this path.
                    switch error {
                    case .symlinkEscapesRoots, .symlinkNotFollowed, .symlinkLoop:
                        continue
                    default:
                        throw error
                    }
                }
            }
        }
    }
}

extension WorkspaceWriter {
    /// A root's rules hold at its installed path. Moving the directory that is,
    /// or contains, another root would carry that root's files away from its
    /// rules, so such a move is refused. (A copy is checked file by file under
    /// the nested root's rules by `requireTreeAllowed`, and leaves the root in
    /// place.)
    func requireNoRootMoved(
        _ source: URL
    ) throws {
        let path = source.standardizedFileURL.path

        for root in access.roots.values {
            let rootPath = root.scope.rootURL.standardizedFileURL.path
            guard rootPath == path || rootPath.hasPrefix(path + "/") else {
                continue
            }

            throw WorkspaceWriterError.movesRoot(
                source: source,
                root: root.id.rawValue
            )
        }
    }
}
