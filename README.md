# Edveo mobile

Flutter app for creators, online educators, coaching teams, and their learners.

## Implemented workflows

- Pre-login “I’m an educator” / “I’m a student” selection. Sign-in is a mobile number and SMS code only. New educators verify their number, add name and email, choose a profile and enter their provisioned workspace.
- Educator profiles: YouTuber, online educator, solo tutor, coaching-centre owner, and school teacher. Returning owners enter directly after the code; owners of multiple workspaces choose one.
- Academy deep links preserve their academy while asking for the entry choice. The choice is onboarding context only; server-authenticated roles, capabilities, and modules still determine the workspace.
- Creator workspace: Home, Products, Live, Audience, More. Destinations follow account capabilities and plan modules.
- Native course drafts, exact minor-unit pricing, curriculum management, video/PDF uploads, publishing, and sales links.
- Safe product editing: preserve settings outside the mobile form and send the backend edit revision to detect concurrent changes.
- Native LiveKit classrooms: waiting room, remote video/screen sharing, shared whiteboard, microphone/camera controls, chat, hand raising, and attendance heartbeat. External providers open their issued join URLs.
- Course-linked live scheduling, Edveo webinars in the academy timezone, and optional learner notifications.
- Audience: existing learner management plus paginated leads, lead creation, and WhatsApp follow-up links.
- Sales: authorised payment receipts and managed-payment settlements. Receipt PDFs use short-lived server-issued links.
- Learner workspace: Home, My Learning, optional Live and Community, Account. Tests/results remain under Account for exam-enabled plans.
- Course discovery, discussions/replies, lesson notes, resource access, and the notification inbox.
- Android video downloads with quality selection, a seven-day access check, account/tenant isolation, watermark retention, and queued watch-progress reports.
- Bundled Roboto fonts for consistent offline rendering; license in `assets/fonts/Roboto_LICENSE.txt`.

## Boundaries

Educator registration is native through an SMS code (Indian numbers). Product checkout uses the existing website. Digital products currently use resource courses. This change does not add native recurring billing, affiliate management, refunds, coupon authoring, AI content authoring, or push-token registration. The notification inbox reads server notifications.

Offline HLS is Android-only. A recent learner identity is cached in secure storage so downloads can reopen offline for up to seven days; signing out removes this identity. Camera and microphone start off. Actual live credentials, device permissions, storage/CDN configuration, and payments still need device validation with a staging account before store release. The review APK is a debug build, not a signed store release.

## Backend companion changes

Deploy the matching backend changes with this app:

- The financial summary endpoint requires `fee.view`; creator teams without finance access do not request it.
- Video playback tokens include the lesson's `downloadable` flag; the app fails closed when this is absent.
- Mobile course structure and lesson lookup include PDF/document/image resources.
- Resource lessons return their `file_type` and use the existing enrolment-authorised resource URL endpoint instead of the video signer.

The backend mobile regression suite covers resource enrolment and existing live access boundaries.

## Development

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

API base: `https://api.edveo.co`. Authentication and API requests retain the tenant header and token-refresh flow. Media uploads/downloads use separate HTTP clients and never forward the API bearer token to the CDN.

The mobile UI uses the supplied Edveo artwork, bundled EdveoSans typography, neutral surfaces, and a restrained violet accent. Creator home prioritises account metrics and real product previews. Creator and learner course cards share cover treatments; learner actions open the existing course flow. Welcome, academy search, sign-in, navigation, course details, and playback use the same visual direction.

`creator_flows_test.dart` and `premium_ui_test.dart` write review previews with illustrative test data:

- `build/mobile-previews/creator-home.png`
- `build/mobile-previews/welcome.png`
- `build/mobile-previews/sign-in.png`
- `build/mobile-previews/learner-library.png`

Layout checks cover 320px phones, enlarged text, keyboard-open sign-in, and working course/View all destinations. Previews use fallback covers where a fixture has no image. Test on physical Android/iOS devices with real academy artwork before release. Android debug review output: `build/app/outputs/flutter-apk/app-debug.apk`.


## Native educator signup deployment

Deploy the matching backend before testing signup against `https://api.edveo.co`:

- Run migration `2027_05_16_000001_allow_otp_before_a_tenant_exists`.
- `POST /api/mobile/educator-onboarding/code`: texts a code (hCaptcha first). `start`: checks it. Existing owners receive a normal session; new users receive a short-lived opaque setup ticket.
- `POST /api/mobile/educator-onboarding/complete`: accepts that ticket, name, email (unverified) and a fixed profile code. The backend chooses the tenant category, owner role, institution type and eligible plan. It provisions through the existing tenant orchestrator and returns an app session plus the actual academy slug.
- YouTuber, online educator, solo tutor and school teacher create `standalone_teacher` workspaces. Coaching centre creates an `edtech` workspace for an online coaching business. School teacher describes an individual, not a school institution.
- Configure an active public self-signup plan for each supported country/category. Solo signup prefers the existing self-serve-free SKU, then a trial. Coaching signup requires an eligible EdTech trial. Optional `MOBILE_EDUCATOR_SOLO_PLAN_CODE` and `MOBILE_EDUCATOR_COACHING_PLAN_CODE` select an exact eligible catalog plan. Paid plans are never silently assigned.
- SMS must be enabled and ready in super admin. Workspaces created this way send codes without being in the SMS pilot list. All sign-up codes share one daily bucket (the per-institute daily limit).
- `MOBILE_EDUCATOR_SIGNUP_ENABLED` defaults to true. The temporary setup ticket expires after 15 minutes. Public signup requests do not attach an existing tenant bearer token or trigger token-refresh redirects.
- The SMS-verified phone is the sign-in factor. Native signup leaves public academy contact fields empty and does not copy account contact into the public homepage. Plan capabilities and quotas remain authoritative; choosing a profile never modifies access in another academy.

`educator_signup_test.dart` writes `build/mobile-previews/educator-number.png`, `educator-details.png`, and `educator-profile.png` with illustrative data. Backend coverage includes wrong and reused codes, each profile, a usable mobile session, retries, expired tickets, privilege tampering, blocked owners and workspace isolation.
