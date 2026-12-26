# Typesetter

Een fontmanager voor macOS die je zelf geïnstalleerde fonts gelijk houdt op al je Macs.
Installeer een font in Font Book op je Mac mini op kantoor, en hij staat even later ook op je MacBook thuis.

- **Geen account, geen server.** Typesetter gebruikt je eigen iCloud Drive (map `iCloud Drive/Typesetter`).
  Je "login" is dus gewoon de Apple ID waarmee je Mac in iCloud is ingelogd.
- **Eén venster voor alles.** Open Typesetter (Dock, Launchpad, Spotlight) voor je bibliotheek, teams, instellingen
  en prullenbak. Sluit je het venster, dan blijft Typesetter in de menubalk draaien en gaat de sync door.
- **De menubalk voor snelle dingen**: zien of alles gesynct is, een font zoeken, fonts toevoegen, iets delen met je
  team, een klant of collectie snel als zip exporteren, en **Open Typesetter**.
- **Veilig.** Een verwijderd of vervangen font staat 30 dagen in de prullenbak van Typesetter (**Prullenbak** onderaan de zijbalk), en bovendien in de Prullenmand van de Finder.

> Status: **versie 3**: persoonlijke sync tussen je eigen Macs, je Font Book-collecties, de modus "hoofd-Mac" en een of meer teambibliotheken. Zie [docs/ONTWERP.md](docs/ONTWERP.md).

## Bibliotheek: alle fonts op je Mac

Het venster van Typesetter toont **alle** fonts die op deze Mac actief zijn: je eigen fonts, teamfonts, systeemfonts
van Apple, Adobe Fonts en de rest. Bovenin zie je of alles gesynct is; de knop met de pijlen synct meteen.
In de zijbalk staan ook je **teams** (klanten beheren, fonts delen, team verlaten), **Instellingen** en de
**Prullenbak**. Bij elke familie staan knoppen om te delen met een team (eerst kies je het team, dan de klant) en om
te exporteren; onder ••• zet je *niet syncen* aan of toon je de bestanden in de Finder. Rechtsklik geeft alles bij elkaar.
Hetzelfde staat in het paneel rechts als je een font aanklikt. De groepen in de zijbalk klap je in en uit met hun
kopje; Typesetter onthoudt dat.

- Links kies je de bron (Alle, Mijn fonts, Team, Systeem, Adobe Fonts, Overig), een klant of een collectie.
- Bovenin zoek je op naam, familie of klant, filter je op soort (schreefloos, schreef, monospace, script, display,
  symbolen), typ je je eigen voorbeeldtekst en kies je de grootte.
- Klik op een font voor de details: versie, maker, ontwerper, licentie, talen, aantal tekens, variabele assen en het
  bestand. Eigen fonts en teamfonts kun je daar ook exporteren; bij Adobe Fonts opent de knop Creative Cloud.
- Systeemfonts en Adobe Fonts kun je bekijken, maar niet syncen, exporteren of verwijderen.
- **Vergelijk**: klik op + bij een font (tot 8); onderaan de lijst verschijnt een balk met *Vergelijk*: alle fonts
  onder elkaar met dezelfde tekst en grootte. Met **← Terug** (of Esc) ga je terug naar de lijst.
- **Alle tekens** (knop bij een font): alle tekens van een font, per groep (hoofdletters, kleine letters, cijfers, leestekens, symbolen,
  accenten). Klik op een teken voor de naam, de Unicode-code en een knop om het te kopiëren.
- **Aan en uit**: fonts die Typesetter beheert (je eigen fonts en teamfonts) zet je met de schakelaar per font of
  familie aan of uit, of in één keer voor een hele klant, team of collectie (knop met het aan/uit-teken naast de
  titel). Een uitgezet font gaat uit je Fonts-map naar `~/Library/Application Support/Typesetter/Uitgezet`, dus het
  verdwijnt uit je apps. Het blijft in je bibliotheek en op je andere Mac; dit geldt alleen voor deze Mac. In de
  bibliotheek kun je het nog wel bekijken (onder **Uitgezet**) en exporteren. Komt er intussen een nieuwere versie
  binnen, dan krijg je die zodra je het font weer aanzet; verwijder je het op een andere Mac, dan gaat de uitgezette
  kopie ook weg.
