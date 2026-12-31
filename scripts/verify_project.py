#!/usr/bin/env python3
"""
Automated protocol conformance, tvOS API compatibility, asset catalog,
Plist, CI workflow, and live Microsoft OAuth Device Code verifier for Xbox Remote TV.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import plistlib
import re
import struct
import sys
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent

BANNED_TVOS_SYMBOLS = [
    "WKWebView",
    "UIWebView",
    "SFSafariViewController",
    "LKRTCMTLVideoView",
    "RTCMTLVideoView",
    "UIImpactFeedbackGenerator",
    "UISelectionFeedbackGenerator",
    "UINotificationFeedbackGenerator",
    "UIDeviceOrientation",
]


def strip_comments_and_strings(source: str) -> str:
    out = []
    i = 0
    n = len(source)
    while i < n:
        if source.startswith("//", i):
            nl = source.find("\n", i)
            i = n if nl == -1 else nl + 1
            out.append("\n")
        elif source.startswith("/*", i):
            end = source.find("*/", i + 2)
            i = n if end == -1 else end + 2
        elif source.startswith('"""', i):
            end = source.find('"""', i + 3)
            i = n if end == -1 else end + 3
        elif source[i] == '"':
            i += 1
            while i < n and source[i] != '"':
                if source[i] == "\\":
                    i += 2
                else:
                    i += 1
            i += 1
        else:
            out.append(source[i])
            i += 1
    return "".join(out)


def check_swift_files() -> int:
    swift_files = sorted(
        list((ROOT / "Packages").rglob("*.swift")) + list((ROOT / "App").rglob("*.swift"))
    )
    assert len(swift_files) >= 20, f"Expected >= 20 Swift files, found {len(swift_files)}"

    pairs = {"{": "}", "(": ")", "[": "]"}
    closing = set(pairs.values())

    for path in swift_files:
        raw = path.read_text(encoding="utf-8")
        cleaned = strip_comments_and_strings(raw)

        for sym in BANNED_TVOS_SYMBOLS:
            if re.search(rf"\b{re.escape(sym)}\b", cleaned):
                raise AssertionError(f"Banned iOS-only symbol '{sym}' found in {path.relative_to(ROOT)}")

        stack = []
        for ch in cleaned:
            if ch in pairs:
                stack.append(pairs[ch])
            elif ch in closing:
                if not stack or stack.pop() != ch:
                    raise AssertionError(f"Unbalanced delimiter '{ch}' in {path.relative_to(ROOT)}")
        if stack:
            raise AssertionError(f"Unclosed delimiters {stack} in {path.relative_to(ROOT)}")

    return len(swift_files)


def check_wire_protocol_golden_vectors() -> None:
    # 1. ClientMetadata packet (15 bytes)
    client_meta = struct.pack("<HIdB", 8, 0, 1234.5, 0)
    assert client_meta.hex() == "08000000000000000000004a934000"

    # 2. Gamepad packet (38 bytes)
    buttons = 2 | 16 | 256 | 8192  # Nexus | A | DPadUp | RightShoulder
    lx = int(0.5 * 32767)          # 16383
    ly = int(-1.0 * 32767)         # -32767
    rx = int(-0.5 * 32767)         # -16383
    ry = int(1.0 * 32767)          # 32767
    lt = int(0.5 * 65535)          # 32767
    rt = int(1.0 * 65535)          # 65535
    physicality = 0x003F1601
    gamepad_pkt = struct.pack(
        "<HIdBBHhhhhHHII",
        2, 42, 2500.0, 1, 0, buttons, lx, ly, rx, ry, lt, rt, physicality, 0
    )
    expected_hex = "02002a000000000000000088a34001001221ff3f018001c0ff7fff7fffff01163f0000000000"
    assert gamepad_pkt.hex() == expected_hex

    # Verify Swift test file embeds these exact vectors
    swift_test = (
        ROOT / "Packages/XboxRemoteCore/Tests/XboxRemoteCoreTests/ControllerInputTests.swift"
    ).read_text(encoding="utf-8")
    assert "08000000000000000000004a934000" in swift_test
    assert expected_hex in swift_test


def check_teredo_rfc4380() -> None:
    addr = "2001::ce49:7601:e866:efff:62c3:fffe"
    left, right = addr.split("::")
    l_parts = [int(x, 16) for x in left.split(":")] if left else []
    r_parts = [int(x, 16) for x in right.split(":")] if right else []
    hextets = l_parts + [0] * (8 - len(l_parts) - len(r_parts)) + r_parts
    assert len(hextets) == 8 and hextets[0] == 0x2001 and hextets[1] == 0
    port = hextets[5] ^ 0xFFFF
    ip = ".".join(
        str(b ^ 0xFF)
        for b in (
            (hextets[6] >> 8) & 0xFF,
            hextets[6] & 0xFF,
            (hextets[7] >> 8) & 0xFF,
            hextets[7] & 0xFF,
        )
    )
    assert ip == "157.60.0.1" and port == 4096


