# Your Adblocker for iPhone, iPad and Mac

A native ad and tracker blocker that works entirely on the device: no account, no server, no data collection.

- **Safari:** six content blockers, plus a Safari Web Extension for the rules Safari cannot apply natively, a toolbar popup and YouTube player ads.
- **All apps and browsers:** optional DNS protection, either filtered on the device through a DNS-only tunnel or by a filtering DNS service the user chooses.
- **Purchase:** 7-day free trial, then a one-time purchase that covers iPhone, iPad and Mac.

Privacy policy: [PRIVACY.md](PRIVACY.md).

## Build

Requirements: Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
# 1. Fetch the filter lists that ship inside the app (not committed).
./scripts/update-snapshot.sh

# 2. Build the Safari Web Extension's JavaScript (needs Node.js; output is not committed).
./scripts/build-webext.sh

# 3. Tell the build which team signs it (this file is not committed).
echo 'DEVELOPMENT_TEAM = <your team ID>' > Config/Local.xcconfig

# 4. Generate the Xcode project and open it. The script includes the DNS tunnel
#    target when DNS_TUNNEL_ENABLED is YES in Config/Base.xcconfig.
./scripts/generate.sh
open YourAdblocker.xcodeproj
```

To build under your own account, change `APP_BUNDLE_ID` in `Config/Base.xcconfig`; the App Group and extension identifiers follow from it.

Command-line builds need `-skipPackagePluginValidation` because SafariConverterLib uses a build plugin:

```sh
xcodebuild -project YourAdblocker.xcodeproj -scheme App \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build -skipPackagePluginValidation build
```

## Tests

| What | How |
|---|---|
| Core logic | `cd Packages/Core && swift test` |
| Conversion with the real lists | `cd Packages/Conversion && swift test` |
| App screens (simulator) | `xcodebuild … -scheme App test -only-testing:AppFlowTests` |
| Purchases against the local StoreKit file (use an iOS 18 simulator) | `xcodebuild … -scheme App test -only-testing:AppTests` |
| Switch our seven Safari extensions on in Settings | `xcodebuild … -scheme UITests test -only-testing:AppUITests/EnableBlockersTests` |
| Blocking in Safari, simulator | `./scripts/safari-check.sh` |
| Blocking in Safari, device | `./scripts/safari-check-device.sh <device id>` |

A manual list for real sites is in `docs/MANUAL_CHECKLIST.md`.

## Scripts

| Script | Purpose |
|---|---|
| `scripts/update-snapshot.sh` | Fetch the bundled filter lists |
| `scripts/build-webext.sh` | Build the Safari Web Extension's JavaScript |
| `scripts/generate.sh` | Generate the Xcode project, with or without the DNS tunnel |
| `scripts/verify-tunnel-flag.sh` | Build both tunnel variants and check what each contains |
| `scripts/check-license-placement.sh` | Check that the Safari popup does not mention the licence or the source |
| `scripts/make-icons.py` | Redraw the app icon and the extension icons |
| `scripts/screenshots.sh` | App Store screenshots in English and Turkish |
| `scripts/tag-release.sh` | Tag the commit a release was built from |

## Licence

GPL-3.0; see `LICENSE` and `THIRD_PARTY_NOTICES.md`.
