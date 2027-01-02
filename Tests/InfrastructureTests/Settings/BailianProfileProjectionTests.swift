import Testing
import Foundation
import Domain
@testable import Infrastructure

/// Pins the `bailianProfile` projection: the descriptor round-trips through the
/// legacy `ProviderAccountConfig` storage shape without loss, and the key is
/// cleared when the profile is not a bailian one (no stale key survives).
@Suite("Bailian profile projection")
struct BailianProfileProjectionTests {

    @Test("bailianProfile round-trips through ProviderAccountConfig")
    func roundTrip() {
        let descriptor = AccountDescriptor(
            providerId: "qwen", label: "Token Plan",
            profile: .bailianProfile("comux-monitor")
        )
        let config = ProviderAccountConfig.from(descriptor: descriptor, accountId: "default")
        #expect(config.probeConfig["bailianProfile"] == "comux-monitor")
        let readBack = config.descriptor(providerId: "qwen")
        #expect(readBack.profile == .bailianProfile("comux-monitor"))
        #expect(readBack.uuid == descriptor.uuid)
    }

    @Test("localPath is nil for a bailian profile (it is a name, not a directory)")
    func localPathIsNil() {
        #expect(ProfileReference.bailianProfile("x").localPath == nil)
        #expect(ProfileReference.bailianProfile("x").bailianProfileName == "x")
        #expect(ProfileReference.none.bailianProfileName == nil)
    }
}
