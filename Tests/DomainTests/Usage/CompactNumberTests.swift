import Testing
@testable import Domain

@Suite
struct CompactNumberTests {
    @Test func `counts are printed in k, M and B`() {
        #expect(CompactNumber.format(999) == "999")
        #expect(CompactNumber.format(340_000) == "340.0k")
        #expect(CompactNumber.format(2_401_700) == "2.40M")
        #expect(CompactNumber.format(189_698_800_000) == "189.70B")
    }

    @Test func `a count that would round up to a thousand takes the next unit`() {
        #expect(CompactNumber.format(999_999) == "1.00M")
        #expect(CompactNumber.format(999_999_999) == "1.00B")
    }
}
