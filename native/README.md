# Bandje — native iOS + macOS

Een gedeelde SwiftUI-app (iOS/iPadOS 17+, macOS 14+), zonder webview of externe Swift-packages. Imports en downloads draaien op de bestaande Python/n8n/slskd/Railway-backend. Standaardserver: `https://dj.reinout.dance`.

## Bouwen via de terminal

Vereist een volledige Xcode-installatie met SDK's; de Xcode-interface hoeft niet open. Build-output staat in de genegeerde map `native/build/`.

```sh
# macOS, lokaal ad-hoc ondertekend
xcodebuild -project native/DiscSituation.xcodeproj -scheme DiscSituation \
  -destination 'platform=macOS' -derivedDataPath native/build/mac \
  CODE_SIGN_IDENTITY=- build
open native/build/mac/Build/Products/Debug/Bandje.app

# iOS Simulator
xcodebuild -project native/DiscSituation.xcodeproj -scheme DiscSituation \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath native/build/ios \
  CODE_SIGNING_ALLOWED=NO build

# Fysiek iOS-device: controleert compilatie, NIET installeerbaar zonder signing
xcodebuild -project native/DiscSituation.xcodeproj -scheme DiscSituation \
  -destination 'generic/platform=iOS' -derivedDataPath native/build/device \
  CODE_SIGNING_ALLOWED=NO build
```

Een simulator starten/installeren kan met `xcrun simctl list devices available`, `xcrun simctl boot <UUID>`, `xcrun simctl install <UUID> native/build/ios/Build/Products/Debug-iphonesimulator/Bandje.app` en `xcrun simctl launch <UUID> dance.reinout.discsituation`.

De zichtbare naam en het buildproduct zijn **Bandje**; de App Store Connect-naam is **Bandje | Muziek manager**. De project-/schemanaam `DiscSituation`, bundle-ID, Keychain-service en bestaande server-URL blijven bewust behouden om signing, logins en integraties niet te verbreken. Het gedeelde cassette-icoon staat in `branding/bandje.svg`; `python3 branding/generate_icons.py` genereert de app-, login- en website-iconen opnieuw met de bestaande lokale Pillow/Playwright-tooling (geen runtime-dependencies).

Een unsigned build is geen installeerbare IPA. Voor distributie bevat dit project een app-icon en `native/ExportOptions.plist` voor het gekozen Apple Developer-team **Savvy.codes (`RSBZ44PQAS`)**. Certificaten, accountgegevens en provisioningprofielen worden niet meegeleverd.

## TestFlight via de terminal

