import SwiftUI

/// The hand-drawn doodles around the mascot and on hero cards: decoration only, hidden from
/// VoiceOver. Drawn like the mascot (the mockup's SVG on a Canvas), so they stay sharp.
enum Doodle {
    /// A lime coin with an ink rim and a drawn "€" (the Saldo dei conti card).
    static func coin(size: CGFloat = 30) -> some View {
        CoinDoodle().frame(width: size, height: size).accessibilityHidden(true)
    }

    /// A lime paper plane at the end of a dashed trail (the featured event and its detail).
    /// The trail is white for the cobalt cards; pass another colour on a light background.
    static func plane(width: CGFloat = 90, trail: Color = Palette.onAccent) -> some View {
        PlaneDoodle(trail: trail).frame(width: width, height: width * 0.55)
            .accessibilityHidden(true)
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
                plane, with: .color(Palette.ink),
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

private struct CoinDoodle: View {
    var body: some View {
        Canvas { context, canvas in
            // The mockup's 30 × 30 box.
            context.scaleBy(x: canvas.width / 30, y: canvas.height / 30)
            let ink = Palette.ink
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
