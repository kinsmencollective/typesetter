// Voor de automatische test: is Typesetter de actieve app, met zijn grote venster zichtbaar vooraan?
// exit 0: ja, 1: nee. Schrijft op wat het ziet.
import AppKit
import CoreGraphics

let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "-"
let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
let windows = list.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
let first = windows.first?[kCGWindowOwnerName as String] as? String ?? "-"
let big = windows.contains {
    ($0[kCGWindowOwnerName as String] as? String) == "Typesetter"
        && ((($0[kCGWindowBounds as String] as? [String: Any])?["Width"] as? Double) ?? 0) > 600
}
print("actieve app: \(front), voorste venster van: \(first), groot Typesetter-venster: \(big)")
exit(front == "Typesetter" && first == "Typesetter" && big ? 0 : 1)