- **Problemen** (in de zijbalk): Typesetter zoekt dubbele fonts (ook tussen je eigen fonts, die van Apple,
  Adobe Fonts en /Library/Fonts), kapotte bestanden en verouderde Type 1-fonts, met uitleg per soort. Extra
  exemplaren in je eigen Fonts-map ruim je met één klik op: ze gaan naar de Prullenmand, het exemplaar met de
  hoogste versie blijft staan, en je andere Mac merkt er niets van.
- **Google Fonts** (in de zijbalk onder *Ontdekken*): zoek in alle Google Fonts, met een voorbeeld in het font zelf
  en je eigen voorbeeldtekst, en voeg een familie met één klik toe. Die komt in je Fonts-map en gaat mee naar je
  andere Mac. De lijst zet GitHub elke week klaar in typesetter-releases (`google-fonts.json`).
- Het venster volgt het hoofdscherm van het Kinsmen-designsysteem: een donker frame met de zijbalk, en de pagina op
  een afgerond paneel. Onderaan de zijbalk kies je licht, donker of zoals macOS. Maak je het venster kleiner, dan
  toont de zijbalk alleen pictogrammen en schuift het paneel van een font over de lijst. De ontwerpregels staan in
  [docs/DESIGN.md](docs/DESIGN.md).

## Wat er gesynct wordt

- Fonts in `~/Library/Fonts`, de map waarin Font Book standaard installeert, inclusief submappen.
- Alleen `.ttf`, `.otf`, `.ttc` en `.otc`.
- **Niet:** systeemfonts, Adobe Fonts (Creative Cloud regelt die zelf), oude formaten zoals `.dfont` en suitcases, en fonts in `/Library/Fonts`.
- Je **Font Book-collecties** met losse fonts of hele families, ook de standaardcollecties van macOS (zoals "Modern" en "Web").
  Slimme collecties en de teamcollecties "Team – …" gaan niet mee. Uitzetten kan onder **Instellingen → Font Book-collecties syncen**.

## Regels

| Situatie | Wat Typesetter doet |
| --- | --- |
| Nieuw font op een Mac | Komt op alle Macs |
| Font verwijderd op een Mac | Verdwijnt op alle Macs en gaat 30 dagen naar de prullenbak |
| Twee versies van hetzelfde font | Het hoogste versienummer wint; de oude versie gaat naar de prullenbak |
| "Niet syncen" aangezet | Font blijft alleen op deze Mac en Typesetter laat het verder met rust |
| Allereerste sync op een Mac | Je ziet eerst een overzicht en klikt zelf op **Start sync** |

Typesetter herkent een font aan zijn interne PostScript-naam, niet aan de bestandsnaam.

Bij collecties wint de laatste wijziging: een collectie die je op de ene Mac aanpast of verwijdert, wordt op de andere Mac ook aangepast of verwijderd.
Hebben twee Macs de eerste keer een collectie met dezelfde naam, dan worden ze samengevoegd.

## Hoofd-Mac

Standaard voegt Typesetter samen: alle Macs zijn gelijk. Wil je dat één Mac bepaalt, kies dan op die Mac
**Instellingen → Sync-modus → Maak hoofd-Mac…**. Dat geldt dan voor al je Macs.

| Situatie | Wat Typesetter doet |
| --- | --- |
| Font of collectie nieuw, gewijzigd of weg op de hoofd-Mac | Gebeurt ook op de andere Macs |
| Font of collectie weggegooid op een andere Mac | Komt terug |
| Extra font geïnstalleerd op een andere Mac | Blijft staan als **alleen lokaal** en gaat niet naar de hoofd-Mac. Met **Opschonen…** onder **Fonts** haal je die fonts weg (naar de Prullenmand) |
| Teamfonts | Blijven gewoon van het team; de hoofd-Mac gaat alleen over je persoonlijke fonts |
| Gegevens van de hoofd-Mac nog niet binnen | Er verandert niets aan je persoonlijke fonts tot ze er zijn |

