import SwiftUI
import AppKit

/// Delivers ← / → / Esc to the window-filling preview.
///
/// A local `NSEvent` monitor is used instead of `.onKeyPress` because the
/// preview replaces the normal view hierarchy: a monitor keeps working no
/// matter which view currently holds focus, and it is removed the moment the
/// preview closes so it never intercepts keystrokes meant for the search field.
struct PreviewKeyHandler: NSViewRepresentable {
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.start()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onPrevious = onPrevious
        context.coordinator.onNext = onNext
        context.coordinator.onClose = onClose
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPrevious: onPrevious, onNext: onNext, onClose: onClose)
    }

    @MainActor
    final class Coordinator {
        var onPrevious: () -> Void
        var onNext: () -> Void
        var onClose: () -> Void
        private var monitor: Any?

        init(
            onPrevious: @escaping () -> Void,
            onNext: @escaping () -> Void,
            onClose: @escaping () -> Void
        ) {
            self.onPrevious = onPrevious
            self.onNext = onNext
            self.onClose = onClose
        }

        func start() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handle(event) ? nil : event
            }
        }

        func stop() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }

        /// Returns true when the event was consumed.
        private func handle(_ event: NSEvent) -> Bool {
            // Ignore modified presses so system shortcuts (⌘W, ⌘, …) still work.
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard modifiers.isSubset(of: [.function, .numericPad]) || modifiers.isEmpty else {
                return false
            }

            switch event.keyCode {
            case 123: // ←
                onPrevious()
                return true
            case 124: // →
                onNext()
                return true
            case 53: // Esc
                onClose()
                return true
            default:
                break
            }

            // Also accept the arrow keys by characters, for non-US layouts.
            switch event.charactersIgnoringModifiers {
            case NSLeftArrowFunctionKeyString:
                onPrevious()
                return true
            case NSRightArrowFunctionKeyString:
                onNext()
                return true
            case "\u{1B}":
                onClose()
                return true
            default:
                return false
            }
        }
    }
}

private let NSLeftArrowFunctionKeyString = "\u{F702}"
private let NSRightArrowFunctionKeyString = "\u{F703}"
