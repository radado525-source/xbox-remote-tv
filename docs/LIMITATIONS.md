# Known Platform & Protocol Limitations

In accordance with strict engineering transparency, the following technical and platform limitations apply to **Xbox Remote TV** on Apple TV 4K:

1. **Xbox Series S Remote Play Stream Ceiling (1080p 60 FPS Stereo H.264)**
   - Microsoft's Xbox Home Remote Play encoder (`V3;WebrtcTransport.dll` on Xbox Series S/X) caps console remote streaming at **1920×1080 @ 60 FPS, H.264 video, and 2-channel stereo Opus audio**.
   - 4K, 120 FPS, HDR10/Dolby Vision, and 5.1/Atmos multichannel bitstream audio are not transmitted by the Xbox console's Remote Play server. Apple TV 4K hardware-upscales the decoded 1080p60 `AVSampleBufferDisplayLayer` output cleanly to your 4K TV display.

2. **tvOS Physical Xbox Guide (`buttonHome`) Interception**
   - On tvOS, pressing the physical **Xbox Guide** button (`GCXboxController.buttonHome`) is intercepted by the operating system for Apple TV Control Center or returning to the tvOS Home Screen.
   - **Implemented Solution:** If tvOS delivers `buttonHome` to the app, it is forwarded immediately; in addition, **quick-tapping `View + Menu` simultaneously (< 0.9s)** sends a synthetic Xbox Guide (`Nexus`) press directly to the Xbox Series S, and the in-stream HUD (summoned by **holding `View + Menu` for 1s** or pressing **Menu** on the Siri Remote) includes a dedicated **Send Xbox Guide** button.

3. **Microphone / Party Voice Chat on Apple TV 4K**
   - Apple TV 4K hardware has no built-in microphone, and tvOS does not expose the 3.5 mm jack on Bluetooth-connected Xbox controllers as an audio input route.
   - **Implemented Solution:** The WebRTC audio engine disables Apple Voice Processing I/O and configures playout-only `AVAudioSession.Category.playback` (48 kHz stereo), preventing VoIP mono audio degradation while negotiating the `sendrecv` SDP audio m-line required by the Xbox signaling server.

4. **Free Apple ID 7-Day Provisioning Window**
   - When sideloading `XboxRemoteTV-atvloadly-unsigned.ipa` with a free Apple ID via ATVLoadly, Apple enforces a 7-day certificate expiration (standard across all non-App-Store tvOS sideloading). Re-sideloading refreshes the app for another 7 days. Using a paid Apple Developer Program account (\$99/year) extends validity to 365 days.

5. **Out-of-Home Symmetric NAT / CGNAT Traversal**
   - Streaming across rooms on the same home LAN (Ethernet or Wi-Fi) uses direct RFC 1918 local host ICE candidates with sub-2 ms network RTT.
   - Streaming across two completely separate internet connections relies on STUN / Teredo (`UDP 9002` / `3074`). If the Xbox Series S is behind ISP Carrier-Grade NAT (CGNAT) without IPv6 or UPnP port mapping, remote WAN ICE connectivity may fail even though local home network streaming works unconditionally.

6. **Windows 11 Local Compilation vs macOS GitHub Actions Compilation**
   - Apple's tvOS SDK, `xcodebuild`, and `VideoToolbox`/`GameController` frameworks only exist on macOS. On this Windows 11 development laptop, protocol wire-format verification, live Microsoft OAuth Device Code verification, and structural/API audits run via Python & Node.js (`python scripts/verify_project.py`), while full Swift compilation, `XCTest` execution on tvOS Simulator, `.xcarchive` validation, and `.ipa` packaging run automatically on GitHub Actions `macos-15` Xcode runners.
