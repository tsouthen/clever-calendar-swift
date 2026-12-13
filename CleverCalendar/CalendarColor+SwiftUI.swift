import AppKit
import CalendarCore
import SwiftUI

extension CalendarColor {
    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue)
    }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .systemBlue
        self.init(red: ns.redComponent, green: ns.greenComponent, blue: ns.blueComponent)
    }
}
