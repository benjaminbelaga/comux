import SwiftUI

/// Nine dots that light up in a diagonal wave while something is loading.
/// Used in the notch, where a spinner would be too heavy.
struct PulseGrid: View {
    let size: CGFloat
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let side = 3
    private static let period: TimeInterval = 1.2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { context in
            let phase = Self.phase(at: context.date)
            Canvas { canvas, canvasSize in
                let cell = canvasSize.width / CGFloat(Self.side)
                let dot = cell * 0.62
                for row in 0..<Self.side {
                    for column in 0..<Self.side {
                        let frame = CGRect(
                            x: CGFloat(column) * cell + (cell - dot) / 2,
                            y: CGFloat(row) * cell + (cell - dot) / 2,
                            width: dot,
                            height: dot
                        )
                        let level = reduceMotion ? 0.8 : Self.level(row: row, column: column, phase: phase)
                        canvas.fill(Path(ellipseIn: frame), with: .color(color.opacity(level)))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Position in the current cycle, from 0 up to 1.
    static func phase(at date: Date) -> Double {
        let seconds = date.timeIntervalSinceReferenceDate
        return seconds.truncatingRemainder(dividingBy: period) / period
    }

    /// Opacity of one dot: the wave runs from the top left to the bottom right.
    static func level(row: Int, column: Int, phase: Double) -> Double {
        let delay = Double(row + column) / Double(side * 2)
        let wave = (cos((phase - delay) * 2 * .pi) + 1) / 2
        return 0.2 + 0.8 * wave
    }
}
