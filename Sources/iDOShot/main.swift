import AppKit
import Foundation
import iDOShotCore

if CommandLine.arguments.contains("--self-check") {
    let slots = ShortcutSlot.allCases.count
    let tools = AnnotationTool.allCases.count
    let ver = UpdateEngine.currentInstalledVersion().description
    print("iDOShot \(ver) self-check OK (slots=\(slots), tools=\(tools))")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
