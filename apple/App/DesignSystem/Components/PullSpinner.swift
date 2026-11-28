import SwiftUI

/// The spinner above a page pulled down to refresh, where iPhone apps always put it: its ticks
/// appear one by one and it turns a little as the finger pulls, then it spins while the page
/// refreshes. Ours because the system's hides under the status bar on pages without a bar.
struct PullSpinner: View {
    /// 0 at rest, 1 when letting go refreshes.
    let progress: CGFloat
    let spinning: Bool

    private static let ticks = 8

    var body: some View {
        Group {
            if spinning {
                ProgressView().controlSize(.regular).tint(Palette.muted)
            } else {
                ZStack {
                    ForEach(0..<Self.ticks, id: \.self) { tick in
                        Capsule()
                            .frame(width: 3, height: 7)
                            .offset(y: -7)
                            .rotationEffect(.degrees(Double(tick) * 360 / Double(Self.ticks)))
                            .opacity(opacity(of: tick))
                    }
                }
                .foregroundStyle(Palette.muted)
                .rotationEffect(.degrees(progress * 135))
            }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }

    /// A tick shows once the pull reaches it, fading in over its own share of the way.
    private func opacity(of tick: Int) -> Double {
        let share = 1 / Double(Self.ticks)
        return min(1, max(0, (Double(progress) - Double(tick) * share) / share))
    }
}

extension View {
    /// Puts a `PullSpinner` above this scroll view's content, centred in the gap a pull opens.
    func pullSpinner(spinning: Bool) -> some View {
        modifier(PullSpinnerOverlay(spinning: spinning))
    }
}

private struct PullSpinnerOverlay: ViewModifier {
    let spinning: Bool
    /// How far the content is pulled below its resting place, in points.
    @State private var pull: CGFloat = 0
    /// The content's top inset at rest, read once: a refresh adds to it while it runs.
    @State private var restingInset: CGFloat?

    /// The pull at which letting go refreshes, about where the system's own control fires.
    private static let fullPull: CGFloat = 90
    private static let size: CGFloat = 28

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: [CGFloat].self) { geometry in
                [geometry.contentOffset.y, geometry.contentInsets.top]
            } action: { _, values in
                let resting = restingInset ?? values[1]
                if restingInset == nil { restingInset = resting }
                pull = max(0, -(values[0] + resting))
            }
            .overlay(alignment: .top) {
                // Shown while pulled, and while spinning only if the gap has room for it.
                if pull > 2 || (spinning && pull >= Self.size) {
                    PullSpinner(progress: min(pull / Self.fullPull, 1), spinning: spinning)
                        .opacity(spinning ? 1 : Double(min(pull / Self.size, 1)))
                        .offset(y: (restingInset ?? 0) + max(0, pull - Self.size) / 2)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
    }
}
