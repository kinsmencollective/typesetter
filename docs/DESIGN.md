# Ontwerpregels voor Typesetter

Typesetter volgt het Kinsmen-designsysteem (`kinsmencollective/kinsmen-ui`, thema "Signal"). De vertaling naar
SwiftUI staat in `Sources/Typesetter/Theme.swift` (kleuren, letters, knoppen, menu's) en
`Sources/Typesetter/AppFrame.swift` (het hoofdscherm). Gebruik in de schermen alleen wat daar staat.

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
3. **Het hoofdscherm is `AppFrameView`**, zoals `app-frame.tsx`: een donker frame met de zijbalk, en de pagina op
   een paneel (hoeken 28). Het frame is in licht en donker gelijk. Uitzondering voor Typesetter: geen lichte rand
   (backdrop) om het frame; het zwart loopt tot de rand van het venster.
4. **De zijbalk** bestaat uit inklapbare groepen (`NavSection`, onthouden per groep) met `SidebarItem`-regels:
   gekozen is een lichter vlak, vette tekst en een stip in de accentkleur. Onderaan staan Instellingen,
   Prullenbak en licht/donker (`FrameThemeSwitch`).
5. **Een pagina** begint met een titel in Space Grotesk 28 (zoals `PageHeader`). Boven elke pagina staat de
   `PageBar` met zoeken en de sync-status.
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
