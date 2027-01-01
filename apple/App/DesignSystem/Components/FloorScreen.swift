import SwiftUI

/// A screen on two floors ("Due piani", 2027-01-01): the upper one, edge to edge and under the
/// clock, is what the screen is about; one sheet slides over it with the details, without cards.
/// The title lives in the system's bar. Once the sheet has covered the upper floor, the bar is
/// what is left of it: same colour, a smaller title, and `summary` (the month's total) next to
/// it, so the number never leaves the screen.
///
/// Inside `upper`, `.primary` and `.secondary` are the floor's own text colours: use `typeFont`
/// there, not `typeStyle`, which always writes in ink.
struct FloorScreen<Upper: View, Sheet: View, Actions: ToolbarContent>: View {
    let title: String
    let floor: Floor
    /// How many things wait here, on a coin after the title; none for 0.
    let waiting: Int
    let summary: String?
    let upper: Upper
    let sheet: Sheet
    /// The bar's buttons, on the system's glass.
    let actions: Actions?

    @State private var upperHeight: CGFloat = 0
    /// The sheet has reached the bar: the upper floor is out of sight.
    @State private var isCovered = false

    init(
        title: String, floor: Floor = .plain, waiting: Int = 0, summary: String? = nil,
        @ViewBuilder upper: () -> Upper, @ViewBuilder sheet: () -> Sheet,
        @ToolbarContentBuilder actions: () -> Actions
    ) {
        self.title = title
        self.floor = floor
        self.waiting = waiting
        self.summary = summary
        self.upper = upper()
        self.sheet = sheet()
        self.actions = actions()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                upperFloor
                sheetFloor
            }
            .tint(Palette.accentText)
        }
        // The bar has its own colour: the system's veil would dim the floor while it is in sight.
        .scrollEdgeEffectHidden(true, for: .top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            upperHeight > 0
                && geometry.contentOffset.y + geometry.contentInsets.top >= upperHeight
        } action: { _, covered in
            withAnimation(.snappy(duration: 0.2)) { isCovered = covered }
        }
        .background {
            Rectangle().fill(floor.fill)
                // What shows through the tab bar's glass, where the page fades out: the sheet.
                .overlay(alignment: .bottom) { Palette.surface.frame(height: 140) }
                .ignoresSafeArea()
        }
        .navigationTitle(title)  // the back button's menu and the Mac's window
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // No glass around it: it is a title, not a button.
                ToolbarItem(placement: .topBarLeading) { barTitle }
                .sharedBackgroundVisibility(.hidden)
                // An empty centre, or the system would write the title there too.
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
            }
            // The bar's colour is drawn here, not with `toolbarBackground`: once the system has
            // shown its own, it darkens what the bar holds, and the coin turns brown.
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .overlay(alignment: .top) {
                Color.clear.frame(height: 0)
                .background(floor.bar, ignoresSafeAreaEdges: .top)
                .opacity(isCovered ? 1 : 0)
            }
            .toolbarColorScheme(floor.barScheme, for: .navigationBar)
        #endif
        .toolbar { if let actions { actions } }
        .tint(.primary)  // the bar's buttons: ink, or white on cobalt
    }

    private var upperFloor: some View {
        VStack(alignment: .leading, spacing: 0) {
            #if os(macOS)
                FloorTitle(title: title, waiting: waiting).padding(.bottom, Spacing.medium)
            #endif
            upper
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.screen)
        .padding(.top, Spacing.small)
        .padding(.bottom, Spacing.large)
        .foregroundStyle(floor.text, floor.secondaryText)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            upperHeight = $0
        }
        // It stays still while the sheet comes up over it; pulled down, it moves with the page.
        .visualEffect { content, proxy in
            content.offset(y: max(0, -proxy.frame(in: .scrollView).minY))
        }
    }

    private var sheetFloor: some View {
        sheet
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.large)
            .foregroundStyle(Palette.ink)
            .environment(\.isOnSheet, true)
            .background(alignment: .top) {
                // It goes on far below its content: a short page, or one pulled up past its end,
                // never shows the upper floor's colour at the bottom.
                UnevenRoundedRectangle(
                    topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet
                )
                .fill(Palette.surface)
                .padding(.bottom, -1200)
            }
    }

    private var barTitle: some View {
        WidthLimit(280) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                FloorTitle(title: title, waiting: waiting, isSmall: isCovered)
                    .foregroundStyle(floor.text)
                if isCovered, let summary {
                    Text(summary).typeFont(.strong).monospacedDigit().fixedSize()
                        .foregroundStyle(floor.secondaryText)
                        .transition(.opacity)
                }
            }
        }
    }
}

/// As wide as its content, up to `width`: then the content has to fit there. A bar offers a title
/// less room than it has, so without this it is cut short, or (a shop's name) runs off the screen.
private struct WidthLimit: Layout {
    let width: CGFloat

    init(_ width: CGFloat) { self.width = width }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        guard ideal.width > width else { return ideal }
        return subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

extension FloorScreen where Actions == ToolbarItem<(), EmptyView> {
    /// A screen with no buttons in its bar.
    init(
        title: String, floor: Floor = .plain, waiting: Int = 0, summary: String? = nil,
        @ViewBuilder upper: () -> Upper, @ViewBuilder sheet: () -> Sheet
    ) {
        self.title = title
        self.floor = floor
        self.waiting = waiting
        self.summary = summary
        self.upper = upper()
        self.sheet = sheet()
        self.actions = nil
    }
}

/// A screen's title, with the coin that says how many things wait there.
private struct FloorTitle: View {
    let title: String
    let waiting: Int
    var isSmall = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title).typeFont(isSmall ? .cardTitle : .floorTitle)
                .lineLimit(1).minimumScaleFactor(0.65)
            if waiting > 0 { CoinCount(waiting) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The app's coin with a number on it: things that wait for me. The full stop of the icon's "s.".
struct CoinCount: View {
    let count: Int
    var size: CGFloat = 22

    init(_ count: Int, size: CGFloat = 22) {
        self.count = count
        self.size = size
    }

    var body: some View {
        Text("\(count)")
            .font(AppFont.display(size * 0.56, relativeTo: .caption))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(count)))
            .foregroundStyle(Palette.onBright)
            .padding(.horizontal, size * 0.25)
            .frame(minWidth: size, minHeight: size)
            .background(Palette.attention, in: .capsule)
            .accessibilityLabel(count == 1 ? "1 da guardare" : "\(count) da guardare")
    }
}
