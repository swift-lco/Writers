import Foundation
import Testing

struct WritersTestStep: Sendable {
    let name: String
    private let operation: @Sendable () async throws -> Void

    init(
        name: String,
        operation: @escaping @Sendable () async throws -> Void
    ) {
        self.name = name
        self.operation = operation
    }

    func run() async throws {
        try await operation()
    }
}

@resultBuilder
enum WritersTestStepBuilder {
    static func buildBlock(
        _ components: [WritersTestStep]...
    ) -> [WritersTestStep] {
        components.flatMap { $0 }
    }

    static func buildExpression(
        _ expression: WritersTestStep
    ) -> [WritersTestStep] {
        [expression]
    }

    static func buildExpression(
        _ expression: [WritersTestStep]
    ) -> [WritersTestStep] {
        expression
    }

    static func buildOptional(
        _ component: [WritersTestStep]?
    ) -> [WritersTestStep] {
        component ?? []
    }

    static func buildEither(
        first component: [WritersTestStep]
    ) -> [WritersTestStep] {
        component
    }

    static func buildEither(
        second component: [WritersTestStep]
    ) -> [WritersTestStep] {
        component
    }

    static func buildArray(
        _ components: [[WritersTestStep]]
    ) -> [WritersTestStep] {
        components.flatMap { $0 }
    }
}

func Step(
    _ name: String,
    _ operation: @escaping @Sendable () throws -> Void
) -> WritersTestStep {
    WritersTestStep(
        name: name
    ) {
        try operation()
    }
}

func Step(
    _ name: String,
    _ operation: @escaping @Sendable () async throws -> Void
) -> WritersTestStep {
    WritersTestStep(
        name: name,
        operation: operation
    )
}

extension Test {
    /// TestFlows' steps, for a package that TestFlows itself depends on.
    init(
        _ id: String,
        title: String? = nil,
        tags: Set<String> = [],
        fileID: String = #fileID,
        filePath: String = #filePath,
        line: UInt = #line,
        column: UInt = #column,
        @WritersTestStepBuilder steps: () -> [WritersTestStep]
    ) {
        let steps = steps()
        let location = TestSourceLocation(
            fileID: fileID,
            filePath: filePath,
            line: line,
            column: column
        )

        self.init(
            id,
            title: title,
            tags: tags,
            fileID: fileID,
            filePath: filePath,
            line: line,
            column: column
        ) { (context: TestContext) async throws -> Void in
            for step in steps {
                let startedAt = Date()
                var failure: (any Error)?

                do {
                    try await step.run()
                } catch {
                    failure = error
                }

                await context.record(
                    TestFlowActionResult(
                        name: step.name,
                        kind: .step,
                        status: failure == nil ? .passed : .failed,
                        startedAt: startedAt,
                        endedAt: Date(),
                        diagnostics: []
                    )
                )

                if let failure {
                    await context.record(
                        TestIssue(
                            failure,
                            fallback: location,
                            step: step.name
                        )
                    )
                    return
                }
            }
        }
    }
}

extension Expect {
    static func snapshot(
        _ actual: String,
        named name: String
    ) throws {
        let url = URL(
            fileURLWithPath: ".testflows/snapshots",
            isDirectory: true
        ).appendingPathComponent(
            "\(name).snap",
            isDirectory: false
        )

        let expected = try String(
            contentsOf: url,
            encoding: .utf8
        )

        try equal(
            actual,
            expected,
            "snapshot.\(name)"
        )
    }
}
