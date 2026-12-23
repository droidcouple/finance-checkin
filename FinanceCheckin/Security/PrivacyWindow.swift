import SwiftUI
import AppKit

/// Excludes the window from screenshots, screen recordings and screen sharing
/// (the window shows as blank to capture tools) when `enabled` is true.
struct PrivacyWindowModifier: ViewModifier {
    var enabled: Bool
    func body(content: Content) -> some View {
        content.background(WindowAccessor { window in
            window.sharingType = enabled ? .none : .readOnly
        })
    }
}

private struct WindowAccessor: NSViewRepresentable {
    var configure: (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let w = view.window { configure(w) } }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { if let w = nsView.window { configure(w) } }
    }
}

extension View {
    func privateWindow(_ enabled: Bool) -> some View { modifier(PrivacyWindowModifier(enabled: enabled)) }
}
