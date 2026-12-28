import AppKit
import VowriteKit

enum MenuBarLogo {
    static let image: NSImage = {
        let url = VowriteBrand.menuTemplate
        let image = url.flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(systemSymbolName: "mic", accessibilityDescription: "Vowrite")
            ?? NSImage(size: NSSize(width: 16, height: 16))
        image.size = NSSize(width: 16, height: 16)
        image.isTemplate = true
        image.accessibilityDescription = "Vowrite"
        return image
    }()
}
