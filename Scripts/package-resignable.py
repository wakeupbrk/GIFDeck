#!/usr/bin/env python3
"""Package Xcode's actual device Release archive product; never synthesize binaries."""
import datetime
import hashlib
import plistlib
import shutil
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent.parent
dist = root / "dist"
source = root / ".build-artifacts/ArchiveInstall/Applications/GIFDeck.app"
assert (source / "GIFDeck").is_file(), "Run the native target archive first"
assert (source / "PlugIns/GIFDeckMessages.appex/GIFDeckMessages").is_file(), "Messages extension missing"
dist.mkdir(exist_ok=True)
archive = dist / "GIFDeck.xcarchive"
if archive.exists():
    shutil.rmtree(archive)
app = archive / "Products/Applications/GIFDeck.app"
app.parent.mkdir(parents=True)
shutil.copytree(source, app)

# Preserve resolved capability requirements in signatures and next to the archive.
# '-' is an ad-hoc integrity signature, NOT an Apple development/distribution identity.
signing = dist / "Signing"
signing.mkdir(exist_ok=True)
entitlements = {}
for name, bundle in [("GIFDeckMessages", app / "PlugIns/GIFDeckMessages.appex"), ("GIFDeck", app)]:
    path = signing / f"{name}.entitlements"
    path.write_bytes(plistlib.dumps(entitlements))
    subprocess.run(["codesign", "--force", "--sign", "-", "--entitlements", str(path),
                    "--generate-entitlement-der", str(bundle)], check=True)
    subprocess.run(["codesign", "--verify", "--strict", str(bundle)], check=True)

info = plistlib.loads((app / "Info.plist").read_bytes())
archive_info = {
    "ArchiveVersion": 2,
    "CreationDate": datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None),
    "Name": "GIFDeck", "SchemeName": "GIFDeck",
    "ApplicationProperties": {
        "ApplicationPath": "Applications/GIFDeck.app", "CFBundleIdentifier": info["CFBundleIdentifier"],
        "CFBundleShortVersionString": info["CFBundleShortVersionString"],
        "CFBundleVersion": info["CFBundleVersion"], "Architectures": ["arm64"],
        "SigningIdentity": "Ad-hoc integrity signature (requires Apple provisioning)"
    }
}
(archive / "Info.plist").write_bytes(plistlib.dumps(archive_info))
dsym_source = root / ".build-artifacts/Release/Release-iphoneos"
for dsym in dsym_source.glob("*.dSYM"):
    folder = archive / "dSYMs"
    folder.mkdir(exist_ok=True)
    shutil.copytree(dsym, folder / dsym.name)

stage = root / ".build-artifacts/IPAPackage"
if stage.exists():
    shutil.rmtree(stage)
(stage / "Payload").mkdir(parents=True)
shutil.copytree(app, stage / "Payload/GIFDeck.app")
ipa = dist / "GIFDeck.ipa"
if ipa.exists():
    ipa.unlink()
subprocess.run(["ditto", "-c", "-k", "--norsrc", "--keepParent", str(stage / "Payload"), str(ipa)], check=True)
digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
(dist / "SHA256SUMS").write_text(f"{digest}  GIFDeck.ipa\n")
(dist / "SIGNING-STATUS.txt").write_text(
    "GIFDeck.ipa contains native physical-iPhone arm64 Release binaries and the Messages extension.\n"
    "Both bundles have ad-hoc integrity signatures. No App Group entitlement is required.\n"
    "No Apple development/distribution identity or provisioning profile is embedded.\n"
    "This IPA is NOT directly installable on a stock iPhone until BOTH bundles are re-signed\n"
    "with valid profiles permitting their bundle IDs and the target device.\n"
    "Preserve and sign the embedded Messages extension. Images are stored in its private library.\n"
    "Archive layout was assembled from Xcode's successful target Release archive action,\n"
    "because this SDK-only host cannot resolve scheme destinations without its simulator runtime.\n"
    "Native PNG icons are packaged; full asset catalogs remain in source.\n"
)
print(f"Created {ipa} ({ipa.stat().st_size:,} bytes); integrity signed only.")
