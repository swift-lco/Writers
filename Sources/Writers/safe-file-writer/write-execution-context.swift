import IO

public struct WriteExecutionContext: Sendable {
    public var backupStore: (any WriteBackupStore)?
    /// Runs right before each planned mutation applies, after the ones before it
    /// have changed the tree. Throwing fails that entry with no effect. A
    /// workspace sets it to authorize every entry again, so an earlier move or
    /// copy cannot change where a later entry's path leads.
    public var admission: (@Sendable (StandardPlannedMutation) throws -> Void)?
    /// Every filesystem operation of an apply or rollback runs inside it, so a
    /// symlink planted after authorization cannot send a write outside the
    /// roots (see `FileSystemConfinement`). The backup store is exempt.
    public var confinement: FileSystemConfinement?

    public init(
        backupStore: (any WriteBackupStore)? = nil,
        admission: (@Sendable (StandardPlannedMutation) throws -> Void)? = nil,
        confinement: FileSystemConfinement? = nil
    ) {
        self.backupStore = backupStore
        self.admission = admission
        self.confinement = confinement
    }
}
