<div align="center">

<!-- Animated SVG Typing Header -->
<a href="https://github.com/Team138Coded/Rely---Personal-Safety-Situation-Response-Application">
  <img src="https://readme-typing-svg.demolab.com?font=Montserrat&weight=800&size=36&duration=2800&pause=900&color=FF1E00¢er=true&vCenter=true&width=720&lines=RELY;PERSONAL+SAFETY+%26+SITUATION+RESPONSE;DISCREET+EXITS.+INSTANT+SOS.;BUILT+FOR+REAL-WORLD+UNCERTAINTY." alt="Rely Animated Banner" />
</a>

<p align="center">
  <em>"Not every unsafe moment starts as an emergency—some start as a feeling you can't explain yet."</em>
</p>

<!-- Live Repo & Tech Stack Badges -->
<p align="center">
  <img src="https://img.shields.io/github/last-commit/Team138Coded/Rely---Personal-Safety-Situation-Response-Application?style=for-the-badge&color=FF1E00&labelColor=0A0A0A" alt="Last Commit" />
  <img src="https://img.shields.io/github/repo-size/Team138Coded/Rely---Personal-Safety-Situation-Response-Application?style=for-the-badge&color=161616&labelColor=0A0A0A" alt="Repo Size" />
  <img src="https://img.shields.io/badge/Platform-Android-3DDC84?style=for-the-badge&logo=android&logoColor=white&labelColor=0A0A0A" alt="Android" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.50+-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-0175C2?style=flat-square&logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/Supabase-3ECF8E?style=flat-square&logo=supabase&logoColor=white" alt="Supabase" />
  <img src="https://img.shields.io/badge/Gemini_AI-8E75B2?style=flat-square&logo=googlegemini&logoColor=white" alt="Gemini AI" />
  <img src="https://img.shields.io/badge/OpenStreetMap-7EBC6F?style=flat-square&logo=openstreetmap&logoColor=white" alt="OpenStreetMap" />
</p>

<!-- Interactive Section Pill Navigation -->
<p align="center">
  <a href="#-try-rely-interactive-situation-simulator">🎮 Interactive Simulator</a> •
  <a href="#-core-capabilities">⚡ Capabilities</a> •
  <a href="#-escalation-state-machine">🔄 State Flow</a> •
  <a href="#-design-tokens">🎨 Design System</a> •
  <a href="#-quick-start">🚀 Setup</a>
</p>

</div>

---

## 🎮 Try Rely: Interactive Situation Simulator

> **No screenshots needed—click any real-world scenario below to step through how Rely responds in real time.**

<details>
<summary><b>🟡 Scenario 1: Uncomfortable Social Gathering — "I need a polite, believable excuse to leave right now"</b></summary>
<br/>

1. **User Action:** Opens **Rely** subtly and taps **Uncertainty Mode**.
2. **Gemini AI Context Engine:** Generates a realistic, context-aware urgent call script tailored to the user's selected excuse (e.g., *family check-in*, *hostel curfew*, or *urgent ride*).
3. **Device Response:** Triggers a realistic incoming call screen with timed prompts so the user can step away naturally without escalating tension.
4. **Silent Safeguard:** Starts a background **10-minute Check-In Timer** until the user confirms they have reached safety.

</details>

<details>
<summary><b>🟠 Scenario 2: Late-Evening Solo Commute — "Track my route and alert someone if I stop responding"</b></summary>
<br/>

1. **User Action:** Sets a **Check-In Timer** (e.g., `20 mins`) before boarding transport and pins live GPS via **OpenStreetMap + Geolocator**.
2. **Active Monitoring:** Rely displays a clean OLED countdown card (`#161616`) with a single **"I'm Safe"** reset tap.
3. **Timeout Trigger:** If the timer hits `00:00` with no confirmation, Rely automatically escalates from **Passive Watch** to **Active Alert**, preparing the last known coordinates for trusted contacts stored in **Supabase**.

</details>

<details>
<summary><b>🔴 Scenario 3: Immediate Threat — "I need help immediately without fumbling through menus"</b></summary>
<br/>

1. **User Action:** Presses the high-contrast **Signal Red (`#FF1E00`) Emergency SOS** trigger on the Home dashboard.
2. **Instant Lock:** Captures live latitude/longitude coordinates and locks the device into high-visibility emergency state.
3. **Rapid Dispatch:** Formats an emergency alert packet with exact map coordinates and dispatches it to the user's pre-configured trusted circle.

