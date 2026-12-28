# Ontwerpregels voor Typesetter

Typesetter heeft sinds 0.19 een eigen look ("werkbank", richting F): warm wit (#FBFAF7), een zachte zijbalk
(#F0EEE8), dunne lijnen en één felle lime (#C6F432). De letters zelf zijn het beeld; al het andere is rustig.
Het logo blijft het app-icoon (zwart vlak, "Aa" in Space Grotesk 700, lime stip) met "Typesetter" in Space Grotesk 700.
Space Grotesk voor titels, Inter voor de rest. De bouwstenen (knoppen, menu's) komen nog uit het Kinsmen-designsysteem.
De vertaling naar SwiftUI staat in `Sources/Typesetter/Theme.swift` (kleuren, letters, knoppen, menu's),
`Sources/Typesetter/AppFrame.swift` (zijbalk, velden, menuknoppen) en `Sources/Typesetter/ActivityPanel.swift`
(Onlangs). Gebruik in de schermen alleen wat daar staat.

## Vaste regels

1. **Nooit een menu van macOS.** Geen `.contextMenu`, `Menu`, `Picker` met menustijl of `NSMenu`. Gebruik:
   - `KIconMenu` voor een knop met een menu (bijvoorbeeld •••);
   - `KActionRow` voor een lijstregel die een menu opent;
   - `.kContextMenu { … }` voor rechtsklikken (en ctrl-klikken).
   In alle drie gebruik je `KMenuButton`, `KMenuSection`, `KMenuDivider` en `KMenuNote`. Zo ziet elk menu er
   hetzelfde uit: een witte kaart met regels, in de letters en kleuren van Kinsmen.
2. **Niets alleen onder rechtsklik.** Wat je met rechtsklikken kunt, kun je ook met een zichtbare knop op dezelfde
   plek: een eigen knop voor de belangrijkste dingen (delen, exporteren) en ••• (`KIconMenu(systemImage: "ellipsis")`)
   voor de rest. Zet de keuzes in één view en gebruik die op beide plekken (zie `FamilyActionItems`).
8. **Delen met een team** heet altijd "Delen met team". Eerst kies je het team, dan de klant (`TeamMenuItems`), ook
   als er maar één team is.
9. **Instellingen en andere brede pagina's** vullen het paneel: in een breed venster twee kolommen naast elkaar.
10. **Een keuzelijst als licht/donker** (`KSegmented`) krijgt pictogrammen als die bestaan.
3. **Het hoofdscherm is `AppFrameView`**: links de zijbalk (`Sidebar`, 228 breed) met één lijst van `SidebarRow`s
   (pictogram, naam, aantal; gekozen is een wit vlak met een zachte schaduw), kopjes voor Teams en Klanten
   (geen collecties), en onderaan Problemen, Uitgezet, Prullenbak, Instellingen en de sync (`SyncFooter`). Rechts de pagina.
   Elk deel krijgt een vaste breedte, zodat niets het scherm breder maakt dan het venster.
4. **Velden en keuzes** zijn zachte vlakken zonder rand (`KField`, `KSearchField`). Zoeken staat klein in de kop,
   links van "Fonts toevoegen"; de voorbeeldtekst krijgt de ruimte. Soorten zijn losse knoppen (`KindChips`), de grootte
   een schuifje (`SizeSlider`).
5. **Een pagina** begint met een titel in Space Grotesk 26 met het aantal in gewone grijze tekst. De bibliotheek is
   een lijst met dunne lijnen (geen kaarten); het gekozen font ligt op een zacht vlak. Per font blijven delen,
   exporteren, vergelijken, ••• en aan/uit op vaste plekken; kan iets niet (bij systeemfonts), dan staat het knopje er
   grijs. Rechts staat het gekozen font groot (`FontDetailPanel`:
   "Ag" in een vak van vaste hoogte, naam, Delen met team en Exporteren, de stijlen elk in hun eigen letter, Op deze Mac);
   bij elk font dezelfde opbouw, zodat niets verspringt. Zonder keuze staat daar Onlangs.
   Google Fonts heeft precies dezelfde indeling (`GoogleFontsPage`, `GoogleFamilyDetail`); in plaats van Fonts toevoegen
   staat er een knop naar fonts.google.com, en in het paneel Toevoegen (lime) en Google Fonts.
   Instellingen (`SettingsPage`): bovenaan drie kaarten (Sync, Versie, Deze Mac) met de stand groot en een paar knoppen;
   een kaart aanklikken opent het onderwerp. Daaronder links de onderwerpen (`TopicRow`) en rechts het paneel met
   `SettingRow`s, net als bij de fonts.
6. **Accentkleur** (`KColor.signal`) alleen voor de hoofdactie op een scherm en voor de stip van de gekozen regel.
7. **Geen eigen kleuren of maten** in de schermen: voeg ze eerst toe aan `Theme.swift` of `AppFrame.swift`, met de
   naam uit `theme.css`.
11. **Kleiner venster:** onder 1040 punten breed toont de zijbalk alleen pictogrammen (de naam staat in de tooltip).
    Is de lijst smaller dan 720 punten, dan verdwijnt het paneel rechts; een gekozen font schuift er dan als paneel
    overheen, met een sluitknop.
12. **Knoppen in een lijst staan op vaste plekken** (`FamilyRowSlots`), zodat ze in elke regel onder elkaar staan.
    Kan een knop bij een regel niet, dan blijft zijn plek leeg. Labels (bron, klant, variabel) staan op de regel
    eronder, rechts uitgelijnd, zodat ze de knoppen niet verschuiven. Het label dat in elke regel staat (de bron:
    My fonts, System; bij Google Fonts soort en licentie) staat helemaal rechts; wat er soms bij komt (Variabel,
    klant, team) schuift er links naast. Zo staat hetzelfde label in elke regel op dezelfde plek.
13. **De hoofdactie in een lijst heeft de accentkleur** (bijvoorbeeld Toevoegen bij Google Fonts), zodat die opvalt
    tussen de rustige knoppen.
14. **Een korte bevestiging is een kleine melding onderin** (een pil met een vinkje), geen groot vlak bovenin. Die
    verdwijnt na een paar seconden vanzelf; een fout blijft wat langer staan en kan met het kruisje dicht.
15. **Een schakelaar die aan staat** is donker met een lime knop (`KSwitch`). Labels bij een font (bron, klant,
    Variabel) zijn gewone tekst, geen vlakjes.
16. **Iets dat de gebruiker deed of dat binnenkwam** (toevoegen, sync, delen, uit- of aanzetten) komt in Onlangs
    (`ActivityStore.shared.record`). Een eerste sync telt niet mee.
