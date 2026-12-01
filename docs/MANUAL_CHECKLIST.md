# Manual checklist for real sites

Automated checks (`scripts/safari-check.sh`, `scripts/safari-check-device.sh`) use a local test page. This list is for a person with a device in hand, before each release. Run it on an iPhone, an iPad and a Mac, in Safari, with the default categories and all six content blockers switched on.

For each site: load the home page and one article, scroll to the end, and note anything in the right-hand column.

## Sites

| Site | What to look for |
|---|---|
| eksisozluk.com | No banner above the first entry, no product strip at the bottom |
| hurriyet.com.tr, sozcu.com.tr, ntv.com.tr, cnnturk.com | No banners between articles, no sticky footer ad, no sponsor banner linking to an ad server |
| sahibinden.com, hepsiburada.com, trendyol.com | Search, product pages, basket and login still work |
| youtube.com | Site works; player ads run fast and muted and are skipped when possible |
| google.com, bing.com | Search works; sponsored results are not expected to be removed |
| nytimes.com, theguardian.com, bbc.com | No banners; article text and images intact |
| reddit.com, x.com | Feed loads, images and video play |
| A bank and e-Devlet (turkiye.gov.tr) | Login pages load and work |
| speedtest.net | Test runs to the end |

## What counts as a problem

| Observation | Action |
|---|---|
| An ad is visible | Note the site and what the ad looks like; check it is not a search or shopping result |
| Page is blank, a button does nothing, a video does not start, login fails | Add the site to Allowed sites and reload. If that fixes it, record the site: a list rule breaks it |
| Empty boxes where ads were | Cosmetic only; record it |

## App checks

- Switch "Safari protection" off: ads return after reloading the page. Switch it on again: they disappear.
- Add the current site to Allowed sites: ads return on that site only.
- Switch a category off and on: the rule count in the header changes and settles.
- Open the app with no network: protection still reports on; "Update now" fails quietly.
- Details screen: no blocker shows an error, "Rules left out" is 0.

## Record

Date, device, OS version, app version, and for every problem: site, page, what happened, screenshot.

## Checks that cannot be automated

Run these on a real iPhone with the release candidate. Write down the device, the
iOS version and the result of each.

### DNS protection: network changes

Switch DNS protection on ("On this device") and open a page after each step; pages
must load and `doubleclick.net` must stay unreachable (Details → DNS counters grow).

1. Wi-Fi → mobile data (switch Wi-Fi off), and back.
2. Aeroplane mode on for 10 seconds, then off.
3. Lock the phone for 10 minutes, unlock, open a page at once.
4. Join a second Wi-Fi network.
5. Add the current Wi-Fi under "Wi-Fi networks without DNS protection": the VPN
   icon must disappear within a few seconds; remove it and the icon returns.
6. Join a Wi-Fi with a sign-in page (café, hotel): the sign-in page must appear. If
   it does not, note the network; this is the known weak spot of DNS tunnels.
7. iOS 27: watch for the Connectivity Assist notice and note its wording.

### DNS protection: battery

1. Charge to 100 %, DNS protection on, use the phone normally for a day.
2. Settings → Battery → Your Adblocker: note the percentage. Above 5 % of the day's
   use is a problem to investigate.

### Background refresh

1. Run `scripts/device-check.sh <device>`: it prints whether iOS accepted the
   request (`pending=1`) and how long each step takes (each must stay well under
   30 seconds).
2. Leave the phone on charge and Wi-Fi overnight without opening the app. Next
   day, Home → "Last check" must be newer than the evening before.
3. If Background App Refresh is off in Settings, the lists only update when the
   app is opened; this is expected.

### YouTube in Safari

The names the module relies on were checked against YouTube's player code on
2026-12-01 (`#movie_player`, `.html5-video-player`, `ad-showing`,
`.ytp-skip-ad-button`, `.ytp-ad-skip-button`, `.ytp-ad-skip-button-modern`). An ad
cannot be forced, so:

1. Signed out, open five popular videos on youtube.com in Safari.
2. When an ad starts it must run fast and silent and the skip button must be
   pressed as soon as it appears; afterwards the video plays at normal speed with
   sound.
3. Repeat on m.youtube.com on the iPhone and on the Mac.
