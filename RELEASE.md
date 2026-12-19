# Edveo mobile app — Release guide (Google Play and App Store)

Written 10 Dec 2026 from the app as it stands. Steps marked **[you]** are done by the account
owner in the Play Console, App Store Connect, Google Cloud or Firebase; the rest are done in this
folder.

---

## 0. Where things stand

| Item | Value now | Ready? |
| --- | --- | --- |
| App ID (Android package and iOS bundle ID) | `co.edveo.edveo` | Yes |
| Name under the icon | `Edveo` on Android and iOS | Yes |
| Version | `1.0.0+1` in `pubspec.yaml` | Yes for a first upload |
| Android target / compile SDK | 35 / 36 | Yes (Play needs 35+) |
| iOS minimum | 15.0 | Yes |
| Android release signing | Gradle reads `android/key.properties`; without it the build warns and signs with the debug key | **No — make the key (step 1.1)** |
| Push notifications | No `google-services.json` / `GoogleService-Info.plist`: app builds, push off | No — step 8.3 |
| SMS-code sign-in | Needs SMS on in super admin, higher daily limits and the hCaptcha key in the build | **No — step 2** |
| Privacy policy page | https://www.edveo.co/privacy-policy (rewritten for the app 19 Dec 2026, live) | Yes |
| Account deletion web page | https://www.edveo.co/delete-account (live 19 Dec 2026); app links privacy + terms (student Account, teacher Account & settings) | Yes |
| Store graphics | None in this folder | No — step 5 |
| Reviewer login | None | No — step 4 |
| Shorebird (`shorebird.yaml`) | App id set; CLI not installed on this Mac | Optional, later |
| Buying courses, Android (Razorpay) | Built; needs Google's alternative billing enrolment | **No — step 10.1** |
| Buying courses, iPhone (Apple) | Built; needs App Store products and server keys | **No — step 10.2** |

Don't upload to the stores until every **No** in bold is fixed.

---

## 1. One-time app changes before the first store build

### 1.1 Upload key and release signing (Android)

1. **[you]** Make the upload key (pick your own passwords; never commit the file):
   ```bash
   keytool -genkey -v -keystore ~/edveo-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Create `android/key.properties` (already ignored by git in Flutter projects — check):
   ```
   storePassword=<store password>
   keyPassword=<key password>
   keyAlias=upload
   storeFile=/Users/user/edveo-upload.jks
   ```
3. Done in `android/app/build.gradle.kts`: it reads `key.properties` and signs release builds
   with it. Without the file the build logs a warning and signs with the debug key, which Play
   refuses. Razorpay's keep rules are in `android/app/proguard-rules.pro`.
4. **Back up** the `.jks` file and both passwords outside this Mac. Losing it doesn't lose the app
   (Google keeps the real signing key), but resetting it needs a support request.

### 1.2 Release flags

Check the release build doesn't point at a test server: the API base is `https://api.edveo.co`.

### 1.3 App name

Done: `android:label="Edveo"` in `android/app/src/main/AndroidManifest.xml`.

---

## 2. Build

On this Mac the system Java is 25, which Gradle rejects. Build with the JDK 21 in
`~/Library/Java`, straight from `android/`:

```bash
cd edveo-mobile && flutter pub get && flutter analyze --no-pub && flutter test --no-pub
```

```bash
cd edveo-mobile/android && JAVA_HOME=$(ls -d ~/Library/Java/jdk-21*/Contents/Home) ./gradlew bundleRelease
```

**Human check before the SMS (required if the server has a captcha secret).** Without the matching
hCaptcha site key in the build, such a server refuses every sign-in code. Add to the Gradle command:

```bash
-Pdart-defines=$(printf 'EDVEO_HCAPTCHA_SITE_KEY=your-site-key' | base64)
```

For iOS: `flutter build ipa --release --dart-define=EDVEO_HCAPTCHA_SITE_KEY=your-site-key`.
The key's allowed domain must be `edveo.live`, or set `EDVEO_HCAPTCHA_HOST_URL` too.

