# GIFDeck

**Your GIFs, one tap away in Messages.**

Save GIFs and photos to your own Messages library, preview them as you browse, and tap to add the original image to a conversation. A light Liquid Glass interface keeps your collection close to the conversation.

[Download the latest IPA](https://github.com/wakeupbrk/GIFDeck/releases/latest) · [Signing guide](Documentation/SIGNING-PROVIDER.md) · [Build and validation](Documentation/QA.md)

<p align="center">
  <img src="Documentation/Screenshots/compact-library.jpg" alt="GIFDeck’s compact Liquid Glass library inside Messages" width="800">
</p>

## Made for your collection

- **Import once, use across conversations.** Add selected GIFs or photos through Photos or Files. Your copies stay saved inside the Messages extension.
- **See the motion before sending.** Visible GIFs animate without an arbitrary 18-preview limit. Offscreen previews pause, and Reduce Motion is respected.
- **Send the original.** Preview crops never change the file inserted into Messages. Tap an image, then press Send yourself.
- **Browse naturally.** Compact and expanded libraries use native scrolling. A presentation button lets you expand or collapse the drawer.
- **Keep it local.** No account, analytics, album syncing, broad Photos permission, or app-controlled cloud service. Duplicate files are deduplicated by content.
- **Remove copies safely.** Long-press a thumbnail to remove it from GIFDeck; the original in Photos or Files remains untouched.

<p align="center">
  <img src="Documentation/Screenshots/expanded-library.png" alt="Expanded GIFDeck library with 37 saved GIFs" width="300">
  <img src="Documentation/Screenshots/setup.png" alt="GIFDeck Fresh setup instructions and Open Messages button" width="300">
</p>

The screenshots show build 7 on an iPhone. The current public package is build 9 with the same interface and neutral app identifiers.

## Install

The release IPA is **re-signable**. It contains integrity signatures only, with no personal Apple identity or provisioning profile. Use your signing installer to sign **both** the app and embedded Messages extension with profiles for your device. The installer’s certificate/profiles determine installation duration.

1. Download the IPA from [Releases](https://github.com/wakeupbrk/GIFDeck/releases/latest) and sign it using your installer.
2. Open a conversation in Messages, tap **+**, and choose **GIFDeck Fresh**.
3. Tap **Add → Add Photos** or **Add Files**, and select your images.
4. Browse, tap a thumbnail, then press **Send** in Messages.

The containing iPhone app provides instructions and an Open Messages button. Importing happens directly in Messages so the saved library is available immediately. A separate app identity starts a separate private library; uninstalling can erase saved copies.

Public app identifiers are `app.gifdeck.library` and `app.gifdeck.library.messages`. No App Group is required.

## Build

Requirements: macOS, Xcode with an iPhoneOS SDK, and Swift 6. The app supports iOS 17 and later; native Liquid Glass controls activate on iOS 26 and later, with material fallback on earlier supported versions. No third-party runtime dependencies.

```sh
swift test --package-path Core --scratch-path .build-artifacts/core
python3 Scripts/privacy-audit.py
Scripts/build.sh resignable
```

Open `GIFDeck.xcodeproj` to work in Xcode. `project.yml` can regenerate it with XcodeGen. The device archive script uses native PNG icons on SDK-only hosts without simulator runtimes; full asset catalogs remain in source for regular builds.

For your own Apple development signing, configure your identifiers/profiles and provide the team at invocation time:

```sh
GIFDECK_TEAM_ID=YOUR_TEAM_ID Scripts/build.sh signed
```

Certificates, profiles, private keys, personal signing settings, device logs, build products, and IPA files are excluded from Git history. IPA files are distributed as release assets. The retired album-sync prototype is kept under `Legacy/AlbumSync` and excluded from production targets.

## Validation

The current source passes 29 core tests, the production privacy audit, the arm64 device Release archive, and IPA signature/structure validation. Tests include byte-preserving imports, persistence, deduplication, invalid-image isolation, safe removal, damaged-index recovery, 37 concurrent frame decoders advancing and looping, and previews after the originals are removed.

Automated checks verify the packaged build and identifiers and the absence of personal Apple signing metadata. They do not establish every Messages gesture or delivery behavior on a phone. See [the QA notes](Documentation/QA.md) for the acceptance checklist.
