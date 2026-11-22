import Foundation
import SpiccioliAPI
import SpiccioliStore

/// Whether this device may talk to the server, and the ways that changes: pasting a token made
/// with `make token`, "Esci", or the server refusing the token (revoked, another server).
@MainActor
@Observable
final class AuthModel {
    private(set) var isSignedIn: Bool
    private(set) var isChecking = false
    var message: String?

    let serverURL: URL
    private let tokens: DeviceTokenStore
    private let store: LocalStore
    private let uploads: PendingUploads?

    init(tokens: DeviceTokenStore, store: LocalStore, uploads: PendingUploads?, serverURL: URL) {
        self.tokens = tokens
        self.store = store
        self.uploads = uploads
        self.serverURL = serverURL
        isSignedIn = tokens.current != nil
    }

    /// Checks a pasted token with the server and keeps it if the server takes it. If it belongs
    /// to another user than the data on this device, that data goes first.
    func signIn(with pasted: String) async {
        let token = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let me = try await SpiccioliClient(serverURL: serverURL, auth: .fixed(token)).me()
            try adopt(me.userID)
            try tokens.save(token)
            message = nil
            isSignedIn = true
        } catch let error as APIError where error.isUnauthorized {
            message = "Codice non valido o revocato."
        } catch let error as APIError {
            message = error.message
        } catch {
            message = "Codice non salvato: \(error.localizedDescription)"
        }
    }

    /// Records whose data this is when the store does not know yet (a store from before owners,
    /// or the app deleted and installed again: the Keychain keeps the token, not the store).
    /// Offline it waits for the next launch.
    func recordOwnerIfUnknown(using client: SpiccioliClient) async {
        guard (try? store.owner()) == nil, let me = try? await client.me() else { return }
        try? adopt(me.userID)
    }

    /// "Esci": the server stops accepting this device's token, the device forgets it. The data
    /// stays: signing in again as the same user finds it, another user's sign-in drops it.
    func signOut() async {
        guard let token = tokens.current else { return }
        do throws(APIError) {
            try await SpiccioliClient(serverURL: serverURL, auth: .fixed(token)).signOut()
        } catch let error where !error.isUnauthorized {
            message =
                "Uscito, ma il server non ha revocato il codice (\(error.message)). "
                + "Revocalo con `spiccioli token revoke`."
        } catch {}
        tokens.clear()
        isSignedIn = false
    }

    /// The server refused `token` (401): back to the sign-in screen. An answer to a request made
    /// with an older token does not throw away the one just pasted.
    func tokenRejected(_ token: String) {
        guard tokens.current == token else { return }
        tokens.clear()
        isSignedIn = false
        message = "Il server non accetta più questo codice: incollane uno nuovo."
    }

    private func adopt(_ owner: UUID) throws {
        if try store.prepare(forOwner: owner) {
            try uploads?.discardAll()  // shared by the user whose data just went
        }
    }
}
