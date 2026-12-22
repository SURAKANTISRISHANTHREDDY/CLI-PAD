import AppKit
import EdgeTouchCore

enum Payload {
    case item(ClipItem, images: URL)
    case snippet(ExpandedSnippet)
}

final class PasteInjector {
    private let toast = EdgeHUDController()

    func deliver(_ payload: Payload, mode: RetrievalMode, target: NSRunningApplication?) {
        write(payload)
        guard mode == .paste, AXIsProcessTrusted(), let target, !target.isTerminated else {
            toast.show(message: "Copied")
            return
        }
        target.activate()
        var cursorSteps = 0
        if case .snippet(let s) = payload { cursorSteps = min(s.charactersAfterCursor ?? 0, 2000) }
        whenModifiersReleased(attempts: 50) { [weak self] in
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier
                    == target.processIdentifier else {
                self?.toast.show(message: "Copied")  // never paste into the wrong app
                return
            }
            self?.press(9, flags: .maskCommand)  // ⌘V
            guard cursorSteps > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                for _ in 0..<cursorSteps { self?.press(123, flags: []) }  // left arrow
            }
        }
    }

    private func write(_ payload: Payload) {
        let board = NSPasteboard.general
        board.clearContents()
        switch payload {
        case .snippet(let s):
            board.setString(s.text, forType: .string)
        case .item(let item, let images):
            switch item.kind {
            case .file:
                let urls = item.text.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
                board.writeObjects(urls as [NSURL])
            case .image:
                if let name = item.imageFile,
                   let data = try? Data(contentsOf: images.appendingPathComponent(name)) {
                    board.setData(data, forType: .png)
                }
            case .text, .command, .url:
                board.setString(item.text, forType: .string)
            }
        }
        board.addTypes([.edgeTouchInternal], owner: nil)
        board.setData(Data(), forType: .edgeTouchInternal)
    }

    /// A hot key is usually still held down; wait so it doesn't alter ⌘V.
    private func whenModifiersReleased(attempts: Int, _ body: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            let held = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
            if held.isEmpty { return body() }
            if attempts > 0 { self?.whenModifiersReleased(attempts: attempts - 1, body) }
        }
    }

    private func press(_ key: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }
}
