<div align="center">

<!-- Animated SVG Typing Header (Matched to Rely's #FF1E00 Red & Montserrat Style) -->
<a href="https://github.com/Team138Coded/Rely---Personal-Safety-Situation-Response-Application">
  <img src="https://readme-typing-svg.demolab.com?font=Montserrat&weight=700&size=34&duration=3000&pause=1000&color=FF1E00¢er=true&vCenter=true&width=650&lines=RELY;Personal+Safety+%26+Situation+Response;Discreet+Exits.+Instant+SOS." alt="Rely Typing Banner" />
</a>

<p align="center">
  <strong>A dark-mode personal safety companion built with Flutter, Supabase, and Gemini AI.</strong><br/>
  Designed for subtle exits from uncomfortable social situations and rapid emergency escalation.
</p>

<!-- Tech Stack & Repo Badges -->
<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.50+-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-0175C2?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/Supabase-3ECF8E?style=for-the-badge&logo=supabase&logoColor=white" alt="Supabase" />
  <img src="https://img.shields.io/badge/Gemini_AI-8E75B2?style=for-the-badge&logo=googlegemini&logoColor=white" alt="Gemini AI" />
  <img src="https://img.shields.io/badge/OpenStreetMap-7EBC6F?style=for-the-badge&logo=openstreetmap&logoColor=white" alt="OpenStreetMap" />
</p>

<!-- Quick Jump Navigation Bar -->
<p align="center">
  <a href="#-core-features">Core Features</a> •
  <a href="#-system-architecture">Architecture</a> •
  <a href="#-app-preview">App Preview</a> •
  <a href="#-quick-setup">Quick Setup</a> •
  <a href="#-team">Team</a>
</p>

</div>

---

## 🛡️ Overview

**Rely** bridges the gap between everyday social discomfort and high-risk emergencies. Instead of jumping straight to loud alarms, Rely gives users discreet, AI-assisted exit strategies alongside one-tap emergency location sharing—all wrapped in an OLED-friendly dark interface (`#0A0A0A` canvas with `#FF1E00` high-visibility alerts).

---

## ⚡ Core Features

<table>
  <tr>
    <td width="50%">
      <h3>🎭 Uncertainty Mode</h3>
      <p>Context-aware simulated incoming calls and realistic alerts powered by <b>Gemini AI</b> to help users excuse themselves safely from uncomfortable situations without drawing suspicion.</p>
    </td>
    <td width="50%">
      <h3>🚨 Emergency SOS</h3>
      <p>Instant high-priority escalation that triggers alerts and dispatches live GPS coordinates to trusted contacts when immediate help is needed.</p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <h3>⏱️ Smart Check-In Timers</h3>
      <p>Set countdown timers for solo commutes or unfamiliar meetups. If you fail to check in before the timer expires, Rely automatically flags your status.</p>
    </td>
    <td width="50%">
      <h3>📍 Live GPS & Contacts</h3>
      <p>Real-time location tracking using native <b>Geolocator</b> and <b>OpenStreetMap</b>, backed by persistent trusted-contact management in <b>Supabase</b>.</p>
    </td>
  </tr>
</table>

---

## 🧠 System Architecture

> *GitHub renders this Mermaid diagram interactively—zoom and pan directly on the page.*

```mermaid
flowchart TD
    A[📱 Rely Flutter App] --> B{User Action}
    B -->|Auth & Profiles| C[(🗄️ Supabase Auth & DB)]
    B -->|Uncertainty Mode| D[✨ Gemini AI Engine]
    B -->|Location & SOS| E[📍 Geolocator + OpenStreetMap]
    
    D -->|Context-Aware Script| F[📞 Simulated Call / Alert UI]
    E -->|Live Coordinates| G[🆘 Trusted Contacts Dispatch]
    C -->|Session State| A
