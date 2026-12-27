# Ontwerpregels voor Typesetter

Typesetter heeft sinds 0.18 een eigen look ("rustig licht", richting B): een warm lichtgrijze achtergrond
(#E6E4DE), witte afgeronde kaarten, grijze pillen en één felle lime (#C6F432). Het logo blijft het app-icoon (zwart
vlak, "Aa" in Space Grotesk 700, lime stip) met "Typesetter" in Space Grotesk 700. Space Grotesk voor titels en
getallen, Inter voor de rest. De bouwstenen (knoppen, menu's) komen nog uit het Kinsmen-designsysteem.
De vertaling naar SwiftUI staat in `Sources/Typesetter/Theme.swift` (kleuren, letters, knoppen, menu's),
`Sources/Typesetter/AppFrame.swift` (het hoofdscherm) en `Sources/Typesetter/ActivityPanel.swift` (overzicht en
Activiteit). Gebruik in de schermen alleen wat daar staat.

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
3. **Het hoofdscherm is `AppFrameView`**: geen zijbalk. Bovenin (`TopBar`) het logo en de hoofdonderdelen als pillen
   (`NavPill`: gekozen wit met een zachte schaduw, anders grijs `KColor.pill`), rechts Instellingen als pictogram.
   Bij weinig plek valt eerst de naam naast het logo weg, daarna de tekst in de pillen.
4. **Daaronder `SubBar`**: de onderdelen van het gekozen hoofdonderdeel als `SubPill` (gekozen inkt, anders wit, met
   aantal), rechts zoeken en de sync-status. Licht/donker staat in Instellingen.
5. **Een pagina** begint met een titel in Space Grotesk 28. Lijsten zijn losse witte kaarten (hoeken 24, 8 punten
   ertussen), niet één kaart met lijnen. Bij Alle fonts en Mijn fonts staat bovenaan het overzicht
   (`LibraryOverview`): deze Mac en een vlak per soort, groot naar klein, het grootste in lime. Rechts staat
   Activiteit (`ActivityPanel`) zolang er geen font gekozen is.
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
15. **Een schakelaar die aan staat** is donker met een lime knop (`KSwitch`).
16. **Iets dat de gebruiker deed of dat binnenkwam** (toevoegen, sync, delen, uit- of aanzetten) komt in Activiteit
    (`ActivityStore.shared.record`). Een eerste sync telt niet mee.
