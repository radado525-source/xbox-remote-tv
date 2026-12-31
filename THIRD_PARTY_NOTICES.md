# Third-Party Notices & Protocol References

Xbox Remote TV is an original, clean-room native Swift and SwiftUI implementation for Apple tvOS.

## Binary Swift Package Dependencies

### LiveKitWebRTC (`livekit/webrtc-xcframework`)
- **Repository:** https://github.com/livekit/webrtc-xcframework
- **Version:** `150.7871.10`
- **License:** MIT License (wrapper distribution) / BSD 3-Clause License (Google WebRTC project authors)
- **Usage:** Provides native `tvos-arm64` and `tvos-arm64-simulator` WebRTC dynamic framework slices with Apple VideoToolbox hardware H.264/H.265 decoding and `AVAudioEngine` Opus audio playout.

---

## Protocol Research References & License Compliance

Prior to writing any source code, the following open-source projects were inspected for protocol behavior and interoperability:

1. **`unknownskl/xbox-xcloud-client` & `unknownskl/xbox-xcloud-player`**
   - **License:** MIT License — Copyright (c) 2019 UnknownSKL (Jim Kroon)
2. **`Geocld/XStreamingDesktop` & `Geocld/xstreaming-player`**
   - **License:** MIT License — Copyright (c) 2024 Geocld
3. **`Geocld/XStreaming`**
   - **License:** GNU Affero General Public License v3.0 (AGPL-3.0)
   - **Compliance:** Inspected strictly for protocol endpoint behavior; **zero source code** was copied or derived from `XStreaming`.
4. **`blacklight-xbox/blacklight`**
   - **License:** PolyForm Noncommercial License 1.0.0 — Copyright (c) 2019 UnknownSKL
   - **Compliance:** Inspected strictly for protocol error handling and console readiness behavior; **zero source code** was copied or derived from `blacklight`.

Xbox, Xbox Series S, Xbox Wireless Controller, and Xbox Live are trademarks of Microsoft Corporation. Apple TV and tvOS are trademarks of Apple Inc. This project is an independent client and is not affiliated with or endorsed by Microsoft or Apple.
