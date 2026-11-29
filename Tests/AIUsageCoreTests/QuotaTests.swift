import XCTest
@testable import AIUsageCore
final class QuotaTests: XCTestCase {
    func testRecovery() throws {
        func parse(_ value: String) throws -> Snapshot {
            try JSONDecoder().decode(Snapshot.self, from: Data(value.utf8))
        }
        let blocked = try parse(#"{"accountId":"a","ordinaryUsageAllowed":false}"#)
        let available = try parse(#"{"accountId":"a","ordinaryUsageAllowed":true}"#)
        let other = try parse(#"{"accountId":"b","ordinaryUsageAllowed":true}"#)
        XCTAssertTrue(Snapshot.recovered(blocked, available))
        XCTAssertFalse(Snapshot.recovered(nil, available))
        XCTAssertFalse(Snapshot.recovered(blocked, other))
        XCTAssertFalse(Snapshot.recovered(available, available))
    }
    func testWindow() {
        XCTAssertEqual(Window(usedPercent: 30, resetsAt: nil).remaining, 70)
    }
}
