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

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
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
    static let maxAnswerHeight: CGFloat = 420
    @ObservedObject var model: PopupModel
    /// Called with the popup's full height whenever it changes, so the window can grow downward to fit.
    var onHeightChange: (CGFloat) -> Void = { _ in }
    @FocusState private var fieldFocused: Bool
    @State private var answerHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("“\(model.selection)”")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            if !model.turns.isEmpty || model.loading {
                ScrollViewReader { proxy in
                    ScrollView {
                        conversation
                            .background(GeometryReader { Color.clear.preference(key: ContentHeightKey.self, value: $0.size.height) })
                    }
                    // As tall as the answer, up to a limit; past that it scrolls.
                    .frame(height: min(max(answerHeight, 16), Self.maxAnswerHeight))
                    .onPreferenceChange(ContentHeightKey.self) { answerHeight = $0 }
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
        .frame(width: 380, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true) // take the content's own height, not the window's
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { onHeightChange(geo.size.height) }
                .onChange(of: geo.size.height) { onHeightChange($0) }
        })
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { fieldFocused = true }
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.turns) { turn in
                turnView(turn).id(turn.id)
            }
            if model.loading { ProgressView().controlSize(.small) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func turnView(_ turn: Turn) -> some View {
        switch turn.role {
        case .user:
            Text(turn.text).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        case .assistant:
            Text(turn.text).font(.system(size: 13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        case .error:
            Text(turn.text).font(.system(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A floating panel that takes keyboard input without pulling focus away from the app you were in.
/// It never moves or resizes other windows: it only floats above them, and grows downward as the answer comes in.
final class PopupPanel: NSPanel {
    private var anchorTop: NSPoint = .zero

    init(model: PopupModel, at mouse: NSPoint) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 380, height: 120),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        anchorTop = NSPoint(x: mouse.x - 20, y: mouse.y - 14)

        let host = NSHostingController(rootView: PopupView(model: model) { [weak self] height in
            self?.fit(height: height)
        })
        host.sizingOptions = [] // the panel sizes itself in fit(height:)
        contentViewController = host
        fit(height: 120)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { close() } // Esc
    override func resignKey() { super.resignKey(); close() } // click anywhere else to dismiss

    /// Keep the top-left corner just below the cursor and grow downward. Only if it would run off the
    /// bottom of the screen does it move up, and it stays within the screen.
    private func fit(height: CGFloat) {
        let screen = NSScreen.screens.first { NSMouseInRect(anchorTop, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame, height > 0 else { return }
        let h = min(ceil(height), visible.height - 16)
        let width: CGFloat = 380
        let x = min(max(anchorTop.x, visible.minX + 8), visible.maxX - width - 8)
        let top = min(max(anchorTop.y, visible.minY + h + 8), visible.maxY - 8)
        let newFrame = NSRect(x: x, y: top - h, width: width, height: h)
        if newFrame != frame { setFrame(newFrame, display: true) }
        invalidateShadow()
    }
}
