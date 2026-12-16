// Builds Copperlight.dmg: a Retina drag-to-Applications installer styled in Copperlight's Lamplight palette.
// Run by the Makefile from the repository's folder:
//   xcrun swift Tools/DMG.swift <path/to/Copperlight.app> <output.dmg>
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: swift Tools/DMG.swift <Copperlight.app> <output.dmg>\n".utf8))
    exit(1)
}

let appURL = URL(filePath: CommandLine.arguments[1]).standardizedFileURL
let outURL = URL(filePath: CommandLine.arguments[2]).standardizedFileURL
let volumeName = "Copperlight"

// Window geometry in points (Finder coordinates: origin at top-left of content area).
let width: CGFloat = 660
let height: CGFloat = 420
let iconSize = 112
let appPos = (x: 185, y: 218)
let appsPos = (x: 475, y: 218)

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

@discardableResult
func run(_ executable: String, _ args: [String], allowFailure: Bool = false) -> String {
    let process = Process()
    process.executableURL = URL(filePath: executable)
    process.arguments = args
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do {
        try process.run()
    } catch {
        fail("failed to run \(executable): \(error)")
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let output = String(decoding: data, as: UTF8.self)
    if process.terminationStatus != 0 && !allowFailure {
        fail("\(executable) \(args.joined(separator: " ")) failed (\(process.terminationStatus)):\n\(output)")
    }
    return output
}

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// Renders the Lamplight DMG background at the given scale factor (1x or 2x) into a PNG.
func renderBackground(scale: Int, to url: URL) {
    let pxW = Int(width) * scale
    let pxH = Int(height) * scale
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { fail("could not create bitmap") }
    rep.size = NSSize(width: width, height: height)

    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { fail("could not create graphics context") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)
    cg.setShouldSmoothFonts(true)

    let bounds = CGRect(x: 0, y: 0, width: width, height: height)

    // 1. Base gradient: deep warm room (#14110F at top -> #0D0B0A at bottom).
    let bgGradient = NSGradient(starting: color(0x161210), ending: color(0x0C0A09))!
    bgGradient.draw(in: bounds, angle: -90)

    // 2. Soft copper lamplight radial glow centered behind the top/middle.
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let glowColors = [
        color(0xE88C4A, alpha: 0.17).cgColor,
        color(0xC87533, alpha: 0.06).cgColor,
        color(0x0E0C0B, alpha: 0.0).cgColor,
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0, 0.48, 1]) {
        let center = CGPoint(x: width / 2, y: height * 0.62)
        cg.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 340, options: [])
    }

    // 3. Subtle rounded glass drop wells behind the two icons.
    // Convert Finder Y (top-down) to AppKit Y (bottom-up).
    let slotCenterY = height - CGFloat(appPos.y)
    let cardW: CGFloat = 172
    let cardH: CGFloat = 178
    for (cx, isTarget) in [(CGFloat(appPos.x), false), (CGFloat(appsPos.x), true)] {
        let rect = CGRect(x: cx - cardW / 2, y: slotCenterY - cardH / 2 - 6, width: cardW, height: cardH)
        let path = NSBezierPath(roundedRect: rect, xRadius: 22, yRadius: 22)
        color(0x1B1714, alpha: 0.72).setFill()
        path.fill()

        if isTarget {
            // Subtle warm dashed border on the Applications drop target.
            color(0xFEBA7A, alpha: 0.24).setStroke()
            path.lineWidth = 1.25
            let dash: [CGFloat] = [5, 5]
            path.setLineDash(dash, count: dash.count, phase: 0)
            path.stroke()
        } else {
            color(0xFFECDA, alpha: 0.09).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    // 4. Copper gradient arrow pointing from Copperlight.app -> Applications.
    let arrowY = slotCenterY + 2
    let arrowStartX: CGFloat = 296
    let arrowEndX: CGFloat = 364
    let headSize: CGFloat = 11

    cg.saveGState()
    cg.setShadow(offset: .zero, blur: 10, color: color(0xE88C4A, alpha: 0.45).cgColor)
    let shaft = NSBezierPath()
    shaft.lineWidth = 2.6
    shaft.lineCapStyle = .round
    shaft.lineJoinStyle = .round
    shaft.move(to: CGPoint(x: arrowStartX, y: arrowY))
    shaft.line(to: CGPoint(x: arrowEndX, y: arrowY))
    shaft.move(to: CGPoint(x: arrowEndX - headSize, y: arrowY + headSize))
    shaft.line(to: CGPoint(x: arrowEndX, y: arrowY))
    shaft.line(to: CGPoint(x: arrowEndX - headSize, y: arrowY - headSize))
    color(0xF0A064, alpha: 0.95).setStroke()
    shaft.stroke()
    cg.restoreGState()

    // 5. Header wordmark + instruction.
    let title = NSAttributedString(string: "Copperlight", attributes: [
        .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
        .foregroundColor: color(0xF3EDE6),
        .kern: -0.4,
    ])
    let titleSize = title.size()
    title.draw(at: CGPoint(x: (width - titleSize.width) / 2, y: height - 56))

    let subtitle = NSAttributedString(string: "Drag Copperlight into Applications to install", attributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .regular),
        .foregroundColor: color(0xA69C92),
    ])
    let subtitleSize = subtitle.size()
    subtitle.draw(at: CGPoint(x: (width - subtitleSize.width) / 2, y: height - 80))

    // 6. Subtle bottom hint.
    let hint = NSAttributedString(string: "Press ⌥Space after opening", attributes: [
        .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
        .foregroundColor: color(0xA69C92, alpha: 0.65),
    ])
    let hintSize = hint.size()
    hint.draw(at: CGPoint(x: (width - hintSize.width) / 2, y: 26))

    NSGraphicsContext.restoreGraphicsState()

    guard let png = rep.representation(using: .png, properties: [:]) else { fail("could not encode PNG") }
    do {
        try png.write(to: url)
    } catch {
        fail("could not write \(url.path): \(error)")
    }
}

