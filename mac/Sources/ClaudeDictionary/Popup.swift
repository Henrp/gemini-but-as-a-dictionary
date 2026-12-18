import AppKit
import SwiftUI

struct Turn: Identifiable {
    enum Role { case user, assistant, error }
    let id = UUID()
    let role: Role
    let text: String
}

@MainActor
final class PopupModel: ObservableObject {
    @Published var turns: [Turn] = []
    @Published var loading = false
    @Published var draft = ""
    let selection: String
    private let conversation = Conversation()
    private let apiKey: () -> String?

    /// askImmediately: "Search with Claude" (send the highlight alone). Otherwise wait for the user's question.
    init(selection: String, askImmediately: Bool, apiKey: @escaping () -> String?) {
        self.selection = selection
        self.apiKey = apiKey
        if askImmediately { send(prompt: selection, shown: nil) }
    }

    func submitDraft() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !loading else { return }
        draft = ""
        let prompt = conversation.isEmpty ? "Highlighted text: \"\(selection)\"\n\nQuestion: \(question)" : question
        send(prompt: prompt, shown: question)
    }

    private func send(prompt: String, shown: String?) {
        if let shown { turns.append(Turn(role: .user, text: shown)) }
        guard let key = apiKey() else {
            turns.append(Turn(role: .error, text: "No API key yet. Set it from the menu bar icon."))
            return
        }
        loading = true
        Task {
            do {
                let answer = try await conversation.send(prompt, apiKey: key)
                turns.append(Turn(role: .assistant, text: answer))
            } catch {
                turns.append(Turn(role: .error, text: error.localizedDescription))
            }
            loading = false
        }
    }
}

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct PopupView: View {
    @ObservedObject var model: PopupModel
    @FocusState private var fieldFocused: Bool
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("“\(model.selection)”")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(3)

            if !model.turns.isEmpty || model.loading {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(model.turns) { turn in
                                turnView(turn).id(turn.id)
                            }
                            if model.loading { ProgressView().controlSize(.small) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
                    }
                    .frame(height: min(max(contentHeight, 16), 360))
                    .onPreferenceChange(HeightKey.self) { contentHeight = $0 }
                    .onChange(of: model.turns.count) { _ in
                        if let last = model.turns.last { proxy.scrollTo(last.id, anchor: .top) }
                    }
                }
            }

            TextField(model.turns.isEmpty && !model.loading ? "Ask about this…" : "Ask a follow-up…", text: $model.draft)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .disabled(model.loading)
                .onSubmit { model.submitDraft() }
        }
        .padding(14)
        .frame(width: 380)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .onAppear { fieldFocused = true }
    }

    @ViewBuilder private func turnView(_ turn: Turn) -> some View {
        switch turn.role {
        case .user:
            Text(turn.text).font(.system(size: 12, weight: .semibold))
        case .assistant:
            Text(turn.text).font(.system(size: 13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        case .error:
            Text(turn.text).font(.system(size: 12)).foregroundStyle(.red)
        }
    }
}

/// A floating panel that takes keyboard input without pulling focus away from the app you were in.
final class PopupPanel: NSPanel, NSWindowDelegate {
    private var anchorTop: NSPoint = .zero

    init(model: PopupModel, at mouse: NSPoint) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 380, height: 120),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        delegate = self

        let host = NSHostingController(rootView: PopupView(model: model))
        host.sizingOptions = [.preferredContentSize]
        contentViewController = host

        anchorTop = NSPoint(x: mouse.x - 20, y: mouse.y - 14)
        reposition()
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() } // Esc

    func windowDidResize(_ notification: Notification) { reposition() }
    func windowDidResignKey(_ notification: Notification) { close() } // click anywhere else to dismiss

    /// Keep the top-left corner just below the cursor as the popup grows, and keep it on screen.
    private func reposition() {
        let screen = NSScreen.screens.first { NSMouseInRect(anchorTop, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let size = frame.size
        let x = min(max(anchorTop.x, visible.minX + 8), visible.maxX - size.width - 8)
        let top = min(max(anchorTop.y, visible.minY + size.height + 8), visible.maxY - 8)
        setFrameTopLeftPoint(NSPoint(x: x, y: top))
        invalidateShadow()
    }
}