Output: `build/app/outputs/bundle/release/app-release.aab`. Copy it to
`dist/Edveo-<version>-build<N>.aab`.

A test APK for phones, same way with `assembleRelease -Ptarget-platform=android-arm,android-arm64`
→ `build/app/outputs/flutter-apk/app-release.apk`.

**Version numbers.** Gradle reads the version from `android/local.properties`, which only
`flutter build` rewrites. For every new build raise it in **both** places:

- `pubspec.yaml` → `version: 1.0.1+2`
- `android/local.properties` → `flutter.versionCode=2`, `flutter.versionName=1.0.1`

Then check the built file really has the new code (Play once rejected an Edufill "build 3" that
was really code 2):

```bash
grep -r "versionCode" edveo-mobile/build/app/intermediates/merged_manifest*/release | head -2
```

Each upload needs a version code higher than every earlier one.

---

## 3. Google Play: account and app **[you]**

1. **Developer account** at https://play.google.com/console/signup. Choose **Organization**
   (needs a D-U-N-S number, store contact email and phone, website edveo.co; US$25 one-time).
   Personal accounts made after Nov 2023 must run a closed test with 12+ testers for 14 days
   before production.
2. **Create app**: name *Edveo*, default language English (India), App, Free, package
   `co.edveo.edveo`. A package name can be used in only one Play account, ever.
3. **App signing**: keep *Let Google manage and protect your app signing key*. After the first
   upload, copy the **App signing key** SHA-1 and SHA-256 from this page — needed in step 8.

---

## 4. Google Play: "App content" answers **[you]**

**Privacy policy** — https://www.edveo.co/privacy-policy

**App access** — *Some functionality is restricted*. Sign-in is by SMS code only, so give Google
two phone numbers on a demo academy, each with real content (a course with a video, a scheduled
class, a test, a fee record). Reviewers can't receive your SMS, so each number needs a fixed code
the server accepts for it, or the review fails at sign-in. **The server has no reviewer-number
option today (checked 19 Dec 2026): it has to be built before submitting.**

- Student: academy name, phone number, fixed code
- Teacher / creator: academy name, phone number, fixed code
- Note: "Choose 'I'm a student' or 'I'm an educator', search the academy, enter the phone number
  and the code above. Live classes need a class scheduled by the teacher."

Without logins the review is usually rejected.

**Ads** — No. **Advertising ID** — No.

**Content rating** — category Education. Say yes to users interacting (live-class chat,
community doubts with photos).

**Target audience** — 13–15, 16–17, 18+. Don't include under 13 unless you're ready for the
Families policy.

**Financial features** — None. That declaration covers loans, banking, trading and crypto; selling
courses is not one. Course sales in the app instead need the alternative billing enrolment in
step 10.1, and the Data safety form must list purchase history (below). **News / Health /
Government** — No.

**Data safety** — collected, encrypted in transit, not sold, deletion on request:

| Data | Why | Optional? |
| --- | --- | --- |
| Name, email, phone | Account | Required |
| User IDs | Account | Required |
| Photos (profile, answer sheets, community doubts, file manager) | App function | Optional |
| Video and audio (camera and mic in live classes, when turned on) | App function | Optional |
| Files and docs (uploaded lessons, answer sheets) | App function | Optional |
| User content (chat, discussions, notes) | App function | Optional |
| App activity (lesson progress, test answers, practice) | App function, reports for the academy | Required |
| Device IDs (push token) | Notifications | Optional |
| Purchase history (course orders; card details stay with Razorpay / Apple) | App function | Optional |

Firebase (push) and the live-class video service process data for us; that's not "sharing" in
Play's terms.

**Account deletion** — Play needs a **web link** as well as the in-app option. Put a page on
edveo.co that explains how to delete an account (and links to a request form or email) before
submitting.

