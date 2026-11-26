import SwiftUI

/// The first screen without a token: paste the code made on the Mac with `make token`.
/// Development UI, system components only.
struct SignInView: View {
    let model: AuthModel
    @State private var code = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Codice di accesso", text: $code)
                        .autocorrectionDisabled()
                        #if os(iOS)
                            .textInputAutocapitalization(.never)
                        #endif
                        .monospaced()
                        .onSubmit { Task { await model.signIn(with: code) } }
                    // No "allow paste" alert: the system button pastes only when tapped.
                    PasteButton(payloadType: String.self) { strings in
                        guard let pasted = strings.first else { return }
                        code = pasted
                        Task { await model.signIn(with: pasted) }
                    }
                } footer: {
                    Text(
                        "Sul Mac lancia `make token DEVICE=iPhone`, copia il codice e incollalo qui. Server: \(model.serverURL.absoluteString)"
                    )
                }
                if let message = model.message {
                    Section { Text(message).foregroundStyle(.red) }
                }
                Section {
                    Button("Accedi") { Task { await model.signIn(with: code) } }
                        .disabled(code.isEmpty || model.isChecking)
                }
                #if DEBUG
                    Section {
                        NavigationLink("Design system") { DesignGallery() }
                    }
                #endif
            }
            .navigationTitle("Spiccioli")
        }
    }
}
