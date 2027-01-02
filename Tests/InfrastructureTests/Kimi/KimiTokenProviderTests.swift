import Testing
@testable import Domain
@testable import Infrastructure

@Suite("Where the Kimi sign-in value comes from")
struct KimiCookieTokenProviderTests {
    @Test("the environment comes first, then the value pasted in Settings")
    func order() throws {
        let both = KimiCookieTokenProvider(environment: ["KIMI_AUTH_TOKEN": "from-env"], pasted: { "pasted" })
        let pastedOnly = KimiCookieTokenProvider(environment: [:], pasted: { " pasted\n" })

        #expect(try both.resolveToken() == "from-env")
        #expect(try pastedOnly.resolveToken() == "pasted")
    }

    @Test("with neither, the account needs a sign-in")
    func neither() {
        let empty = KimiCookieTokenProvider(environment: [:], pasted: { "  " })

        #expect(throws: ProbeError.authenticationRequired) { try empty.resolveToken() }
    }
}
