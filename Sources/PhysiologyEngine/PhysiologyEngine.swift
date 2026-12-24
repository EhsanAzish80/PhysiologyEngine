import Foundation

public enum PhysiologyEngine {
    public static let version = "neuroease-2.0-engine-20261223"
    /// The privacy resource bundled by SwiftPM; useful for integration auditing.
    public static var privacyManifestURL: URL? { Bundle.module.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") }
}