Terug naar samenvoegen: **Instellingen → Sync-modus → Samenvoegen…**. Fonts die "alleen lokaal" waren, gaan dan alsnog naar je andere Macs.

## Exporteren

Wil je fonts naar iemand sturen? Rechtsklik in het venster op een familie, of klik op een font en gebruik het
deel-knopje (↑) in het paneel rechts, en kies **Exporteer…** (naar een map) of **Exporteer als zip…**.
Een collectie exporteer je onder **Instellingen → Collecties**; een klant of collectie als zip kan ook snel via de
menubalk (**Snel exporteren**).

In de lijst staat de naam van elk font in dat font zelf, zodat je ziet hoe het eruitziet. Heeft een font niet alle
letters van zijn naam (bijvoorbeeld een symboolfont), dan zie je de gewone letter. Uitzetten kan onder
**Instellingen → Namen tonen in het font zelf**.

Met het knopje met de twee poppetjes (in het paneel rechts) deel je een familie met een team, of haal je hem eruit.

Je krijgt de originele bestanden met hun eigen namen. Een familie of collectie komt in een map met die naam.
Systeemfonts van macOS (bijvoorbeeld in de collectie "Modern") gaan niet mee; Typesetter zegt welke zijn overgeslagen.
Let op de licentie van de fonts als je ze doorstuurt.

## Teambibliotheek

Een teambibliotheek is een gedeelde map in iCloud Drive. Fonts die erin staan, komen bij iedereen in het team.

**Een team maken**

1. Kies in de zijbalk van Typesetter **Team toevoegen** en dan **Kies teammap…**, maak een nieuwe map (bijvoorbeeld `iCloud Drive/Typesetter/Studio`) en geef het team een naam.
   Elke submap van de Typesetter-map kan, behalve `Fonts` en `Devices`.
2. Deel die map in de Finder: rechtsklik → **Deel**. Nodig je collega's uit en kies of ze mogen wijzigen of alleen kijken.

**Lid worden:** accepteer de uitnodiging, installeer Typesetter en kies via **Team toevoegen** dezelfde map.

**Meer teams:** kies in de zijbalk **Nog een team**. Elk team staat in de zijbalk onder **Teams**.

**Fonts delen:** klik op het vak op de pagina van het team en kies fonts (of sleep ze erin), rechtsklik op een familie
en kies **Deel met …**, of gebruik **Delen met je team…** in de menubalk.

**Klantmappen:** zet de fonts van een klant bij elkaar in een map.

- Maak een klant via **Team → ··· → Nieuwe klant…**, of kies bij het delen **Deel met … → Nieuwe klant…**.
- Fonts toevoegen aan een klant: **··· bij de klant → Voeg fonts toe…**. Bij een nieuwe klant opent dat venster
  meteen. Slepen op een klantmap kan ook, als het Typesetter-venster open blijft.
- Met het mapje in een fontregel zet je een font of familie bij een (andere) klant, of haal je hem uit de klantmap.
- Zoek op klantnaam: je ziet dan alle fonts van die klant. In de bibliotheek kun je ook op klantnaam zoeken.
- Per klant kun je in één keer exporteren, syncen aan of uit zetten (alleen op jouw Mac), hernoemen, of de klant uit het
  team halen.
- Klantmappen bestaan alleen in Typesetter: in de iCloud-map staan de fonts gewoon in `Fonts/`. Een nieuwe klant
  zonder fonts zie je alleen op je eigen Mac, tot je er fonts in zet; hij blijft bewaard, ook na een update.
- Iedereen in het team heeft Typesetter 0.5 of nieuwer nodig om de klantmappen te zien.

