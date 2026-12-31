# Installation & Setup Guide (Windows 11 + Apple TV 4K + Xbox Series S)

This guide walks through building **Xbox Remote TV** in GitHub Actions (no Mac required), sideloading the `.ipa` wirelessly from your Windows 11 Lenovo ThinkPad onto your **Apple TV 4K** using **ATVLoadly**, pairing your **Xbox Wireless Controller**, and connecting to your **Xbox Series S**.

---

## Part 1: Prepare Your Xbox Series S

1. Power on your **Xbox Series S** and sign into your Xbox profile.
2. Open **Settings → General → Power options** and select **Sleep** (*Instant-On*) so Apple TV can wake your console from another room.
3. Open **Settings → Devices & connections → Remote features**:
   - Check **Enable remote features**.
   - Under *Remote play preferences*, select **Allow connections from any device** (or *Only from profiles signed in on this Xbox*).
4. *(Recommended)* Connect your Xbox Series S to your router with an **Ethernet cable** (or 5 GHz Wi-Fi on the same local network as your Apple TV 4K).

---

## Part 2: Build the IPA on GitHub Actions (No Mac Required)

1. Push this repository to your GitHub account (public or private):
   ```powershell
   git remote add origin https://github.com/<your-username>/xbox-remote-tv.git
   git push -u origin main
   ```
2. Open your repository on GitHub and click the **Actions** tab.
3. Select **Build & Test Xbox Remote TV (tvOS)** (runs automatically on push, or click **Run workflow**).
4. Once the macOS runner finishes (~4–7 minutes):
   - Download the **`XboxRemoteTV-tvOS-Build-<sha>`** artifact zip.
   - Extract it on Windows 11 to obtain:
     - **`XboxRemoteTV-atvloadly-unsigned.ipa`** — Ready to drop directly into **ATVLoadly** / **Sideloadly** (signs automatically with your free or paid Apple ID!).
     - **`XboxRemoteTV-signed.ipa`** — Included automatically if you configured Apple code-signing GitHub Secrets (see Part 4 below).

---

## Part 3: Enable Apple TV 4K Developer Mode & Install via ATVLoadly

### Step A — Pair & Enable Developer Mode on Apple TV 4K
1. Ensure your **Windows 11 ThinkPad** and **Apple TV 4K** are connected to the **same Wi-Fi / LAN network**.
2. On Apple TV 4K, open **Settings → Remotes and Devices → Remote App and Devices** and stay on that screen so the Apple TV is discoverable for wireless pairing.
3. Install and launch **ATVLoadly** (or **Sideloadly** v0.50+ with wireless Apple TV support, ensuring Apple iTunes / Apple Devices drivers from Apple's direct installer—not the Microsoft Store version—and Bonjour are installed on Windows 11):
   - Pair your Apple TV 4K by entering the 6-digit pairing PIN displayed on your TV screen.
4. Once paired, Apple TV unlocks the **Settings → Privacy and Security → Developer Mode** menu on tvOS 17+:
   - Open **Settings → Privacy and Security → Developer Mode** on Apple TV 4K.
   - Toggle **Developer Mode** ON.
   - Apple TV will reboot; after reboot, confirm **Turn On** on the prompt.

### Step B — Sideload `XboxRemoteTV-atvloadly-unsigned.ipa`
1. In **ATVLoadly** on Windows 11:
   - Select your paired **Apple TV 4K** as the target device.
   - Drag and drop **`XboxRemoteTV-atvloadly-unsigned.ipa`**.
   - Enter your **Apple ID** email (a free Apple ID works; if prompted for 2FA, enter the 6-digit verification code sent to your Apple device).
   - Click **Start / Install**.
2. ATVLoadly automatically signs the tvOS app bundle and embedded `LiveKitWebRTC.framework` with your Apple ID development certificate and installs **Xbox Remote TV** onto your Apple TV 4K Home Screen.
   - *Note on Free Apple IDs:* Free Apple Developer accounts issue 7-day provisioning profiles. Re-installing via ATVLoadly every 7 days refreshes the signature while keeping your Keychain sign-in intact (as long as the same Apple ID / bundle ID is used). Paid Apple Developer Program (\$99/year) profiles remain valid for 1 year.

---

## Part 4: Optional — Automated CI Signing with GitHub Secrets

If you have an Apple Developer Program certificate (`.p12`) and a tvOS Development or Ad-Hoc Provisioning Profile (`.mobileprovision`) that includes your Apple TV 4K UDID, you can configure these repository secrets under **GitHub → Settings → Secrets and variables → Actions**:

| Secret Name | Description |
|---|---|
| `BUILD_CERTIFICATE_BASE64` | Base64 string of your `.p12` signing certificate (`[Convert]::ToBase64String([IO.File]::ReadAllBytes("cert.p12"))` in PowerShell) |
| `P12_PASSWORD` | Password protecting the `.p12` file |
| `BUILD_PROVISION_PROFILE_BASE64` | Base64 string of your tvOS `.mobileprovision` file |
| `APPLE_TEAM_ID` | Your 10-character Apple Developer Team ID |
| `BUNDLE_IDENTIFIER` | *(Optional)* Custom bundle ID matching your provisioning profile (default: `com.xboxremotetv.app`) |
| `EXPORT_METHOD` | *(Optional)* `development` (default) or `ad-hoc` |
| `KEYCHAIN_PASSWORD` | *(Optional)* Temporary CI keychain password |

When those 4 required secrets are set, GitHub Actions automatically exports **`XboxRemoteTV-signed.ipa`** via `xcodebuild -exportArchive`.

---

## Part 5: Pair Xbox Wireless Controller to Apple TV 4K

1. Turn on your **Xbox Wireless Controller** by pressing the **Xbox** button.
2. Hold the **Pair / Sync** button on the top edge of the controller for 3 seconds until the Xbox logo flashes rapidly.
   - *Tip:* On Xbox Series X|S controllers, **double-tapping** the top Pair button switches back to your Xbox console, and **holding** the Pair button switches back to your last paired Bluetooth device (Apple TV 4K)!
3. On Apple TV 4K, go to **Settings → Remotes and Devices → Bluetooth**.
4. Select **Xbox Wireless Controller** under *Other Devices* to pair.

---

## Part 6: Sign In & Play

1. Launch **Xbox Remote TV** on your Apple TV 4K.
2. Click **Sign In with Microsoft**.
3. Scan the on-screen QR code with your phone (or visit **`https://www.microsoft.com/link`**) and enter the 8-character code displayed on your TV.
4. Once approved, your **Xbox Series S** appears automatically on the Home dashboard alongside your Gamertag and recently played titles.
5. Press **Connect to Xbox**:
   - If your Xbox Series S is in Standby, the app wakes it automatically and connects at **1080p 60 FPS** with hardware H.264 decoding and 48 kHz stereo audio.
6. **In-Game Controls:**
   - **Quick-tap `View + Menu` together:** Sends the **Xbox Guide (Nexus)** button to your Xbox Series S.
   - **Hold `View + Menu` for 1 second (or press `Menu` on the Apple TV Siri Remote):** Opens the **Xbox Remote Play Controls HUD** (Resume, Send Xbox Guide, Toggle Network Stats Overlay, Refresh Video Keyframe, Reconnect, Disconnect).
