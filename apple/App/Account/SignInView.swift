import SwiftUI

/// The first launch without a token: Benvenuto, then the code made on the Mac with `make token`.
/// The mockup's other first-launch steps (bank, cash, Satispay) are not here: the data comes from
/// the server once signed in, and those live in Tu.
struct SignInView: View {
    let model: AuthModel

    var body: some View {
        NavigationStack {
            WelcomeStep(model: model)
        }
        .tint(Palette.accentText)
    }
}

/// The mascot and the promise in one sentence; one button, no choices yet.
private struct WelcomeStep: View {
    let model: AuthModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Spacer(minLength: Spacing.large)
            mascot
            Spacer(minLength: Spacing.large)
            Text(Self.headline)
                .font(AppFont.display(44, relativeTo: .largeTitle))
                .tracking(-1.2)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Banca, Satispay e contanti si raccolgono da soli. Tu scopri dove vanno.")
                .font(AppFont.text(17))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink("Iniziamo") { CodeStep(model: model) }
                .buttonStyle(.primary(.regular, fullWidth: true))
                .padding(.top, Spacing.regular)
        }
        .frame(maxWidth: 440)
        .padding(.horizontal, Spacing.screen)
        .padding(.bottom, Spacing.small)
        .frame(maxWidth: .infinity)
        .background(Palette.background)
        #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    /// The happy mascot among sparkles, a coin and a receipt, as in the mockup.
    private var mascot: some View {
        Spicciolo(mood: .happy, size: 170)
            .frame(maxWidth: .infinity)
            .frame(height: 300)
            .overlay(alignment: .topLeading) {
                Doodle.sparkle(size: 34).offset(x: 30, y: 10)
            }
            .overlay(alignment: .topTrailing) {
                Doodle.sparkle(size: 22, fill: Palette.attention).offset(x: -36, y: 60)
            }
            .overlay(alignment: .bottomLeading) {
                Doodle.coin(size: 34).rotationEffect(.degrees(-15)).offset(x: 20, y: -30)
            }
            .overlay(alignment: .bottomTrailing) {
                Doodle.receipt(size: 36).rotationEffect(.degrees(12)).offset(x: -24, y: -50)
            }
    }

    /// "I tuoi soldi, tutti in un posto solo." with the last words on a lime highlighter.
    private static let headline: AttributedString = {
        var start = AttributedString("I tuoi soldi, tutti in un ")
        var marked = AttributedString("posto solo")
        marked.backgroundColor = Palette.positive
        marked.foregroundColor = Palette.onBright
        start.append(marked)
        start.append(AttributedString("."))
        return start
    }()
}

/// Paste the code: where it comes from, the field, and "Accedi" at the bottom.
private struct CodeStep: View {
    let model: AuthModel
    @State private var code = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Incolla il tuo codice").typeStyle(.title)
                Text(
                    "Lo generi dal computer, una volta per ogni dispositivo. "
                        + "Resta salvato nel portachiavi del telefono."
                )
                .font(AppFont.text(16))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                field
                if let message = model.message {
                    Banner(problem: message)
                }
                hint
                #if DEBUG
                    NavigationLink("Design system") { DesignGallery() }
                        .font(AppFont.text(13, weight: .bold))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, Spacing.large)
                #endif
            }
            .frame(maxWidth: 440, alignment: .leading)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background)
        .safeAreaInset(edge: .bottom) {
            Button {
                signIn(code)
            } label: {
                if model.isChecking {
                    ProgressView().tint(Palette.onAccent)
                } else {
                    Text("Accedi")
                }
            }
            .buttonStyle(.primary(.regular, fullWidth: true))
            .keyboardShortcut(.defaultAction)
            .disabled(code.isEmpty || model.isChecking)
            .frame(maxWidth: 440)
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.small)
            .frame(maxWidth: .infinity)
            .background(Palette.background)
        }
        .screenTitle("")
    }

    /// The code in a monospaced field, with the system paste button beside it.
    private var field: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: Spacing.small) {
                Text("Codice di accesso").typeStyle(.label)
                // Turned to point down at the field.
                Doodle.arrow(size: 34).rotationEffect(.degrees(40)).offset(y: 6)
            }
            HStack(spacing: Spacing.small) {
                TextField("spc_…", text: $code)
                    .font(.system(size: 15, design: .monospaced))
                    .autocorrectionDisabled()
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit { signIn(code) }
                    .inputField(height: 50)
                // No "allow paste" alert: the system button pastes only when tapped.
                PasteButton(payloadType: String.self) { strings in
                    guard let pasted = strings.first else { return }
                    code = pasted
                    signIn(pasted)
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.capsule)
                .tint(Palette.accent)
            }
        }
    }

    /// Where the code comes from, and the server it talks to.
    private var hint: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.accentText)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text("Non ce l'hai? Dal computer: **`make token DEVICE=iPhone`**")
                    .font(AppFont.text(14, relativeTo: .subheadline))
                    .foregroundStyle(Palette.ink)
                Text("Server: \(model.serverURL.absoluteString)").typeStyle(.caption)
            }
        }
        .card()
    }

    private func signIn(_ code: String) {
        Task { await model.signIn(with: code) }
    }
}
