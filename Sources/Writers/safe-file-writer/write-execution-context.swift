public struct WriteExecutionContext: Sendable {
    public var backupStore: (any WriteBackupStore)?
    /// Runs right before each planned mutation applies, after the ones before it
    /// have changed the tree. Throwing fails that entry with no effect. A
    /// workspace sets it to authorize every entry again, so an earlier move or
    /// copy cannot change where a later entry's path leads.
    public var admission: (@Sendable (StandardPlannedMutation) throws -> Void)?

    public init(
        backupStore: (any WriteBackupStore)? = nil,
        admission: (@Sendable (StandardPlannedMutation) throws -> Void)? = nil
    ) {
        self.backupStore = backupStore
        self.admission = admission
    }
}
