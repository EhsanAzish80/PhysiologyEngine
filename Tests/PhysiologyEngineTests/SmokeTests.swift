import XCTest
@testable import PhysiologyEngine
final class SmokeTests:XCTestCase {func testVersion(){XCTAssertEqual(PhysiologyEngine.version,CatchUpEngineVersion.current)}}
