// Renders the app icon into an .iconset, using the same artwork as the app
// (Sources/ConvertFiles/DesignSystem/AppIconArtwork.swift).
// build_app.sh compiles both files together:
//   swiftc -parse-as-library Scripts/make_icon.swift Sources/ConvertFiles/DesignSystem/AppIconArtwork.swift
import AppKit

@main
struct MakeIcon {
    static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            try AppIconArtwork.png(pixels: base)!.write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
            try AppIconArtwork.png(pixels: base * 2)!.write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
        }
    }
}
