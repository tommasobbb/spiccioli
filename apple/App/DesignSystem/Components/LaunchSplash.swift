import SwiftUI

/// The first second of the app on the iPhone: the system's launch screen is plain cobalt
/// (`LaunchBackground` in Assets.xcassets, a static screen cannot draw the mascot), and this
/// view carries on from the same flat blue with the spicciolo, so the two read as one screen.
/// Shown over the root by `.launchSplash()`, then faded away.
struct LaunchSplash: View {
    /// Starts small and settles in, unless Reduce Motion is on.
    var animatesIn = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    var body: some View {
        ZStack {
            // Flat, not the cards' gradient: it must match the launch screen's colour exactly.
            Palette.accent.ignoresSafeArea()
            VStack(spacing: Spacing.large) {
                mascot
                Text("Spiccioli")
                    .font(AppFont.display(44, relativeTo: .largeTitle))
                    .tracking(-1.2)
                    .foregroundStyle(Palette.onAccent)
            }
            .scaleEffect(settled ? 1 : 0.88)
            .opacity(settled ? 1 : 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spiccioli")
        .onAppear {
            guard animatesIn, !reduceMotion else {
                settled = true
                return
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { settled = true }
        }
    }

    /// The happy mascot among white and lime sparkles, like the app icon.
    private var mascot: some View {
        Spicciolo(mood: .happy, size: 150)
            .frame(width: 260, height: 230)
            .overlay(alignment: .topLeading) {
                Doodle.sparkle(size: 30, fill: Palette.onAccent).offset(x: 8, y: 6)
            }
            .overlay(alignment: .topTrailing) {
                Doodle.sparkle(size: 24).offset(x: -14, y: 40)
            }
            .overlay(alignment: .bottomLeading) {
                Doodle.coin(size: 32).rotationEffect(.degrees(-15)).offset(x: 14, y: -24)
            }
            .overlay(alignment: .bottomTrailing) {
                Doodle.sparkle(size: 18, fill: Palette.onAccent).offset(x: -20, y: -36)
            }
    }
}

extension View {
    /// Covers the app with `LaunchSplash` for a moment after launch, then fades it out.
    /// iPhone only: a Mac app opens straight into its window.
    func launchSplash() -> some View {
        #if os(iOS)
            modifier(LaunchSplashModifier())
        #else
            self
        #endif
    }
}

#if os(iOS)
    private struct LaunchSplashModifier: ViewModifier {
        /// Long enough to see the mascot settle, short enough not to be in the way.
        private static let duration: Duration = .milliseconds(900)

        @State private var isShowing = true

        func body(content: Content) -> some View {
            content.overlay {
                if isShowing {
                    LaunchSplash()
                        .transition(.opacity)
                        .task {
                            try? await Task.sleep(for: Self.duration)
                            withAnimation(.easeOut(duration: 0.35)) { isShowing = false }
                        }
                }
            }
        }
    }
#endif
