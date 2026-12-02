import Observation
import SpiccioliCore
import SpiccioliStore

/// Which cards the Home shows, in which order: kept in the preferences, so the same on every
/// device. The editor works on a copy and saves it once.
@Observable @MainActor
final class HomeLayoutModel {
    private(set) var layout: HomeLayout
    var message: String?
    private let store: LocalStore
    private let engine: SyncEngine

    init(store: LocalStore, engine: SyncEngine) {
        self.store = store
        self.engine = engine
        // Read now, not observed later: no flash of the standard Home at launch.
        layout = HomeLayout(texts: try? store.homeCards())
    }

    /// Follows the layout: saved here, or on another device and pulled.
    func observe() async {
        do {
            for try await texts in store.homeCardsUpdates() {
                let stored = HomeLayout(texts: texts)
                if stored != layout { layout = stored }
            }
        } catch is CancellationError {
            return
        } catch {
            message = "Lettura delle preferenze non riuscita."
        }
    }

    /// True when saved; otherwise `message` says why.
    func save(_ edited: HomeLayout) -> Bool {
        message = nil
        guard edited != layout else { return true }
        do {
            try store.setHomeCards(edited.texts)
        } catch {
            message = "Modifica non salvata."
            return false
        }
        layout = edited  // at once, before the store's update arrives
        Task {
            if let note = await syncNote(engine, reportingUnreachable: false) { message = note }
        }
        return true
    }
}
