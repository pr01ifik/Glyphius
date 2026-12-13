<p align="center">
  <img src="Glyphius/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Glyphius">
</p>

<h1 align="center">Glyphius</h1>

<p align="center">
  <b>Ta glycémie, en un coup d'œil.</b><br>
  Une app native SwiftUI pour iOS et macOS qui suit tes mesures FreeStyle Libre, prévoit l'heure à venir et propose des doses directement sur ton appareil.
</p>

<p align="center">
  <img alt="iOS 26" src="https://img.shields.io/badge/iOS-26-4C8DFF?style=flat-square">
  <img alt="macOS 26" src="https://img.shields.io/badge/macOS-26-4C8DFF?style=flat-square">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square">
  <img alt="Langues" src="https://img.shields.io/badge/langues-EN%20·%20ES%20·%20FR-4DDBCC?style=flat-square">
  <img alt="Confidentialité" src="https://img.shields.io/badge/données-100%25%20sur%20l'appareil-30E08F?style=flat-square">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.es.md">Español</a> · <b>Français</b>
</p>

---

## Pourquoi Glyphius

Glyphius est un projet personnel conçu par une personne vivant avec le diabète, pour celles et ceux qui vivent avec. Il récupère tes mesures via LibreLinkUp, les affiche à côté de ton insuline et de tes glucides, et apprend de **tes propres données** pour prévoir la suite. Tout est calculé sur ton appareil : pas de serveur, pas de compte à créer.

## Captures d'écran

<p align="center">
  <img src="screenshots/fr_login.png" width="23%" alt="Connexion">
  <img src="screenshots/fr_dashboard.png" width="23%" alt="Tableau de bord">
  <img src="screenshots/fr_insights.png" width="23%" alt="Prévisions et observations">
  <img src="screenshots/fr_bolus.png" width="23%" alt="Conseil de dose et journal">
</p>

<sub>Captures réalisées avec des données fictives.</sub>

## Fonctionnalités

- **Glycémie en direct** depuis ton FreeStyle Libre via un client LibreLinkUp natif (aucun serveur à lancer), avec flèche de tendance, état dans la cible et temps dans la cible.
- **Graphique sur 24 h** avec tes seuils bas et haut et tes injections et glucides en surimpression. Les entrées prises ensemble sont regroupées dans un seul badge.
- **Prévisions à 15, 30 et 60 minutes** par un ensemble régression ridge + petit réseau de neurones, avec intervalle de confiance à 80 % et estimation du risque d'hypo/hyper. Les modèles s'entraînent en local et se personnalisent avec ton historique.
- **Détection de tendances** : hypos récurrentes à une heure donnée, variabilité (CV) et temps dans la cible.
- **Suggestion de dose** : correction par paliers (tous les 30 mg/dL) plus couverture du repas selon ton ratio insuline/glucides, avec alerte si de l'insuline rapide est encore active. Les facteurs de correction peuvent s'ajuster seuls à partir de tes corrections réelles.
- **Analyse de repas par photo** : reconnaissance des aliments sur l'appareil (Apple Vision) reliée à une table embarquée d'une cinquantaine d'aliments. Tu ajustes les portions et la dose se recalcule en direct.
- **Journal des traitements** : injections (rapide, lente, mixte) et glucides, antidatables.
- Interface en **anglais, espagnol et français**, mode sombre, mise en page pour iPhone, iPad et Mac.

## Confidentialité

- Les mesures, les modèles et ton journal restent **sur ton appareil**. Rien n'est envoyé à un serveur à moi, et il n'y a ni analytique ni suivi.
- Le seul trafic réseau est entre l'app et le service LibreLinkUp d'Abbott, pour récupérer tes mesures.
- Tes identifiants LibreLinkUp sont stockés dans le **Trousseau** du système.

## Démarrage

Il te faut un Xcode récent (cible de déploiement iOS / macOS 26.5) et un compte LibreLinkUp relié à un capteur FreeStyle Libre.

```bash
git clone https://github.com/pr01ifik/Glyphius.git
open Glyphius/Glyphius.xcodeproj
```

Dans Xcode, choisis ton équipe dans *Signing & Capabilities* (et change au besoin le bundle id `com.pr01ifik.Glyphius`), puis lance l'app. Connecte-toi avec ton email et ton mot de passe LibreLinkUp.

## Comment ça marche

| Couche | Rôle |
| --- | --- |
| `LibreLinkClient` | Dialogue avec l'API LibreLinkUp (connexion, redirection de région, graphe et logbook). |
| `HistoryStore` / `TreatmentStore` | Conservent mesures et entrées du journal en local pour entraîner les modèles. |
| `ML/` | Extraction de variables, régression ridge, MLP, prévision d'ensemble et apprentissage des corrections. |
| `BolusAdvisor` | Correction par paliers + dose du repas, arrondie au demi-UI. |
| `MealAnalyzer` | Classification Vision + base de glucides embarquée. |

## Avertissement

Glyphius est un projet personnel. Il n'est **pas affilié à Abbott** et **pas certifié comme dispositif médical**. L'API LibreLinkUp n'est pas officielle et peut changer sans préavis. Les prévisions et suggestions de dose sont indicatives : ne les utilise jamais seules pour une décision de traitement et suis les consignes de ton équipe soignante.
