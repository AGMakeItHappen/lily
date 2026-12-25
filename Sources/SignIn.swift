import SwiftUI

/// Remembers which web panels handed their sign-in to the browser, so each can say so.
@MainActor
final class SignInNotes: ObservableObject {
    static let shared = SignInNotes()
    struct Note { var page: URL }
    @Published var shown: [String: Note] = [:]
}

/// Lies over a web panel after its sign-in was opened in the browser.
struct SignInBanner: View {
    @ObservedObject var notes: SignInNotes
    @ObservedObject var model: BarModel
    let panel: String

    var body: some View {
        if let note = notes.shown[panel] {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Sign-in opened in your browser").font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 8)
                    Button { notes.shown[panel] = nil } label: { Image(systemName: "xmark").frame(width: 22, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Close this note")
                }
                Text("Your passkeys work there. This panel stays signed out, because browsers don't share sign-ins with other apps.").font(.system(size: 12)).foregroundStyle(model.theme.quietColor).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Open again") { WebPane.Coordinator.openInBrowser(note.page) }.buttonStyle(ThemedButton(main: true))
                }
            }
            .foregroundStyle(model.theme.textColor).environment(\.look, Look(model.settings))
            .padding(16).frame(maxWidth: 460).card(Look(model.settings)).padding(14)
        }
    }
}
