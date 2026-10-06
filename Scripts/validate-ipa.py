#!/usr/bin/env python3
import argparse
import hashlib
import json
import plistlib
import subprocess
import tempfile
import zipfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("ipa", type=Path)
parser.add_argument("--require-provisioned", action="store_true")
args = parser.parse_args()
report = {"ipa": args.ipa.name, "sha256": hashlib.sha256(args.ipa.read_bytes()).hexdigest(), "bundles": []}
with tempfile.TemporaryDirectory(prefix="gifdeck-validate-") as temp:
    with zipfile.ZipFile(args.ipa) as z:
        names = z.namelist()
        assert all(not name.startswith("/") and ".." not in Path(name).parts for name in names)
        assert not any(name.endswith((".swift", ".mobileprovision", ".log")) for name in names) or args.require_provisioned
        z.extractall(temp)
    app = Path(temp) / "Payload/GIFDeck.app"
    extension = app / "PlugIns/GIFDeckMessages.appex"
    assert extension.is_dir(), "Embedded Messages extension missing"
    versions = []
    for bundle in [extension, app]:
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        binary = bundle / info["CFBundleExecutable"]
        assert binary.is_file()
        assert info.get("CFBundleSupportedPlatforms") == ["iPhoneOS"], "Simulator product packaged"
        assert "GIFDeckAppGroup" not in info
        assert not any(key.endswith("UsageDescription") for key in info), "Broad permission prompt is not needed"
        assert info["CFBundleVersion"] == "8", "Expected GIFDeck build 8"
        expected_identifier = "app.gifdeck.library.messages" if bundle == extension else "app.gifdeck.library"
        assert info["CFBundleIdentifier"] == expected_identifier, "Wrong fresh bundle identifier"
        if bundle == extension:
            metadata = info["NSExtension"]
            assert metadata["NSExtensionPointIdentifier"] == "com.apple.message-payload-provider"
            assert metadata["NSExtensionPrincipalClass"].endswith(".MessagesViewController")
        arch = subprocess.check_output(["lipo", "-archs", str(binary)], text=True).strip()
        assert arch == "arm64", f"Unexpected architecture {arch}"
        load = subprocess.check_output(["vtool", "-show-build", str(binary)], text=True)
        assert "platform IOS" in load and "IOSSIMULATOR" not in load
        proc = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", str(bundle)], capture_output=True, check=True)
        signed_entitlements = plistlib.loads(proc.stdout) if proc.stdout.strip() else {}
        assert not signed_entitlements.get("com.apple.security.application-groups"), "Manual Messages library must not require App Groups"
        assert not any("icloud" in key.lower() or "ubiquity" in key.lower() for key in signed_entitlements)
        subprocess.run(["codesign", "--verify", "--strict", str(bundle)], check=True, capture_output=True)
        signature = subprocess.run(["codesign", "-dv", str(bundle)], capture_output=True, text=True, check=True).stderr
        adhoc = "Signature=adhoc" in signature
        profile_path = bundle / "embedded.mobileprovision"
        provisioned = False
        if profile_path.exists():
            profile = plistlib.loads(subprocess.check_output(["security", "cms", "-D", "-i", str(profile_path)]))
            provisioned = not adhoc
        if args.require_provisioned:
            assert provisioned, "Not signed with an Apple identity and profile"
        versions.append((info["CFBundleShortVersionString"], info["CFBundleVersion"]))
        privacy = plistlib.loads((bundle / "PrivacyInfo.xcprivacy").read_bytes())
        assert privacy["NSPrivacyTracking"] is False and not privacy["NSPrivacyCollectedDataTypes"]
        assert info["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconFiles"], "Icon metadata missing"
        report["bundles"].append({"bundle": bundle.name, "identifier": info["CFBundleIdentifier"],
            "architecture": arch, "appGroupRequired": False, "version": info["CFBundleShortVersionString"], "build": info["CFBundleVersion"], "signature": "ad-hoc integrity only" if adhoc else "Apple identity",
            "provisioned": provisioned, "privacyManifest": True, "codeSignatureValid": True})
    assert versions[0] == versions[1]
report["appleProfilesPresent"] = all(b["provisioned"] for b in report["bundles"])
report["physicalDeviceAcceptanceVerified"] = False
report["validation"] = "passed"
output = args.ipa.parent / "VALIDATION.json"
output.write_text(json.dumps(report, indent=2) + "\n")
print(json.dumps(report, indent=2))
