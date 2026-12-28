import SwiftUI

/// Whether a refresh is in progress, and when the last one ended. Kept apart from `Store`: every change of the
/// store draws the whole window again, which is a lot for a spinner that turns on and off at each refresh.
@MainActor
final class Activity: ObservableObject {
    @Published var refreshing = false
    @Published var lastRefresh: Date?
}

/// A piece of view that follows the refresh, alone: `ActivityReader(store) { a in … a.refreshing … }`.
struct ActivityReader<Content: View>: View {
    @ObservedObject private var activity: Activity
    private let content: (Activity) -> Content

    init(_ store: Store, @ViewBuilder content: @escaping (Activity) -> Content) {
        activity = store.activity
        self.content = content
    }

    var body: some View { content(activity) }
}

extension Store {
    /// Views that show it must sit in an `ActivityReader`, except while nothing was read yet (see `redraw`).
    var refreshing: Bool {
        get { activity.refreshing }
        set {
            activity.refreshing = newValue
            if records.isEmpty { redraw() }  // the pages that say "Reading…" follow the store
        }
    }

    var lastRefresh: Date? {
        get { activity.lastRefresh }
        set {
            let first = activity.lastRefresh == nil
            activity.lastRefresh = newValue
            if first { redraw() }  // from "Reading…" to the numbers
        }
    }

    /// Draws everything again although no value changed: time alone moves the charts and the forecasts.
    func redraw() {
        redrawnAt = Date()
        objectWillChange.send()
    }

    /// Same, unless it was done less than a minute ago: nothing would look different.
    func redrawIfOld() {
        if Date().timeIntervalSince(redrawnAt) >= 60 { redraw() }
    }
}
