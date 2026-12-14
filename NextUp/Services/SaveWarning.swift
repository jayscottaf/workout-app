import SwiftUI
import SwiftData
import Combine

extension ModelContext {
    static let saveFailed = Notification.Name("NextUp.saveFailed")
    static let saveRetried = Notification.Name("NextUp.saveRetried")

    #if DEBUG
    private static var simulated = false
    #endif

    /// Keep unsaved edits in their original context until the user can retry.
    @discardableResult
    func saveOrReport() -> Bool {
        do {
            #if DEBUG
            if !Self.simulated, ProcessInfo.processInfo.arguments.contains("-demoData"),
               ProcessInfo.processInfo.arguments.contains("-failFirstLog"),
               changedModelsArray.contains(where: { ($0 as? SetEntry)?.completedAt != nil }) {
                Self.simulated = true
                throw CocoaError(.fileWriteOutOfSpace)
            }
            #endif
            try save()
            NotificationCenter.default.post(name: Self.saveRetried, object: self)
            return true
        } catch {
            NotificationCenter.default.post(name: Self.saveFailed, object: self)
            return false
        }
    }
}

struct SaveWarning: ViewModifier {
    @State private var failed: ModelContext?
    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.saveFailed)) {
                failed = $0.object as? ModelContext
            }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.saveRetried)) {
                if failed === ($0.object as? ModelContext) { failed = nil }
            }
            .safeAreaInset(edge: .top) {
                if let failed {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Changes haven’t saved").bold()
                        Text("Keep Next Up open and check free space. If you were finishing, tap Finish again after retrying.")
                        Button("Retry save") { if failed.saveOrReport() { WatchLink.shared.push() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding().background(Theme.surface2)
                }
            }
    }
}
