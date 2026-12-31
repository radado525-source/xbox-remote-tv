# Xbox Remote Play Protocol Research & tvOS Architecture Notes

This document summarizes findings from inspecting `unknownskl/xbox-xcloud-client` (MIT), `unknownskl/xbox-xcloud-player` (MIT), `Geocld/XStreamingDesktop` (MIT), `Geocld/XStreaming` (AGPLv3 — read-only protocol inspection, zero code copied), and `blacklight-xbox/blacklight` (PolyForm Noncommercial — read-only protocol inspection, zero code copied), together with the tvOS-specific engineering adaptations made for **Xbox Remote TV**.

---

## 1. Authentication (Why iOS WebView Auth Fails on tvOS & How We Solved It)

### Protocol Findings
Reference desktop/mobile clients support two Microsoft authentication paths:
1. **SISU + XAL Device Proof-of-Possession (`EC P-256` signed JWT + interactive browser redirect `ms-xal-000000004c20a908://auth`)**.
2. **MSAL OAuth 2.0 Device Authorization Grant (RFC 8628)** against Microsoft's consumer identity endpoint (`client_id = 1f907974-e22b-4810-a9de-d9647380c97e`, `scope = xboxlive.signin openid profile offline_access`).

### Critical tvOS Adaptation
- **tvOS does NOT include `WKWebView`, `SFSafariViewController`, or a system web browser.** Any iOS authentication code relying on embedded web views fails to compile on tvOS.
- Using **OAuth 2.0 Device Code Flow**, Apple TV requests a one-time `user_code` from `POST https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode`, renders a `CoreImage` (`CIQRCodeGenerator`) QR code for `https://www.microsoft.com/link`, and polls `POST https://login.microsoftonline.com/consumers/oauth2/v2.0/token` (respecting `authorization_pending` and `slow_down` backoff).
- From the resulting OAuth `access_token` and `refresh_token`, the full token chain is exchanged:
  1. **Xbox Live User Token:** `POST https://user.auth.xboxlive.com/user/authenticate` (`AuthMethod: "RPS"`, `RpsTicket: "d=<access_token>"`).
  2. **Web XSTS Token:** `POST https://xsts.auth.xboxlive.com/xsts/authorize` (`RelyingParty: "http://xboxlive.com"`) → formatted as `XBL3.0 x=<uhs>;<Token>` for profile, console wake-up, and title history APIs.
  3. **GSSV XSTS Token:** `POST https://xsts.auth.xboxlive.com/xsts/authorize` (`RelyingParty: "http://gssv.xboxlive.com/"`).
  4. **xHome Streaming Token:** `POST https://xhome.gssv-play-prod.xboxlive.com/v2/login/user` (`offeringId: "xhome"`, `x-gssv-client: "XboxComBrowser"`) → yields `gsToken` and regional `baseUri` gateways (e.g., `https://weu.core.gssv-play-prod.xboxlive.com`).
  5. **Console Connect Transfer Token:** `POST https://login.live.com/oauth20_token.srf` (`grant_type: "refresh_token"`, `scope: "service::http://Passport.NET/purpose::PURPOSE_XBOX_CLOUD_CONSOLE_TRANSFER_TOKEN"`) → yields the `lpt` token required during session `ReadyToConnect`.
- **Storage on tvOS:** On tvOS, app file directories are purgeable by the OS; `KeychainTokenStore` persists tokens encrypted in the tvOS Keychain (`kSecClassGenericPassword`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).

---

## 2. Console Discovery & Remote Wake-Up

- **Primary Discovery:** `GET <regionBaseUri>/v6/servers/home?mr=50` with `Authorization: Bearer <gsToken>` and `X-MS-Device-Info` returns registered consoles (`serverId`, `deviceName`, `consoleType: "XboxSeriesS"`, `powerState: "On" | "ConnectedStandby" | "Off"`).
- **Fallback Discovery:** `GET https://xccs.xboxlive.com/lists/devices?queryCurrentDevice=false&includeStorageDevices=true` with `XBL3.0` authorization.
- **Console Wake-Up:** `POST https://xccs.xboxlive.com/commands` with header `skillplatform: RemoteManagement`, `x-xbl-contract-version: 4`, and body:
  ```json
  {
    "destination": "Xbox",
    "type": "Power",
    "command": "WakeUp",
    "sessionId": "<uuid>",
    "sourceId": "com.microsoft.smartglass",
    "parameters": [],
    "linkedXboxId": "<serverId>"
  }
  ```
  When a user connects to a console in `ConnectedStandby`, Xbox Remote TV automatically dispatches `WakeUp` and polls until the console transitions to `On` before provisioning the stream.

---

## 3. Remote Play Handshake & Session Establishment

1. **Start Session:** `POST <regionBaseUri>/v5/sessions/home/play` with `nanoVersion: "V3;WebrtcTransport.dll"`, `sdkType: "web"`, `osName: "windows"` (reporting `"windows"` + `1920x1080` in `X-MS-Device-Info` unlocks **1080p 60 FPS** on Xbox Series S; reporting `"android"` caps to 720p).
2. **State Machine Polling:** `GET /v5/sessions/home/<sessionId>/state`:
   - `Provisioning` → continue polling.
   - `ReadyToConnect` → send MSAL transfer token via `POST /v5/sessions/home/<sessionId>/connect` (`{ "userToken": "<lpt>" }`).
   - `Provisioned` → console WebRTC transport is ready for SDP & ICE signaling.
   - `Failed` → surface `errorDetails.code` and `errorDetails.message`.
