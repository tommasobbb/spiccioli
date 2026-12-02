import SwiftUI

/// The hand-drawn doodles around the mascot and on hero cards: decoration only, hidden from
/// VoiceOver. Drawn like the mascot (the mockup's SVG on a Canvas), so they stay sharp.
enum Doodle {
    /// A lime coin with a dark rim and a drawn "€" (the Saldo dei conti card).
    static func coin(size: CGFloat = 30) -> some View {
        CoinDoodle().frame(width: size, height: size).accessibilityHidden(true)
    }

    /// A lime paper plane at the end of a dashed trail (the featured event and its detail).
    /// The trail is white for the cobalt cards; pass another colour on a light background.
    static func plane(width: CGFloat = 90, trail: Color = Palette.onAccent) -> some View {
        PlaneDoodle(trail: trail).frame(width: width, height: width * 0.55)
            .accessibilityHidden(true)
    }

    /// A four-pointed sparkle, lime by default (hero cards, around the mascot).
    static func sparkle(size: CGFloat = 26, fill: Color = Palette.positive) -> some View {
        SparkleDoodle(fill: fill).frame(width: size, height: size).accessibilityHidden(true)
    }

    /// A white receipt with a torn edge (next to the mascot asking about Satispay).
    static func receipt(size: CGFloat = 34) -> some View {
        ReceiptDoodle().frame(width: size, height: size * 1.15).accessibilityHidden(true)
    }

    /// A loose hand-drawn ring, orange, to put round a number (Conta i contanti).
    static func ring(width: CGFloat = 250, color: Color = Palette.attention) -> some View {
        RingDoodle(color: color).frame(width: width, height: width * 0.45)
            .accessibilityHidden(true)
    }

    /// A wavy hand-drawn line, ink by default (under a number, at the edge of a hero card).
    static func squiggle(width: CGFloat = 70, color: Color = Palette.ink) -> some View {
        SquiggleDoodle(color: color).frame(width: width, height: width * 0.25)
            .accessibilityHidden(true)
    }

    /// A curved hand-drawn arrow pointing up and right, ink by default (towards what to do next).
    static func arrow(size: CGFloat = 60, color: Color = Palette.ink) -> some View {
        ArrowDoodle(color: color).frame(width: size, height: size * 0.6)
            .accessibilityHidden(true)
    }

    /// Lime, orange and white confetti in a wide strip (the week closed).
    static func confetti(width: CGFloat = 300) -> some View {
        ConfettiDoodle().frame(width: width, height: width * 0.28).accessibilityHidden(true)
    }
}

private struct SparkleDoodle: View {
    let fill: Color

