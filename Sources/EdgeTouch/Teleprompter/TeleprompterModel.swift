import SwiftUI
import AppKit
import Combine

enum PrompterFontStyle: String, CaseIterable, Identifiable {
    case system = "Default"
    case serif = "Serif"
    case rounded = "Round"
    case mono = "Mono"

    var id: String { rawValue }

    var design: Font.Design {
        switch self {
        case .system: return .default
        case .serif: return .serif
        case .rounded: return .rounded
        case .mono: return .monospaced
        }
    }
}

enum PrompterAlignment: String, CaseIterable, Identifiable {
    case leading = "Left"
    case center = "Center"
    case trailing = "Right"

    var id: String { rawValue }

    var textAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

@MainActor
final class TeleprompterModel: ObservableObject {
    static let shared = TeleprompterModel()

    @Published var isVisible: Bool {
        didSet {
            UserDefaults.standard.set(isVisible, forKey: "teleprompter.isVisible")
            NotchPrompterWindowController.shared.setVisible(isVisible)
        }
    }
    @Published var hoverToExpand: Bool {
        didSet {
            UserDefaults.standard.set(hoverToExpand, forKey: "teleprompter.hoverToExpand")
            if !hoverToExpand {
                isExpanded = true
            } else {
                isExpanded = isHovering
            }
        }
    }
    @Published var isHovering: Bool = false {
        didSet {
            if hoverToExpand {
                withAnimation(.spring(response: 0.56, dampingFraction: 0.88)) {
                    isExpanded = isHovering
                }
            }
        }
    }
    @Published var isExpanded: Bool = false
    @Published var isPlaying: Bool = false {
        didSet { isPlaying ? startScrolling() : stopScrolling() }
    }

    @Published var script: String {
        didSet { UserDefaults.standard.set(script, forKey: "teleprompter.script") }
    }
    @Published var fontStyle: PrompterFontStyle {
        didSet { UserDefaults.standard.set(fontStyle.rawValue, forKey: "teleprompter.fontStyle") }
    }
    @Published var fontSize: Double {
        didSet { UserDefaults.standard.set(fontSize, forKey: "teleprompter.fontSize") }
    }
    @Published var lineSpacing: Double {
        didSet { UserDefaults.standard.set(lineSpacing, forKey: "teleprompter.lineSpacing") }
    }
    @Published var alignment: PrompterAlignment {
        didSet { UserDefaults.standard.set(alignment.rawValue, forKey: "teleprompter.alignment") }
    }
    @Published var width: Double {
        didSet {
            UserDefaults.standard.set(width, forKey: "teleprompter.width")
            NotchPrompterWindowController.shared.updateFrame()
        }
    }
    @Published var height: Double {
        didSet {
            UserDefaults.standard.set(height, forKey: "teleprompter.height")
            NotchPrompterWindowController.shared.updateFrame()
        }
    }
    @Published var scrollSpeed: Double {
        didSet { UserDefaults.standard.set(scrollSpeed, forKey: "teleprompter.scrollSpeed") }
    }

    @Published var scrollOffset: CGFloat = 0
    private var timer: Timer?

    private init() {
        let d = UserDefaults.standard
        let visible = d.object(forKey: "teleprompter.isVisible") as? Bool ?? false
        let hover = d.object(forKey: "teleprompter.hoverToExpand") as? Bool ?? true
        self.isVisible = visible
        self.hoverToExpand = hover
        self.isExpanded = !hover
        self.script = d.string(forKey: "teleprompter.script") ?? "Paste your script here. Hover over the notch to expand and scroll with your trackpad."
        self.fontStyle = PrompterFontStyle(rawValue: d.string(forKey: "teleprompter.fontStyle") ?? "") ?? .mono
        self.fontSize = d.object(forKey: "teleprompter.fontSize") as? Double ?? 15
        self.lineSpacing = d.object(forKey: "teleprompter.lineSpacing") as? Double ?? 4
        self.alignment = PrompterAlignment(rawValue: d.string(forKey: "teleprompter.alignment") ?? "") ?? .leading
        self.width = d.object(forKey: "teleprompter.width") as? Double ?? 520
        self.height = d.object(forKey: "teleprompter.height") as? Double ?? 150
        self.scrollSpeed = d.object(forKey: "teleprompter.scrollSpeed") as? Double ?? 28

        if visible {
            DispatchQueue.main.async {
                NotchPrompterWindowController.shared.setVisible(true)
            }
        }
    }

    func toggleOverlay() {
        isVisible.toggle()
        if isVisible {
            scrollOffset = 0
            isExpanded = !hoverToExpand
        } else {
            isPlaying = false
            isHovering = false
        }
    }

    func adjustScroll(by deltaY: CGFloat) {
        // Trackpad natural scrolling: negative delta moves content up (increases offset)
        scrollOffset = max(0, scrollOffset - deltaY)
    }

    func resetScroll() {
        scrollOffset = 0
    }

    private func startScrolling() {
        stopScrolling()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying, self.isExpanded else { return }
                self.scrollOffset += CGFloat(self.scrollSpeed) / 60.0
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func stopScrolling() {
        timer?.invalidate()
        timer = nil
    }
}
