// Hulpje voor de end-to-end test: maak, toon of verwijder een Font Book-collectie.
//   swift scripts/ci-collection.swift make <naam> <familie>
//   swift scripts/ci-collection.swift show <naam>
//   swift scripts/ci-collection.swift delete <naam>
import AppKit

let args = CommandLine.arguments.dropFirst().map { $0 }
guard args.count >= 2 else { print("gebruik: make|show|delete <naam> [familie]"); exit(2) }
let name = NSFontCollection.Name(rawValue: args[1])
switch args[0] {
case "make":
    let descriptor = NSFontDescriptor(fontAttributes: [.family: args[2]])
    try NSFontCollection.show(NSFontCollection(descriptors: [descriptor]), withName: name, visibility: .user)
    print("gemaakt: \(args[1])")
case "show":
    guard let c = NSFontCollection(name: name, visibility: .user) else { print("bestaat niet"); exit(1) }
    for d in c.queryDescriptors ?? [] { print("lid: \(d.fontAttributes)") }
case "delete":
    try? NSFontCollection.hide(withName: name, visibility: .user)
    print("weg: \(args[1])")
default:
    exit(2)
}
