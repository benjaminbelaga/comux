import Testing
@testable import Domain

@Suite("Settings wording")
struct SettingsWordingTests {
    @Test("the quota display choices have three different names")
    func quotaDisplayChoices() {
        #expect(UsageDisplayMode.allCases.map(\.choiceLabel) == ["Remaining", "Used", "Pace"])
    }

    @Test("the menu bar choices are in English")
    func menuBarChoices() {
        #expect(MenuBarGlyphMode.allCases.map(\.displayName) == ["Text", "Brain", "Brain + text"])
    }

    @Test("the sessions card is off until somebody asks for it")
    func sessionsAreOptional() {
        #expect(FeatureModule.sessions.defaultVisibility == .hidden)
        #expect(FeatureModule.providers.defaultVisibility == .automatic)
    }
}
