// Voor de automatische test: staat er een actief font op een pad dat dit stuk tekst bevat?
// Gebruik: fontcheck "Library/Fonts/E2E-Toggle"  (exit 0: ja, 1: nee)
import CoreText
import Foundation

let needle = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ""
let urls = (CTFontManagerCopyAvailableFontURLs() as? [URL]) ?? []
let hits = urls.filter { $0.path.contains(needle) }
for url in hits { print(url.path) }
exit(hits.isEmpty ? 1 : 0)
