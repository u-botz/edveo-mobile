# Edveo mobile app — User flows: student and tutor

Written 10 Dec 2026 from the app's code (`lib/app/router.dart`, the two shells and their
screens). "Tutor" here means anyone in the educator workspace: YouTubers, online educators, solo
tutors, coaching-centre owners and school teachers.

Diagrams use Mermaid; they draw on GitHub and in VS Code's Markdown preview.

**What decides what a person sees.** After sign-in the server says who the person is. Learners go
to the student workspace; anyone allowed into the creator workspace goes to the tutor workspace;
anyone else is signed out and sent back to the start. Tabs and menu items then appear only when
the academy's plan has the module or the person's role has the permission (noted as *if …*).

---

## 1. Opening the app (everyone)

```mermaid
flowchart TD
    A[Open app] --> B{Signed in on this phone?}
    B -- Yes --> R[Loading your workspace]
    B -- No --> C["Choose your experience:<br/>I'm a student / I'm an educator"]
    L[Academy link<br/>edveo://app/join/slug] --> C
    C -- Student --> S[Student sign-in, section 2]
    C -- Educator --> T[Tutor sign-in, section 4]
    R --> D{Who is this?}
    D -- Learner, online --> SH[Student workspace]
    D -- Learner, offline --> OFF[Offline downloads only]
    D -- Educator / staff --> TH[Tutor workspace]
    D -- Neither --> X[Signed out, back to start]
    R -. no connection .-> E[Could not connect · Try again]
```

- A signed-in person skips the start screens and lands straight in their workspace.
- An academy link keeps that academy picked while asking "student or educator".
- If the session runs out and can't be refreshed, the app goes back to the start screen.
- If the app was opened from a notification, that notification's page opens on top of the home
  screen.

---

## 2. Student: first sign-in

```mermaid
flowchart TD
    A[I'm a student] --> B["Find your academy<br/>(type a link or code, or search by name)"]
    B --> C[Pick the academy]
    C --> D[Welcome back · sign in to your academy]
    D --> E{How?}
    E -- Email + password --> F[Sign in]
    E -- Google --> G{Google allowed<br/>for this academy?}
    G -- Yes --> F
    G -- No --> H[Message: use email and password]
    D --> FP[Forgot password?]
    D --> CA[Choose another academy] --> B
    F --> I[Student workspace · Home]
```

Errors the student may see: "Email and password are required", "No account found for your Google
identity in this academy. Contact your admin", "Too many attempts. Please wait and try again".
Students can't create an account in the app; the academy gives them one.

---

## 3. Student workspace

Bottom tabs: **Home · My Learning · Live** *(if the live classes module is on)* **· Community**
*(if the forum module is on)* **· Account**.

Account menu: Explore courses · Tests & results *(if exams)* · Practice *(if chapter practice)* ·
Downloads · Fees & payments *(if LMS)* · Payment receipts · Notifications · Profile & security ·
Log out.

### 3.1 Continue learning

```mermaid
flowchart LR
    H[Home] --> N[Next lesson card] --> L[Lesson]
    H --> ML[My Learning] --> CD[Course page<br/>chapters and lessons] --> L
    L --> V[Video: resumes where they stopped]
    L --> T[Text lesson / PDF / document / image]
    L --> NT[Take a lesson note]
    H --> EX[Explore courses] --> BUY[Buy course / Join for free, see 3.2]
```

### 3.2 Buy a course

```mermaid
flowchart TD
    A[Account → Explore courses] --> B{Course price}
    B -- Free --> F[Join for free] --> OK
    B -- Paid --> P{Phone}
    P -- Android --> R[Razorpay payment sheet<br/>UPI, card, netbanking, wallet]
    R -- paid --> V[App confirms with the server] --> OK
    R -- cancelled / failed --> MSG[Message, nothing charged]
    R -- wallet app --> W[Access opens when the payment arrives]
    P -- iPhone --> AP{Course price is an<br/>App Store price level?}
    AP -- No --> NO[Message: can't be bought on iPhone yet]
    AP -- Yes --> C[Confirm App Store price] --> AS[Apple payment sheet]
    AS -- paid --> RD[App sends the purchase to the server] --> OK
    OK[You're enrolled · course in My Learning]
```