    var body: some View {
        Canvas { context, canvas in
            // The mockup's 24 × 24 box: four curved points meeting at (12, 12).
            context.scaleBy(x: canvas.width / 24, y: canvas.height / 24)
            var path = Path()
            path.move(to: CGPoint(x: 12, y: 1.5))
            path.addCurve(
                to: CGPoint(x: 22.5, y: 12), control1: CGPoint(x: 13, y: 8.5),
                control2: CGPoint(x: 15.5, y: 11))
            path.addCurve(
                to: CGPoint(x: 12, y: 22.5), control1: CGPoint(x: 15.5, y: 13),
                control2: CGPoint(x: 13, y: 15.5))
            path.addCurve(
                to: CGPoint(x: 1.5, y: 12), control1: CGPoint(x: 11, y: 15.5),
                control2: CGPoint(x: 8.5, y: 13))
            path.addCurve(
                to: CGPoint(x: 12, y: 1.5), control1: CGPoint(x: 8.5, y: 11),
                control2: CGPoint(x: 11, y: 8.5))
            path.closeSubpath()
            context.fill(path, with: .color(fill))
            context.stroke(
                path, with: .color(Palette.onBright),
                style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        }
    }
}

private struct ReceiptDoodle: View {
    var body: some View {
        Canvas { context, canvas in
            // The mockup's 26 × 30 box: a zigzag bottom edge, three lines of text.
            context.scaleBy(x: canvas.width / 26, y: canvas.height / 30)
            let edge: [CGPoint] = [
                .init(x: 4, y: 2), .init(x: 22, y: 2), .init(x: 22, y: 28), .init(x: 19, y: 25.5),
                .init(x: 16, y: 28), .init(x: 13, y: 25.5), .init(x: 10, y: 28),
                .init(x: 7, y: 25.5), .init(x: 4, y: 28),
            ]
            var paper = Path()
            paper.addLines(edge)
            paper.closeSubpath()
            context.fill(paper, with: .color(.white))
            context.stroke(
                paper, with: .color(Palette.onBright),
                style: StrokeStyle(lineWidth: 2, lineJoin: .round)
            )
            var lines = Path()
            for (y, end) in [(8.0, 18.0), (12.5, 18.0), (17.0, 14.0)] {
                lines.move(to: CGPoint(x: 8, y: y))
                lines.addLine(to: CGPoint(x: end, y: y))
            }
            context.stroke(
                lines, with: .color(Palette.onBright),
                style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}

private struct ConfettiDoodle: View {
    /// x, y and turn in degrees, as in the mockup; every third piece is a dot.
    private static let pieces: [(CGFloat, CGFloat, Double)] = [
        (14, 20, 18), (60, 8, -24), (110, 30, 40), (170, 10, -10), (230, 26, 30),
        (280, 12, -35), (30, 70, 50), (260, 64, -15), (200, 52, 20), (90, 58, -40),
    ]
    private static let colors = [
        Palette.positive, Palette.attention, Color.white, Palette.positive, Color.white,
        Palette.attention,
    ]

    var body: some View {
        Canvas { context, canvas in
            // The mockup's 300 × 84 box.
            context.scaleBy(x: canvas.width / 300, y: canvas.height / 84)
            for (index, (x, y, turn)) in Self.pieces.enumerated() {
                let piece: Path
                if index % 3 == 0 {
                    piece = Path(ellipseIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10))
                } else {
                    // A 12 × 6 strip with its top-left corner at (x, y), turned around it.
                    let strip = Path(
                        roundedRect: CGRect(x: 0, y: 0, width: 12, height: 6), cornerRadius: 1.5)
                    piece = strip.applying(
                        CGAffineTransform(rotationAngle: turn * .pi / 180)
                            .concatenating(CGAffineTransform(translationX: x, y: y)))
                }
                context.fill(piece, with: .color(Self.colors[index % Self.colors.count]))
                context.stroke(piece, with: .color(Palette.onBright), lineWidth: 1.5)
            }
        }
    }
}

private struct PlaneDoodle: View {
    let trail: Color

    var body: some View {
        Canvas { context, canvas in
            // The mockup's 100 × 55 box.
            context.scaleBy(x: canvas.width / 100, y: canvas.height / 55)
            var path = Path()
            path.move(to: CGPoint(x: 4, y: 48))
            path.addCurve(
                to: CGPoint(x: 50, y: 34), control1: CGPoint(x: 24, y: 50),
                control2: CGPoint(x: 30, y: 30))
            path.addCurve(
                to: CGPoint(x: 74, y: 30), control1: CGPoint(x: 70, y: 38),
                control2: CGPoint(x: 70, y: 44))
            context.stroke(
                path, with: .color(trail),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [4, 6]))
            // The plane, drawn in its own 24 × 24 box, then turned 20° and moved to the trail's end.
            let place = CGAffineTransform(rotationAngle: .pi / 9)
                .concatenating(CGAffineTransform(translationX: 70, y: 4))
            let plane = Self.plane.applying(place)
            context.fill(plane, with: .color(Palette.positive))
            context.stroke(
                plane, with: .color(Palette.onBright),
                style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        }
    }

    private static let plane: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 10.5, y: 13.5))
        path.addLine(to: CGPoint(x: 3, y: 11))
        path.addLine(to: CGPoint(x: 4.5, y: 9.5))
        path.addLine(to: CGPoint(x: 12.5, y: 10))
        path.addLine(to: CGPoint(x: 17, y: 5.5))
        // The nose: half a circle from (17, 5.5) to (20, 8.5).
        path.addArc(
            center: CGPoint(x: 18.5, y: 7), radius: 1.5 * 2.squareRoot(),
            startAngle: .degrees(-135), endAngle: .degrees(45), clockwise: false)
        path.addLine(to: CGPoint(x: 15.5, y: 13))
        path.addLine(to: CGPoint(x: 16, y: 21))
        path.addLine(to: CGPoint(x: 14.5, y: 22.5))
        path.addLine(to: CGPoint(x: 12, y: 15))
        path.closeSubpath()
        return path
    }()
}

