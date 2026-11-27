import SwiftUI

/// The hand-drawn doodles around the mascot and on hero cards: decoration only, hidden from
/// VoiceOver. Drawn like the mascot (the mockup's SVG on a Canvas), so they stay sharp.
enum Doodle {
    /// A lime coin with an ink rim and a drawn "€" (the Saldo dei conti card).
    static func coin(size: CGFloat = 30) -> some View {
        CoinDoodle().frame(width: size, height: size).accessibilityHidden(true)
    }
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
