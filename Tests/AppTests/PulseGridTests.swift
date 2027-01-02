import Foundation
import Testing
@testable import Comux

@Suite("Pulse grid")
struct PulseGridTests {
    @Test("the phase stays within one cycle")
    func phaseRange() {
        for offset in stride(from: 0.0, through: 5.0, by: 0.37) {
            let phase = PulseGrid.phase(at: Date(timeIntervalSinceReferenceDate: 800_000_000 + offset))
            #expect(phase >= 0 && phase < 1)
        }
    }

    @Test("a dot is never invisible and never over full opacity")
    func levelRange() {
        for row in 0..<3 {
            for column in 0..<3 {
                for phase in stride(from: 0.0, to: 1.0, by: 0.05) {
                    let level = PulseGrid.level(row: row, column: column, phase: phase)
                    #expect(level >= 0.2 && level <= 1.0)
                }
            }
        }
    }

    @Test("the wave starts at the top left and reaches the opposite corner later")
    func waveDirection() {
        #expect(PulseGrid.level(row: 0, column: 0, phase: 0) > PulseGrid.level(row: 2, column: 2, phase: 0))
        let arrival = 4.0 / 6.0
        #expect(PulseGrid.level(row: 2, column: 2, phase: arrival) > PulseGrid.level(row: 0, column: 0, phase: arrival))
    }
}
