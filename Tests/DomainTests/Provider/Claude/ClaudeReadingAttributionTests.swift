import Foundation
import Testing
@testable import Domain

@Suite("Claude reading attribution")
struct ClaudeReadingAttributionTests {

    private func identity(_ email: String?, uuid: String? = nil) -> ClaudeAccountIdentity {
        ClaudeAccountIdentity(email: email, accountUUID: uuid)
    }

    // MARK: - Mailbox decides first, case-insensitively

    @Test func sameMailboxInDifferentCaseAttributes() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity("Alpha@Example.invalid"),
            expected: identity("alpha@example.invalid"),
            sourceIsShared: true
        ) == .attribute)
    }

    @Test func aDifferentMailboxIsRefusedEvenOnAnUnsharedSource() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity("beta@example.invalid"),
            expected: identity("alpha@example.invalid"),
            sourceIsShared: false
        ) == .refuse(.foreignIdentity))
    }

    @Test func surroundingWhitespaceNeverMakesOneMailboxLookLikeAnother() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity("  alpha@example.invalid \n"),
            expected: identity("alpha@example.invalid"),
            sourceIsShared: false
        ) == .attribute)
    }

    // MARK: - UUID decides second

    @Test func aMatchingProviderUUIDAttributesWhenTheMailboxIsAbsent() {
        let uuid = UUID().uuidString
        #expect(ClaudeReadingAttribution.decide(
            reading: identity(nil, uuid: uuid),
            expected: identity(nil, uuid: uuid.lowercased()),
            sourceIsShared: true
        ) == .attribute)
    }

    @Test func aDifferentProviderUUIDIsRefused() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity(nil, uuid: UUID().uuidString),
            expected: identity(nil, uuid: UUID().uuidString),
            sourceIsShared: false
        ) == .refuse(.foreignIdentity))
    }

    /// The mailbox is compared FIRST: two sides agreeing on UUID but carrying
    /// different mailboxes is a contradiction, and a contradiction is never
    /// resolved in favour of attributing.
    @Test func aMailboxContradictionWinsOverAMatchingUUID() {
        let uuid = UUID().uuidString
        #expect(ClaudeReadingAttribution.decide(
            reading: identity("beta@example.invalid", uuid: uuid),
            expected: identity("alpha@example.invalid", uuid: uuid),
            sourceIsShared: false
        ) == .refuse(.foreignIdentity))
    }

    // MARK: - No identity: only an unshared source can claim it

    @Test func anAnonymousReadingOnASharedSourceIsRefused() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity(nil),
            expected: identity("alpha@example.invalid"),
            sourceIsShared: true
        ) == .refuse(.ambiguousSource))
    }

    @Test func anAnonymousReadingOnAnUnsharedSourceAttributes() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity(nil),
            expected: identity("alpha@example.invalid"),
            sourceIsShared: false
        ) == .attribute)
    }

    @Test func neitherSideCarryingAnIdentityAttributesWhenTheSourceIsUnshared() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity(nil),
            expected: identity(nil),
            sourceIsShared: false
        ) == .attribute)
    }

    @Test func neitherSideCarryingAnIdentityIsRefusedWhenTheSourceIsShared() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity(nil),
            expected: identity(nil),
            sourceIsShared: true
        ) == .refuse(.ambiguousSource))
    }

    @Test func aBlankMailboxIsAnAbsenceNotAValue() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity("   "),
            expected: identity("alpha@example.invalid"),
            sourceIsShared: false
        ) == .attribute)
    }

    /// The measure names someone but the ACCOUNT is configured without a
    /// mailbox, on a source another account also reads: another account may be
    /// the real owner, so the message names the missing configuration rather
    /// than calling the measure anonymous.
    @Test func aNamedMeasureAgainstAnUnconfiguredAccountOnASharedSourceIsRefusedInItsOwnWords() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity("alpha@example.invalid"),
            expected: identity(nil),
            sourceIsShared: true
        ) == .refuse(.unconfiguredAccount))
        #expect(ClaudeReadingAttribution.Refusal.unconfiguredAccount.message
            == "This account has no email address, so the reading cannot be attributed.")
    }

    /// …but on a source NOBODY else reads, refusing would leave a
    /// single-account install unmeasured forever — the built-in Default
    /// account carries no mailbox, and the production CLI probe always fills
    /// one, so every measure would be refused and the bars would stay blank.
    @Test func aNamedMeasureAgainstTheOnlyAccountOfADedicatedSourceAttributes() {
        #expect(ClaudeReadingAttribution.decide(
            reading: identity("alpha@example.invalid"),
            expected: identity(nil),
            sourceIsShared: false
        ) == .attribute)
    }

    // MARK: - Which refusals are final

    /// A CONTRADICTION is final: every probe tier reads the same login, so
    /// retrying it would only measure the wrong account again. An ABSENCE of
    /// identity is not: another tier may be able to name the reading.
    @Test func onlyAContradictionIsFinal() {
        #expect(ClaudeReadingAttribution.Refusal.foreignIdentity.isContradiction)
        #expect(ClaudeReadingAttribution.Refusal.unconfiguredAccount.isContradiction)
        #expect(!ClaudeReadingAttribution.Refusal.ambiguousSource.isContradiction)
    }

    // MARK: - Two stored directories can name ONE login

    /// `nil`, the home directory and `<home>/.claude` are the SAME default
    /// login — the probe factories collapse them before probing, so comparing
    /// the raw strings would let an anonymous reading fan out over accounts
    /// that really share a login.
    @Test func theDefaultLoginHasSeveralSpellings() {
        let home = "/Users/example"
        #expect(ClaudeReadingAttribution.normalizedSource(nil, home: home) == nil)
        #expect(ClaudeReadingAttribution.normalizedSource("", home: home) == nil)
        #expect(ClaudeReadingAttribution.normalizedSource("   ", home: home) == nil)
        #expect(ClaudeReadingAttribution.normalizedSource(home, home: home) == nil)
        #expect(ClaudeReadingAttribution.normalizedSource("\(home)/.claude", home: home) == nil)
        #expect(ClaudeReadingAttribution.normalizedSource("\(home)/.claude/", home: home) == nil)
    }

    @Test func twoSpellingsOfTheDefaultLoginShareASource() {
        let home = "/Users/example"
        #expect(ClaudeReadingAttribution.sourcesShareALogin(nil, "\(home)/.claude", home: home))
        #expect(ClaudeReadingAttribution.sourcesShareALogin(home, nil, home: home))
    }

    @Test func twoRealProfilesDoNotShareASource() {
        let home = "/Users/example"
        #expect(!ClaudeReadingAttribution.sourcesShareALogin("\(home)/alpha", "\(home)/beta", home: home))
        #expect(!ClaudeReadingAttribution.sourcesShareALogin(nil, "\(home)/alpha", home: home))
    }

    // MARK: - The operator-facing words

    @Test func refusalsNeverClaimTheProfileIsUnavailable() {
        #expect(ClaudeReadingAttribution.Refusal.foreignIdentity.message
            == "Reading belongs to another identity. This profile was not measured.")
        #expect(ClaudeReadingAttribution.Refusal.ambiguousSource.message
            == "Reading names no account on a shared login. This profile was not measured.")
        // The same words reach the UI through `LocalizedError`.
        #expect(ClaudeIdentityRefusal(reason: .foreignIdentity).errorDescription
            == ClaudeReadingAttribution.Refusal.foreignIdentity.message)
    }
}
