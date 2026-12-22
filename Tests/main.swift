import AppKit

// `make test` compiles these files together with the app's own sources, all but its
// entry point, and runs the result. Nothing is shown, sent, opened or downloaded.

NSApplication.shared.setActivationPolicy(.prohibited)

var checks = 0
var failures = 0

func expect<Value: Equatable>(_ actual: Value, _ expected: Value, _ what: String) {
    checks += 1
    guard actual != expected else { return }
    failures += 1
    print("FAILED \(what): expected \(expected), got \(actual)")
}

/// In real time, because the click window and the hover are real timers.
func wait(_ seconds: Double) async {
    try? await Task.sleep(for: .seconds(seconds))
}

// The clicks and drags wait most of the time, so they run side by side.
await withDiscardingTaskGroup { group in
    for test in clickTests + dragTests {
        group.addTask { await test() }
    }
}
testMissingFiles()
await testUpdateChecker()

print(failures == 0 ? "All \(checks) tests passed" : "\(failures) of \(checks) tests failed")
exit(failures == 0 ? 0 : 1)
