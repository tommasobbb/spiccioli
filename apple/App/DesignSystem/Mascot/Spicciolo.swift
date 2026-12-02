import SwiftUI

/// The mascot "spicciolo": an orange coin with a face. Only at moments that matter (welcome, the
/// end of a week, empty states, questions), never inside lists. Vector drawing, sharp at any size.
struct Spicciolo: View {
    enum Mood: CaseIterable {
        /// Welcome, an import that worked.
        case happy
        /// An invitation: close the week.
        case wink
        /// Big numbers, a record.
        case wow
        /// A question: did you use Satispay?
        case think
        /// Empty states, Inbox at zero.
        case sleepy
        /// Week closed, onboarding done.
        case party
    }

    var mood = Mood.happy
    /// The width; the height is a bit more (legs, hat).
    var size: CGFloat = 100

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, canvas in
            // The mockup's coordinates: a 124 × 150 box starting at y = -16 (room for the hat),
            // with a margin all round for the sticker's border.
            let margin = margin
            context.scaleBy(
                x: canvas.width / (124 + 2 * margin), y: canvas.height / (150 + 2 * margin))
            context.translateBy(x: margin, y: 16 + margin)
            // On dark the outline would vanish: the whole figure becomes a sticker.
            if isSticker {
                MascotDrawing(context: context, mood: mood, sticker: true).drawFigure()
            }
            MascotDrawing(context: context, mood: mood).draw()
        }
        // Negative: the margin does not count in the layout, the figure keeps its size.
        .padding(-size * margin / 124)
        .frame(width: size, height: size * 150 / 124)
        .accessibilityHidden(true)
    }

    private var isSticker: Bool { colorScheme == .dark }

    /// In the drawing's own units.
    private var margin: CGFloat { isSticker ? 8 : 0 }
}

/// The drawing commands, one mood at a time (ported from the mockup's SVG).
private struct MascotDrawing {
    let context: GraphicsContext
    let mood: Spicciolo.Mood
    /// Draws the light border only: the same lines, wider and all in one light colour.
    var sticker = false

    private let ink = Palette.onBright
    private let stickerColor = Color(hex: 0xF3F5FC)
    private let coin = Palette.attention
    private let coinDark = Color(hex: 0xD95F0B)
    private let cheek = Color(hex: 0xFFB27A)

    /// What the sticker's border goes round: limbs, coin, hat.
    func drawFigure() {
        // Behind the coin: legs and arms.
        line(polyline((50, 104), (46, 122), (38, 122)))
        line(polyline((70, 104), (74, 122), (82, 122)))
        drawArms()
        context.fill(body, with: .color(coin))
        line(body)
        if mood == .party { drawPartyHat() }
    }

    private var body: Path { circle(60, 62, 44) }