Een betaald Developer-lidmaatschap en een aangemeld Apple-account in Xcode met distributierechten zijn vereist. Maak eenmalig in [App Store Connect](https://appstoreconnect.apple.com/apps) onder **Savvy.codes** een iOS-app aan met naam **Bandje | Muziek manager**, bundle-ID **`dance.reinout.discsituation`**, primaire taal **English (U.S.)** en een unieke SKU, bijvoorbeeld **`bandje-ios`**. Als de bundle-ID niet selecteerbaar is, controleer eerst team en accountrechten; wijzig niet zomaar de bundle-ID van de build.

```sh
xcodebuild -project native/DiscSituation.xcodeproj -scheme DiscSituation \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath native/build/Bandje.xcarchive \
  DEVELOPMENT_TEAM=RSBZ44PQAS -allowProvisioningUpdates archive

# Optioneel: lokale App Store-distributie-IPA exporteren
xcodebuild -exportArchive -archivePath native/build/Bandje.xcarchive \
  -exportOptionsPlist native/ExportOptions.plist \
  -exportPath native/build/bandje-testflight -allowProvisioningUpdates

# Uploadconfiguratie genereren en naar App Store Connect uploaden
plutil -replace destination -string upload -o native/build/UploadOptions.plist \
  native/ExportOptions.plist
xcodebuild -exportArchive -archivePath native/build/Bandje.xcarchive \
  -exportOptionsPlist native/build/UploadOptions.plist \
  -exportPath native/build/bandje-upload -allowProvisioningUpdates
```

Na succesvolle upload en verwerking door Apple: open de app in App Store Connect → TestFlight, voeg de build toe aan een interne testgroep en voeg je eigen App Store Connect-gebruiker toe als tester. Installeer TestFlight op je iPhone en accepteer de uitnodiging. Externe testers hebben doorgaans eerst Beta App Review nodig.

Status op 28 november 2026: Bandje versie 1.0, build 4, succesvol ondertekend en naar App Store Connect geüpload, inclusief de iPhone-verbeteringen, volledige mapverwijdering en lang-indrukken-verwijdermodus. Apple meldt “Uploaded package is processing” en “Upload succeeded”; voltooide verwerking en toewijzing aan een TestFlight-testgroep zijn nog niet geverifieerd. Het ondertekende archief staat in `native/build/Bandje-4.xcarchive`; de eerdere lokale distributie-IPA staat in `native/build/bandje-testflight/Bandje.ipa`.

De website inclusief native API- en albumcover-updates is met toestemming gedeployed naar de bestaande Railway-dienst op `https://dj.reinout.dance` (deployment `abaa9a53-3e9e-4f79-9eb9-9cec9f762679`, status SUCCESS). Publiek gecontroleerd: `/health` → 200, cassette-icoon → 200, dashboard zonder login → 401 met realm Bandje. De dienstlog bevestigt een Soulseek-login en een geauthenticeerd `/api/status`-request met 200; een volledige import/download via de iPhone is hiermee nog niet getest.

## Backend eerst bijwerken

### iOS-pushmeldingen

iOS-imports versturen `notificationChannel=ios` en, na toestemming, een installatie-ID. De backend onderdrukt alle `/workflow-notify`-Telegramberichten voor die imports, ook wanneer meldingen geweigerd zijn. Website- en Mac-imports behouden de bestaande Telegramroute. De iPhone toont geen Telegraminstellingen meer.

De app registreert een APNs-token via de geauthenticeerde `/api/push/register`; `/api/push/unregister` trekt de registratie in. Registraties staan accountgebonden in de bestaande private SQLite-database. Uitloggen trekt de registratie in vóór de accountgegevens worden verwijderd; bij een netwerkfout blijft de gebruiker ingelogd zodat geen onbereikbare registratie achterblijft. Een notificatie opent Downloads. Er is geen background-polling of lokale notificatie die alleen werkt zolang de app open is.

De server controleert iedere tien seconden iOS-imports met workflowfase `final`, inclusief directe YouTube-/SoundCloud-downloads. Een APNs-acceptatie wordt opgeslagen bij de import; tijdelijke fouten worden na een minuut opnieuw geprobeerd. De melding vermeldt hoeveel nummers beschikbaar zijn en claimt dus geen volledige download bij gedeeltelijk mislukte imports. APNs kan meldingen vertragen of niet afleveren; serveracceptatie is geen bewijs van ontvangst op de telefoon.

Voor ingebruikname zijn nodig:

- Een APNs `.p8`-sleutel van het Apple-team voor bundle-ID `dance.reinout.discsituation` (Push Notifications ingeschakeld).
- Railway-variabelen `APNS_PRIVATE_KEY` (PEM-inhoud), `APNS_KEY_ID` en `APNS_TEAM_ID=RSBZ44PQAS`. Sleutels nooit committen. Deze variabelen waren bij implementatie nog niet aanwezig.
- Backenddeploy met `requirements-push.txt` (`httpx[http2]` en `PyJWT[crypto]`) en een nieuwe ondertekende iOS-build/provisioning met `Push.entitlements`. Debug gebruikt APNs sandbox; Release/TestFlight production.
- Toestemming voor meldingen op de iPhone; de app vraagt dit bij de eerste import. Zonder toestemming blijft importeren mogelijk, zonder Telegramfallback.

Controles: `python3 test_push.py`, `python3 test_native_api.py`, iOS- en macOS-CLI-builds. Echte levering terwijl de app gesloten is moet op een fysieke iPhone met de nieuwe build én ingestelde APNs-sleutel worden gecontroleerd. Een volumewipe wist ook pushregistraties; opnieuw openen/inloggen registreert het toestel weer.

Deploy de gewijzigde `app.py` via de bestaande deploymentprocedure. Geen nieuwe dienst of volume nodig; APNs gebruikt de hierboven genoemde dependencies en variabelen. De native app verwacht:

| Endpoint | Contract |
| --- | --- |
| `GET /api/profile` | Accountnaam, Spotify-naam, Telegram-naam/chat; nooit tokens |
| `GET /api/library?folder=&offset=0&limit=200` | Bestanden/mappen, bekende Spotify-tags/covers, totaal en `nextOffset`; max. 500 per pagina |
| `GET /api/status` | Laatste 100 zichtbare imports, bestaande accountgefilterde transfers en servicewaarschuwing |
| `POST /submit` | Bestaande URL-encoded import, met `Accept: application/json` een JSON-bevestiging i.p.v. redirect |
| `POST /cleanup` | Bestaande preview + fingerprint + expliciete delete |
| `GET /file`, `GET /zip` | Bestaande bestandsoverdracht, gestreamd naar een tijdelijk lokaal bestand |
| `POST /profile/…`, `/spotify/…`, `/clear-history` | Bestaande acties, JSON-bevestiging bij JSON Accept-header |

De webinterface blijft werken. Native POST-verzoeken gebruiken dezelfde Origin-controle en Basic auth als de webclient. Native verbindingen zijn uitsluitend HTTPS; er is geen ATS-uitzondering. Login staat in de device-local Keychain, niet in UserDefaults. Redirects van geauthenticeerde requests worden niet gevolgd. De client herhaalt imports/verwijderingen niet automatisch na een onzekere netwerkfout.

## Bediening en bewuste grenzen

### macOS-werkplek

De Mac-app heeft een eigen native werkplek in `MacWorkspace.swift`, los van de iPhone-tabinterface: een materiaalzijbalk met account- en actieve-downloadstatus, collectietegels met hoverfeedback en echte albumcovers, een importdesk met plakknop en URL-/tekstdrop, en een downloadsoverzicht met klikbare statuskaarten. Geen uppercase labels, slogans, promotiebanners of uitlegblokken: titels, acties en voortgang staan centraal. Alle serveracties, export- en verwijderbeveiligingen blijven gedeeld met de bestaande client. Bandje blijft een muziekmanager, geen speler.

Sneltoetsen: ⌘N voor een import, ⌘1–4 voor Bibliotheek/Downloads/Importeren/Account, ⌘Return om een ingevulde import te starten en ⌘R om downloadstatus te vernieuwen. Escape verlaat de verwijdermodus op de Mac. Alleen plakken of slepen start geen import. Hoverbewegingen respecteren Verminder beweging. Het standaardvenster is 1180 × 800; minimum 940 × 640. De app gebruikt systeemkleuren voor contentoppervlakken en een donkergroene cassette-identiteit voor de zijbalkselectie en het loginvlak; licht/donker blijft via Account beschikbaar.

### iPhone-bediening

- Eén native navigatietitel per scherm; mappen en detailvensters hebben een compacte titel. Bibliotheekzoeken blijft direct bereikbaar en zoekt in bestandsnaam, tracktitel en artiest. Via het optiemenu kun je sorteren op naam of wijzigingsdatum en selecteren om te verwijderen; zoek/sorteerbereik blijft de geladen pagina's in de huidige map.
- Lang indrukken op een collectie of track laat covers wiebelen en toont rode minknoppen. Geen invoegbanner of verschuivende tegels: de selectieacties zweven onderaan boven de bestaande content. Klaar is bereikbaar in de toolbar én de actiebalk; het optiemenu en een toegankelijkheidsactie bieden dezelfde ingang zonder lang indrukken. Het selectiemenu biedt alles selecteren en selectie wissen. Verwijderen blijft via serverpreview en expliciete bevestiging lopen. Vanuit een geopende map is Verwijder deze map beschikbaar; ook een lege playlistmap kan volledig weg, waarna het scherm teruggaat naar de bovenliggende map. Een lege bibliotheek biedt een directe route naar Importeren; laadfouten blijven onderscheiden van een lege map.
- Imports hebben een native plakknop, geschikt toetsenbord, een duidelijke startactie en na ontvangst een knop naar Downloads. Er wordt niet automatisch opnieuw ingediend na een onzekere netwerkfout.
- Downloads scheidt Actief, Mislukt, Gereed en Alles; recente imports blijven bovenaan bereikbaar, maximaal drie voordat je alle imports opent. Een verwerkte import wordt niet gelijkgesteld aan een volledig geslaagde download. Transfer-rijen gebruiken stabiele server-ID's.
- Bestanden ophalen toont een statusbalk; het resultaatvenster maakt duidelijk dat je een tijdelijke kopie nog moet bewaren of delen. De primaire actie is Bewaar in Bestanden. Uitloggen vraagt bevestiging, login heeft toetsenbordnavigatie en geavanceerde serverinstellingen zijn ingeklapt.
- Dynamic Type blijft actief: collecties gaan naar één kolom en downloadfilters naar een menu bij toegankelijkheidstekstgroottes; download- en importrijen stapelen dan verticaal.

Controles voor deze verbetering: Swift-contractchecks voor metadatazoeken en de vier downloadfilters; CLI-builds voor iOS en macOS; simulatorbeelden met geïsoleerde testgegevens voor bibliotheek, imports, downloads, lege bibliotheek, donkere modus en grote tekst. Vijf native XCTest-simulatortests slagen: gewone tik opent een map; lang indrukken op een map activeert verwijdermodus met werkende preview, annuleren en Klaar; een hele map verwijderen via de min; een lege map verwijderen vanuit het mapmenu en terugkeren naar de bibliotheek; lang indrukken op een track. De testgegevens en tijdelijke XCTest-target staan uitsluitend in een kopie buiten de repository; Release-builds gebruiken de echte HTTPS-client. Fysieke iPhone- en VoiceOver-tests zijn niet uitgevoerd.

- iPhone: tabs; macOS: native zijbalk. Bibliotheek: collectiemappen met vierkante tegels, tracklijsten, zoeken en paginering. Een map is niet per definitie een album.
- Bestaande Spotify-tags en cover-URL's worden gebruikt wanneer een getagd bestand exact aan een import gekoppeld is. Geen metadata raden uit bestandsnamen; zonder gegevens gebruikt de app SF Symbols. Apple Music-assets zijn niet gekopieerd.
- Albumcovers verschijnen ook bij imports, downloadrijen en importtracks zodra Spotify ze levert. De backend embedt covers zonder audio-hercodering in MP3, FLAC, M4A/MP4, Ogg/Opus en AIFF. WAV ondersteunt deze embedding niet; een mislukte coverophaalactie laat het originele audiobestand intact en wordt bij Soulseek tot drie keer geprobeerd. Nieuwe/gewijzigde covermetadata start opnieuw een poging. Directe YouTube/SoundCloud-imports embedden de beschikbare bron-thumbnail; dat is niet gegarandeerd de albumcover. Bestaande bestanden zonder herleidbare metadata worden niet op titel gegokt of massaal opnieuw gedownload.
- Zoeken in de bibliotheek geldt voor geladen items in de huidige map; “Meer laden” haalt volgende pagina's op. Downloadstatus wordt elke vijf seconden vernieuwd wanneer de app actief is. Bibliotheek vernieuwen met de knop/pull-to-refresh of bij hervatten.
- Bestanden/ZIP's downloaden, bewaren via het platformdialoog en delen. Tijdelijke exports worden bij sluiten opgeruimd. Dit is nog geen offline muziekspeler of achtergrond-downloadclient.
- Selecteren → preview met aantallen/bytes → definitief verwijderen. Tijdelijke downloads, profielgrenzen en gewijzigde selecties blijven door de bestaande backend beveiligd.
- Spotify koppelen opent de systeembrowser; de bestaande callback kan daar om Basic auth vragen. Gebruik hetzelfde dashboardaccount en vernieuw daarna Account. Telegrambeheer is native.
- Licht/donker/systeem via Account. Geen audio-afspeler, AirPlay, native share-extension of Apple Music-catalogusintegratie toegevoegd.

## Checks

```sh
python3 test_native_api.py
python3 test_cleanup.py --browser
python3 test_downloads.py --browser
xcrun swiftc native/DiscSituation/Models.swift native/DiscSituation/Server.swift \
  native/Tests/ContractChecks.swift -o native/build/contract-checks
native/build/contract-checks
```

De API-checks gebruiken tijdelijke bestanden, een lokale HTTP-testserver en testaccounts; geen productie-imports of productie-delete. De Swift-check controleert URL-validatie, Basic auth, formulierencoding en JSON-modellen. CLI-builds controleren beide platformen; de simulator-smoketest controleert opstarten en het loginscherm, niet alle geauthenticeerde schermen op productie.

## Music.app: REA-bronnen en ontwerpkeuzes

Read-only resource-analyse van `/System/Applications/Music.app` (Music 1.7.0.163), niet van private frameworks of executable gedrag:

- Info.plist: `ev_6468f05fe47085fd8998e099eeb1c7a06381d0cedcf4ee9b936848c5bf701d0c` — MainMenu, applicatie-identiteit en KeyColor-verwijzing.
- Interface Builder: `ev_fc8c25c7871d85b6014b79d667edba32a087f9529bd13a4ffa57d65a8055cc70` — 42 documenten, 6.204 herkende nodes en 5.276 edges. Gedeeltelijke decoding; geen runtimegedrag of pixelgeometrie vastgesteld.
- MainMenu-projectie: `ev_5b2fbc6c7f954bea066c7706b74ccb8f38296ccbb352550ca1de26fe77eeae45` — de eerste 1.000 van 1.293 nodes tonen o.a. Recently Added, Albums, Songs, Download, Remove Download, Delete from Library en Organize Library. Dit zijn gearchiveerde labels, geen bewezen werkende handlers.
- SidebarMenus: `ev_b587453c8fbaeb9570d978024fb04b275975c02f742c9e3d6b270e9db73accdc` — outline-view, playlistmapacties en verwijzingen naar systeemiconen.
- Assetcatalogus: `ev_532b43463f6291ebd0ad8e9fa8c21cca63ec2c7d2a151156dd0196e4be27c10c` — KeyColor plus Aqua/DarkAqua-varianten; geen assets geëxtraheerd/gekopieerd.

Zijbalk, muziektegels, aparte download- en verwijderacties zijn eigen ontwerpkeuzes op basis van die observaties. iPhone-tabs, SwiftUI-materialen en systeemtypografie zijn publieke platformvoorzieningen, geen door REA bewezen één-op-één reconstructie. Bandje gebruikt een eigen groen/crème cassette-identiteit. De volledige REA-evidence is lokaal geëxporteerd naar de sessie-tempmap als `music-ui-evidence.json`; de resource-sessie is gesloten.
