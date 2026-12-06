<div align="center">

<img src="https://capsule-render.vercel.app/api?type=waving&color=0:0a0a0a,100:ff1e00&height=230&section=header&text=RELY&fontSize=80&fontColor=ffffff&animation=fadeIn&fontAlignY=36&desc=Prevent.+Exit.+Alert.&descSize=22&descAlignY=58" width="100%" alt="Rely banner" />

<!-- Optional: save your logo as assets/readme/logo.svg, then uncomment the next line
<img src="assets/readme/logo.svg" width="110" alt="Rely logo" />
-->

<a href="https://github.com/YOUR_USERNAME/rely">
  <img src="https://readme-typing-svg.demolab.com?font=Montserrat&weight=600&size=22&pause=1200&color=FF1E00&center=true&vCenter=true&width=640&lines=Get+out+of+awkward+moments.;Get+help+when+it+matters.;Stay+protected+even+when+you+cannot+reach+your+phone." alt="Typing tagline" />
</a>

<br/>

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-3ECF8E?style=for-the-badge&logo=supabase&logoColor=white)
![Node.js](https://img.shields.io/badge/Node.js-339933?style=for-the-badge&logo=nodedotjs&logoColor=white)
![Google Maps](https://img.shields.io/badge/Google_Maps-4285F4?style=for-the-badge&logo=googlemaps&logoColor=white)
![Twilio](https://img.shields.io/badge/Twilio-F22F46?style=for-the-badge&logo=twilio&logoColor=white)

![Status](https://img.shields.io/badge/status-student_prototype-ff1e00?style=for-the-badge)
![Course](https://img.shields.io/badge/COMSATS_Wah-CSC303_Mobile_App_Development-0a0a0a?style=for-the-badge)

**[Overview](#overview) · [Modes](#the-three-modes) · [Screens](#screens) · [Architecture](#architecture) · [Setup](#getting-started) · [Roadmap](#roadmap) · [FAQ](#faq)**

</div>

---

> [!WARNING]
> Rely is a university project and a prototype. It is not a replacement for emergency services. If you are in immediate danger, call your local emergency number directly (1122 in Pakistan).

## Overview

Most safety tools only handle the extreme case, an SOS button. Most social escape tools only handle the mild case, a fake call. Real life sits between the two, and a person in a stressful moment should not have to switch apps or improvise.

**Rely puts the whole range in one calm, fast interface.** It prepares your response in advance, so when you need it you only need a tap or two.

<table align="center">
  <tr>
    <td align="center"><h3>1. Prevent</h3>Set a check in timer before a risky situation.</td>
    <td align="center"><h3>2. Exit</h3>Leave an uncomfortable situation with a believable excuse.</td>
    <td align="center"><h3>3. Alert</h3>Share your live location and reach help fast.</td>
  </tr>
</table>

---

## The Three Modes

<details open>
<summary><b>Uncertainty Mode: leave awkward situations gracefully</b></summary>

<br/>

You are in a meeting, a family gathering, or a conversation you want to end, and you do not want a scene.

* Pick a situation chip (meeting, unwanted conversation, family gathering, unwanted visitor, or write your own).
* Choose who is calling, and trigger now or after a delay.
* An AI model generates a realistic pretext and shows it as a convincing incoming call or reminder.
* If the internet is down, pre written fallback responses are used instead.

</details>

<details>
<summary><b>Check In and Safety Timer: protection that does not depend on you</b></summary>

<br/>

Before a solo ride, a late walk home, or meeting someone new, set a timer with an optional note.

* Near the end of the timer, Rely asks you to confirm you are safe.
* If you do not respond within the grace period, Rely escalates to the emergency flow on your behalf.
* An active timer shows a banner on every screen so you never forget it is running.

</details>

<details>
<summary><b>Emergency SOS: help when it matters</b></summary>

<br/>

* The SOS button is reachable from every screen, in the same position on both home layouts.
* A short cancel window prevents accidental alerts.
* Once confirmed, your live location is sent to your chosen emergency contacts.
* You can escalate to a direct call to a contact or an emergency number.

</details>

```mermaid
flowchart TD
    A([Home Screen]) --> B[Uncertainty Mode]
    A --> C[Check In Timer]
    A --> D[Emergency SOS]
    B --> B1[Pick a situation]
    B1 --> B2[AI generates a response]
    B2 --> B3[Fake call or reminder]
    C --> C1[Set timer]
    C1 --> C2{Confirmed safe?}
    C2 -->|Yes| C3[All clear]
    C2 -->|No| D
    D --> D1[Cancel window]
    D1 --> D2[Live location sent to contacts]
    D2 --> D3[Call a contact or 1122]
```

---

## Features

| Feature | What it does |
| :--- | :--- |
| Response generator | Creates a believable exit pretext for the situation you pick |
| Check in timer | Escalates automatically if you do not confirm you are safe |
| Emergency SOS | Cancellable countdown, then live location to your contacts |
| Emergency contacts | Add, edit and remove the people who get alerted |
| Duress PIN | A decoy unlock that opens the app normally while silently alerting contacts |
| Safe points map | Shows the nearest police stations and hospitals |
| Notifications and sound | Reminders for check ins and alerts for emergencies |
| History and logs | A record of past check ins and emergency events |

---

## Screens

> Screenshots are coming soon. Replace the placeholders below with real images in `assets/readme/`.

<div align="center">
<table>
  <tr>
    <td align="center"><img src="https://placehold.co/200x420/0a0a0a/ff1e00/png?text=Splash" width="170" alt="Splash" /><br/><sub>Splash</sub></td>
    <td align="center"><img src="https://placehold.co/200x420/0a0a0a/ff1e00/png?text=Login" width="170" alt="Login" /><br/><sub>Login</sub></td>
    <td align="center"><img src="https://placehold.co/200x420/0a0a0a/ff1e00/png?text=Uncertainty" width="170" alt="Uncertainty home" /><br/><sub>Uncertainty home</sub></td>
    <td align="center"><img src="https://placehold.co/200x420/0a0a0a/ff1e00/png?text=Emergency" width="170" alt="Emergency home" /><br/><sub>Emergency home</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="https://placehold.co/200x420/0a0a0a/ff1e00/png?text=Fake+Call" width="170" alt="Fake call" /><br/><sub>Fake call</sub></td>
    <td align="center"><img src="https://placehold.co/200x420/0a0a0a/ff1e00/png?text=Check+In" width="170" alt="Check in" /><br/><sub>Check in</sub></td>
    <td align="center"><img src="https://placehold.co/200x420/0a0a0a/ff1e00/png?text=SOS" width="170" alt="SOS countdown" /><br/><sub>SOS countdown</sub></td>
    <td align="center"><img src="https://placehold.co/200x420/0a0a0a/ff1e00/png?text=Drawer" width="170" alt="Drawer" /><br/><sub>Drawer</sub></td>
  </tr>
</table>
</div>

---

## Architecture

```mermaid
flowchart LR
    App[Flutter App] <--> SB[(Supabase)]
    App --> API[Node.js Service]
    App --> Maps[Google Maps API]
    API --> LLM[Groq LLM API]
    API --> SMS[Twilio SMS]
    SB --> API
```

<details>
<summary><b>Tech stack</b></summary>

<br/>

| Layer | Technology | Why |
| :--- | :--- | :--- |
| Mobile app | Flutter and Dart | One codebase for Android and iOS, with full control over custom UI and animation |
| Database and auth | Supabase | Authentication, Postgres, row level security and real time updates |
| Escalation service | Node.js and Express | Timer expiry checks, alert dispatch, and a safe proxy to the LLM |
| AI responses | Groq API | Fast language model responses for situational pretexts |
| Maps and location | Google Maps API, device GPS | Live location and nearby safe points |
| Fallback alerts | Twilio SMS | Alerts when mobile data is weak or unavailable |

</details>

<details>
<summary><b>Data model</b></summary>

<br/>

```mermaid
erDiagram
    USER ||--o{ EMERGENCY_CONTACT : has
    USER ||--o{ CHECK_IN : sets
    USER ||--o{ EMERGENCY_EVENT : triggers
    CHECK_IN }o--o| EMERGENCY_EVENT : escalates_to

    USER {
        uuid id
        string phone
        string duress_pin_hash
    }
    EMERGENCY_CONTACT {
        uuid id
        string name
        string phone
        string alert_preferences
    }
    CHECK_IN {
        uuid id
        timestamp started_at
        int duration_minutes
        string note
        string status
    }
    EMERGENCY_EVENT {
        uuid id
        timestamp triggered_at
        string location_trail
        string status
    }
```

</details>

<details>
<summary><b>Project structure</b></summary>

<br/>

Adjust this to match your repository.

```text
rely/
├── lib/
│   ├── main.dart
│   ├── screens/        one folder per feature
│   ├── services/       auth, contacts, check in, emergency, response
│   ├── models/
│   ├── widgets/        shared UI components
│   └── utils/
├── assets/
│   ├── lottie/         logo animation
│   └── readme/         screenshots for this file
├── backend/            Node.js escalation service
├── docs/               PRD and SRS
├── .env.example
└── pubspec.yaml
```

</details>

---

## Design Rules

These rules guide every decision in the app.

1. SOS is reachable from every screen.
2. The situation type only changes the content of a response, never the ability to escalate.
3. A check in that expires unconfirmed escalates to the emergency flow, never to a fake call.
4. Every SOS has a cancel window before anything is sent.
5. Your private data is only shared with your contacts during an emergency or an escalated check in.

---

## Getting Started

<details>
<summary><b>Prerequisites</b></summary>

<br/>

* [Flutter SDK](https://docs.flutter.dev/get-started/install)
* [Node.js](https://nodejs.org/)
* A [Supabase](https://supabase.com/) project
* API keys for Groq, Google Maps and Twilio

</details>

<details>
<summary><b>Run the app</b></summary>

<br/>

```bash
# 1. Clone the repository
git clone https://github.com/YOUR_USERNAME/rely.git
cd rely

# 2. Create your environment file and fill in your own keys
cp .env.example .env

# 3. Install dependencies
flutter pub get

# 4. Run on a connected device or emulator
flutter run
```

</details>

<details>
<summary><b>Environment variables</b></summary>

<br/>

```env
SUPABASE_URL=your_supabase_url
SUPABASE_ANON_KEY=your_supabase_anon_key
GROQ_API_KEY=your_groq_key
GOOGLE_MAPS_API_KEY=your_google_maps_key
TWILIO_ACCOUNT_SID=your_twilio_sid
TWILIO_AUTH_TOKEN=your_twilio_token
```

> [!IMPORTANT]
> Never commit your real `.env` file. Keep it in `.gitignore` and share only `.env.example`.

</details>

<details>
<summary><b>Run the backend service</b></summary>

<br/>

```bash
cd backend
npm install
npm start
```

</details>

---

## Roadmap

- [x] Project proposal, PRD and SRS
- [x] Logo and animated splash
- [ ] Authentication with Supabase
- [ ] Home screen with Uncertainty and Emergency layouts
- [ ] Emergency contacts
- [ ] Check in and safety timer
- [ ] Emergency SOS with live location
- [ ] AI response generator and fake call screen
- [ ] Notifications and sound
- [ ] Duress PIN
- [ ] Safe points map
- [ ] Settings, history and logs
- [ ] Node.js escalation service and SMS fallback

**Future ideas:** audio evidence capture, low battery fallback, voice activated duress phrase, wearable support.

---

## FAQ

<details>
<summary><b>Why a fake call instead of just leaving?</b></summary>

<br/>

Leaving abruptly can create conflict or feel rude. A believable reason lets you step away without drama and without having to think of an excuse under pressure.

</details>

<details>
<summary><b>What if I press SOS by accident?</b></summary>

<br/>

Every SOS starts with a short countdown. Cancel during that window and nothing is sent.

</details>

<details>
<summary><b>What happens if I have no internet?</b></summary>

<br/>

The response generator falls back to pre written responses, and emergency alerts can fall back to SMS.

</details>

<details>
<summary><b>Who can see my location?</b></summary>

<br/>

Only the emergency contacts you choose, and only when an emergency or an escalated check in actually happens.

</details>

---

## Team

| Name | Role |
| :--- | :--- |
| Sarah Shad | Developer |
| Fizza Ahmad | Developer |

Built for **Mobile Application Development (CSC303)**, Department of Computer Science, COMSATS University Islamabad, Wah Campus.

---

<div align="center">

<img src="https://capsule-render.vercel.app/api?type=waving&color=0:ff1e00,100:0a0a0a&height=120&section=footer" width="100%" alt="footer" />

</div>
