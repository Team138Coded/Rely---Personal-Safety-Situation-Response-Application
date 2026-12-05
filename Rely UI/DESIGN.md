---
name: Obsidian Kinetic
colors:
  surface: '#131315'
  surface-dim: '#131315'
  surface-bright: '#39393b'
  surface-container-lowest: '#0e0e10'
  surface-container-low: '#1b1b1d'
  surface-container: '#201f21'
  surface-container-high: '#2a2a2c'
  surface-container-highest: '#353437'
  on-surface: '#e5e1e4'
  on-surface-variant: '#eabcb3'
  inverse-surface: '#e5e1e4'
  inverse-on-surface: '#303032'
  outline: '#b0877f'
  outline-variant: '#5f3f39'
  surface-tint: '#ffb4a6'
  primary: '#ffb4a6'
  on-primary: '#660600'
  primary-container: '#ff553b'
  on-primary-container: '#5a0500'
  inverse-primary: '#bd1400'
  secondary: '#c8c6c8'
  on-secondary: '#303032'
  secondary-container: '#474649'
  on-secondary-container: '#b6b4b7'
  tertiary: '#ffb4a7'
  on-tertiary: '#670500'
  tertiary-container: '#fd583f'
  on-tertiary-container: '#5a0400'
  error: '#ffb4ab'
  on-error: '#690005'
  error-container: '#93000a'
  on-error-container: '#ffdad6'
  primary-fixed: '#ffdad4'
  primary-fixed-dim: '#ffb4a6'
  on-primary-fixed: '#400200'
  on-primary-fixed-variant: '#900d00'
  secondary-fixed: '#e4e2e4'
  secondary-fixed-dim: '#c8c6c8'
  on-secondary-fixed: '#1b1b1d'
  on-secondary-fixed-variant: '#474649'
  tertiary-fixed: '#ffdad4'
  tertiary-fixed-dim: '#ffb4a7'
  on-tertiary-fixed: '#400200'
  on-tertiary-fixed-variant: '#910b00'
  background: '#131315'
  on-background: '#e5e1e4'
  surface-variant: '#353437'
typography:
  display-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 40px
    fontWeight: '800'
    lineHeight: 48px
    letterSpacing: -0.03em
  headline-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 32px
    fontWeight: '700'
    lineHeight: 40px
    letterSpacing: -0.02em
  headline-lg-mobile:
    fontFamily: Plus Jakarta Sans
    fontSize: 26px
    fontWeight: '700'
    lineHeight: 34px
    letterSpacing: -0.02em
  headline-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 22px
    fontWeight: '700'
    lineHeight: 28px
    letterSpacing: -0.01em
  headline-sm:
    fontFamily: Plus Jakarta Sans
    fontSize: 18px
    fontWeight: '600'
    lineHeight: 24px
  body-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 16px
    fontWeight: '400'
    lineHeight: 24px
  body-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 14px
    fontWeight: '400'
    lineHeight: 20px
  label-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 14px
    fontWeight: '700'
    lineHeight: 20px
    letterSpacing: 0.06em
  label-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 12px
    fontWeight: '600'
    lineHeight: 16px
    letterSpacing: 0.04em
  label-sm:
    fontFamily: Plus Jakarta Sans
    fontSize: 10px
    fontWeight: '700'
    lineHeight: 14px
    letterSpacing: 0.08em
rounded:
  sm: 0.5rem
  DEFAULT: 1rem
  md: 1.5rem
  lg: 2rem
  xl: 3rem
  full: 9999px
spacing:
  gutter: 1rem
  gutter-tablet: 1.25rem
  gutter-desktop: 1.5rem
  margin: 1.25rem
  margin-tablet: 2rem
  margin-desktop: 3rem
  space-xs: 0.25rem
  space-sm: 0.5rem
  space-md: 1rem
  space-lg: 1.5rem
  space-xl: 2.5rem
---

## Brand & Style

This design system embodies high-energy precision, reliability, and modern velocity. Designed for demanding digital workflows and on-the-go interactions, the aesthetic merges bold contrast with refined minimalism.

- **Brand Personality**: Decisive, resilient, premium, and focused. It conveys absolute confidence and prompt feedback without visual clutter.
- **Design Movement**: High-Contrast Minimalist with subtle tactile highlights. Deep, pure dark tones meet stark geometric pill silhouettes and surgical, high-luminance red accents.
- **Emotional Response**: Empowers users with a sense of control, immediacy, and high-performance craft.

## Colors

The palette is engineered around pure visual punch and strict tonal hierarchy:

