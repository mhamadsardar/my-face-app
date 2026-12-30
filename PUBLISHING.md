# Publishing MYFaces on the App Store

A step-by-step checklist for mohammed. The app code is done; publishing is
mostly accounts, signing, and store paperwork. **Nothing here has been done
for you** — enrollment, signing and submission are yours to do, in your name.

> Current placeholder bundle ID: **`com.mohammed.myfaces`**
> Confirm you own/want this identifier (reverse-domain style). You can
> change it now; you **cannot** change it after the app is published.

---

## 0. What you need

- [ ] An **Apple ID** (the one you will publish under).
- [ ] **Apple Developer Program** membership — **$99/year**
      (developer.apple.com/programs). Required to publish on the App Store.
      Enroll as an individual unless you have a registered company.
- [ ] A **Mac with current Xcode** to build and sign the iOS app.
      iOS apps cannot be built or signed on Linux or Windows.
      - No Mac? Options: buy/borrow one, rent a cloud Mac, or use a cloud
        CI service with macOS builders (e.g. **Codemagic**, which has
        Flutter + App Store publishing support). You still need the
        Developer Program membership and your signing certificates.
- [ ] An **iPhone paired with an Apple Watch** to create `.watchface`
      files and to test (see `ios/WatchFaces/README.md`).
- [ ] A public **privacy policy URL** and **support URL** (a simple page
      on any website you control, e.g. GitHub Pages, is fine).

## 1. Create and bundle the `.watchface` files

The gallery previews are drawn in Flutter, but a real one-tap "Add to
Apple Watch" needs a `.watchface` file per style, created from an Apple
face configured in the Watch app. Full workflow:
[`ios/WatchFaces/README.md`](ios/WatchFaces/README.md).

- [ ] Create one `.watchface` per style you want to offer (file name must
      match the face id, e.g. `neon.watchface`, `sport-rings.watchface`).
- [ ] Add them to the Xcode project (Runner target → Copy Bundle Resources).
- [ ] Remember: complications inside a distributed `.watchface` must come
      from apps with a valid App Store ID. If a complication's app is not
      installed, that slot shows empty for the user.

Until this step is done, the in-app button shows a clear "file not bundled
yet" message instead of failing silently, and users can still use the
photo-face route.

## 2. Register the bundle ID

1. Go to developer.apple.com → Certificates, Identifiers & Profiles →
   Identifiers → **+**.
2. Choose **App IDs → App**, enter the bundle ID
   (`com.mohammed.myfaces` or your replacement).
3. No special capabilities are required for ClockKit face sharing or
   WatchConnectivity pairing checks. (If you later add a watchOS companion
   app or complications of your own, revisit this.)

If you change the bundle ID, update it in:
- Xcode: Runner target → Signing & Capabilities → Bundle Identifier
  (or `PRODUCT_BUNDLE_IDENTIFIER` in `ios/Runner.xcodeproj/project.pbxproj`)
- Android (optional, for consistency): `applicationId` in
  `android/app/build.gradle.kts`

## 3. Create the App Store Connect record

1. Go to appstoreconnect.apple.com → My Apps → **+ → New App**.
2. Platform: iOS. Name: see `APP_STORE_LISTING.md` (must be unique on the
   store — have 2–3 alternatives ready). Primary language, bundle ID,
   SKU (any internal code, e.g. `myfaces-001`).
3. Fill in the listing from `APP_STORE_LISTING.md`: subtitle, description,
   keywords, category (**Utilities** or **Lifestyle**), support URL,
   privacy policy URL, age rating questionnaire.
4. **Privacy labels** ("App Privacy" section): this app collects no data
   and has no analytics/ads, so you can declare "Data Not Collected" —
   as long as that stays true. If you add analytics later, update this.

## 4. Build and upload with Xcode / Flutter (on the Mac)

```bash
flutter pub get
flutter build ipa --release
```

Then upload `build/ios/ipa/*.ipa` with **Transporter** (free on the Mac
App Store) or Xcode Organizer. First time, open `ios/Runner.xcworkspace`
in Xcode, select your team under Signing & Capabilities, and let Xcode
manage signing automatically. Also verify `WatchFaceChannel.swift`
compiles — it was written on Linux and never compiled (see README).

Before building, bump the version in `pubspec.yaml` (`version: 1.0.0+1` —
name + build number; every upload needs a new build number).

## 5. TestFlight (strongly recommended)

1. In App Store Connect → TestFlight, add yourself as an internal tester.
2. Install the build on your iPhone, pair your watch, and test:
   - [ ] Every face's "Add to Apple Watch" opens the Watch app and adds.
   - [ ] Faces look right on the actual watch (all sizes you support).
   - [ ] Photo-face instructions work.
   - [ ] Dark/light theme, favorites, search.
3. Fix, bump build number, re-upload as needed.

## 6. Screenshots and review

- [ ] Screenshots: required sizes change over time; App Store Connect
      shows what is needed (currently 6.9″ and 6.5″ iPhone, plus iPad if
      you support it). Use the gallery, a customizer screen, and favorites.
      Do **not** use Apple's marketing images or watch product photos.
- [ ] **App Review notes**: explain that faces are original artwork,
      that "Add to Apple Watch" uses ClockKit (`CLKWatchFaceLibrary`)
      with bundled `.watchface` files, and how the reviewer can test
      (a paired watch helps; the gallery/customizer work without one).
- [ ] Submit for review. Typical review time is 1–3 days; rejections come
      with a reason and you can reply/fix/resubmit.

## 7. Trademark rules — read this

Apple is strict here, and this is the most likely rejection reason for
watch-face apps:

