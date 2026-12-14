public struct WorkspaceMutationAPI: Sendable {
    public let workspace: WorkspaceWriter

    public init(
        workspace: WorkspaceWriter
    ) {
        self.workspace = workspace
    }

    public func standardEntries(
        _ entries: [WorkspaceMutationEntry]
    ) throws -> [StandardMutationEntry] {
        try entries.map {
            try $0.standardEntry(
                in: workspace
            )
        }
    }

    public func standardEntry(
        _ entry: WorkspaceMutationEntry
    ) throws -> StandardMutationEntry {
        try entry.standardEntry(
            in: workspace
        )
    }

    public func plan(
        _ entries: [WorkspaceMutationEntry],
        metadata: [String: String] = [:]
    ) throws -> StandardMutationPlan {
        try workspace.writer.mutations.plan(
            standardEntries(
                entries
            ),
            metadata: metadata
        )
    }

    public func plan(
        _ entry: WorkspaceMutationEntry,
        metadata: [String: String] = [:]
    ) throws -> StandardMutationPlan {
        try plan(
            [
                entry,
            ],
            metadata: metadata
        )
    }

    /// Applies `plan`, authorizing each entry again right before it runs: the
    /// plan authorized every path against the tree as it was, and an earlier
    /// move or copy in the same plan can put a symlink on a later entry's path.
    /// A caller's own `admission` runs first.
    @discardableResult
    public func apply(
        _ plan: StandardMutationPlan,
        options: StandardMutationApplyOptions = .init(),
        context: WriteExecutionContext = .init()
    ) -> StandardMutationResult {
        var context = context
        let outer = context.admission
        let workspace = workspace

        if context.confinement == nil {
            context.confinement = workspace.confinement
        }

        context.admission = { planned in
            try outer?(
                planned
            )
            try workspace.reauthorize(
                planned.entry
            )
        }

        return workspace.writer.mutations.apply(
            plan,
            options: options,
            context: context
        )
    }

    @discardableResult
    public func rollback(
        _ plan: StandardMutationRollbackPlan,
        options: StandardMutationRollbackApplyOptions = .init(),
        context: WriteExecutionContext = .init()
    ) -> StandardMutationRollbackResult {
        workspace.writer.rollbacks.apply(
            plan,
            options: options,
            context: context
        )
    }
}
