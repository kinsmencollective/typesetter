# Typesetter

Een menubalk-app voor macOS die je zelf geïnstalleerde fonts gelijk houdt op al je Macs.
Installeer een font in Font Book op je Mac mini op kantoor, en hij staat even later ook op je MacBook thuis.

- **Geen account, geen server.** Typesetter gebruikt je eigen iCloud Drive (map `iCloud Drive/Typesetter`).
  Je "login" is dus gewoon de Apple ID waarmee je Mac in iCloud is ingelogd.
- **Font Book blijft je fontprogramma.** Typesetter werkt op de achtergrond, in de menubalk.
- **Veilig.** Een verwijderd of vervangen font staat 30 dagen in de prullenbak van Typesetter, en bovendien in de Prullenmand van de Finder.

> Status: **versie 1**, de persoonlijke sync tussen je eigen Macs. De teambibliotheek, het syncen van collecties en de modus "hoofd-Mac" volgen. Zie [docs/ONTWERP.md](docs/ONTWERP.md).

## Wat er gesynct wordt

- Fonts in `~/Library/Fonts`, de map waarin Font Book standaard installeert, inclusief submappen.
- Alleen `.ttf`, `.otf`, `.ttc` en `.otc`.
- **Niet:** systeemfonts, Adobe Fonts (Creative Cloud regelt die zelf), oude formaten zoals `.dfont` en suitcases, en fonts in `/Library/Fonts`.

## Regels

| Situatie | Wat Typesetter doet |
| --- | --- |
| Nieuw font op een Mac | Komt op alle Macs |
| Font verwijderd op een Mac | Verdwijnt op alle Macs en gaat 30 dagen naar de prullenbak |
| Twee versies van hetzelfde font | Het hoogste versienummer wint; de oude versie gaat naar de prullenbak |
| "Niet syncen" aangezet | Font blijft alleen op deze Mac en Typesetter laat het verder met rust |
| Allereerste sync op een Mac | Je ziet eerst een overzicht en klikt zelf op **Start sync** |

Typesetter herkent een font aan zijn interne PostScript-naam, niet aan de bestandsnaam.

## Installeren (zonder Xcode)

Elke versie wordt automatisch gebouwd en getest op een Mac van GitHub, en komt daarna onder
[Releases](https://github.com/kinsmencollective/typesetter/releases/latest).

1. Download `Typesetter-….zip` onder **Assets** en dubbelklik erop.
2. Sleep **Typesetter** naar de map **Programma's**.
3. Open Typesetter. macOS blokkeert hem de eerste keer, omdat hij niet bij Apple is aangemeld.
   Ga dan naar **Systeeminstellingen → Privacy en beveiliging**, scroll naar beneden en klik bij Typesetter op **Toch openen**.
4. Sta toegang tot **iCloud Drive** toe, en meldingen als je die wilt.
5. Bekijk het overzicht van de eerste sync en klik op **Start sync**.

Doe dit op elke Mac. Bij een nieuwe versie herhaal je stap 1 tot en met 3.

## Zelf bouwen met Xcode

Je hebt Xcode nodig (gratis). Een Apple Developer-account is niet nodig.

```bash
git clone https://github.com/kinsmencollective/typesetter.git
```

```bash
cd typesetter
```

```bash
scripts/build-app.sh --install
```

Dit bouwt `Typesetter.app` (voor Apple Silicon én Intel), zet hem in `/Applications` en start hem.
Het icoon verschijnt rechtsboven in de menubalk. Doe dit op elke Mac.

**Bij de eerste start:**

1. macOS vraagt of Typesetter bij je bestanden in iCloud Drive mag. Klik op **Sta toe**.
2. Je krijgt een melding-verzoek. Sta het toe als je meldingen wilt.
3. Het venster *Eerste sync* laat zien wat er gaat gebeuren. Wil je bepaalde fonts niet syncen, bijvoorbeeld trialversies? Zet ze dan eerst uit in het menubalk-menu onder **Fonts**. Klik daarna op **Start sync**.

Typesetter zet zichzelf aan bij het inloggen. Dat kun je uitzetten onder **Instellingen**.

> Tip: begin op de Mac met de meeste fonts en wacht tot iCloud alles geüpload heeft voordat je de tweede Mac aansluit.
> Bij de eerste upload van honderden fonts kan dat even duren.

### Bijwerken

```bash
git pull && scripts/build-app.sh --install
```

Omdat de app niet met een Developer-account is ondertekend, kan macOS na een update opnieuw om toestemming voor iCloud Drive vragen.

### Op de Mac van een collega (later, voor de teambibliotheek)

Stuur `build/Typesetter.app` door, bijvoorbeeld als zip. Omdat de app niet bij Apple is aangemeld (genotariseerd), geeft macOS de eerste keer een waarschuwing:

1. Open de app één keer. macOS blokkeert hem.
2. Ga naar **Systeeminstellingen → Privacy en beveiliging**, scroll naar beneden en klik bij Typesetter op **Toch openen**.
3. Bevestig met je wachtwoord. Daarna start hij gewoon.

Na elke nieuwe versie moet dit opnieuw.

## Ontwikkelen

- Open de map in Xcode (**File → Open…** en kies de map `typesetter`). Xcode leest `Package.swift`.
- Het schema **Typesetter** start de app direct vanuit Xcode. Meldingen en "Starten bij inloggen" werken dan niet, want daarvoor moet het een echte `.app` zijn. Gebruik daarvoor `scripts/build-app.sh`.
- Tests draaien met **⌘U** in Xcode, of `swift test` in de Terminal.

```
Sources/TypesetterCore/   alle sync-logica (zonder AppKit/SwiftUI, volledig getest)
  FontParser.swift        leest PostScript-naam en versie uit fontbestanden
  Resolver.swift          de regels: welke versie wint
  LibraryStore.swift      de iCloud-map
  SyncEngine.swift        één sync-ronde
Sources/Typesetter/       de menubalk-app (SwiftUI)
Tests/TypesetterCoreTests/
scripts/build-app.sh      bouwt en ondertekent Typesetter.app
```

## Problemen oplossen

- **"iCloud Drive staat niet aan op deze Mac"**: zet iCloud Drive aan in Systeeminstellingen → [je naam] → iCloud, en klik in Typesetter op *Opnieuw proberen*.
- **Een font blijft "onderweg"**: iCloud heeft het bestand nog niet op deze Mac gezet. Dat lost zich vanzelf op.
- **Alles opnieuw beginnen op één Mac**: stop Typesetter en verwijder `~/Library/Application Support/Typesetter`. Bij de volgende start krijg je weer het overzicht van de eerste sync. Je fonts blijven staan.