- Android uses the academy's own Razorpay, exactly like the website. An academy on another
  payment provider (Cashfree, PayU, PhonePe) gets "can't be used in the app yet".
- If the app loses its answer after paying, access still opens: Razorpay tells the server
  directly, and an unfinished Apple purchase is sent again the next time the app opens.
- Programmes still open their page on the website.

### 3.3 Watch offline (Android)

```mermaid
flowchart LR
    L[Lesson the tutor allows to download] --> Q[Pick quality] --> D[Downloads]
    D --> W[Watch with no internet<br/>up to 7 days since last online check]
    W --> P[Progress saved, sent when back online]
    O[Open app with no internet] --> OD[Offline downloads screen]
```

Signing out removes the downloads' access on that phone.

### 3.4 Join a live class

```mermaid
flowchart TD
    A[Home: next class card<br/>or Live tab: Upcoming] --> B{Class type}
    B -- Edveo Live --> C[Join class]
    B -- Zoom / Meet / YouTube --> Z[Opens that app or link]
    C --> W[Waiting for your host]
    W -- host lets them in --> IN[You're in the class]
    W -- host declines --> DEC[Message: contact your educator]
    IN --> F[See teacher video, screen share, whiteboard<br/>Chat · Raise hand · Camera and mic, both off at start]
    F --> LV[Leave class · can rejoin while it's open]
```

If camera or microphone permission is refused, the app says to allow it in phone settings.
Attendance is recorded while the student stays in the class.

### 3.5 Take a test

```mermaid
flowchart TD
    A[Account → Tests & results] --> B[Test list]
    B --> S[Start screen: time, marks, rules]
    S --> ST[Start exam / Continue exam]
    ST --> Q[Answer questions<br/>Next · Previous · Mark for review · Clear answer]
    Q --> SV[Answers saved as they go<br/>'Not saved — retrying' when offline]
    Q --> PAPER{Paper answers needed?}
    PAPER -- Yes --> UP[Photograph each page or choose a PDF, in order]
    PAPER -- No --> SUB
    UP --> SUB[Submit]
    SUB --> R[Result]
    R --> HIS[Test history · Retake if allowed]
```

The timer starts on "Start exam" and keeps running if the student leaves the screen.

### 3.6 Practise

```mermaid
flowchart LR
    A[Account → Practice] --> B[Pick exam, then chapter or topic]
    B --> F[Optional filter: previous-year only]
    F --> Q[Answer, checked at once with explanation]
    Q --> SV[Save a question]
    Q --> G[Counts toward the daily goal and streak]
    A --> RM[Redo mistakes]
```

### 3.7 Community, fees and notifications

- **Ask a doubt:** Community tab → Ask a doubt → type, add a photo (camera or gallery) → post.
  Others reply.
- **Fees:** Account → Fees & payments → dues, overdue, payments made, how to pay. View only;
  paying happens outside the app.
- **Notifications:** bell on Home or Account → Notifications.
- **Leave:** Account → Profile & security → change password or delete account; or Log out.

---

## 4. Tutor: getting in

### 4.1 New tutor (sign up with a mobile number)

```mermaid
flowchart TD
    A[I'm an educator] --> G[Mobile number → SMS code]
    G --> K{Number already owns an academy?}
    K -- One --> W[Tutor workspace]
    K -- Several --> P[Pick a workspace] --> W
    K -- No --> PH[Name and email]
    PH --> PR["Choose a profile:<br/>YouTuber · Online educator · Solo tutor ·<br/>Coaching-centre owner · School teacher"]
    PR --> SET["We're getting your teaching space ready"]
    SET --> W
```

The academy is created by the server from the chosen profile and the plans open in India (SMS
codes go to Indian numbers only). Its SMS sign-in is on from the start. The sign-up step expires
after 15 minutes.

### 4.2 Existing tutor or academy staff

I'm an educator → **Sign in to an existing academy** → find the academy → mobile number and
SMS code → Tutor workspace.

---

## 5. Tutor workspace

