// Writes the app icon, using the same drawing code the app uses for its live Dock icon.
// Run from the repository root:
//
//     swiftc -parse-as-library scripts/generate-app-icon.swift CleverCalendar/AppIconRenderer.swift -o /tmp/generate-app-icon && /tmp/generate-app-icon
//
// Output: CleverCalendar/AppIcon.icon, an Icon Composer icon (macOS 26) with one full-bleed
// layer whose image switches between light and dark; the system applies the icon shape,
// shadow and glass. Optional: pass a directory to also write 1024 px previews of the static
// and dated icons, light and dark.

import AppKit

@main
struct GenerateAppIcon {
    static func main() throws {
        let icon = URL(filePath: "CleverCalendar/AppIcon.icon")
        let assets = icon.appending(path: "Assets")
        try? FileManager.default.removeItem(at: icon)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

        for (name, dark) in [("Calendar.png", false), ("Calendar-Dark.png", true)] {
            guard let data = AppIconRenderer.pngData(pixels: 1024, date: nil, dark: dark, fullBleed: true) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try data.write(to: assets.appending(path: name))
        }

        let json: [String: Any] = [
            "fill": ["solid": "srgb:1.00000,1.00000,1.00000,1.00000"],
            "fill-specializations": [
                ["value": ["solid": "srgb:1.00000,1.00000,1.00000,1.00000"]],
                ["appearance": "dark", "value": ["solid": "srgb:0.12000,0.12000,0.12000,1.00000"]],
            ],
            "groups": [[
                "layers": [[
                    "name": "Calendar",
                    // No plain "image-name": with one, actool ignores the specializations.
                    "image-name-specializations": [
                        ["value": "Calendar.png"],
                        ["appearance": "dark", "value": "Calendar-Dark.png"],
                    ],
                    "glass": false,
                ]],
            ]],
            "supported-platforms": ["squares": ["macOS"]],
        ]
        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: icon.appending(path: "icon.json"))
        print("Wrote \(icon.path())")

        if CommandLine.arguments.count > 1 {
            let previews = URL(filePath: CommandLine.arguments[1])
            for (name, date, dark) in [("icon-static", nil, false), ("icon-today", Date.now, false),
                                       ("icon-static-dark", nil, true), ("icon-today-dark", Date.now, true)] as [(String, Date?, Bool)] {
                try AppIconRenderer.pngData(pixels: 1024, date: date, dark: dark)?.write(to: previews.appending(path: "\(name).png"))
            }
            print("Wrote previews to \(previews.path())")
        }
    }
}
