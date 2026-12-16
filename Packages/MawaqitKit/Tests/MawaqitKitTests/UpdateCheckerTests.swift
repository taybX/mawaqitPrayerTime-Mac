import Testing
@testable import MawaqitKit

@Suite("Update check")
struct UpdateCheckerTests {
    @Test(arguments: [
        ("v1.1", "1.0"),
        ("1.0.1", "1.0"),
        ("v1.10", "1.9"),
        ("2.0", "1.9.9"),
    ])
    func newerReleaseIsAnUpdate(release: String, running: String) {
        #expect(UpdateChecker.isNewer(release, than: running))
    }

    @Test(arguments: [
        ("v1.0", "1.0"),
        ("1.0", "1.0.0"),
        ("v1.0", "1.1"),
        ("v1.1-beta", "1.0"),
        ("", "1.0"),
        ("v1.1", "not a version"),
    ])
    func sameOlderOrUnreadableIsNot(release: String, running: String) {
        #expect(!UpdateChecker.isNewer(release, than: running))
    }
}