private struct RingDoodle: View {
    let color: Color

    var body: some View {
        Canvas { context, canvas in
            // The mockup's 120 × 54 box: one stroke that goes round and overshoots its start.
            context.scaleBy(x: canvas.width / 120, y: canvas.height / 54)
            var path = Path()
            path.move(to: CGPoint(x: 12, y: 32))
            path.addCurve(
                to: CGPoint(x: 94, y: 13), control1: CGPoint(x: 2, y: 12),
                control2: CGPoint(x: 62, y: 2))
            path.addCurve(
                to: CGPoint(x: 56, y: 49), control1: CGPoint(x: 122, y: 24),
                control2: CGPoint(x: 100, y: 50))
            path.addCurve(
                to: CGPoint(x: 32, y: 16), control1: CGPoint(x: 18, y: 48),
                control2: CGPoint(x: 4, y: 32))
            context.stroke(
                path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }
}

private struct SquiggleDoodle: View {
    let color: Color

    var body: some View {
        Canvas { context, canvas in
            // The mockup's 80 × 20 box: waves 12 wide, crests at y 3 and 21 in turn; the last
            // one runs past the right edge and is cut, as in the mockup.
            context.scaleBy(x: canvas.width / 80, y: canvas.height / 20)
            var path = Path()
            path.move(to: CGPoint(x: 3, y: 12))
            for wave in 0..<7 {
                let start = 3 + CGFloat(wave) * 12
                path.addQuadCurve(
                    to: CGPoint(x: start + 12, y: 12),
                    control: CGPoint(x: start + 6, y: wave.isMultiple(of: 2) ? 3 : 21))
            }
            context.stroke(
                path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }
}

private struct ArrowDoodle: View {
    let color: Color

    var body: some View {
        Canvas { context, canvas in
            // The mockup's 60 × 36 box: one curve, then the two strokes of the head at (52, 12).
            context.scaleBy(x: canvas.width / 60, y: canvas.height / 36)
            let tip = CGPoint(x: 52, y: 12)
            var path = Path()
            path.move(to: CGPoint(x: 4, y: 30))
            path.addCurve(to: tip, control1: CGPoint(x: 14, y: 6), control2: CGPoint(x: 34, y: 2))
            path.move(to: tip)
            path.addLine(to: CGPoint(x: 43, y: 10))
            path.move(to: tip)
            path.addLine(to: CGPoint(x: 49, y: 20))
            context.stroke(
                path, with: .color(color),
                style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
        }
    }
}

private struct CoinDoodle: View {
    var body: some View {
        Canvas { context, canvas in
            // The mockup's 30 × 30 box.
            context.scaleBy(x: canvas.width / 30, y: canvas.height / 30)
            let ink = Palette.onBright
            let rim = Path(ellipseIn: CGRect(x: 3, y: 3, width: 24, height: 24))
            context.fill(rim, with: .color(Palette.positive))
            context.stroke(rim, with: .color(ink), lineWidth: 2.2)
            // "€": an arc of radius 6 open on the right, from (18.5, 10.5) to (18.5, 19.5)
            // round the left side, and two bars.
            let opening = Angle.radians(atan2(4.5, sqrt(36 - 4.5 * 4.5)))
            var euro = Path()
            euro.addArc(
                center: CGPoint(x: 18.5 - sqrt(36 - 4.5 * 4.5), y: 15), radius: 6,
                startAngle: -opening, endAngle: opening, clockwise: true)
            euro.move(to: CGPoint(x: 9, y: 13.5))
            euro.addLine(to: CGPoint(x: 16, y: 13.5))
            euro.move(to: CGPoint(x: 9, y: 16.5))
            euro.addLine(to: CGPoint(x: 16, y: 16.5))
            context.stroke(
                euro, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}
