# Xbox Remote TV — Native Xbox Series S Remote Play for Apple TV 4K

**Xbox Remote TV** is a native **Swift + SwiftUI** tvOS 17+ application that streams gameplay at **1080p 60 FPS** with hardware **VideoToolbox H.264** decoding, zero-copy **`AVSampleBufferDisplayLayer`** display output, **48 kHz stereo Opus** audio, and continuous **Xbox Wireless Controller** input (including 4-motor CoreHaptics rumble) directly from your **Xbox Series S** (or Series X / Xbox One) to an **Apple TV 4K** in another room.

Built to compile, test, archive, and package `.ipa` artifacts 100% in the cloud via **GitHub Actions macOS Xcode runners** — no local Mac required.

---

## Key Features

- **Native tvOS 17+ Swift & SwiftUI Interface** — Xbox-inspired dark carbon & Velocity Green living-room UI optimized for Apple TV Focus Engine, Siri Remote, and Xbox Wireless Controller navigation.
- **Browserless Microsoft Device Code Sign-In** — Uses Microsoft's official OAuth 2.0 Device Authorization Grant (`microsoft.com/link` + on-screen `CoreImage` QR code). Zero hardcoded credentials, zero password entry on TV, encrypted **tvOS Keychain** token persistence, and automatic silent token refresh.
- **Xbox Series S Discovery & Instant-On Wake-Up** — Discovers consoles via Xbox GSSV (`/v6/servers/home`) with SmartGlass XCCS (`/lists/devices`) fallback, displays recently played games from Xbox TitleHub, and wakes sleeping consoles remotely (`Power/WakeUp`) before streaming.
- **1080p 60 FPS Low-Latency Hardware Pipeline** — Integrates `LiveKitWebRTC` (`tvos-arm64` & `tvos-arm64-simulator`) with VideoToolbox hardware H.264 High/Main decoding, `kCMSampleAttachmentKey_DisplayImmediately` hardware layer rendering, LAN host + RFC 4380 Teredo ICE candidate expansion, and 48 kHz 2-channel stereo `AVAudioEngine` playout (VoIP mono voice-processing disabled).
- **Full Xbox Controller & Guide Support** — Continuous 125 Hz / 250 Hz `GCExtendedGamepad` / `GCXboxController` sampling with smooth radial deadzones, 4-motor rumble via `CoreHaptics`, `GCEventViewController` focus lock so `B` and `Menu` never exit your game, `View + Menu` quick-tap for **Xbox Guide (Nexus)**, and `View + Menu` hold (or Siri Remote `Menu`) for the in-stream HUD & live Network Statistics Overlay.
- **Two-Tier Network Recovery** — Transient grace window → WebRTC ICE restart → exponential-backoff session re-provisioning + dynamic bitrate adaptation & IDR keyframe recovery on packet loss.

---

## Repository Structure

```text
.
├── .github/workflows/
│   └── tvos-build.yml                 # macOS-15 Xcode CI/CD: swift test, tvOS Sim test, archive, IPA export
├── project.yml                        # XcodeGen tvOS 17.0 project & shared scheme specification
├── App/
│   ├── Resources/
│   │   ├── Assets.xcassets/           # tvOS layered App Icon & 4K Top Shelf BrandAssets
│   │   └── Info.plist                 # tvOS GameController & Local Network configuration
│   ├── Sources/
│   │   ├── XboxRemoteTVApp.swift      # App entry point & screensaver prevention during stream
│   │   ├── Engine/
│   │   │   ├── AppViewModel.swift     # End-to-end auth, discovery, signaling & reconnection coordinator
│   │   │   ├── GameControllerManager.swift # GCXboxController 125/250Hz polling + CoreHaptics rumble
│   │   │   └── XboxWebRTCClient.swift # LiveKitWebRTC, stereo audio session & 4 SCTP DataChannels
│   │   └── UI/
│   │       ├── ActiveStreamScreen.swift        # GCEventViewController, AVSampleBufferDisplayLayer & Stats HUD
│   │       ├── AuthSignInView.swift            # QR Code + Microsoft Device Code sign-in view
│   │       ├── DashboardView.swift             # Hero Connect card, Wake Console & Recently Played shelf
│   │       ├── QualityAndDiagnosticsViews.swift# Quality settings, endpoint prober & Keychain sign-out
│   │       ├── RootView.swift                  # Tab navigation & full-screen stream presentation
│   │       └── XboxTheme.swift                 # Velocity Green focus styles & CoreImage QR generator
│   └── Tests/
│       └── XboxRemoteTVAppTests.swift # tvOS Simulator WebRTC offer, hardware video view & QR tests
├── Packages/XboxRemoteCore/
│   ├── Package.swift                  # Modular protocol & media Swift Package (tvOS 17+ / macOS 14+)
│   ├── Sources/XboxRemoteCore/
│   │   ├── Auth/                      # Device Code OAuth, XBL RPS, XSTS, xHome GSSV & KeychainTokenStore
│   │   ├── Channels/                  # Binary InputPacket v8 encoder/decoder, messageV1 & controlV1
│   │   ├── Controller/                # Radial deadzone mapper & View+Menu Xbox Guide chord detector
│   │   ├── Diagnostics/               # Bitrate/RTT telemetry, adaptive bitrate & ReconnectionPolicy
│   │   ├── Discovery/                 # GSSV + XCCS console discovery, WakeUp & TitleHub history
│   │   ├── Media/                     # VideoToolbox H.264 decompression & 48kHz stereo AVAudioEngine probes
│   │   ├── Networking/                # Injectable HTTPClientProtocol & URLSession implementation
│   │   └── Signaling/                 # /v5/sessions/home/play, SDP mutator & RFC 4380 Teredo ICE parser
│   └── Tests/XboxRemoteCoreTests/     # 6 automated XCTest suites covering all protocol & media layers
├── docs/
│   ├── INSTALLATION_GUIDE.md          # Apple TV Developer Mode, ATVLoadly sideloading & Series S setup
│   ├── LIMITATIONS.md                 # Documented technical & tvOS platform constraints
│   └── PROTOCOL_RESEARCH.md           # Wire protocol findings & tvOS architectural adaptations
├── scripts/
│   └── verify_project.py              # Cross-platform protocol vector, live OAuth & tvOS source verifier
├── LICENSE                            # MIT License
└── THIRD_PARTY_NOTICES.md             # Dependency licenses & clean-room research disclosures
```

---

## Documentation

- **[Installation & Sideloading Guide (ATVLoadly + Apple TV 4K)](docs/INSTALLATION_GUIDE.md)**
- **[Protocol Research & tvOS Architecture](docs/PROTOCOL_RESEARCH.md)**
- **[Known Platform & Protocol Limitations](docs/LIMITATIONS.md)**
- **[Third-Party Notices & Licenses](THIRD_PARTY_NOTICES.md)**
