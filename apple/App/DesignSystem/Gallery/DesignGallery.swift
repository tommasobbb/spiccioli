#if DEBUG
    import SpiccioliCore
    import SwiftUI

    /// Every piece of the design system on one screen, to see them together (Debug builds only:
    /// from the sign-in screen and from Tu).
    struct DesignGallery: View {
        @State private var toggleOn = true
        @State private var toggleOff = false
        @State private var direction = "Uscita"
        @State private var filter = "Tutti"
        @State private var typed = AmountInput(Decimal(string: "12.5")!)
        @State private var showsFloors = false
        @Environment(ToastCenter.self) private var toasts

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.large) {
                    header
                    Button("Apri una schermata a due piani") { showsFloors = true }
                        .buttonStyle(.primary(.regular, fullWidth: true))
                    colours
                    typography
                    buttons
                    labels
                    controls
                    keypad
                    cards
                    alerts
                    movements
                    badges
                    accounts
                    mascot
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.regular)
            }
            .background(Palette.background)
            .navigationTitle("Design system")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .fullScreenCover(isPresented: $showsFloors) { FloorGallery() }
            #else
                .sheet(isPresented: $showsFloors) { FloorGallery() }
            #endif
        }

        private var header: some View {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text("Due piani · chiaro e A notte").typeStyle(.label)
                    Text("spiccioli").typeStyle(.title)
                }
                Spacer()
                Spicciolo(mood: .wink, size: 64)
            }
        }

        // MARK: Tokens

        private var colours: some View {
            section("Colori") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Spacing.small)]) {
                    swatch("accent", "il blu dell'app", Palette.accent)
                    swatch("accentText", "blu come testo", Palette.accentText)
                    swatch("accentCalendar", "calendari", Palette.accentCalendar)
                    swatch("accentSoft", "azioni quiete", Palette.accentSoft)
                    swatch("attention", "guarda qui", Palette.attention)
                    swatch("attentionTint", "card di avviso", Palette.attentionTint)
                    swatch("positive", "fatto", Palette.positive)
                    swatch("positiveTint", "entrate", Palette.positiveTint)
                    swatch("ink", "testo", Palette.ink)
                    swatch("muted", "testo secondario", Palette.muted)
                    swatch("surface", "card", Palette.surface)
                    swatch("raised", "il cursore", Palette.raised)
                    swatch("slab", "toast, banche", Palette.slab)
                    swatch("destructive", "esci, scollega", Palette.destructive)
                }
                HStack(spacing: 6) {
                    ForEach(CategoryPastel.allCases, id: \.self) { pastel in
                        Circle().fill(pastel.floor).frame(width: 34, height: 34)
                            .overlay { Circle().fill(pastel.color).padding(5) }
                    }
                    Text("categorie").typeStyle(.caption)
                }
            }
        }

        private func swatch(_ name: String, _ role: String, _ color: Color) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                RoundedRectangle(cornerRadius: 10).fill(color).frame(height: 40)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.hairline))
                Text(name).typeStyle(.strong)
                Text(role).typeStyle(.caption)
            }
            .card(padding: Spacing.small)
        }

        private var typography: some View {
            section("Tipografia") {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    HeroAmount(money: eur("1284.50"))
                    Text("Movimenti").typeStyle(.title)
                    Text("Dove sono andati").typeStyle(.section)
                    Text("Stesso pagamento?").typeStyle(.cardTitle)
                    Text("Banca, Satispay e contanti si raccolgono da soli.").typeStyle(.body)
                    Text("Ieri · mar 25 nov").typeStyle(.label)
                    VStack(alignment: .trailing, spacing: Spacing.tight) {
                        MoneyText(money: eur("-68.40"), tone: .flow)
                        MoneyText(money: eur("-119.90"), tone: .flow)
                        MoneyText(money: eur("2150.00"), tone: .flow)
                        MoneyText(money: eur("312.07")).foregroundStyle(Palette.muted)
                    }
                    .font(AppFont.text(15))
                }
                .card()
            }
        }

        // MARK: Components

        private var buttons: some View {
            section("Bottoni") {
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    Button("Azione principale") {}.buttonStyle(.primary(.regular, fullWidth: true))
                    Button("Secondaria") {}.buttonStyle(.ghost(.regular, fullWidth: true))
                    HStack(spacing: Spacing.small) {
                        Button("Sì, uniscili", systemImage: "checkmark") {}
                            .buttonStyle(.primary(.small))
                        Button("No") {}.buttonStyle(.ghost(.small))
                        Button("Spento") {}.buttonStyle(.primary(.small)).disabled(true)
                    }
                    Button("Nuova categoria", systemImage: "plus") {}.buttonStyle(.dashed)
                    Button("Torna alla home (solo a settimana chiusa)") {}
                        .buttonStyle(.positive(.regular, fullWidth: true))
                    HStack(spacing: 6) {
                        Text("Bottoni rotondi accanto a un titolo").typeStyle(.caption)
                        Spacer()
                        Button("Mese prima", systemImage: "chevron.left") {}.buttonStyle(.icon)
                        Button("Mese dopo", systemImage: "chevron.right") {}.buttonStyle(.icon)
                            .disabled(true)
                    }
                }
            }
        }

        private var labels: some View {
            section("Chip e stati") {
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    HStack(spacing: Spacing.small) {
                        ForEach(["Tutti", "Fineco"], id: \.self) { name in
                            Button {
                                filter = name
                            } label: {
                                Chip(title: name, style: filter == name ? .selected : .normal)
                            }
                            .buttonStyle(.plain)
                        }
                        Chip(title: "Spesa", systemImage: "cart", style: .soft)
                        Chip(title: "Nuova", systemImage: "plus", style: .dashed)
                    }
                    HStack(spacing: Spacing.small) {
                        Pill(title: "Saldato")
                        Pill(title: "Da vedere", tone: .attention)
                        Pill(title: "Chiede", tone: .accent)
                        Pill(title: "Provvisorio", tone: .plain)
                        Pill(title: "Chiede", tone: .neutral)
                    }
                }
            }
        }

        private var controls: some View {
            section("Interruttori e segmenti") {
                VStack(spacing: Spacing.medium) {
                    Toggle("Regola attiva", isOn: $toggleOn).tint(Palette.accent)
                    Toggle("Avvisami", isOn: $toggleOff).tint(Palette.accent)
                    PillSegmented(selection: $direction, options: ["Uscita", "Entrata"]) { $0 }
                }
                .typeStyle(.body)
                .card()
            }
        }

        private var keypad: some View {
            section("Tastierino") {
                VStack(spacing: Spacing.medium) {
                    TypingAmount(input: typed, currency: "EUR")
                    Keypad(input: $typed)
                }
            }
        }

        private var cards: some View {
            section("Card") {
                VStack(spacing: Spacing.regular) {
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Text("Novembre · speso").font(AppFont.text(13, weight: .bold))
                            .opacity(0.85)
                        HeroAmount(money: eur("1284.50"))
                        Text("212,40 € meno di ottobre").font(AppFont.text(13)).opacity(0.85)
                    }
                    .card(.accent, padding: 20)
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text("Una card normale").typeStyle(.cardTitle)
                        Text("Bianca, raggio 22, piatta, nessun bordo.")
                            .typeStyle(.caption)
                    }
                    .card()
                    HStack(alignment: .top, spacing: Spacing.medium) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Palette.attention)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Il permesso di Fineco scade tra 5 giorni").typeStyle(.strong)
                            Text("Rinnovalo per continuare a ricevere i movimenti.")
                                .typeStyle(.caption)
                        }
                    }
                    .card(.attention)
                    WeekReviewCard(
                        weekName: "16–22 novembre", pendingCount: 3, isProminent: true
                    ) {}
                    WeekReviewCard(
                        weekName: "16–22 novembre", pendingCount: 0, isProminent: false
                    ) {}
                    VStack(alignment: .leading, spacing: 0) {
                        CategoryBar(segments: [
                            CategorySegment(id: 0, color: CategoryPastel.cobalt.color, value: 520),
                            CategorySegment(id: 1, color: CategoryPastel.lime.color, value: 268),
                            CategorySegment(id: 2, color: CategoryPastel.peach.color, value: 214),
                            CategorySegment(id: 3, color: CategoryPastel.butter.color, value: 98),
                        ])
                        .padding(.bottom, Spacing.small)
                        LegendRow(
                            color: CategoryPastel.cobalt.color, title: "Casa", amount: eur("520"))
                        LegendRow(
                            color: CategoryPastel.lime.color, title: "Spesa",
                            amount: eur("268.30"))
                    }
                    .card()
                    MonthColumns(columns: [
                        MonthColumn(id: 0, label: "giu", value: 248),
                        MonthColumn(id: 1, label: "lug", value: 302),
                        MonthColumn(id: 2, label: "ago", value: 190),
                        MonthColumn(id: 3, label: "set", value: 231),
                        MonthColumn(id: 4, label: "ott", value: 241),
                        MonthColumn(id: 5, label: "nov", value: 214.6),
                    ])
                    .card()
                }
            }
        }

        private var movements: some View {
            section("Righe movimento") {
                VStack(spacing: 0) {
                    MovementRowContent(
                        look: CategoriesModel.defaultLooks["groceries"]!, title: "Esselunga",
                        notes: "Fineco · da vedere", amount: eur("-68.40"), isUnseen: true)
                    Divider().overlay(Palette.hairline)
                    MovementRowContent(
                        look: CategoriesModel.defaultLooks["eating_out"]!, title: "Pret A Manger",
                        notes: "Revolut · Londra", amount: eur("-9.78"),
                        otherAmounts: [try! Money(parsing: "-8.45", currency: "GBP")])
                    Divider().overlay(Palette.hairline)
                    MovementRowContent(
                        look: CategoriesModel.defaultLooks["salary"]!, title: "Stipendio",
                        notes: "Fineco · Acme srl", amount: eur("2150.00"))
                    Divider().overlay(Palette.hairline)
                    MovementRowContent(
                        look: .transfer, title: "Fineco → Revolut", notes: "Giroconto",
                        amount: eur("200.00"), isTransfer: true)
                }
                .card(padding: Spacing.regular)
                VStack(spacing: 0) {
                    InboxRowContent(
                        look: CategoriesModel.defaultLooks["groceries"]!, title: "Esselunga",
                        amount: eur("-68.40"), notes: "Fineco · 26 nov",
                        guess: .suggested("Spesa?", CategoryLook(.lime, "cart"))
                    ) {}
                    Divider().overlay(Palette.hairline)
                    InboxRowContent(
                        look: .transfer, title: "Fineco → Revolut", amount: eur("-200.00"),
                        notes: "Fineco · 26 nov", isTransfer: true
                    ) {}
                    Divider().overlay(Palette.hairline)
                    InboxRowContent(
                        look: .unclassified, title: "Amazon", amount: eur("-56.00"),
                        notes: "Fineco · 26 nov", guess: .choose
                    ) {}
                }
                .card(padding: Spacing.regular)
            }
        }

        private var badges: some View {
            section("Icone categoria") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: Spacing.small)]) {
                    ForEach(CategoriesModel.defaultLooks.keys.sorted(), id: \.self) { key in
                        CategoryBadge(look: CategoriesModel.defaultLooks[key]!)
                    }
                    CategoryBadge(look: .transfer)
                    CategoryBadge(look: .unclassified)
                }
                .card()
            }
        }

        private var accounts: some View {
            section("Conti") {
                HStack(spacing: Spacing.medium) {
                    BankMark(name: "Fineco")
                    BankMark(name: "Revolut")
                    BankMark(name: "Banca Esempio")  // no bundled icon: its initial
                    Spacer()
                    Doodle.coin(size: 36).rotationEffect(.degrees(12))
                }
                .card()
                HStack {
                    Text("Lisbona").font(AppFont.display(26))
                    Spacer()
                    Doodle.plane(width: 110)
                }
                .card(.accent)
                VStack(spacing: 0) {
                    ActionRowLabel(
                        title: "Importa da Satispay", systemImage: "iphone",
                        detail: "Ultimo: domenica 16 nov", opensPage: true)
                    Divider().overlay(Palette.hairline)
                    ActionRowLabel(title: "Categorie", systemImage: "folder", opensPage: true)
                }
                .padding(.horizontal, Spacing.regular)
                .card(padding: 0)
                EmptyState(title: "Nessuna banca", text: "Collegane una per vedere i movimenti.") {
                    Button("Collega una banca") {}.buttonStyle(.primary)
                }
                .card()
                // The Text's own colour wins over the one typeStyle puts around it.
                Text("Esci da questo iPhone").foregroundStyle(Palette.destructive)
                    .typeStyle(.strong)
            }
        }

        private var mascot: some View {
            section("Lo spicciolo") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Spacing.small)]) {
                    ForEach(Spicciolo.Mood.allCases, id: \.self) { mood in
                        VStack(spacing: Spacing.tight) {
                            Spicciolo(mood: mood, size: 72)
                            Text(String(describing: mood)).typeStyle(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .card(padding: Spacing.small)
                    }
                }
                HStack(spacing: Spacing.medium) {
                    Doodle.sparkle()
                    Doodle.receipt()
                    Spacer()
                    Doodle.confetti(width: 160)
                }
                .card()
                HStack(spacing: Spacing.medium) {
                    Doodle.coin()
                    Doodle.squiggle()
                    Spacer()
                    Doodle.arrow()
                }
                .card()
                Doodle.ring(width: 200).frame(maxWidth: .infinity).card()
                StepsBar(number: 3, total: 5).card()
                LaunchSplash(animatesIn: false)
                    .frame(height: 380)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.card))
            }
        }

        private var alerts: some View {
            section("Avvisi e stati") {
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    Banner(
                        tone: .offline, title: "Sei offline.",
                        text: "Puoi continuare: sincronizzo appena torna la rete.")
                    Banner(
                        tone: .success, title: "Satispay: 6 movimenti nuovi.",
                        text: "2 erano già in Fineco: li ho uniti.")
                    Banner(
                        tone: .attention, title: "Revolut: permesso scaduto.",
                        text: "Non arrivano più movimenti.", actionTitle: "Rinnova", action: {})
                    Banner(
                        tone: .calm, title: "Fineco non risponde.",
                        text: "Riprovo da solo più tardi, non devi fare niente.")
                    Banner(problem: "Importo non valido.")
                    Toast(text: "Saldo aggiornato: 38,50 €")
                    Toast(text: "Confermato: Bar", onUndo: {})
                    Button("Mostra un toast") { toasts.show("Questo è un toast di conferma") }
                        .buttonStyle(.primary(.small))
                }
            }
        }

        // MARK: Helpers

        private func section<Content: View>(
            _ title: String, @ViewBuilder content: () -> Content
        ) -> some View {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text(title).typeStyle(.section)
                content()
            }
        }

        private func eur(_ amount: String) -> Money {
            try! Money(parsing: amount, currency: "EUR")
        }
    }

    #Preview {
        NavigationStack { DesignGallery() }.environment(ToastCenter())
    }
#endif
