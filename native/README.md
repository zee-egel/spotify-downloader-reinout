# The Disc Situation — native iOS + macOS

Een gedeelde SwiftUI-app (iOS/iPadOS 17+, macOS 14+), zonder webview of externe Swift-packages. Imports en downloads draaien op de bestaande Python/n8n/slskd/Railway-backend. Standaardserver: `https://dj.reinout.dance`.

## Bouwen via de terminal

Vereist een volledige Xcode-installatie met SDK's; de Xcode-interface hoeft niet open. Build-output staat in de genegeerde map `native/build/`.

```sh
# macOS, lokaal ad-hoc ondertekend
xcodebuild -project native/DiscSituation.xcodeproj -scheme DiscSituation \
  -destination 'platform=macOS' -derivedDataPath native/build/mac \
  CODE_SIGN_IDENTITY=- build
open native/build/mac/Build/Products/Debug/DiscSituation.app

# iOS Simulator
xcodebuild -project native/DiscSituation.xcodeproj -scheme DiscSituation \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath native/build/ios \
  CODE_SIGNING_ALLOWED=NO build

# Fysiek iOS-device: controleert compilatie, NIET installeerbaar zonder signing
xcodebuild -project native/DiscSituation.xcodeproj -scheme DiscSituation \
  -destination 'generic/platform=iOS' -derivedDataPath native/build/device \
  CODE_SIGNING_ALLOWED=NO build
```

Een simulator starten/installeren kan met `xcrun simctl list devices available`, `xcrun simctl boot <UUID>`, `xcrun simctl install <UUID> native/build/ios/Build/Products/Debug-iphonesimulator/DiscSituation.app` en `xcrun simctl launch <UUID> dance.reinout.discsituation`.

Voor installatie op iPhone of distributie is provisioning/signing nodig. Geef bijvoorbeeld `DEVELOPMENT_TEAM=<team-id>` aan `xcodebuild archive` mee en gebruik je eigen bundle-ID indien nodig. Dit project bevat geen team, certificaten, provisioningprofielen of App Store-exportconfiguratie. Een unsigned build is geen installeerbare IPA. App-iconen en storemateriaal moeten voor distributie nog worden toegevoegd.

## Backend eerst bijwerken

Deploy de gewijzigde `app.py` via de bestaande deploymentprocedure. Geen nieuwe dienst, dependency, volume of omgevingsvariabele nodig. De native app verwacht:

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

- iPhone: tabs; macOS: native zijbalk. Bibliotheek: collectiemappen met vierkante tegels, tracklijsten, zoeken en paginering. Een map is niet per definitie een album.
- Bestaande Spotify-tags en cover-URL's worden gebruikt wanneer een getagd bestand exact aan een import gekoppeld is. Geen metadata raden uit bestandsnamen; zonder gegevens gebruikt de app SF Symbols. Apple Music-assets zijn niet gekopieerd.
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

Zijbalk, muziektegels, aparte download- en verwijderacties zijn eigen ontwerpkeuzes op basis van die observaties. iPhone-tabs, SwiftUI-materialen, systeemtypografie en `.pink` zijn publieke platformvoorzieningen, geen door REA bewezen één-op-één reconstructie. De volledige REA-evidence is lokaal geëxporteerd naar de sessie-tempmap als `music-ui-evidence.json`; de resource-sessie is gesloten.
