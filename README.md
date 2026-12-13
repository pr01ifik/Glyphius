<p align="center">
  <img src="Glyphius/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Glyphius">
</p>

<h1 align="center">Glyphius</h1>

Application iOS / macOS (SwiftUI) de suivi de la glycémie pour les utilisateurs de capteurs FreeStyle Libre.

## Aperçu

<p align="center">
  <img src="screenshots/login.png" width="23%" alt="Connexion">
  <img src="screenshots/dashboard.png" width="23%" alt="Tableau de bord">
  <img src="screenshots/insights.png" width="23%" alt="Prévisions et observations">
  <img src="screenshots/bolus.png" width="23%" alt="Conseil de dose et journal">
</p>

<sub>Captures réalisées avec des données fictives.</sub>

## Fonctionnalités

- **Suivi en direct** : récupération de la glycémie courante et de l'historique via LibreLinkUp (client natif, sans backend).
- **Prédictions** à 15, 30 et 60 minutes (ensemble régression ridge + petit réseau MLP, avec intervalle de confiance et risque d'hypo/hyperglycémie), entraînées localement sur vos propres données.
- **Suggestion de dose** : correction par paliers + couverture des glucides, avec alerte si de l'insuline rapide est encore active.
- **Analyse de repas par photo** : détection des aliments (Vision) et estimation des glucides, ajustable.
- **Journal des traitements**, historique graphique et détection de tendances (insights).
- **Confidentialité** : les calculs et les modèles restent sur l'appareil. Les identifiants sont stockés dans le Trousseau.

## Prérequis

- Xcode récent (cibles de déploiement iOS / macOS 26.5)
- Un compte LibreLinkUp relié à un capteur FreeStyle Libre

## Lancer le projet

```bash
git clone https://github.com/pr01ifik/Glyphius.git
open Glyphius/Glyphius.xcodeproj
```

Dans Xcode, choisissez votre équipe dans *Signing & Capabilities* (et changez au besoin le bundle id `com.pr01ifik.Glyphius`), puis lancez l'app.

## Avertissement

Projet personnel, **non affilié à Abbott** et **non certifié comme dispositif médical**. L'API LibreLinkUp n'est pas officielle et peut changer sans préavis. Les prédictions et suggestions de dose sont indicatives : ne les utilisez jamais seules pour une décision de traitement, et suivez les consignes de votre équipe soignante.