    func draw() {
        drawFigure()
        // The coin's dotted rim, shine, cheeks.
        context.stroke(
            circle(60, 62, 35), with: .color(coinDark),
            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [2, 5]))
        var shine = Path()
        shine.addArc(
            center: CGPoint(x: 60, y: 62), radius: 35.5, startAngle: .degrees(206.6),
            endAngle: .degrees(245.6), clockwise: false)
        line(shine, color: .white.opacity(0.85), width: 4.5)
        context.fill(ellipse(37, 71, 5.5, 3.5), with: .color(cheek))
        context.fill(ellipse(83, 71, 5.5, 3.5), with: .color(cheek))
        drawFace()
    }

    private func drawArms() {
        let leftDown = curve((17, 70), (5, 76), (7, 90))
        let rightDown = curve((103, 70), (115, 76), (113, 90))
        let wave = curve((103, 64), (119, 58), (117, 36))
        switch mood {
        case .happy, .wink:
            line(leftDown)
            line(wave)
            hand(117, 33)
        case .wow:
            line(curve((17, 66), (3, 60), (5, 42)))
            line(curve((103, 66), (117, 60), (115, 42)))
        case .sleepy:
            line(leftDown)
            line(rightDown)
        case .party:
            line(curve((17, 64), (1, 58), (4, 36)))
            hand(4, 34)
            line(wave)
            hand(117, 33)
        case .think:
            line(leftDown)
            line(curve((103, 72), (111, 90), (89, 94)))
            hand(86, 94)
        }
    }

    private func drawFace() {
        switch mood {
        case .happy:
            openEye(47, 58)
            openEye(73, 58)
            line(curve((49, 72), (60, 83), (71, 72)))
        case .wink:
            openEye(73, 58)
            line(curve((41, 59), (47, 53), (53, 59)))
            line(curve((49, 73), (60, 84), (71, 72)))
        case .wow:
            for x: CGFloat in [46, 74] {
                context.fill(circle(x, 57, 8), with: .color(.white))
                line(circle(x, 57, 8), width: 3)
                context.fill(circle(x + 1, 58, 3.6), with: .color(ink))
            }
            context.fill(ellipse(60, 79, 6, 7.5), with: .color(ink))
        case .think:
            context.fill(ellipse(47, 57, 5, 6.5), with: .color(ink))
            context.fill(ellipse(75, 55, 5, 6.5), with: .color(ink))
            context.fill(circle(49, 54, 1.7), with: .color(.white))
            context.fill(circle(77, 52, 1.7), with: .color(.white))
            line(curve((68, 44), (75, 39), (82, 43)), width: 3)
            line(curve((53, 78), (60, 74), (67, 79)))
            text("?", size: 22, color: Palette.accentText, at: (98, 18))
        case .sleepy:
            line(curve((40, 58), (46, 63), (52, 58)))
            line(curve((68, 58), (74, 63), (80, 58)))
            line(polyline((55, 77), (65, 77)))
            text("z", size: 18, color: Palette.ink, at: (96, 14))
            text("z", size: 13, color: Palette.ink, at: (108, 0))
        case .party:
            line(curve((40, 60), (46, 52), (52, 60)))
            line(curve((68, 60), (74, 52), (80, 60)))
            drawPartyMouth()
        }
    }

    private func drawPartyMouth() {
        var mouth = Path()
        mouth.move(to: CGPoint(x: 46, y: 70))
        mouth.addLine(to: CGPoint(x: 74, y: 70))
        mouth.addQuadCurve(to: CGPoint(x: 60, y: 86), control: CGPoint(x: 74, y: 86))
        mouth.addQuadCurve(to: CGPoint(x: 46, y: 70), control: CGPoint(x: 46, y: 86))
        mouth.closeSubpath()
        context.fill(mouth, with: .color(ink))
        context.fill(ellipse(60, 81, 6, 3.5), with: .color(coinDark))
    }

    private func drawPartyHat() {
        var hat = polyline((46, 22), (60, -12), (74, 22))
        hat.closeSubpath()
        context.fill(hat, with: .color(Palette.accent))
        line(hat, width: 3)
        line(polyline((52, 8), (67, 12)), color: Palette.positive, width: 3)
        line(polyline((49, 16), (69, 21)), color: Palette.positive, width: 3)
        context.fill(circle(60, -13, 5.5), with: .color(Palette.positive))
        line(circle(60, -13, 5.5), width: 2.5)
    }

    // MARK: Pieces

    private func openEye(_ x: CGFloat, _ y: CGFloat) {
        context.fill(ellipse(x, y, 5, 6.5), with: .color(ink))
        context.fill(circle(x + 1.6, y - 2.2, 1.7), with: .color(.white))
    }

    private func hand(_ x: CGFloat, _ y: CGFloat) {
        context.fill(circle(x, y, 5), with: .color(coin))
        line(circle(x, y, 5))
    }

    private func line(_ path: Path, color: Color? = nil, width: CGFloat = 3.5) {
        context.stroke(
            path, with: .color(sticker ? stickerColor : color ?? ink),
            style: StrokeStyle(
                lineWidth: sticker ? width + 8 : width, lineCap: .round, lineJoin: .round))
    }

    private func text(_ string: String, size: CGFloat, color: Color, at point: (CGFloat, CGFloat)) {
        context.draw(
            Text(string).font(AppFont.display(size)).foregroundStyle(color),
            at: CGPoint(x: point.0, y: point.1), anchor: .bottomLeading)
    }
}

// MARK: Path shortcuts, in the mockup's numbers

private func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
    ellipse(x, y, radius, radius)
}

private func ellipse(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
}

/// A quadratic curve: start, control point, end.
private func curve(
    _ start: (CGFloat, CGFloat), _ control: (CGFloat, CGFloat), _ end: (CGFloat, CGFloat)
) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: start.0, y: start.1))
    path.addQuadCurve(to: CGPoint(x: end.0, y: end.1), control: CGPoint(x: control.0, y: control.1))
    return path
}

private func polyline(_ points: (CGFloat, CGFloat)...) -> Path {
    var path = Path()
    path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
    return path
}
