# Signing GIFDeck

Release IPAs contain ad-hoc integrity signatures only. They do not contain an Apple development/distribution certificate, team identifier, provisioning profile, or personal signing entitlement.

| Bundle | Public identifier |
|---|---|
| iPhone app | `app.gifdeck.library` |
| Messages extension | `app.gifdeck.library.messages` |

The iOS/Messages display name is GIFDeck Fresh. The public release is version 1.1, build 9. The running Messages header displays its actual build number.

Use your signing installer to provision and sign both bundles. Preserve `PlugIns/GIFDeckMessages.appex`, sign the extension before the containing app, and package the complete Payload. The capability entitlement files are empty: App Groups are not required.

Changing a bundle identifier requires updating the extension identifier consistently and providing matching profiles. The app identity determines its private library; a new identity has separate storage. Installation duration comes from your signing provider's actual certificate/profile, not from the chosen bundle name.

Validate a provider-signed package with:

```sh
python3 Scripts/validate-ipa.py path/to/signed.ipa --require-provisioned
```

For a custom identifier, adapt the script's expected identifiers to match. Keep certificates, profiles, private keys, passwords, and developer-team settings outside tracked source. `Config/Signing.local.xcconfig` and common credential/profile formats are ignored.