Bottom tabs: **Home · Products** *(if allowed to view courses)* **· Live** *(if live classes
module and permission)* **· Audience** *(if allowed to view students or leads)* **· More**.

More ("Your business"): Sales & payments *(if fee or billing access)* · Community *(if forum)* ·
Assessments *(if quiz access)* · Media library *(if allowed to create or edit courses)* ·
Notifications · Share your academy · Account & preferences (student intelligence, password,
notification settings).

### 5.1 Create and publish a course

```mermaid
flowchart TD
    A[Home or Products → Create a product] --> B["Title, description, page address<br/>Format: recorded · live · text & resources<br/>Allow downloads? Discussions?"]
    B --> C[Create draft & add lessons]
    C --> M[Course manager]
    M --> SUB[Add subject] --> CH[Add chapter] --> LE[Add lesson]
    LE --> U1[Upload video or PDF from the phone]
    LE --> U2[Paste a YouTube or Vimeo link]
    M --> PS[Product settings]
    PS --> PRICE[Price, title, description · Save changes]
    PS --> PUB[Publish product → confirm]
    PUB --> LINK[Copy product sales link → share]
    PS --> UNPUB[Unpublish → no new buyers]
```

If someone else changed the course on the website meanwhile, the app asks to refresh before
saving, so neither edit is lost.

### 5.2 Schedule and teach a live class

```mermaid
flowchart TD
    A[Home or Live tab → Schedule a class] --> B["Course · class title · start time · minutes<br/>Provider: Edveo Live webinar · Zoom · Google Meet"]
    B --> N[Notify enrolled learners?]
    N --> S[Schedule class]
    S --> UP[Live tab: Upcoming]
    UP --> J[Open class / Join class]
    J --> R["Live room: camera, mic, screen share, whiteboard,<br/>chat, see raised hands, let learners in"]
    R --> Q[Optional: quiz for after class]
    R --> E[Leave class → Past]
```

Times are shown in the phone's time zone. Zoom and Meet classes open their own link.

### 5.3 Make a quiz, mark it, read the results

```mermaid
flowchart TD
    A[More → Assessments] --> L[Quiz list]
    L --> C[Create quiz]
    C --> Q[Add questions]
    Q --> T1["Write: MCQ, multiple answer, numerical,<br/>fill in the blank, match, descriptive + picture"]
    Q --> T2[Pick from question bank]
    Q --> T3[Create with AI]
    C --> ST["Settings: exam-hall screen, shuffle,<br/>students upload one answer sheet"]
    L --> MK[Marking: descriptive answers and answer sheets]
    L --> AN[Analytics: attempts, average, pass rate, time]
    L --> MORE[Copy as draft · Pause · Close · Hide]
```

Course link, schedule, sections and certificates for a quiz are set on the website.

### 5.4 Students and leads

```mermaid
flowchart LR
    A[Audience tab] --> LR[Learners: list and details · add a student]
    A --> LD[Leads] --> ADD["Add a lead: name, phone, email, interested in"]
    LD --> WA[Follow up on WhatsApp]
```

Staff without lead access see only the learner list.

### 5.5 Student intelligence

More → Account & preferences → Student intelligence → Offline / Online → students at risk
(score under 50) and weakest areas → open one student → topic-wise right answers and exam
readiness (coverage 35% + mastery 45% + consistency 20%).

### 5.6 Money and sharing

- **Sales:** More → Sales & payments → receipts (open the PDF) and settlements.
- **Share:** More → Share your academy → copies the academy's public website link.
- **Files:** More → Media library → files for use in products.

---

## 6. Gaps found while tracing

- On iPhone a paid course can be bought only if its price matches one of the App Store price
  levels Edveo has set up; Android has no such limit.
- Programmes still open on the website; on iPhone that page must not show a pay button.
- Students can't sign up in the app; the academy must create the account.
- Student intelligence sits inside Account & preferences, two taps deep; tutors may not find it.
- Several older teacher screens (in `features/teacher_standalone/`) still use blue instead of the
  brand violet (see `DESIGN_SYSTEM.md`).
- None of these flows have been walked through on a real phone yet (see `RELEASE.md`, step 6).
