# Third-party notices

Your Adblocker is licensed under the GNU General Public License, version 3 (see `LICENSE`). It includes or downloads the following work by others. Versions are the ones used when this file was last updated (2026-11-30).

## Software built into the app

| Component | Version | Licence | Source |
|---|---|---|---|
| SafariConverterLib (ContentBlockerConverter, FilterEngine), © AdGuard Software Ltd | 4.3.2 | GPL-3.0 | <https://github.com/AdguardTeam/SafariConverterLib> |
| DnsLibs (AGDnsProxy), © AdGuard Software Ltd. Only in builds with Local filtering | 2.8.45 | Apache-2.0 | <https://github.com/AdguardTeam/DnsLibs> |
| swift-psl (PublicSuffixList), © Andrey Meshkov | 1.1.x | MIT | <https://github.com/ameshkov/swift-psl> |
| PunycodeSwift, © Gumob | 3.0.0 | MIT | <https://github.com/gumob/PunycodeSwift> |
| @adguard/safari-extension, © AdGuard Software Ltd | 4.1.0 | GPL-3.0 | <https://github.com/AdguardTeam/SafariConverterLib/tree/master/Extension> |
| @adguard/scriptlets, © AdGuard Software Ltd | 2.2.9 | GPL-3.0 | <https://github.com/AdguardTeam/Scriptlets> |
| @adguard/extended-css, © AdGuard Software Ltd | 2.1.1 | GPL-3.0 | <https://github.com/AdguardTeam/ExtendedCss> |
| webextension-polyfill, © Mozilla | 0.12.0 | MPL-2.0 | <https://github.com/mozilla/webextension-polyfill> |

The npm packages above bring further small dependencies into the bundled JavaScript; their licence texts are kept as comments in the built files (`WebExtension/Resources/*.js`).

DnsLibs is distributed as a binary framework. Its licence text ships inside the framework's release archive and is available at <https://github.com/AdguardTeam/DnsLibs/blob/master/LICENSE.md>.

## Design and code adapted from other projects

| Project | Licence | What was taken |
|---|---|---|
| AdGuard for iOS, © AdGuard Software Ltd | GPL-3.0 | The split of filters into six content blockers, the JSON size limits for content blockers, the staged background update, and the split-tunnel settings for DNS filtering. See `docs/ADGUARD_NOTES.md`. |
| DnsLibs sample tunnel, © AdGuard Software Ltd | Apache-2.0 | The tunnel network settings and the use of `AGDnsTunListener` in `Tunnel/PacketTunnelProvider.swift`. |
| Your Adblocker for Chrome (same author) | GPL-3.0 | The YouTube ad handling in `WebExtension/js/src/youtube.js` and the rules in `filters/your-adblocker.txt`. |

## Filter lists

The lists are bundled as a snapshot and updated from the addresses below.

| List | Licence | Source |
|---|---|---|
| AdGuard Base, Mobile Ads, Tracking Protection, Mail Tracking Protection, Social Media, Cookie Notices, Popups, Mobile App Banners, Other Annoyances, Widgets filters; AdGuard Russian, German, Japanese, Dutch, Spanish/Portuguese, Turkish, French, Ukrainian, Italian, Polish and Chinese filters, © AdGuard Software Ltd and contributors | GPL-3.0 | <https://github.com/AdguardTeam/AdguardFilters>, distributed through <https://github.com/AdguardTeam/FiltersRegistry> |
| EasyList, included in the AdGuard Base filter, © The EasyList authors | GPL-3.0-or-later or CC BY-SA 3.0-or-later | <https://easylist.to/> |
| Scam Blocklist by DurableNapkin | MIT | <https://github.com/durablenapkin/scamblocklist> |
| AdGuard DNS filter (Local filtering), © AdGuard Software Ltd and contributors; a compilation that includes rules from other lists named in its header | GPL-3.0 | <https://github.com/AdguardTeam/AdGuardSDNSFilter> |
| Your Adblocker filter (`filters/your-adblocker.txt`) | GPL-3.0 | this repository |

Not shipped, and why: the Phishing URL Blocklist contains OpenPhish data, whose terms forbid commercial use without written consent.

## Tools used only to build

XcodeGen (MIT), esbuild (MIT), swift-argument-parser (Apache-2.0, a dependency of SafariConverterLib's command-line tool).