**Foreground service** — only if the build declares one for live classes (it doesn't today). If
added later, Play asks for a short video of a class running with the screen locked.

---

## 5. Store listing **[you]**

| Field | Draft |
| --- | --- |
| App name (≤30) | Edveo — Learn and Teach |
| Short description (≤80) | Courses, live classes, tests and practice for students and educators. |
| Icon | 512×512 PNG, no transparency |
| Feature graphic | 1024×500 |
| Phone screenshots | 2–8, from a demo academy (no real student names) |
| Category | Education |
| Contact | support email and https://edveo.co |

Full description (≤4000), starting text:

> Edveo is one app for learners and the educators who teach them.
>
> For students
> • Watch your course lessons, read notes and resources, and pick up where you left off.
> • Download lessons to watch offline (Android).
> • Join live classes: see the teacher's screen and whiteboard, chat and raise your hand.
> • Take tests and see your results; practise chapter by chapter with a daily goal and streak.
> • Ask doubts in your academy's community.
> • See your fees and payments.
>
> For educators and coaching centres
> • Create courses, upload video and PDF lessons, and share a sales link.
> • Schedule live classes and webinars and teach from your phone.
> • Build quizzes from your question bank or with AI, and mark answers.
> • See which students are at risk and how ready they are for their exams.
>
> Sign in to your academy with your phone number, or sign up as an educator in a minute.

Screenshot list (see `FEATURES.md`): welcome / academy search, learner home, a course and lesson,
live class, test result, practice with daily goal, creator home, product editor, quiz analytics.

---

## 6. Internal testing, then production **[you]**

1. **Internal testing → Create new release** → upload the `.aab`, release name `1.0.0 (1)`.
2. Add testers' Gmail addresses, open the join link on each test phone, install from Play.
3. On a real phone check: student and educator sign-in by SMS code, educator sign-up by SMS
   code, a video lesson, buying a course (Razorpay test mode), an offline download, joining a live class (camera and mic), a test, practice, fees view, delete-account
   screen (don't confirm), push notification (after step 8.3).
4. **Production → Countries** → India (and others). **Create release → Add from library** →
   the same bundle. Notes: "First release of Edveo: courses, live classes, tests, practice and
   creator tools."
5. Review for a new account takes 1–7 days.

---

## 7. Every later Android update

1. Raise the version in `pubspec.yaml` **and** `android/local.properties` (step 2).
2. Build the bundle, check the version code.
3. Upload to Internal testing, check on a phone, then promote the same release to Production.

---

## 8. After the first Play upload: things tied to the signing key

Google re-signs the app with its own key, so use the fingerprints from step 3.3.

1. **Sign-in** is by SMS code only: nothing here depends on the signing key.
2. **Links that open the app** — the manifest has an `edveo://app/join/...` scheme and an
   `https` link filter. If those https links should open the app without asking, the site's
   `/.well-known/assetlinks.json` must list `co.edveo.edveo` with the **App signing SHA-256**.
   No such entry exists in `frontend/app/.well-known` today.
3. **Push** — add Android app `co.edveo.edveo` to the Firebase project the server sends through,
   put `google-services.json` in `android/app/`, raise the version and rebuild. The Gradle file
   turns push on by itself when the file is there.

---

## 9. App Store (iOS)

Needs a Mac with Xcode (this one) and an **Apple Developer Program** membership
(Organization, D-U-N-S, US$99 a year).

1. **[you]** In App Store Connect create the app: bundle ID `co.edveo.edveo`, name *Edveo*,
   primary language English (India), SKU `edveo-mobile`.
2. **Reviewer sign-in** — App Review needs a number that can receive the SMS code.
3. **Push on iOS** — add the iOS app in Firebase, put `GoogleService-Info.plist` in
   `ios/Runner/`, upload an APNs key to Firebase, and turn on Push Notifications and Background
   Modes → Remote notifications in Xcode.
4. In Xcode (`ios/Runner.xcworkspace`) set the Team under Signing & Capabilities.
5. Build and upload:
   ```bash
   cd edveo-mobile && flutter build ipa --release
   ```
   Then upload `build/ios/ipa/*.ipa` with the Transporter app (or Xcode → Organizer).
6. **TestFlight** — add internal testers, run the same phone checks as step 6.3. Offline
   downloads are Android-only, so expect them missing on iPhone.
7. **App Privacy** answers — same data as the Play table (step 4). Tracking: No.
8. **Review notes** — the same student and teacher phone numbers and codes as step 4, plus:
   "Courses are bought with Apple in-app purchase; fees for offline classes are paid to the
   academy outside the app and are only shown in the app." Apple can reject apps that link to
   outside payment for digital courses, so check that the app doesn't open a paying web page on
   iOS before submitting.
9. Camera, microphone and photo library texts are already in `Info.plist`.
10. Screenshots: 6.9" iPhone set is required (1320×2868 or 1290×2796); iPad only if iPad is
    supported.

Each upload needs a higher build number (the `+N` in `pubspec.yaml`).

---

## 10. Selling courses in the app

Decided 10 Dec 2026: Android pays with Razorpay, iPhone pays with Apple in-app purchase. Code:
`lib/features/student/purchase/course_purchase.dart` (app) and
`StorePurchaseUseCase::beginCourse` (backend).

### 10.1 Android: Razorpay **[you]**

Google Play normally requires Play Billing for digital courses. Razorpay inside the app is
allowed only after Edveo enrols in Google's **alternative billing for users in India**
(Play Console → Monetisation setup → Alternative billing). Do this before the first release that
contains the Buy button, or the app can be removed. Google still charges a service fee
(lower than Play Billing) on these sales and needs monthly reports of them.

The app uses each academy's own Razorpay keys (Settings → Student payment on the website), so the
money goes straight to the academy. Academies on Cashfree, PayU or PhonePe can't sell in the app
yet; their students see a message.

The app includes Google's billing library through the `in_app_purchase` package (used only on
iPhone). If Play asks about it, say the app does not use Play Billing.

### 10.2 iPhone: Apple in-app purchase **[you]**

One app serves every academy, so products are **price levels**, not courses. A ₹499 course is
sold as product `edveo_tier_499`, whatever the academy.

1. App Store Connect → the Edveo app → **In-App Purchases** → create one **Consumable** per
   price you want to support, product ID `edveo_tier_<rupees>` (e.g. `edveo_tier_199`,
   `edveo_tier_499`, `edveo_tier_999`), with the matching India price. Add a review screenshot
   of the Buy dialog to each.
2. Sign the **Paid Apps Agreement** and add bank and tax details (Business section).
3. Create an **In-App Purchase key** (Users and Access → Integrations → In-App Purchase) and
   download the `.p8` file.
4. On the server's `.env` (production steps are yours to run):
   ```
   EDVEO_IAP_ENABLED=true
   EDVEO_IAP_TIERS=199,499,999
   EDVEO_APPLE_IAP_BUNDLE_ID=co.edveo.edveo
   EDVEO_APPLE_IAP_ISSUER_ID=<issuer id>
   EDVEO_APPLE_IAP_KEY_ID=<key id>
   EDVEO_APPLE_IAP_KEY_BASE64=<base64 of the .p8 file>
   STORE_PURCHASES_ALLOW_TEST=true   # only while testing and in App Review
   ```
   then `php artisan config:cache` and reload PHP (OPcache).
5. A course whose price isn't in `EDVEO_IAP_TIERS` shows "can't be bought on iPhone yet".
6. **Money:** Apple pays Edveo, minus its 15–30% commission. Edveo then owes each academy for its
   sales; the server records each sale (gateway `app_store`, amount = the App Store price) but
   **does not pay academies automatically yet**. Decide how and when academies are paid before
   turning this on.
7. Refunds Apple grants are not passed to the server yet; access stays open.

## 11. Open questions for the owner

- Which company account owns the apps on Play and the App Store?
- The support email shown on the store pages.
- Where the account-deletion web page will live.
- Who keeps the backup of the upload key.
- Whether the iOS app ships at the same time as Android or later.