- **Primary (`#FF1E00`)**: The signature electric crimson. Reserved for key actions, brand marks, active status indicators, and focal transitions.
- **Secondary (`#242426`)**: Charcoal slate. Acts as the intermediate surface backdrop, subtle button resting state, and contextual separation layer.
- **Tertiary (`#FF5940`)**: A vivid coral-red tint used for hover states, focus glows, and secondary warnings.
- **Neutral (`#101012`)**: Deep obsidian base canvas. Layered surface containers step up gradually (`#161618`, `#1E1E22`, `#2A2A30`) to retain depth without washing out the deep dark mood.
- **Text & Foreground**: Highest contrast is reserved for `#FFFFFF` on active primary elements, while supporting body text uses `#A1A1AA` (zinc 400) and muted metadata sits at `#71717A`.

## Typography

Typography prioritizes sharp geometric legibility using **Plus Jakarta Sans** across all hierarchies.

- **Headlines & Display**: Uppercase tracking is applied to titles (e.g., `SIGN UP`, `LOGIN`) to anchor authority and impact.
- **Labels**: Button texts and form labels employ clean semi-bold and bold weights with subtle positive tracking for instantaneous recognition against dark backgrounds.
- **Body Text**: Generous line-heights prevent fatigue on OLED and high-resolution displays.

## Layout & Spacing

The layout utilizes an intentional vertical flow geared for mobile-first utility, scaling to a disciplined 12-column grid on desktop.

- **Mobile Rhythm**: Single-column vertical stacks with `margin: 1.25rem` screen edge offsets. Critical actions anchor near the bottom interaction zone.
- **Grid Specs**:
  - **Mobile (<768px)**: 4 columns, `1rem` gutters.
  - **Tablet (768px - 1024px)**: 8 columns, `1.25rem` gutters.
  - **Desktop (>1024px)**: 12 columns, `1.5rem` gutters, max layout width constrained to `1200px` for optimal eye scanning.
- **Spacing Units**: Built on an 8-point harmonic scale, scaling down to 4px for tight badge padding and interior pill elements.

## Elevation & Depth

Visual hierarchy does not rely on heavy drop shadows; instead, it utilizes a combination of **tonal surface stepping** and **focused luminescence**:

- **Layer 0 (Base)**: `#101012` raw backdrop.
- **Layer 1 (Cards & Inputs)**: `#19191D` with a crisp 1px hairline border (`rgba(255, 255, 255, 0.08)`).
- **Layer 2 (Floating Action Buttons & Drawers)**: `#242426` or pure `#FF1E00` with subtle colored diffusion: `0 8px 24px rgba(255, 30, 0, 0.28)`.
- **Drawer Panels**: Full-bleed immersion overlays or solid slide-in sheets anchored with soft outer black scrims (`rgba(0, 0, 0, 0.72)`).

## Shapes

The design uses a distinctive **pill-shaped geometry (`roundedness: 3`)** for high-touch interactives, paired with disciplined softened rectangles for content containment:

- **Interactive Core**: Primary buttons, quick action chips, and text inputs utilize full-radius rounded capsules (`9999px` / pill format).
- **Structural Surfaces**: Modals, drawer sheets, and cards carry a refined `24px` to `32px` radius on outer edges, preserving structural presence without appearing harsh.

## Components

### Buttons
- **Primary Pill**: Background `#FF1E00`, text `#FFFFFF`, bold uppercase `label-lg`, height `52px`, pill radius (`9999px`). Active state slightly scales (`0.98`) with subtle red glow.
- **Secondary Pill**: Background `#242426`, text `#FFFFFF`, border `1px solid rgba(255, 255, 255, 0.12)`.
- **Inverted / Ghost**: Background transparent, text `#FF1E00`, border `1.5px solid #FF1E00`.

### Input Fields
- Capsule-shaped text fields (`52px` height) with `#1A1A1E` background, white text, and `#71717A` placeholder copy.
- Focus state activates an intense `#FF1E00` hairline stroke with a 3px diffused outer halo (`rgba(255, 30, 0, 0.2)`).

### Chips & Badges
- Pill-shaped compact badges (`28px` height). Neutral chips utilize `#222226` background with `#E4E4E7` typography. Active status chips employ vibrant crimson `#FF1E00` with solid white text.

### Cards & Panels
- Resting containers feature `#161619` surface fills with `20px` border-radius and a light-diffusing top edge border (`rgba(255, 255, 255, 0.06)`).

### Navigation & Drawers
- **Drawer Panels**: Bold, full-bleed `#FF1E00` or `#161618` side sheets that command the canvas with stark white navigation links and micro-dot status indicators.
- **Floating Controls**: Circular or pill action triggers with high contrast, elevated `16px` above the bottom edge.