</details>

---

## ⚡ Core Capabilities

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>🎭 Uncertainty Mode (AI Exit)</h3>
      <p>Bridges the grey area before an emergency. Uses <b>Gemini AI</b> to craft context-aware simulated calls and alerts so you can exit awkward or unsafe situations cleanly.</p>
      <code>Status: Active</code> • <code>Powered by Gemini API</code>
    </td>
    <td width="50%" valign="top">
      <h3>🚨 One-Tap Emergency SOS</h3>
      <p>Zero-clutter red trigger designed for high-stress muscle memory. Locks live GPS coordinates and initiates immediate trusted-contact escalation.</p>
      <code>Status: Active</code> • <code>Accent: #FF1E00</code>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>⏱️ Dead-Man Check-In Timers</h3>
      <p>Automated safety countdowns for solo travel. Missed check-ins automatically transition the app into alert mode without requiring manual intervention.</p>
      <code>Status: Active</code> • <code>Local + Cloud Sync</code>
    </td>
    <td width="50%" valign="top">
      <h3>🔐 Supabase Auth & Vault</h3>
      <p>Persistent user sessions, encrypted environment configuration (<code>.env</code>), and cloud-synced emergency contacts backed by <b>Supabase</b>.</p>
      <code>Status: Active</code> • <code>Supabase Flutter SDK</code>
    </td>
  </tr>
</table>

---

## 🔄 Escalation State Machine

> *Interactive Mermaid diagram—click, zoom, or pan directly inside GitHub.*

```mermaid
stateDiagram-v2
    [*] --> Authenticated: Supabase Login / Signup
    Authenticated --> StandbyDashboard: Home Screen (#0A0A0A)
    
    StandbyDashboard --> UncertaintyMode: Subtle Discomfort
    StandbyDashboard --> CheckInTimer: Solo Commute
    StandbyDashboard --> EmergencySOS: Immediate Danger (#FF1E00)
    
    UncertaintyMode --> SimulatedCall: Gemini AI Script Ready
    SimulatedCall --> StandbyDashboard: Exited Safely
    SimulatedCall --> EmergencySOS: Situation Escalates
    
    CheckInTimer --> StandbyDashboard: User Taps "I'm Safe"
    CheckInTimer --> EmergencySOS: Timer Expires (00:00)
    
    EmergencySOS --> LocationDispatch: Geolocator + OpenStreetMap
    LocationDispatch --> [*]: Trusted Contacts Notified
🎨 Design System & Visual TokensRely uses an OLED-first dark palette engineered for low glare at night and instant visual hierarchy under stress:Token RoleHex CodePreviewUsage in AppOLED Canvas#0A0A0APrimary scaffold background across all screensElevated Surface#161616Action cards, timer containers, input fieldsSignal Alert#FF1E00Emergency SOS trigger, active alerts, primary CTAsPrimary Ink#F5F5F5High-contrast Montserrat headings & body copy🚀 Quick StartClick any drawer below to view setup steps:🔑 Step 1 — Configure Local Environment Keys (.env)Create a .env file in the root directory of relyapp (automatically excluded from Git via .gitignore):envSUPABASE_URL=your_supabase_project_url
SUPABASE_ANON_KEY=your_supabase_anon_key
GEMINI_API_KEY=your_google_ai_studio_api_key
⚙️ Step 2 — Install Dependencies & BuildBashgit clone [https://github.com/Team138Coded/Rely---Personal-Safety-Situation-Response-Application.git](https://github.com/Team138Coded/Rely---Personal-Safety-Situation-Response-Application.git)
cd Rely---Personal-Safety-Situation-Response-Application
flutter pub get
flutter run
📦 Step 3 — Share Direct Android APK BuildTo test on an Android device without setting up Flutter:Build the debug APK locally using flutter build apk --debug.Locate the generated installer at build/app/outputs/flutter-apk/app-debug.apk.Install directly on Android (with .env keys bundled inside).👥 Built by Team138CodedBS Computer Science — Mobile Application Development (Semester 5)COMSATS University Islamabad, Wah Campus • 2026[
### How to Push This `README.md` to GitHub:
1. Open `README.md` in VS Code (`relyapp\README.md`), replace everything inside with the markdown block above, and press **`Ctrl + S`**.
2. In your VS Code terminal, run:
   ```powershell
   git add README.md
   git commit -m "Add interactive README with simulator and state diagram"
   git push origin main
