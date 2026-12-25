import Testing

@main
enum WritersTestFlowsMain {
    static func main() async {
        await TestCLI.run(WritersFlowSuite.suite)
    }
}
