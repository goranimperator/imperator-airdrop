import Foundation

/// Answers every request in this process, so no test reaches the network.
nonisolated final class FakeGitHub: URLProtocol {
    /// The status code and body of the next answer, or nil for no connection.
    nonisolated(unsafe) static var answer: (status: Int, body: String)?

    static func release(_ version: String) -> (Int, String) {
        (200, #"{"tag_name": "v\#(version)", "html_url": "https://github.com/goranimperator/imperator-airdrop/releases/tag/v\#(version)"}"#)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let answer = Self.answer else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// The test binary has no version of its own, so UpdateChecker takes it to be "0".
func testUpdateChecker() async {
    expect(UpdateChecker.isNewer("1.2.0.1", than: "1.2.0"), true, "1.2.0.1 is newer than 1.2.0")
    expect(UpdateChecker.isNewer("1.0.10", than: "1.0.9"), true, "1.0.10 is newer than 1.0.9")
    expect(UpdateChecker.isNewer("1.2", than: "1.2.0.0"), false, "1.2 is the same as 1.2.0.0")
    expect(UpdateChecker.isNewer("1.1.9", than: "1.2.0"), false, "1.1.9 is older than 1.2.0")

    URLProtocol.registerClass(FakeGitHub.self)
    // The test binary's own settings, not the app's.
    let defaults = UserDefaults.standard, domain = ProcessInfo.processInfo.processName
    defaults.removePersistentDomain(forName: domain)
    defer { defaults.removePersistentDomain(forName: domain) }
    // Already told about this version, so no check asks for the notification permission.
    defaults.set("9.9.9", forKey: "notifiedUpdateVersion")

    let checker = UpdateChecker()
    FakeGitHub.answer = FakeGitHub.release("9.9.9")
    await checker.check()
    expect(checker.available?.version, "9.9.9", "a newer release is found")

    FakeGitHub.answer = nil
    await checker.check()
    expect(checker.status, .failed, "a check without a connection fails")
    expect(checker.available?.version, "9.9.9", "and keeps the release found before it")

    FakeGitHub.answer = (403, "rate limited")
    await checker.check()
    expect(checker.available?.version, "9.9.9", "so does a check GitHub turns down")

    let relaunched = UpdateChecker()
    relaunched.restoreAvailable()
    expect(relaunched.available?.version, "9.9.9", "the release is still there after a relaunch")

    FakeGitHub.answer = FakeGitHub.release("0")
    await relaunched.check()
    expect(relaunched.status, .upToDate, "the running version is the latest")
    expect(relaunched.available, nil, "and the release from before is forgotten")

    let relaunchedAgain = UpdateChecker()
    relaunchedAgain.restoreAvailable()
    expect(relaunchedAgain.available, nil, "after a relaunch as well")

    defaults.set("9.9.9", forKey: "knownUpdateVersion")
    defaults.set("https://github.com.example.com/", forKey: "knownUpdatePage")
    let tampered = UpdateChecker()
    tampered.restoreAvailable()
    expect(tampered.available, nil, "a stored page outside GitHub is not used")
}
