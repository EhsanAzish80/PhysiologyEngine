import Foundation
import XCTest
@testable import PhysiologyEngine

final class PrivacyTests: XCTestCase {
    func testManifestShipsWithThePackageAndDeclaresOnlyUsedCategories() throws {
        let url = try XCTUnwrap(PhysiologyEngine.privacyManifestURL)
        let data = try Data(contentsOf: url)
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)
        let rows = try XCTUnwrap(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let reasons = Dictionary(uniqueKeysWithValues: rows.map { ($0["NSPrivacyAccessedAPIType"] as! String, $0["NSPrivacyAccessedAPITypeReasons"] as! [String]) })
        XCTAssertEqual(reasons, ["NSPrivacyAccessedAPICategoryUserDefaults": ["C56D.1"], "NSPrivacyAccessedAPICategorySystemBootTime": ["35F9.1"]])
    }
}
