# MYFaces

A full Flutter app by mohammed: **60 original watch face styles** — including a **Kurdish collection** and **Kurdish Cities** faces with photorealistic artwork of Kurdish city symbols, made for Kurdish people (no other app has Kurdish faces) to
preview with the live time, customize, design your own in the Studio,
save to your collection, and — on iPhone — add to a paired Apple Watch
through Apple's ClockKit. Built to be published on the App Store by
mohammed in the future (see `PUBLISHING.md`).

> MYFaces is an independent app. It is not affiliated with, endorsed by,
> or sponsored by Apple Inc. Apple, Apple Watch, iPhone and App Store
> are trademarks of Apple Inc. All face artwork is original — drawn in
> Flutter code (`CustomPaint`) or generated for MYFaces; no Apple
> artwork is used.

## Features

- **Onboarding** welcome tour (skippable, replayable in Settings)
- **Home**: Kurdish Collection + Kurdish Cities banners, featured face
  of the day, trending row, categories, search, Studio banner
- **Kurdish collection (16)**: Newroz Sunrise, Roj Sun, Zagros Mountains,
  Erbil Citadel, Hawraman, Sulaymaniyah Peaks, Duhok, Kilim Pattern,
  Nergiz Flowers, Hinar, Halgurd Snow, Silav Typography (سڵاو),
  Kurdish Numerals (١٢٣), Temboor, Kurdish Chai, Golden Wheat
- **Kurdish Cities (10)**: photorealistic artwork of each city's symbol —
  Erbil Citadel + Choli Minaret, Sulaymaniyah Goyzha, Duhok dam lake,
  Zakho Delal Bridge, Amedi cliff town, Akre Newroz fire, Rawandiz
  Gali Ali Beg waterfall, Korek cable car, Kirkuk Citadel + Baba Gurgur,
  Halabja Ahmad Awa — with English + Sorani city labels
- **Gallery**: all 60 styles (the original 18, 16 Kurdish, 10 Kurdish
  Cities, and 16 more: Aurora, Galaxy, Ocean Deep, Desert Dunes, Forest,
  Sakura, Autumn Leaves, Winter Snow, Sunset, Marble, Carbon Fiber,
  Gold Luxury, Circuit Tech, Aviator, Diver, Bauhaus) with category
  filters, search, sorting (popular / name / newest) and grid/list views
- **Advanced customizer**: watch mockup (band, case, crown), live time,
  accent / band / case colors, complication toggles (heart rate, steps,
  weather, battery, date), always-on dim preview, randomize, reset,
  save design, favorite
- **MYFaces Studio**: pick any base style, colors and complications,
  name your design, save it (or hit "Surprise me")
- **My Collection**: saved designs + favorites, **persisted on-device**
  with `shared_preferences` (also theme, accent, clock format and
  onboarding state)
- **MYFaces Pro screen** (UI preview only — no real payments; StoreKit
  setup is required before charging, see `PUBLISHING.md`)
- **Settings**: dark/light/system theme, app accent color, 12/24-hour
  clock, Sorani script rendered with bundled Noto Sans Arabic (OFL); full Kurdish/Arabic localization planned, privacy, how to
  add a face, disclaimer
- **Add to Apple Watch** via a native Swift ClockKit bridge
  (`ios/Runner/WatchFaceChannel.swift`), with graceful messages on
  web/Android and when a `.watchface` file is not bundled yet
- Material 3, smooth animations, responsive phone + desktop layouts
  (bottom navigation on phones, side rail on wide screens)

## Run it

Built with **Flutter 3.50.4 (stable)** and **Dart 3.14.4**.

```bash
flutter pub get

flutter run -d chrome              # web preview
flutter run                        # phone / simulator / emulator

flutter build web --release --no-web-resources-cdn
flutter build apk --release        # Android
flutter build ipa --release        # iOS — needs a Mac + Xcode
```

## Project layout

| Path | What it is |
| --- | --- |
| `lib/main.dart` | The whole app, in organized sections (data, painters, screens) |
| `assets/city/` | Photorealistic Kurdish Cities artwork (10 WebP) |
| `assets/fonts/` | Noto Sans Arabic (OFL) for Sorani script |
| `ios/Runner/WatchFaceChannel.swift` | Native iOS bridge (ClockKit + WatchConnectivity) |
| `ios/WatchFaces/README.md` | How to create and bundle `.watchface` files |
| `PUBLISHING.md` | Step-by-step App Store checklist (incl. Pro/IAP) |
| `APP_STORE_LISTING.md` | Draft store listing |
| `tools/generate_icon.py` | Regenerates the MYFaces icon (all sizes) |
| `test/widget_test.dart` | Widget + unit tests |

## Status / honest limitations

- ✅ App, tests, web build and icon are done and verified.
- ⚠️ **No `.watchface` files are bundled yet** — create them on an
  iPhone/Mac (see `ios/WatchFaces/README.md`). Until then the iOS
  button explains what is missing; the photo-face route works today.
- ⚠️ **Swift bridge not compiled** (built on Linux; iOS needs a Mac
  with Xcode). Verify in Xcode before publishing.
- ⚠️ **Pro purchases not implemented** — UI placeholder only.
- ⚠️ Bundle ID placeholder: `com.mohammed.myfaces` — confirm/change
  before registering with Apple; it cannot change after publishing.
