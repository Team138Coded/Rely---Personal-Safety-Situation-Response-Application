# Rely App Architecture & Rules
- **Project:** Rely — a cross-platform Flutter personal safety & situation response app (Uncertainty Mode, Emergency SOS Mode, Check-In Safeguards).
- **Styling:** Dark theme (`#0A0A0A` scaffold, `#161616` cards), primary red (`#FF1E00`), Montserrat typography (`google_fonts`).
- **Assets & Icons:** Use standard `Icons.<name>` for common nav icons; use `SvgPicture.asset('assets/vectors/...')` (`flutter_svg`) for custom icons, logos, and the SOS button. Never use PNGs.
- **UI Widgets:** Use semantic Material widgets (`Card`, `ListView.builder`, `ListTile`, `Row`, `Column`, `Switch`, `ElevatedButton`).
- **Backend & Keys:** Read `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `GEMINI_API_KEY` from the bundled `.env` via `Env` (`lib/utils/env_utils.dart`). `VITE_SUPABASE_URL` / `VITE_SUPABASE_ANON_KEY` aliases are still accepted. Use `geolocator` / OpenStreetMap (`flutter_map`) instead of paid Google Maps APIs.
- **Verification:** Always run `flutter analyze` after making edits and fix all errors before finishing.