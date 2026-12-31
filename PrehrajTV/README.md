# PrehrajTV (tvOS)

Natívna **Apple TV (tvOS 17+)** streamovacia aplikácia v **SwiftUI**, ktorá spája kompletný katalóg **TMDB (The Movie Database)** s priamym prehrávaním z **Prehraj.to (Premium / VIP účet)** bez demo dát či mockov.

---

## Architektúra projektu

```text
PrehrajTV/
├── App/
│   ├── PrehrajTVApp.swift          # @main vstupný bod aplikácie
│   ├── AppContainer.swift          # Dependency Injection kontajner (@Observable)
│   └── Info.plist                  # tvOS konfigurácia a ATS pre médiá
├── Core/
│   ├── Auth/
│   │   ├── KeychainHelper.swift    # Bezpečné ukladanie cookies a profilu do Keychain
│   │   └── SessionManager.swift    # Správa Prehraj.to Premium relácie
│   ├── Config/
│   │   └── APIConfig.swift         # TMDB v3/v4 kľúče a Prehraj.to endpointy (ľahká rotácia)
│   ├── Networking/
│   │   ├── TMDB/
│   │   │   └── TMDBService.swift   # Async/await TMDB klient (sk-SK → cs-CZ → en-US fallback)
│   │   └── PrehrajTo/
│   │       ├── PrehrajToService.swift  # Login, stav VIP účtu, vyhľadávanie a direct streamy
│   │       ├── PrehrajToParser.swift   # Izolované HTML/JSON parsery a skórovanie zdrojov
│   │       └── PrehrajToError.swift    # Slovenské mapovanie chýb
│   ├── Persistence/
│   │   ├── PersistenceModels.swift # SwiftData modely (Knižnica, Rozpozerané, História)
│   │   └── PersistenceStore.swift  # SwiftData + UserDefaults fallback a preferencie
│   └── Player/
│       ├── VideoEngineProtocol.swift   # Jednotné rozhranie prehrávača
│       ├── AVPlayerEngine.swift        # Natívny AVPlayer s cookie/header injekciou a HDR
│       ├── KSPlayerEngine.swift        # Adaptér pre KSPlayer / TVVLCKit (#if canImport)
│       ├── VideoEngineFactory.swift    # Automatická voľba enginu + fallback pri chybe
│       └── SubtitleOverlayParser.swift # Externé SRT/VTT titulky s live posunom (-500..+500 ms)
├── Models/
│   ├── TMDBModels.swift
│   ├── PrehrajToModels.swift
│   └── PlayerModels.swift
├── ViewModels/
│   ├── HomeViewModel.swift
│   ├── CatalogViewModel.swift
│   ├── DetailViewModel.swift
│   ├── SearchViewModel.swift
│   ├── LibraryViewModel.swift
│   ├── SettingsViewModel.swift
│   └── PlayerViewModel.swift
├── Views/
│   ├── Components/
│   │   ├── DesignSystem.swift      # Obsidian #050508, ambient backlight, liquid glass, Focus Engine
│   │   ├── AsyncCachedImage.swift  # Cache obrázkov + extrakcia dominantnej farby
│   │   ├── GlassTabBar.swift       # Plávajúci glassmorphic pill tab bar
│   │   ├── MediaCardView.swift     # Poster a Continue Watching karty
│   │   └── MirrorRowView.swift     # Zdrojový riadok s badge (4K, DV, Atmos, CZ/SK, VIP)
│   └── Screens/
│       ├── RootView.swift
│       ├── HomeScreen.swift
│       ├── CatalogScreen.swift
│       ├── DetailScreen.swift
│       ├── SearchScreen.swift
│       ├── LibraryScreen.swift
│       ├── SettingsScreen.swift
│       └── VideoPlayerScreen.swift # Vlastný tvOS prehrávač s OSD, Drawerom, Skip Intro, Up Next
└── project.yml                     # XcodeGen definícia projektu
```

---

## Generovanie Xcode projektu (macOS)

1. Nainštalujte [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
2. V priečinku `PrehrajTV/` spustite:
   ```bash
   xcodegen generate
   open PrehrajTV.xcodeproj
   ```
3. Vyberte cieľ **Apple TV Simulator** alebo svoju fyzickú **Apple TV** a zostavte (`⌘R`).

---

## Pridanie `KSPlayer` alebo `TVVLCKit` cez Swift Package Manager

Projekt sa skompiluje čisto aj bez externých knižníc (používa natívny `AVPlayerEngine`). Pre natívnu podporu **MKV, AVI, DTS, TrueHD, AC3 a SSA/ASS titulkov** pridajte jeden z balíkov v Xcode:

### Možnosť A: KSPlayer (Odporúčané pre tvOS)
1. V Xcode otvorte **File → Add Package Dependencies…**
2. Zadajte URL: `https://github.com/kingslay/KSPlayer.git`
3. Pridajte produkt `KSPlayer` k targetu `PrehrajTV`.
4. `KSPlayerEngine.swift` automaticky aktivuje vetvu `#if canImport(KSPlayer)` a `VideoEngineFactory` ho použije pre MKV/DTS streamy alebo pri zlyhaní dekódovania v `AVPlayer`.

### Možnosť B: TVVLCKit
1. Pridajte `TVVLCKit` cez Swift Package Manager (napr. oficiálny binárny XCFramework balík VLCKit pre tvOS).
2. `KSPlayerEngine.swift` automaticky aktivuje vetvu `#if canImport(TVVLCKit)` s podporou HTTP hlavičiek (`Cookie`, `Referer`, `User-Agent`) a live posunu titulkov v milisekundách.

---

## Úprava HTML/JSON selektorov v `PrehrajToParser.swift`

Všetka parsovacia logika pre Prehraj.to je izolovaná v `Core/Networking/PrehrajTo/PrehrajToParser.swift`:
- **Prihlasovací formulár a CSRF tokeny**: `parseLoginForm(from:)` — upravte `actionPath`, `emailFieldName` alebo `passwordFieldName`, ak Prehraj.to zmení Nette formulár.
- **Detekcia Premium / VIP stavu**: `parseAccountProfile(from:fallbackUsername:)` — upravte kľúčové slová alebo regex pre `Platnosť do` a `Kredit / Dáta`.
- **Výsledky vyhľadávania**: `parseSearchResults(from:...)` — upravte selektory `video--link`, `video__title`, `video__tag--time`, `video__tag--size`.
- **Extrakcia priameho streamu a titulkov**: `parseDirectStreamSources(from:pageURL:)` a `parseExternalSubtitles(from:baseURL:)`.

Ak priame prihlásenie narazí na CAPTCHA alebo 2FA, v sekcii **Nastavenia → Zadať session cookie** môžete vložiť hlavičku `Cookie` z prihláseného prehliadača.

---

## Rotácia TMDB kľúčov

Všetky TMDB kľúče a Read Access Token sú uložené na jednom mieste v `Core/Config/APIConfig.swift`.
