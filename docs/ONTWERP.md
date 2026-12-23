# Ontwerp

Dit zijn de afspraken uit de ontwerpsessie, plus de technische uitwerking. Nieuwe keuzes worden hier bijgeschreven.

## Uitgangspunten

| Onderwerp | Besluit |
| --- | --- |
| Doelgroep | Eerst jijzelf (MacBook en Mac mini), daarna je team |
| Login | Geen eigen inlogscherm. Je Apple ID via iCloud is de login |
| Opslag | Een gewone iCloud Drive-map. Geen server, geen CloudKit, geen Developer-account |
| Wat synct | Alleen zelf geïnstalleerde TTF, OTF, TTC en OTC in `~/Library/Fonts` |
| Niet | Systeemfonts, Adobe Fonts, `.dfont` en suitcases, `/Library/Fonts`, aan/uit-status in Font Book |
| Sync-modus | Standaard **samenvoegen** (alles overal). Optioneel: **hoofd-Mac** (versie 3) |
| Verwijderen | Geldt op alle Macs. Het font gaat 30 dagen naar de prullenbak |
| Versieconflict | Herkennen op PostScript-naam. Het hoogste versienummer wint; de oude versie gaat naar de prullenbak |
| Uitsluiten | Schakelaar "Niet syncen" per font, per Mac |
| Wanneer | Automatisch: bij een wijziging, elke 5 minuten en na het ontwaken. Ook te pauzeren, plus de knop "Sync nu". Starten bij inloggen |
| Eerste sync | Eerst een overzicht; er gebeurt pas iets na akkoord |
| Meldingen | Eén samenvatting per ronde (uit te zetten). Fouten worden altijd gemeld, dezelfde fout maar één keer |
| Vorm | Menubalk-app in Swift en SwiftUI, macOS 14+. Font Book blijft het programma om fonts te bekijken |
| Taal | Nederlands en Engels; volgt de taal van macOS |
| Bundle-ID | `nl.kinsmen.typesetter` |
| Verspreiden | Ad-hoc ondertekend. Collega's openen hem via "Toch openen" (later eventueel een Developer-account) |

## Volgorde van bouwen

1. **Versie 1 (klaar):** persoonlijke sync tussen je eigen Macs (samenvoegen), prullenbak, conflictafhandeling op versie, overzicht bij de eerste sync, "Niet syncen". In 0.1.1 kwam de fontlijst per familie erbij.
2. **Versie 2 (klaar, 0.2.0):** teambibliotheek. Een gedeelde iCloud Drive-map die je zelf kiest met "Kies teammap", de knop "Deel met team" plus slepen naar het menubalkicoon, rechten via iCloud-delen, en een automatische Font Book-collectie "Team – …". Haal je een font uit het team, dan verdwijnt hij bij iedereen, behalve bij wie hem ook persoonlijk heeft.
3. **Versie 3 (klaar, 0.3.0):** eigen Font Book-collecties syncen (via `NSFontCollection`), de modus "hoofd-Mac" (extra fonts op een volgende Mac blijven staan als "alleen lokaal", met een knop "Opschonen"), en meerdere teambibliotheken.

## Teambibliotheek (versie 2)

### Keuzes die tijdens het bouwen zijn gemaakt

| Vraag | Keuze |
| --- | --- |
| Slepen naar het menubalkicoon | Kan niet met de menubalk-bouwsteen van macOS. In plaats daarvan sleep je naar het vak in het tabblad **Team** |
| Teamfont verwijderd in Font Book | Komt terug, want het team bepaalt. Wil je hem niet op deze Mac, zet dan **Niet syncen** aan |
| Teamfonts en je persoonlijke bibliotheek | Een font dat Typesetter uit een team installeert, wordt geen persoonlijk font. Een font dat je zelf installeert is altijd persoonlijk, ook als het team precies hetzelfde bestand heeft |
| Lidmaatschap per Mac | Elke Mac kiest zelf of hij lid is. Lid zijn op je MacBook zet het team niet automatisch op je Mac mini |
| Team verlaten | Fonts die deze Mac alleen via dat team had, gaan naar de Prullenmand. Fonts die je zelf had, blijven |
| Teammap onbereikbaar | Teamfonts blijven staan, er verandert niets, en ze worden ook geen persoonlijke fonts. Typesetter meldt het probleem |
| Versies tussen team en persoonlijk | Ook hier wint het hoogste versienummer. Je persoonlijke bibliotheek krijgt de nieuwere versie dan ook |
| Rechten | Via iCloud-delen. Typesetter test of het in de teammap mag schrijven; zo niet, dan kun je alleen kijken |
| Aantal teams | Meerdere teams; in versie 3 kwam de keuze tussen teams in het tabblad Team erbij |

### Teammap

Dezelfde opbouw als de persoonlijke bibliotheek, plus `team.json` (team-ID en naam):

