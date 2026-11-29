import AppKit

/// Blinko's mark, derived from the Figma export by `Scripts/make-logo-assets.swift`.
/// The images are black with an alpha cut-out, so they work as template images
/// in the menu bar and with the nudge card's accent tint.
enum BlinkoLogo {
    static func template(pointSize: CGFloat, dimmed: Bool = false) -> NSImage {
        let name = dimmed ? "blinko-mark-dim" : "blinko-mark"
        if let url = Bundle.module.url(forResource: name, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            image.size = NSSize(width: pointSize, height: pointSize)
            image.isTemplate = true
            return image
        }
        // Keep the UI usable if a development bundle is missing the resource.
        let symbolName = dimmed ? "eye.slash" : "eye"
        return NSImage(systemSymbolName: symbolName, accessibilityDescription: "Blinko") ?? NSImage()
    }
}
