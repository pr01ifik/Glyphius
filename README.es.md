<p align="center">
  <img src="Glyphius/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Glyphius">
</p>

<h1 align="center">Glyphius</h1>

<p align="center">
  <b>Tu glucemia, de un vistazo.</b><br>
  Una app nativa en SwiftUI para iOS y macOS que sigue tus mediciones de FreeStyle Libre, predice la próxima hora y sugiere dosis en tu dispositivo.
</p>

<p align="center">
  <img alt="iOS 26" src="https://img.shields.io/badge/iOS-26-4C8DFF?style=flat-square">
  <img alt="macOS 26" src="https://img.shields.io/badge/macOS-26-4C8DFF?style=flat-square">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square">
  <img alt="Idiomas" src="https://img.shields.io/badge/idiomas-EN%20·%20ES%20·%20FR-4DDBCC?style=flat-square">
  <img alt="Privacidad" src="https://img.shields.io/badge/datos-100%25%20en%20el%20dispositivo-30E08F?style=flat-square">
</p>

<p align="center">
  <a href="README.md">English</a> · <b>Español</b> · <a href="README.fr.md">Français</a>
</p>

---

## Por qué Glyphius

Glyphius es un proyecto personal creado por una persona que vive con diabetes, para personas que viven con diabetes. Obtiene tus mediciones de LibreLinkUp, las dibuja junto a tu insulina y tus carbohidratos, y aprende de **tus propios datos** para predecir lo que viene. Todo se calcula en tu dispositivo: no hay servidor ni hace falta crear una cuenta.

## Capturas

<p align="center">
  <img src="screenshots/es_login.png" width="23%" alt="Inicio de sesión">
  <img src="screenshots/es_dashboard.png" width="23%" alt="Panel">
  <img src="screenshots/es_insights.png" width="23%" alt="Previsiones y observaciones">
  <img src="screenshots/es_bolus.png" width="23%" alt="Consejo de dosis y diario">
</p>

<sub>Las capturas usan datos de ejemplo inventados.</sub>

## Funciones

- **Glucemia en directo** desde tu FreeStyle Libre con un cliente nativo de LibreLinkUp (sin servidor), con flecha de tendencia, estado en rango y tiempo en rango.
- **Gráfico de 24 horas** con tus umbrales bajo y alto y tus entradas de insulina y carbohidratos superpuestas. Las entradas tomadas a la vez se agrupan en una sola etiqueta.
- **Previsiones a 15, 30 y 60 minutos** con un conjunto de regresión ridge y una pequeña red neuronal, con intervalo de confianza del 80 % y estimación del riesgo de hipo/hiper. Los modelos se entrenan en local y se personalizan con tu historial.
- **Detección de patrones**: hipoglucemias recurrentes a cierta hora, variabilidad (CV) y tiempo en rango.
- **Sugerencia de dosis**: corrección por niveles (cada 30 mg/dL) más cobertura de la comida según tu proporción insulina/carbohidratos, con aviso si aún hay insulina rápida activa. Los factores de corrección pueden ajustarse solos con tus correcciones reales.
- **Análisis de comida con una foto**: reconocimiento de alimentos en el dispositivo (Apple Vision) vinculado a una tabla integrada de unos 50 alimentos. Ajustas las raciones y la dosis se actualiza al instante.
- **Diario de tratamientos** de inyecciones (rápida, lenta, mixta) y carbohidratos, con fecha editable.
- Interfaz en **inglés, español y francés**, modo oscuro y diseño para iPhone, iPad y Mac.

## Privacidad

- Las mediciones, los modelos y tu diario se quedan **en tu dispositivo**. No se envía nada a ningún servidor mío y no hay analítica ni rastreo.
- El único tráfico de red es entre la app y el servicio LibreLinkUp de Abbott, para obtener tus mediciones.
- Tus credenciales de LibreLinkUp se guardan en el **llavero** del sistema.

## Primeros pasos

Necesitas un Xcode reciente (destino iOS / macOS 26.5) y una cuenta de LibreLinkUp vinculada a un sensor FreeStyle Libre.

```bash
git clone https://github.com/pr01ifik/Glyphius.git
open Glyphius/Glyphius.xcodeproj
```

En Xcode, elige tu equipo en *Signing & Capabilities* (y cambia el bundle id `com.pr01ifik.Glyphius` si hace falta) y ejecuta. Inicia sesión con tu correo y contraseña de LibreLinkUp.

## Cómo funciona

| Capa | Qué hace |
| --- | --- |
| `LibreLinkClient` | Habla con la API de LibreLinkUp (inicio de sesión, redirección de región, gráfico y registro). |
| `HistoryStore` / `TreatmentStore` | Guardan mediciones y entradas del diario en local para entrenar los modelos. |
| `ML/` | Extracción de características, regresión ridge, MLP, previsor combinado y aprendizaje de correcciones. |
| `BolusAdvisor` | Corrección por niveles + dosis de comida, redondeada a medias unidades. |
| `MealAnalyzer` | Clasificación con Vision + base de carbohidratos integrada. |

## Aviso

Glyphius es un proyecto personal. **No está afiliado a Abbott** ni es un **producto sanitario certificado**. La API de LibreLinkUp no es oficial y puede cambiar sin previo aviso. Las previsiones y las sugerencias de dosis son orientativas: nunca las uses como único criterio para una decisión de tratamiento y sigue las indicaciones de tu equipo sanitario.