```
Studio Team/        (gedeeld via iCloud Drive)
  team.json
  Fonts/
  Devices/<id>.json   alleen leden met schrijfrechten hebben hier een bestand
```

Een lid met schrijfrechten schrijft alleen naar zijn eigen manifest als hij iets deelt, weghaalt of terugzet. Voor de rest leest Typesetter alleen.
Per Mac houdt `state.json` bij welke fonts Typesetter uit welk team heeft geïnstalleerd (`teamKeys`).

## Versie 3: collecties en hoofd-Mac

### Keuzes die tijdens het bouwen zijn gemaakt

| Vraag | Keuze |
| --- | --- |
| Welke collecties | Alle collecties in `~/Library/FontCollections` met losse fonts (PostScript-naam), hele families of familie + stijl. Ook de standaardcollecties van macOS ("Fun", "Modern", "PDF", "Traditional", "Web"). Niet: slimme collecties, lege collecties, "Team – …" en `com.apple.…` |
| Conflicten bij collecties | De laatste wijziging wint. Bij de eerste keer worden collecties met dezelfde naam samengevoegd, zodat er niets verloren gaat |
| Collecties niet te lezen | Dan slaat de ronde collecties over; ze gelden niet als verwijderd |
| Wie kiest de hoofd-Mac | Elke Mac kan zichzelf hoofd-Mac maken of terug naar samenvoegen. De laatste keuze geldt voor alle Macs; die staat in elk manifest (`mode`) |
| Weggooien op een volgende Mac | Komt terug: de hoofd-Mac bepaalt |
| Extra fonts op een volgende Mac | Blijven staan als "alleen lokaal". **Opschonen…** gooit alleen fonts weg die de hoofd-Mac niet heeft en die niet uit een team komen, en vraagt eerst om bevestiging |
| Hoofd-Mac nog niet binnen | Een volgende Mac verandert dan niets aan persoonlijke fonts en collecties, en "Opschonen" weigert |
| Teams en hoofd-Mac | Staan los van elkaar: teamfonts komen altijd van het team |

### In de manifesten

Elk manifest heeft er twee optionele velden bij, zodat oudere versies ze gewoon overslaan:

- `collections`: per naam de leden (`name:<PostScript>`, `family:<familie>`, `face:<familie>\t<stijl>`), `present`, `changedAt` en `changedBy`.
- `mode`: `merge` of `primary`, met de ID en naam van de hoofd-Mac en wanneer dat gekozen is.

Een volgende Mac neemt in zijn eigen manifest alleen de fonts en collecties van de hoofd-Mac over. Gaat hij terug naar samenvoegen,
dan ziet hij zijn "alleen lokaal"-fonts als nieuw en deelt hij ze alsnog.

## Versie 0.5: klantmappen in een team

- **Eén team, klant als label.** Een klant is het veld `client` op een record in het teammanifest, geen echte map op
  schijf. Zo blijft de opslag (`Fonts/<hash>-<naam>`) gelijk en reist de klant mee met de gewone sync-regels.
- **Klant wijzigen** schrijft een kopie van de winnende record met een nieuwe `changedAt`; gelijke versie, dus de
  laatste wijziging wint. Er wordt niets opnieuw geïnstalleerd, want de hash is gelijk.
- **Delen zonder klant** (bijv. een nieuwe versie) neemt de klant over van wat het team al had.
- **Lege klant** bestaat alleen in de app (in het geheugen) tot er fonts in staan.
- **Syncen aan/uit per klant** zet `Niet syncen` voor al zijn fonts, alleen op deze Mac.
- **Teammap hernoemd:** staat er naast de oude plek een map met `team.json` van hetzelfde team, dan wordt die vanzelf
  gebruikt. Anders: **Kies map opnieuw…** (`relocateTeam`), dat een map van een ander team weigert.

## Vormgeving

De app volgt het Kinsmen-designsysteem (`kinsmencollective/kinsmen-ui`, thema "Signal"). Dat pakket is voor
web-apps; `Sources/Typesetter/Theme.swift` is de vertaling naar SwiftUI:

- **Kleuren:** de tokens uit `theme.css` (licht en donker): beige pagina, witte kaarten met een lijn, inkt voor tekst,
  de accentkleur alleen voor de hoofdactie ("Start sync", "Kies teammap…").
- **Lettertypes:** Inter voor tekst, Space Grotesk voor titels vanaf 18 px, met de tekstschaal uit `docs/tekst.md`.
  De bestanden zitten in de app (`Resources/Fonts`, OFL-licentie) en worden alleen door Typesetter zelf gebruikt:
  ze komen niet in `~/Library/Fonts` en worden dus ook niet gesynct.
- **Knoppen:** pillen van 32 px (in lijsten en kaarten) of 40 px (dialogen), zonder schaduw; hover en indrukken
  veranderen alleen de kleur (`docs/knoppen.md`).
