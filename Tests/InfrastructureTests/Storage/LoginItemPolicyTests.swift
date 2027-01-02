import Testing
@testable import Infrastructure

struct LoginItemPolicyTests {
    @Test
    func `installed release app may register at login`() {
        #expect(LoginItemPolicy.canRegister(bundlePath: "/Applications/Comux.app", isDebugBuild: false))
    }

    @Test
    func `a debug build never registers, even from Applications`() {
        #expect(!LoginItemPolicy.canRegister(bundlePath: "/Applications/Comux.app", isDebugBuild: true))
    }

    @Test
    func `a DerivedData or backup bundle never registers`() {
        #expect(!LoginItemPolicy.canRegister(
            bundlePath: "/Users/me/Library/Developer/Xcode/DerivedData/Comux-x/Build/Products/Debug/Comux.app",
            isDebugBuild: false))
        #expect(!LoginItemPolicy.canRegister(bundlePath: "/tmp/Comux-rolledback.app", isDebugBuild: false))
        #expect(!LoginItemPolicy.canRegister(bundlePath: "/Applications/../tmp/Comux.app", isDebugBuild: false))
    }
}