let fm = FileManager.default
guard fm.fileExists(atPath: appURL.path) else { fail("app not found: \(appURL.path)") }

let workDir = fm.temporaryDirectory.appending(path: "copperlight-dmg-\(UUID().uuidString)")
let stagingDir = workDir.appending(path: "staging")
let bgDir = stagingDir.appending(path: ".background")
let rwDMG = workDir.appending(path: "rw.dmg")

defer { try? fm.removeItem(at: workDir) }

try fm.createDirectory(at: bgDir, withIntermediateDirectories: true)

// Build multi-resolution Retina TIFF (1x + 2x) so Finder draws crisp text and lines on every display.
let bg1x = workDir.appending(path: "bg.png")
let bg2x = workDir.appending(path: "bg@2x.png")
let bgTIFF = bgDir.appending(path: "background.tiff")
renderBackground(scale: 1, to: bg1x)
renderBackground(scale: 2, to: bg2x)
run("/usr/bin/tiffutil", ["-cathidpicheck", bg1x.path, bg2x.path, "-out", bgTIFF.path])

// Stage Copperlight.app and Applications symlink.
let stagedApp = stagingDir.appending(path: appURL.lastPathComponent)
run("/usr/bin/ditto", [appURL.path, stagedApp.path])
try fm.createSymbolicLink(atPath: stagingDir.appending(path: "Applications").path, withDestinationPath: "/Applications")

// Copy the app icon as the mounted volume icon if present.
let appIcon = appURL.appending(path: "Contents/Resources/AppIcon.icns")
if fm.fileExists(atPath: appIcon.path) {
    try fm.copyItem(at: appIcon, to: stagingDir.appending(path: ".VolumeIcon.icns"))
}

// Create a writable sparse-ish UDRW DMG with room for .DS_Store.
run("/usr/bin/hdiutil", [
    "create", "-srcfolder", stagingDir.path,
    "-volname", volumeName,
    "-fs", "HFS+",
    "-fsargs", "-c c=64,a=16,e=16",
    "-format", "UDRW",
    "-size", "80m",
    rwDMG.path,
])

// Attach the writable DMG so Finder can lay out the window and write .DS_Store.
let attachPlist = run("/usr/bin/hdiutil", ["attach", "-readwrite", "-noverify", "-noautoopen", "-plist", rwDMG.path])
guard let plist = try PropertyListSerialization.propertyList(from: Data(attachPlist.utf8), format: nil) as? [String: Any],
      let entities = plist["system-entities"] as? [[String: Any]],
      let mountPoint = entities.compactMap({ $0["mount-point"] as? String }).first,
      let device = entities.compactMap({ $0["dev-entry"] as? String }).first else {
    fail("could not determine mount point from hdiutil attach")
}

// Mark custom volume icon flag if SetFile is available (Xcode ships it).
if fm.fileExists(atPath: "\(mountPoint)/.VolumeIcon.icns") {
    run("/usr/bin/xcrun", ["SetFile", "-a", "C", mountPoint], allowFailure: true)
}

// Configure the Finder window layout and background image.
let finderScript = """
tell application "Finder"
    tell disk "\(volumeName)"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 140, \(200 + Int(width)), \(140 + Int(height))}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to \(iconSize)
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.tiff"
        set position of item "\(appURL.lastPathComponent)" of container window to {\(appPos.x), \(appPos.y)}
        set position of item "Applications" of container window to {\(appsPos.x), \(appsPos.y)}
        update without registering applications
        delay 2
        close
        open
        delay 1
        close
    end tell
end tell
"""
run("/usr/bin/osascript", ["-e", finderScript])

// Ensure Finder flushed .DS_Store and disable Spotlight indexing on the DMG.
run("/bin/sync", [])
Thread.sleep(forTimeInterval: 1.0)
run("/usr/bin/hdiutil", ["detach", device, "-quiet"])

// Convert to compressed read-only UDZO DMG.
try? fm.removeItem(at: outURL)
try fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
run("/usr/bin/hdiutil", [
    "convert", rwDMG.path,
    "-format", "UDZO",
    "-imagekey", "zlib-level=9",
    "-o", outURL.path,
])

print("Created \(outURL.path)")
