# PrehrajTV pre Google TV / Android TV

Natívna aplikácia pre **Google TV / Android TV (Android 8.0+ / API 26+)** napísaná v **Kotlin + Jetpack Compose for TV + Media3 ExoPlayer**, s plnou podporou diaľkového ovládača (D-Pad), katalógom **TMDB** a priamym prehrávaním **Prehraj.to (Premium / VIP)**.

## Ovládanie diaľkovým ovládačom (Google TV Remote)

### Navigácia v aplikácii
- **Šípky (D-Pad):** Plynulý presun medzi kartami, žánrami, rokmi, zdrojmi a hornou lištou (so zväčšením `1.08×` a jasným bielym ohraničením aktívneho prvku).
- **OK / Stred (DPAD_CENTER):** Otvorenie titulu, výber filtra alebo spustenie streamu.
- **Späť (BACK):** Zatvorenie detailu → návrat na `Domov`.

### Prehrávač (Netflix / YouTube štýl)
- **OK / Play-Pause:** Pozastavenie / spustenie prehrávania.
- **Šípka vľavo / vpravo (pri skrytom OSD):** Okamžité pretočenie `-10 s` / `+10 s`.
- **Šípka hore:** Zobrazenie hornej a dolnej lišty (po 3,5 s sa automaticky skryjú pre čistý obraz).
- **Šípka dole / Menu / Info:** Otvorenie panelu nastavení (**Zdroj**, **Zvuk a titulky**, **Obraz a rýchlosť**, **Stats for Nerds**).
- **Späť (BACK):** Zatvorenie panelu nastavení → skrytie OSD → odchod z prehrávača (s uložením pozície).

## Inštalácia na Google TV
1. Stiahnite hotový súbor `PrehrajTV-GoogleTV.apk` z **GitHub Actions → Build PrehrajTV Google TV APK** (alebo skompilujte v Android Studio cez `Build → Build APK(s)`).
2. Preneste `.apk` na Google TV (cez aplikáciu *Send Files to TV*, *Downloader*, USB kľúč alebo `adb install PrehrajTV-GoogleTV.apk`).
3. V aplikácii prejdite do **Nastavenia → Pripojiť Premium účet** (alebo **Zadať session cookie**).
