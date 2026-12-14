import Foundation
import IO
import Path
import Testing
import Writers

// Security scan 2026-12-12: F21 (backup directory followed a planted link), F27
// (mutation records world-readable), F7 (batch entries authorized only up front),
// F11/F12 (directory copy and move skipped deny rules on descendants).
// plans/code/io/issues/security/2026-12-12-*.md

private func mode(
    _ url: URL
) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
}

private func denying(
    _ root: URL
) throws -> WorkspaceWriter {
    let rules: [PathAccessRule] = [
        .denyExpression(
            PathExpression(
                pattern: PathPattern(
                    [.literal("config"), .literal("credentials.json")],
                    terminalHint: .file
                )
            ),
            reason: "test: exact path"
        ),
        .denyExpression(
            PathExpression(
                pattern: PathPattern(
                    [.literal(".github"), .literal("workflows"), .recursive],
                    terminalHint: .unspecified
                )
            ),
            reason: "test: subtree"
        ),
    ]

    return try WorkspaceWriter(
        root: root,
        policy: PathAccessPolicy(
            rules: rules + PathAccessPolicy.defaults.workspace.rules,
            default: PathAccessPolicy.defaults.workspace.default
        )
    )
}

extension WritersFlowSuite {
    static var securityScanFlow: TestFlow {
        TestFlow(
            "writers.security-scan",
            tags: ["security", "symlink", "backup", "workspace", "regression"]
        ) {
            Step("a planted safe-file-backups link is refused and nothing lands outside (F21)") {
                let workspace = try TestWorkspace("security-backup-link")
                defer { workspace.remove() }

                let outside = try workspace.directory("outside")
                let project = try workspace.directory("project")
                try FileManager.default.createSymbolicLink(
                    at: project.appendingPathComponent("safe-file-backups"),
                    withDestinationURL: outside
                )

                let file = project.appendingPathComponent("notes.txt")
                _ = try StandardWriter(file).write("before\n", options: .overwriteWithoutBackup)

                try Expect.throwsError("backup.link-refused") {
                    _ = try StandardWriter(file).write("after\n", options: .overwrite)
                }

                try Expect.equal(try workspace.names(in: outside), [], "backup.outside-empty")
                try Expect.equal(try workspace.read(file), "before\n", "backup.target-unchanged")
            }

            Step("mutation record payloads are 0600 in 0700 directories (F27)") {
                let workspace = try TestWorkspace("security-record-mode")
                defer { workspace.remove() }

                let records = try workspace.directory("records")
                let secret = workspace.file("secret.txt")
                _ = try StandardWriter(secret).write("token=1\n", options: .overwriteWithoutBackup)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: secret.path)

                let payloads = StandardMutationRecordStore.Payloads(
                    directoryURL: records.appendingPathComponent("payloads")
                )
                let location = try payloads.storeContent("token=1\n", mutationID: UUID(), name: "before.txt")

                guard let payload = location?.localURL else {
                    throw TestFlowAssertionFailure(
                        label: "record.location",
                        message: "expected a local payload",
                        actual: String(describing: location),
                        expected: "local"
                    )
                }

                try Expect.equal(try mode(payload), 0o600, "record.file-mode")
                try Expect.equal(try mode(payload.deletingLastPathComponent()), 0o700, "record.directory-mode")
                try Expect.equal(
                    try mode(payload.deletingLastPathComponent().deletingLastPathComponent()),
                    0o700,
                    "record.payloads-mode"
                )
            }

            Step("a move cannot put a link on a later entry's path (F7)") {
                let workspace = try TestWorkspace("security-batch-reauthorize")
                defer { workspace.remove() }

                let outside = try workspace.directory("outside")
                let project = try workspace.directory("project")
                let source = project.appendingPathComponent("src_dir")
                try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
                try FileManager.default.createSymbolicLink(
                    atPath: source.appendingPathComponent("link").path,
                    withDestinationPath: outside.appendingPathComponent("planted.plist").path
                )
                try FileManager.default.createSymbolicLink(
                    atPath: project.appendingPathComponent("alias").path,
                    withDestinationPath: "d2"
                )

                let writer = try WorkspaceWriter(root: project)
                let plan = try writer.mutations.plan(
                    [
                        .move(from: "src_dir", to: "d2"),
                        .createText(at: "alias/link", content: "<plist/>\n"),
                    ]
                )
                let result = writer.mutations.apply(plan)

                try Expect.true(result.failed != nil, "batch.create-refused: \(result.status)")
                try Expect.equal(result.failed?.index, 2, "batch.second-entry-failed (1-based): \(String(describing: result.failed))")
                try Expect.false(
                    FileManager.default.fileExists(atPath: outside.appendingPathComponent("planted.plist").path),
                    "batch.nothing-outside"
                )
            }

            Step("a directory swapped for a link during apply cannot redirect the write (F7 race)") {
                let workspace = try TestWorkspace("security-apply-race")
                defer { workspace.remove() }

                let outside = try workspace.directory("outside")
                let project = try workspace.directory("project")
                try FileManager.default.createDirectory(
                    at: project.appendingPathComponent("src"),
                    withIntermediateDirectories: true
                )

                let writer = try WorkspaceWriter(root: project)
                let plan = try writer.mutations.plan(
                    .createText(at: "src/new.swift", content: "let x = 1\n")
                )

                // Runs inside the operation, after the parent was checked and
                // opened: the moment an attacker would swap it.
                let racing = FileSystemConfinement(roots: [project]) { physical, _, _ in
                    guard physical.lastPathComponent.hasSuffix(".tmp"),
                          !FileManager.default.fileExists(atPath: project.appendingPathComponent("src-old").path)
                    else { return }
                    try FileManager.default.moveItem(
                        at: project.appendingPathComponent("src"),
                        to: project.appendingPathComponent("src-old")
                    )
                    try FileManager.default.createSymbolicLink(
                        at: project.appendingPathComponent("src"),
                        withDestinationURL: outside
                    )
                }

                let result = writer.mutations.apply(plan, context: .init(confinement: racing))

                try Expect.true(
                    FileManager.default.fileExists(atPath: project.appendingPathComponent("src-old").path),
                    "race.swap-happened"
                )
                try Expect.equal(try workspace.names(in: outside), [], "race.outside-empty: \(result.status)")
            }

            Step("workspace mutations run confined and still work") {
                let workspace = try TestWorkspace("security-confined-ops")
                defer { workspace.remove() }

                let project = try workspace.directory("project")
                let writer = try WorkspaceWriter(root: project)
                let steps: [WorkspaceMutationEntry] = [
                    .createText(at: "a/one.txt", content: "one\n"),
                    .copy(from: "a", to: "b"),
                    .move(from: "b", to: "c"),
                    .delete(at: "c/one.txt"),
                ]

                for entry in steps {
                    let result = writer.mutations.apply(try writer.mutations.plan(entry))
                    try Expect.equal(result.status, .applied, "confined.\(entry): \(String(describing: result.failed))")
                }

                let replace = writer.mutations.apply(
                    try writer.mutations.plan(.replaceText(at: "a/one.txt", content: "two\n"))
                )
                try Expect.equal(replace.status, .applied, "confined.replace: \(String(describing: replace.failed))")
                try Expect.equal(try workspace.read(project.appendingPathComponent("a/one.txt")), "two\n", "confined.replace.content")
            }

            Step("a move that would carry a nested root away is refused") {
                let workspace = try TestWorkspace("security-nested-root-move")
                defer { workspace.remove() }

                let project = try workspace.directory("project")
                let nested = project.appendingPathComponent("area/vendor")
                try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(
                    at: project.appendingPathComponent("docs"),
                    withIntermediateDirectories: true
                )
                _ = try StandardWriter(nested.appendingPathComponent("lib.txt"))
                    .write("x\n", options: .overwriteWithoutBackup)
                _ = try StandardWriter(project.appendingPathComponent("docs/a.md"))
                    .write("a\n", options: .overwriteWithoutBackup)

                let writer = WorkspaceWriter(
                    access: PathAccessController(
                        roots: [
                            .init(id: "project", label: "Project", scope: try .init(root: project), isDefault: true),
                            .init(id: "vendor", label: "Vendor", scope: try .init(root: nested)),
                        ],
                        defaultRootIdentifier: "project"
                    )
                )

                try Expect.throwsError("nested.move-area-refused") {
                    _ = try writer.mutations.plan(.move(from: "area", to: "elsewhere"))
                }
                let plan = try writer.mutations.plan(.move(from: "docs", to: "guide"))
                try Expect.equal(writer.mutations.apply(plan).status, .applied, "nested.other-move-applied")
            }

            Step("directory copy and move check every descendant against deny rules (F11, F12)") {
                let workspace = try TestWorkspace("security-tree-deny")
                defer { workspace.remove() }

                let project = try workspace.directory("project")
                for (path, text) in [
                    ("config/credentials.json", "{}\n"),
                    ("config/app.json", "{}\n"),
                    ("gh_tmp/workflows/evil.yml", "on: push\n"),
                    ("docs/readme.md", "hi\n"),
                ] {
                    let url = project.appendingPathComponent(path)
                    try FileManager.default.createDirectory(
                        at: url.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    _ = try StandardWriter(url).write(text, options: .overwriteWithoutBackup)
                }

                let writer = try denying(project)

                try Expect.throwsError("tree.copy-config-refused") {
                    _ = try writer.mutations.plan(.copy(from: "config", to: "notes/cfg"))
                }
                try Expect.throwsError("tree.move-config-refused") {
                    _ = try writer.mutations.plan(.move(from: "config", to: "tmp_config"))
                }
                try Expect.throwsError("tree.move-onto-github-refused") {
                    _ = try writer.mutations.plan(.move(from: "gh_tmp", to: ".github"))
                }

                let plan = try writer.mutations.plan(.move(from: "docs", to: "guide"))
                try Expect.equal(writer.mutations.apply(plan).status, .applied, "tree.clean-move-applied")
                try Expect.equal(
                    try workspace.read(project.appendingPathComponent("guide/readme.md")),
                    "hi\n",
                    "tree.clean-move-content"
                )
            }
        }
    }
}