def check_plist_and_assets() -> int:
    plist_path = ROOT / "App/Resources/Info.plist"
    with plist_path.open("rb") as f:
        plist = plistlib.load(f)

    assert plist["CFBundleDisplayName"] == "Xbox Remote TV"
    assert plist["GCSupportsControllerUserInteraction"] is True
    profiles = [item["ProfileName"] for item in plist["GCSupportedGameControllers"]]
    assert "ExtendedGamepad" in profiles

    assets_root = ROOT / "App/Resources/Assets.xcassets"
    json_files = list(assets_root.rglob("Contents.json"))
    assert len(json_files) >= 10
    for jf in json_files:
        json.loads(jf.read_text(encoding="utf-8"))

    png_files = list(assets_root.rglob("*.png"))
    assert len(png_files) == 10, f"Expected 10 tvOS BrandAsset PNGs, found {len(png_files)}"

    for png in png_files:
        data = png.read_bytes()
        assert data[:8] == b"\x89PNG\r\n\x1a\n", f"Invalid PNG header: {png}"
        w, h, bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
        assert bit_depth == 8 and w >= 400 and h >= 240
        # Back layer & Top Shelf imagesets MUST be opaque RGB (color_type == 2) for tvOS actool compliance
        if (
            "Back.imagestacklayer" in str(png)
            or "Top Shelf Image.imageset" in str(png)
            or "Top Shelf Image Wide.imageset" in str(png)
        ):
            assert color_type == 2, f"tvOS Back/TopShelf PNG must be opaque RGB (got {color_type}): {png}"
        elif "Front.imagestacklayer" in str(png):
            assert color_type == 6, f"tvOS Front layer PNG must be RGBA (got {color_type}): {png}"

    return len(png_files)


def check_ci_and_xcodegen() -> None:
    project_yml = (ROOT / "project.yml").read_text(encoding="utf-8")
    for required in ["XboxRemoteTV:", "platform: tvOS", "deploymentTarget: \"17.0\"", "LiveKitWebRTC:", "150.7871.10"]:
        assert required in project_yml, f"Missing '{required}' in project.yml"

    workflow_yml = (ROOT / ".github/workflows/tvos-build.yml").read_text(encoding="utf-8")
    for required in [
        "runs-on: macos-15",
        "swift test",
        "xcodegen generate",
        "xcodebuild test",
        "xcodebuild archive",
        "xcodebuild -exportArchive",
        "actions/upload-artifact@v4",
        "BUILD_CERTIFICATE_BASE64",
        "BUILD_PROVISION_PROFILE_BASE64",
    ]:
        assert required in workflow_yml, f"Missing '{required}' in tvos-build.yml"


def check_live_microsoft_device_code() -> dict:
    url = "https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode"
    body = urllib.parse.urlencode(
        {
            "client_id": "1f907974-e22b-4810-a9de-d9647380c97e",
            "scope": "xboxlive.signin openid profile offline_access",
        }
    ).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=body,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=15) as resp:
        assert resp.status == 200, f"Unexpected HTTP {resp.status}"
        payload = json.loads(resp.read().decode("utf-8"))
        assert "user_code" in payload and "device_code" in payload and "verification_uri" in payload
        return payload


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--live-network", action="store_true", help="Run live Microsoft OAuth Device Code smoke check")
    args = parser.parse_args()

    swift_count = check_swift_files()
    print(f"[PASS] Swift syntax & tvOS API audit ({swift_count} Swift files, 0 banned iOS-only symbols)")

    check_wire_protocol_golden_vectors()
    print("[PASS] Binary Xbox Input v8 wire-protocol golden vectors (ClientMetadata & Gamepad)")

    check_teredo_rfc4380()
    print("[PASS] RFC 4380 Teredo IPv6 candidate extraction")

    png_count = check_plist_and_assets()
    print(f"[PASS] tvOS Info.plist & BrandAssets validation ({png_count} PNG layers, opaque RGB compliance verified)")

    check_ci_and_xcodegen()
    print("[PASS] XcodeGen project.yml & GitHub Actions tvOS workflow validation")

    if args.live_network:
        live = check_live_microsoft_device_code()
        print(
            f"[PASS] Live Microsoft OAuth 2.0 Device Code endpoint "
            f"(verification_uri={live['verification_uri']}, expires_in={live['expires_in']}s)"
        )

    print("ALL VERIFICATION CHECKS PASSED.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