- **Schakelaars en tabbladen:** aan/gekozen is inkt; de tabbladen zijn een segmentgroep met een schuivende pil.

- **App-icoon:** "Aa." in beige op inkt, met een lime punt. `Resources/AppIcon.png` (1024 px) is het origineel;
  `Resources/AppIcon.svg` is de bron (tekst in Space Grotesk Bold). `scripts/build-app.sh` maakt er `AppIcon.icns` van.

Systeemdialogen (bevestigen, map kiezen) en het rechtsklikmenu blijven van macOS zelf.

## Hoe de sync werkt

### De iCloud-map

```
iCloud Drive/Typesetter/
  Fonts/
    3f9a1c…e2-Aeonik-Bold.otf     inhoud-hash (16 tekens) + oorspronkelijke bestandsnaam
  Devices/
    <device-id>.json              wat die Mac weet; elke Mac schrijft alléén zijn eigen bestand
  LEESMIJ.txt
```

Twee Macs schrijven dus nooit naar hetzelfde bestand. Daardoor ontstaan er geen iCloud-conflicten.
Fontbestanden zijn naar hun inhoud genoemd: hetzelfde font van twee Macs is hetzelfde bestand.

### Per Mac

`~/Library/Application Support/Typesetter/` bevat:

- `state.json`: wat deze Mac per font heeft afgesproken, de lokale paden, de uitgesloten fonts en de eigen prullenbak-items.
- `device-id`: een vaste ID voor deze Mac.

### Eén sync-ronde (`SyncEngine.run`)

1. **Lokale wijzigingen.** Typesetter leest `~/Library/Fonts` en vergelijkt dat met `state.json`.
   - Een nieuw of ander bestand wordt een record "aanwezig" met tijdstip *nu*. Bij de allereerste sync telt de installatiedatum van het bestand, zodat een oud font een eerdere verwijdering op een andere Mac niet ongedaan maakt.
   - Een verdwenen font wordt een record "verwijderd" (tombstone), plus een prullenbak-item.
2. **De andere Macs.** Typesetter leest `Devices/*.json`.
3. **Per font de winnaar** (`Resolver`):
   - De laatste verwijdering geldt voor alles wat vóór die verwijdering geïnstalleerd was.
   - Van wat daarna nog geïnstalleerd is, wint het hoogste versienummer. Daarna de laatste wijziging, en daarna de hash, zodat elke Mac hetzelfde kiest.
4. **Deze Mac aanpassen.** De winnaar wordt geïnstalleerd, vervangen of verwijderd. Lokale bestanden gaan naar de Prullenmand van de Finder. Ontbreekt de winnaar in `Fonts/` terwijl deze Mac hem heeft, dan uploadt Typesetter hem (dat herstelt zichzelf).
5. **Opslaan.** `state.json` wordt bijgewerkt. Het eigen manifest wordt alleen geschreven als de inhoud veranderd is; zo ontstaat er geen sync-lus via iCloud.
6. **Opruimen.** Een bestand in `Fonts/` waar geen enkele Mac nog naar verwijst (ook niet vanuit een prullenbak-item jonger dan 30 dagen) wordt opgeruimd, maar pas als het ouder is dan 24 uur.

### Vangnetten

- Een fontbestand dat even niet te lezen is (bijvoorbeeld half gekopieerd) geldt **niet** als verwijderd.
- Lijkt `~/Library/Fonts` ineens leeg terwijl er minstens 5 fonts gesynct waren, dan stopt de ronde met een foutmelding in plaats van alles overal te verwijderen.
- Een bestand uit iCloud wordt pas geïnstalleerd als de hash klopt. Een half gedownload bestand komt dus nooit in je Fonts-map.
- Nieuwe bestanden worden eerst als verborgen tijdelijk bestand geschreven en daarna in één keer hernoemd.
- Staan er twee bestanden van hetzelfde font, dan geldt de hoogste versie, en bij verwijderen gaan ze allebei weg.

### Bekende beperkingen

- De klokken van je Macs moeten ongeveer gelijk lopen; dat regelt macOS normaal zelf.
- Een bewust oudere versie terugzetten kan niet, want de nieuwste wint altijd. Het oude bestand is wel via de prullenbak te vinden ("Toon").
- Slimme collecties gaan niet mee; die kun je op elke Mac zelf maken.
- Font Book merkt nieuwe bestanden in `~/Library/Fonts` vanzelf op. Programma's die al open staan, zoals de Adobe-apps, moeten soms opnieuw starten voordat ze een nieuw font zien.

## Licenties

De meeste desktoplicenties staan een paar computers van dezelfde gebruiker toe. Voor de teambibliotheek (versie 2) geldt: wat je met collega's deelt, valt onder de licentie van de fonts, en dat blijft jullie eigen verantwoordelijkheid.