- **Do not** put "Apple Watch", "Apple", or similar in the **app name or
  subtitle** in a way that implies it is an official Apple app.
  "MYFaces" is safe; "Apple Watch Faces" is not.
- You may refer to compatibility descriptively in the description, e.g.
  "faces for your Apple Watch", and you should keep the disclaimer:
  *"Not affiliated with Apple Inc. Apple Watch is a trademark of
  Apple Inc."* (already in the app and in `APP_STORE_LISTING.md`).
- **Do not** copy Apple's face artwork, icons, or screenshots. Every face
  in this app is original and drawn in code — keep it that way. When you
  create `.watchface` files, configure them yourself; don't redistribute
  faces someone else shared with you.
- Avoid names of Apple face styles as your *product* name. Generic style
  names inside the gallery (Minimal, Neon, Analog…) are descriptive.

## 7b. MYFaces Pro (in-app purchases) — not live yet

The app contains a **MYFaces Pro screen (UI only)**. No payment code is
implemented and nothing can be charged. Before charging money you must:

- [ ] Create the subscription / non-consumable products in App Store
      Connect (Monthly, Yearly, Lifetime — prices in the app are
      placeholders).
- [ ] Sign the Paid Applications agreement and add banking/tax info.
- [ ] Implement StoreKit (e.g. the `in_app_purchase` Flutter package):
      product loading, purchase, **restore purchases**, receipt/entitlement
      checks, and handling pending/failed states.
- [ ] Gate the Pro features (unlocks, unlimited designs) on entitlement.
- [ ] Test in the StoreKit sandbox and with TestFlight.
- [ ] Add subscription terms + privacy policy links on the paywall
      (Apple requires these) and declare purchases in App Review notes.

Until then, keep the in-app "preview only" wording so users are not misled.

## 8. After launch

- Reply to reviews, fix bugs, add faces (new `.watchface` files + gallery
  entries in `lib/main.dart`).
- Each update: bump version/build, `flutter build ipa`, upload, submit.
- Keep the $99/year membership active or the app is removed from sale.

---

### Quick reference

| Item | Value |
| --- | --- |
| App display name | MYFaces |
| Bundle ID (placeholder) | `com.mohammed.myfaces` |
| Version | 1.0.0+1 (in `pubspec.yaml`) |
| Category | Utilities (or Lifestyle) |
| Data collection | None |
| Minimum iOS for face adding | iOS 14 (ClockKit) |


## Kurdish collection — your differentiator

MYFaces' selling point is that no other watch-face app has Kurdish
faces. Lead with it everywhere: the Home banners, the first App Store
screenshots (Kurdish Collection, Kurdish Cities gallery, Erbil
customizer), the subtitle and keywords (kurdish, newroz, kurdistan,
erbil, hewler, sulaymaniyah, zakho). The 10 Kurdish Cities faces use
photorealistic artwork in `assets/city/`; make sure you keep the
rights paperwork for generated artwork with your App Store records.
Sorani labels render with the bundled Noto Sans Arabic font (OFL
license in `assets/fonts/LICENSE-Noto.txt`) — keep that license file
in the project.

---

## Codemagic signed TestFlight workflow (`ios-testflight`)

`codemagic.yaml` now has two workflows: `ios-workflow` (unsigned IPA,
no secrets) and `ios-testflight` (signed, uploads to TestFlight).
**No secrets are in the repository.** Signing uses Codemagic's App
Store Connect integration and an environment variable group.

Steps only you can do:

1. Join the Apple Developer Program ($99/year) with your Apple ID.
2. In App Store Connect, create the app record for bundle ID
   `com.mohammed.myfaces` (or change the bundle ID everywhere first:
   Xcode project, `codemagic.yaml` `BUNDLE_ID` + `bundle_identifier`).
   Note the numeric Apple ID shown in App Information.
3. In App Store Connect > Users and Access > Integrations, create an
   App Store Connect API key (Admin or App Manager role). Download the
   `.p8` file once and note Issuer ID + Key ID. Never commit these.
4. In Codemagic > your app > Settings > Integrations, connect App
   Store Connect with that key and name the integration `codemagic`
   (must match `integrations: app_store_connect: codemagic` in YAML),
   or rename it in the YAML to match.
5. Create a certificate private key on your own computer (once, keep
   the file safe and reuse the same key for every build so Codemagic
   reuses the same distribution certificate instead of creating new
   ones until Apple refuses):
   `openssl genrsa -out certificate_private_key.pem 2048`
   In Codemagic > Environment variables, create group
   `appstore_credentials` and add two **secret** variables:
   - `APP_STORE_APPLE_ID` = the numeric Apple ID from step 2
   - `CERTIFICATE_PRIVATE_KEY` = the full contents of
     `certificate_private_key.pem` (including the BEGIN/END lines)
   Mark both **Secret**. Never commit the key, the `.p8` file, or
   these values to the repository; the workflow only reads them from
   the secret group (`--certificate-key=@env:CERTIFICATE_PRIVATE_KEY`).
6. In App Store Connect > TestFlight, create a beta group named
   `Internal Testers` and add yourself, or change `beta_groups` in
   the YAML.
7. Run the `ios-testflight` workflow in Codemagic. It fetches/creates
   signing files, builds a signed IPA and submits to TestFlight.
8. Wait for Apple processing, answer export-compliance if asked, then
   install via the TestFlight app on your iPhone and test with your
   paired Apple Watch (especially faces with bundled `.watchface`
   files and the photo-face route).
9. For App Store release later: complete listing/screenshots/privacy
   in App Store Connect, select the TestFlight build, submit for review.