3. **Keepalive & Teardown:** `POST /<sessionPath>/keepalive` every 30 seconds; `DELETE /<sessionPath>` on disconnect.

---

## 4. Video, Audio, SDP, and ICE / Teredo Protocol

- **Transceivers & SCTP DataChannels:** Before creating the WebRTC offer, the client opens 4 SCTP data channels (`input` with `protocol: "1.0", ordered: true`; `chat` with `protocol: "chatV1"`; `control` with `protocol: "controlV1", ordered: true`; `message` with `protocol: "messageV1", ordered: true`), an `audio` transceiver (`sendrecv`), and a `video` transceiver (`recvonly`).
- **SDP Offer Mutation:**
  - Reorders H.264 payload types on `m=video` so `profile-level-id=4d...` (High/Main) leads while keeping `42e`/`420` and RTX/FEC fallbacks.
  - Injects `b=AS:<kbps>` bandwidth limits on `m=video` (default `15000` kbps) and `m=audio` (`160` kbps).
  - Appends `stereo=1; sprop-stereo=1` after `useinbandfec=1` on the Opus `a=fmtp` line.
- **SDP & ICE Polling Envelope:** `GET /<sessionPath>/sdp` and `GET /<sessionPath>/ice` return HTTP `204` or empty payloads until ready, then return `{ "exchangeResponse": "<escaped-json-string>" }`.
- **Teredo & LAN Candidate Prioritization:** Xbox consoles frequently advertise RFC 4380 Teredo IPv6 addresses (`2001:0000:...`). `TeredoAddress` XOR-decodes hextet 5 (`port ^ 0xFFFF`) and hextets 6–7 (`ip ^ 0xFFFFFFFF`) to synthesize direct UDP IPv4 candidates on port `9002` and the decoded Teredo port, while prioritizing RFC 1918 private LAN IPv4 host candidates (`192.168.x.x`, `10.x.x.x`, `172.16-31.x.x`) first for sub-2 ms local home streaming.
- **tvOS Hardware Video Rendering (`AVSampleBufferDisplayLayer`):** Upstream Google WebRTC annotates `RTCMTLVideoView` with `NS_CLASS_AVAILABLE_IOS(9)` (marking it unavailable in Swift on tvOS). `LowLatencyTVVideoView` implements `LKRTCVideoRenderer` directly atop Apple TV's hardware `AVSampleBufferDisplayLayer` with `kCMSampleAttachmentKey_DisplayImmediately = kCFBooleanTrue`, displaying VideoToolbox-decoded NV12 `CVPixelBuffer`s zero-copy with no intermediate frame queue.
- **tvOS Stereo Audio (`LKRTCAudioDeviceModule`):** Stock mobile WebRTC enables Apple's `VoiceProcessingIO` (`playAndRecord`), which forces mono VoIP filtering and fails when no microphone hardware exists on Apple TV 4K. `XboxWebRTCClient` initializes `LKRTCPeerConnectionFactory` with `bypassVoiceProcessing: true`, `setPlatformVoiceProcessingAllowed(false)`, `LKRTCAudioEngineAvailability(isInputAvailable: false, isOutputAvailable: true)`, and `AVAudioSession.Category.playback` at `48,000 Hz` stereo.

---

## 5. DataChannel Bootstrap & Binary Controller Input Protocol (v8)

1. When `message` (`messageV1`) opens, client sends `{"type":"Handshake","version":"messageV1","id":"<uuid>","cv":"<cv>"}`.
2. Upon receiving `HandshakeAck`:
   - `control` channel sends `authorizationRequest` (`accessKey: "4BDB3609-C1F1-4195-9B37-FEFF45DA8B8E"`), `gamepadChanged` (`wasAdded: false` → `true`), and `videoKeyframeRequested` every 5s.
   - `input` channel sends 15-byte little-endian `ClientMetadata` (`reportType = 8`, `sequence = 0`, `timestampMs: Float64`, `maxTouchPoints = 0`).
   - `message` channel sends `/streaming/systemUi/configuration`, `/streaming/properties/clientappinstallidchanged`, `/streaming/characteristics/orientationchanged`, `/streaming/characteristics/touchinputenabledchanged`, `/streaming/characteristics/clientdevicecapabilities`, and `/streaming/characteristics/dimensionschanged` (`1920x1080`).
3. **Binary Input Packet (`InputPacketEncoder`):**
   - 14-byte header: `reportType: UInt16 LE`, `sequence: UInt32 LE`, `timestampMs: Float64 LE`.
   - `Metadata` (`reportType |= 1`): `count: UInt8` + `count * 28` bytes (`7 * UInt32 LE` frame timing keys). Returning rendered video frame metadata keeps Xbox Series S's congestion controller pacing frames smoothly at 60 FPS.
   - `Gamepad` (`reportType |= 2`): `count: UInt8` + `count * 23` bytes (`gamepadIndex: UInt8`, `buttonMask: UInt16 LE`, `leftX/leftY/rightX/rightY: Int16 LE` where `+32767` = Right/Up matching `GCExtendedGamepad`, `leftTrigger/rightTrigger: UInt16 LE` `0..65535`, `physicalPhysicality: UInt32 LE`, `virtualPhysicality: UInt32 LE`).
   - Incoming `Vibration` (`reportType == 128`): 4-motor intensities (`leftMotor`, `rightMotor`, `leftTrigger`, `rightTrigger`, `durationMs`) routed to `CoreHaptics` (`GCDeviceHaptics`).
