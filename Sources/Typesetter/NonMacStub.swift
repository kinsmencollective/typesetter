#if !os(macOS)
// De app zelf is alleen voor macOS. Op andere platforms (bijv. Linux, voor de tests)
// bouwt dit doel een leeg programma, zodat `swift test` overal werkt.
@main
enum TypesetterNonMacStub {
    static func main() {
        print("Typesetter draait alleen op macOS.")
    }
}
#endif