**Regels:**

| Situatie | Wat Typesetter doet |
| --- | --- |
| Font gedeeld met het team | Komt bij alle teamleden; in Font Book in de collectie "Team – <naam>" |
| Teammap hernoemd | Typesetter vindt hem vanzelf terug als hij op dezelfde plek staat; anders: **Team → ··· → Kies map opnieuw…** |
| Font bij een klant gezet | Bij iedereen in het team staat het font in die klantmap; de laatste wijziging telt. Een nieuwe versie van het font blijft bij dezelfde klant |
| Font uit het team gehaald | Verdwijnt bij alle teamleden, behalve bij wie het zelf geïnstalleerd heeft. Het font staat 30 dagen in de prullenbak |
| Teamfont verwijderd in Font Book | Komt terug. Wil je hem op jouw Mac niet, zet dan **Niet syncen** aan |
| Teamfont op je eigen Macs | Teamfonts gaan niet naar je persoonlijke bibliotheek; elke Mac kiest zelf of hij lid is |
| Alleen-kijken-rechten | Je krijgt alle teamfonts, maar kunt niets toevoegen of weghalen |
| Team verlaten | Fonts die je alleen via het team had, gaan van je Mac af; je eigen fonts blijven |

Let op: wat je met collega's deelt, valt onder de licentie van de fonts.

## Updates

Typesetter zoekt zelf naar nieuwe versies (bij het opstarten en elke zes uur; uit te zetten onder
**Instellingen → Updates**). Is er een nieuwe versie, dan staat bovenin **Installeer en herstart**: de app downloadt de
nieuwe versie, vervangt zichzelf en start opnieuw. Dat werkt als Typesetter in de map Apps staat.

De downloads staan in de openbare repository
[kinsmencollective/typesetter-releases](https://github.com/kinsmencollective/typesetter-releases); de broncode blijft
privé. Vaste downloadlink voor de nieuwste versie (ook handig voor collega's):
https://github.com/kinsmencollective/typesetter-releases/raw/main/Typesetter.zip

Een nieuwe versie publiceren: na een geslaagde release op `main`,
`scripts/publish-public.sh <tag> "<notities>"` (zet `Typesetter.zip` en `latest.json` in de openbare repository).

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
3. Het venster *Eerste sync* laat zien wat er gaat gebeuren. Wil je bepaalde fonts niet syncen, bijvoorbeeld trialversies? Kies dan eerst **Later** en zet ze op *niet syncen* in het venster van Typesetter (••• bij de familie). Klik daarna op **Start sync**.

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
Sources/Typesetter/       de app: venster en menubalk (SwiftUI)
Tests/TypesetterCoreTests/
scripts/build-app.sh      bouwt en ondertekent Typesetter.app
```

## Problemen oplossen

Typesetter houdt een logboek bij in `~/Library/Logs/Typesetter.log` (**Instellingen → Logboek → Toon in Finder**).
Daarin staat per ronde wat er gebeurde en hoe lang elke stap duurde.

Blijft Typesetter lang op "Bezig met syncen" staan, dan wacht hij meestal op iCloud: fonts die je andere Mac net heeft
toegevoegd, moeten eerst helemaal geüpload en hier gedownload zijn. Sinds 0.3.1 slaat Typesetter zulke bestanden
over en probeert hij het de volgende ronde opnieuw, in plaats van erop te wachten.

- **"iCloud Drive staat niet aan op deze Mac"**: zet iCloud Drive aan in Systeeminstellingen → [je naam] → iCloud, en klik in Typesetter op *Opnieuw proberen*.
- **Een font blijft "onderweg"**: iCloud heeft het bestand nog niet op deze Mac gezet. Dat lost zich vanzelf op.
- **Alles opnieuw beginnen op één Mac**: stop Typesetter en verwijder `~/Library/Application Support/Typesetter`. Bij de volgende start krijg je weer het overzicht van de eerste sync. Je fonts blijven staan.
