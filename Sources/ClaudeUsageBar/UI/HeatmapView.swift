import AppKit

/// A grid of colored squares, one per day over the trailing 30 days —
/// oldest at top-left, today at bottom-right, read left-to-right then
/// top-to-bottom (10 columns × 3 rows). Color intensity is relative to the
/// heaviest day in the window — green = light, red = heavy, same four-tier
/// scale as `UsageSeverity` — with a distinct empty-gray for a day with no
/// usage at all, since 0% of a small max would otherwise still paint green.
final class HeatmapView: NSView {
    private static let columns = 10
    private static let rows = 3
    private static let cellGap: CGFloat = 2

    private let days: [Int]

    init(days: [Int], width: CGFloat) {
        self.days = days
        let cellSize = Self.cellSize(forWidth: width)
        let height = CGFloat(Self.rows) * cellSize + CGFloat(Self.rows - 1) * Self.cellGap
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { false }

    private static func cellSize(forWidth width: CGFloat) -> CGFloat {
        (width - CGFloat(columns - 1) * cellGap) / CGFloat(columns)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !days.isEmpty else { return }
        let maxValue = days.max() ?? 0
        let cellSize = Self.cellSize(forWidth: bounds.width)

        for (index, tokens) in days.enumerated() {
            let col = index % Self.columns
            let row = index / Self.columns
            // Index 0 is the oldest day and should sit at the visual top;
            // AppKit's y-axis grows upward here (isFlipped == false), so
            // row 0 needs the largest y.
            let x = CGFloat(col) * (cellSize + Self.cellGap)
            let y = bounds.height - CGFloat(row + 1) * cellSize - CGFloat(row) * Self.cellGap
            let rect = NSRect(x: x, y: y, width: cellSize, height: cellSize)

            let color: NSColor
            if tokens <= 0 {
                color = NSColor.tertiaryLabelColor.withAlphaComponent(0.25)
            } else {
                let pct = maxValue > 0 ? Int((Double(tokens) / Double(maxValue)) * 100) : 0
                color = UsageSeverity.color(for: pct)
            }
            let path = NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2)
            color.setFill()
            path.fill()
        }
    }
}
