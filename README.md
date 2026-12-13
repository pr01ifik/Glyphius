<p align="center">
  <img src="Glyphius/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Glyphius">
</p>

<h1 align="center">Glyphius</h1>

<p align="center">
  <b>Your glucose, at a glance.</b><br>
  A native SwiftUI app for iOS and macOS to follow your FreeStyle Libre readings, forecast the next hour and get on-device dose suggestions.
</p>

<p align="center">
  <img alt="iOS 26" src="https://img.shields.io/badge/iOS-26-4C8DFF?style=flat-square">
  <img alt="macOS 26" src="https://img.shields.io/badge/macOS-26-4C8DFF?style=flat-square">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square">
  <img alt="Languages" src="https://img.shields.io/badge/languages-EN%20·%20ES%20·%20FR-4DDBCC?style=flat-square">
  <img alt="Privacy" src="https://img.shields.io/badge/data-100%25%20on--device-30E08F?style=flat-square">
</p>

<p align="center">
  <b>English</b> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a>
</p>

---

## Why Glyphius

Glyphius is a personal project made by a person living with diabetes, for people living with diabetes. It pulls your readings from LibreLinkUp, draws them next to your insulin and carbs, and learns from **your own data** to forecast what comes next. Everything is computed on your device: there is no backend and no account to create.

## Screenshots

<p align="center">
  <img src="screenshots/en_login.png" width="23%" alt="Sign in">
  <img src="screenshots/en_dashboard.png" width="23%" alt="Dashboard">
  <img src="screenshots/en_insights.png" width="23%" alt="Forecasts and observations">
  <img src="screenshots/en_bolus.png" width="23%" alt="Dose advice and log">
</p>

<sub>Screenshots use made-up sample data.</sub>

## Features

- **Live glucose** from your FreeStyle Libre through a native LibreLinkUp client (no server to run), with trend arrow, in-range status and time in range.
- **24-hour chart** with your low/high thresholds and your insulin and carb entries overlaid. Entries taken together are grouped into a single badge.
- **Forecasts at 15, 30 and 60 minutes** from a ridge-regression + small neural-network ensemble, with an 80 % confidence interval and a hypo/hyper risk estimate. Models train locally and personalize as your history grows.
- **Pattern detection**: recurring lows at a given hour, variability (CV) and time in range.
- **Dose suggestion**: stepwise correction (every 30 mg/dL) plus meal coverage from your insulin-to-carb ratio, with a warning if rapid-acting insulin is still active. Correction factors can auto-tune from your real corrections.
- **Meal analysis from a photo**: on-device food recognition (Apple Vision) mapped to a built-in carb table of about 50 foods. You adjust portions and the dose updates live.
- **Treatment log** for injections (rapid, long, mixed) and carbs, back-datable.
- **English, Spanish and French** UI, dark mode, and a layout that works on iPhone, iPad and Mac.

## Privacy

- Readings, models and your log stay **on your device**. Nothing is sent to any server of mine, and there is no analytics or tracking.
- The only network traffic is between the app and Abbott's LibreLinkUp service, to fetch your readings.
- Your LibreLinkUp credentials are stored in the system **Keychain**.

## Getting started

You need a recent Xcode (deployment target iOS / macOS 26.5) and a LibreLinkUp account linked to a FreeStyle Libre sensor.

```bash
git clone https://github.com/pr01ifik/Glyphius.git
open Glyphius/Glyphius.xcodeproj
```

In Xcode, pick your team under *Signing & Capabilities* (and change the bundle id `com.pr01ifik.Glyphius` if you need to), then run. Sign in with your LibreLinkUp email and password.

## How it works

| Layer | What it does |
| --- | --- |
| `LibreLinkClient` | Talks to the LibreLinkUp API (login, region redirect, graph and logbook). |
| `HistoryStore` / `TreatmentStore` | Persist readings and log entries locally to train the models. |
| `ML/` | Feature extraction, ridge regression, MLP, ensemble forecaster and correction learner. |
| `BolusAdvisor` | Stepwise correction + meal dose, rounded to half units. |
| `MealAnalyzer` | Vision classification + embedded carb database. |

## Disclaimer

Glyphius is a personal project. It is **not affiliated with Abbott** and **not a certified medical device**. The LibreLinkUp API is unofficial and can change without notice. Forecasts and dose suggestions are indicative only: never rely on them alone for a treatment decision, and follow the advice of your healthcare team.
