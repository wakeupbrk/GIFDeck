# Public release validation — build 9

Version 1.1, build 9. The public package uses neutral identifiers `app.gifdeck.library` and `app.gifdeck.library.messages`. It contains the build-7 UI and native scrolling behavior, with no search bar or compact-restoration workaround.

## Executed checks

- 29 macOS core tests passed with Swift 6: imports preserve original GIF/PNG bytes, saved copies reopen without their originals, content is deduplicated, invalid inputs do not discard existing content, removal leaves source files untouched, and a damaged index is rebuilt from the saved images.
- Preview tests exercise 37 simultaneous independent decoders, distinct animation frames and looping, bounded thumbnail size and frame delay, saved previews without their source, and static-image handling.
- Production privacy audit passed: selected-image picking only, no album sync, App Groups, broad Photos permission, network client, or automatic send operation.
- Both physical-device arm64 Release targets compiled with complete concurrency checking and compiler warnings treated as errors.
- IPA structure and integrity signatures passed validation. Both bundles contain build 9 and the neutral expected identifiers. No Apple provisioning profile or personal signing entitlement is embedded.
- The publication includes only source/resources, selected screenshots, documentation, and the release assets. Local device logs, key material, profiles, and signed development builds are excluded.

The supplied screenshots show build 7's compact library, expanded collection, and setup screen on an iPhone. Build 9 preserves that interface. No phone installation is performed as part of publication, and automated decoder checks do not substitute for runtime Messages testing.

## Device acceptance

1. Sign/install both bundles using your installer, then open Messages → GIFDeck Fresh. Verify Build 9 and no search bar.
2. Import animated GIFs and a static image from Photos and Files. Check persistence, duplicate handling, cancellation, progress, and failure feedback.
3. Scroll through compact and expanded libraries; verify lower rows remain reachable and visible GIFs animate. Check normal host expansion and the explicit presentation button.
4. Insert a GIF, press Send, and verify the recipient receives animation from the original attachment.
5. Check light/dark, Dynamic Type, VoiceOver, Reduce Motion/Transparency, landscape, and responsiveness with a large library.
