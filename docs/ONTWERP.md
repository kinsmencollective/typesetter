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
| Sync-modus | Standaard **samenvoegen** (alles overal). Optioneel later: **hoofd-Mac** |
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
3. **Versie 3:** eigen Font Book-collecties syncen (via `NSFontCollection`), de modus "hoofd-Mac" (extra fonts op een volgende Mac blijven staan als "alleen lokaal", met een knop "Opschonen"), en meerdere teambibliotheken.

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
| Aantal teams | De app toont nu één team; de opbouw ondersteunt er meer |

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
- Font Book merkt nieuwe bestanden in `~/Library/Fonts` vanzelf op. Programma's die al open staan, zoals de Adobe-apps, moeten soms opnieuw starten voordat ze een nieuw font zien.

## Licenties

De meeste desktoplicenties staan een paar computers van dezelfde gebruiker toe. Voor de teambibliotheek (versie 2) geldt: wat je met collega's deelt, valt onder de licentie van de fonts, en dat blijft jullie eigen verantwoordelijkheid.
