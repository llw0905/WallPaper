import Foundation
import AppKit

/// Applies an image file to the macOS desktop.
///
/// Kept separate from `WallpaperManager` because `NSScreen` and the
/// `NSWorkspace` desktop APIs are main-actor bound: this type does no I/O, so
/// nothing needs to cross an isolation boundary while holding a screen reference.
@MainActor
enum DesktopApplier {
    /// Screens to target for the given preference.
    static func targetScreens(for behaviour: MultiScreenBehaviour, current: NSScreen?) -> [NSScreen] {
        let all = NSScreen.screens
        guard !all.isEmpty else { return [] }
        switch behaviour {
        case .allScreens:
            return all
        case .mainScreen:
            return [all.first].compactMap { $0 }
        case .currentScreen:
            return [current ?? all.first].compactMap { $0 }
        }
    }

    /// Sets the desktop picture on each target screen.
    ///
    /// - Throws: `WallpaperError.fileSystem` when the system rejects the change.
    static func apply(
        imageURL: URL,
        to screens: [NSScreen],
        scaling: WallpaperScaling
    ) throws {
        guard !screens.isEmpty else {
            throw WallpaperError.unsupported("未检测到可用屏幕")
        }

        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: scaling.desktopOptionKey,
            .allowClipping: true,
        ]

        for screen in screens {
            do {
                try NSWorkspace.shared.setDesktopImageURL(imageURL, for: screen, options: options)
            } catch {
                throw WallpaperError.fileSystem(error.localizedDescription)
            }
        }
    }

    /// The desktop picture currently set on the main screen, if any.
    static func currentDesktopImage() -> URL? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)
    }
}
