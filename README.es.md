<div align="center">

[English](README.md) · [Português](README.pt-BR.md) · **Español**

<img src="docs/icon.png" width="128" alt="Icono de Motion Wall">

# Motion Wall

**Cualquier vídeo como fondo animado en la pantalla bloqueada de macOS.**

Una escena de anime, un videoclip, un vídeo tuyo: se reproduce en la pantalla bloqueada, frena
suavemente cuando desbloqueas y se queda como fondo del escritorio.

![macOS 15.4+](https://img.shields.io/badge/macOS-15.4%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-blue)
![Idiomas](https://img.shields.io/badge/idiomas-EN%20%C2%B7%20ES%20%C2%B7%20PT--BR-purple)
![Licencia MIT](https://img.shields.io/badge/licencia-MIT-green)

<img src="docs/es/screenshot.png" width="720" alt="Motion Wall con un vídeo abierto">

</div>

---

## ✨ Qué hace

- 🎬 **Cualquier vídeo**: mp4, mov, mkv, webm…, de cualquier resolución o duración. Lo recorta para llenar la pantalla, sin franjas negras.
- 🔗 **Descarga directa de YouTube**: pega el enlace y listo. Toma la mejor calidad disponible (hasta 8K), solo el vídeo.
- ✂️ **Elige el fragmento** en una línea de tiempo con miniaturas, fotograma a fotograma.
- 🖼️ **Elige el fotograma del fondo**: el vídeo empieza y termina en él, así el bucle no salta.
- 👀 **Vista previa** del resultado en bucle, tal como se verá en la pantalla bloqueada.
- 🐢 **Frenado suave** al desbloquear, como los fondos de Apple: la app genera fotogramas intermedios por interpolación de movimiento.
- ↩️ **Restaurar original**: el vídeo de Apple se guarda y vuelve con un clic.
- 🌍 **Inglés, español y portugués**, según el idioma del sistema.

<div align="center">
<img src="docs/es/screenshot-empty.png" width="560" alt="Pantalla inicial de Motion Wall">
</div>

## 🚀 Instalación

Requiere **macOS 15.4 o posterior** con **Apple Silicon**, y [Homebrew](https://brew.sh) con
`ffmpeg` y `yt-dlp` (la app los usa para leer, convertir y descargar los vídeos):

```sh
brew install ffmpeg yt-dlp
```

### Descargar

1. Descarga **`MotionWall-<versión>.dmg`** de la [última versión](https://github.com/rbferreira/motion-wall/releases/latest).
2. Ábrelo y arrastra **Motion Wall** a **Aplicaciones**.
3. La primera vez, macOS bloquea la app porque no está notarizada por Apple. Abre
   **Ajustes del Sistema › Privacidad y seguridad**, baja hasta el final y haz clic en **Abrir igualmente**
   (o ejecuta `xattr -dr com.apple.quarantine "/Applications/Motion Wall.app"`).

### Compilar desde el código

También necesitas las [Command Line Tools](https://developer.apple.com/xcode/resources/):

```sh
xcode-select --install          # si aún no las tienes

git clone https://github.com/rbferreira/motion-wall.git
cd motion-wall
./scripts/build-app.sh          # genera build/MotionWall.app
open build/MotionWall.app
```

¿Lo quieres en Aplicaciones? `cp -R build/MotionWall.app /Applications/`

## 🎮 Cómo se usa

1. En **Ajustes del Sistema › Fondo de pantalla**, elige uno de los fondos animados de Apple (p. ej. *Tahoe Day*) y espera a que se descargue. Ese es el que reproducirá tu vídeo.
2. Abre **Motion Wall**. Arrastra un vídeo, haz clic en **Abrir…** o pega un enlace de YouTube.
3. En la línea de tiempo, arrastra los **bordes amarillos** para elegir el fragmento y el **marcador blanco** para el fotograma que queda en el escritorio. Las flechas ◀ ▶ avanzan de a un fotograma.
4. Haz clic en **Vista previa** si quieres comprobarlo antes.
5. Haz clic en **Aplicar a la pantalla bloqueada** y luego en **Bloquear pantalla para verlo** (o ⌃⌘Q).

Para deshacer: **Restaurar original**.

## 🔬 Cómo funciona por dentro

Desde Sonoma, los fondos animados de Apple ("Aerials") son archivos `.mov` en
`~/Library/Application Support/com.apple.wallpaper/aerials/videos/<ID>.mov`. Motion Wall
convierte tu vídeo al mismo formato y lo pone en lugar de uno de ellos. El original se guarda en
`~/Library/Application Support/MotionWall/backup/`.

Lo difícil es que macOS acepte el vídeo. Esto es lo que muestran los logs de `WallpaperAerialsExtension`:

| Lo que hace macOS | Consecuencia |
|---|---|
| El fondo fijo es el **fotograma del instante cero** (`Generating image of video at time 'zero'`) | el vídeo generado **empieza** en el fotograma elegido |
| En la pantalla bloqueada el vídeo se reproduce y **se repite solo** al terminar | también **termina** en ese fotograma, para que el bucle no salte |
| Al desbloquear **frena** decodificando más capas temporales (`RAMP-DOWN switch from level 1 to level 2…`) | el HEVC necesita **capas temporales** (fotogramas TSA), como la cámara lenta del iPhone |
| Sin esas capas la lectura falla (`VideoSampleReadingErrors Code=4`) | el fondo se quedaba **negro** al desbloquear |
| En cámara lenta, los fotogramas repetidos se ven como **tirones** | los 240 fps tienen que ser fotogramas **distintos**, generados por interpolación |

Por eso la conversión tiene tres pasos:

```
tu vídeo ──► ffmpeg ──► ffmpeg ─────────────────► VideoToolbox ─────────────► .mov del aerial
            arma el    4K 16:9, quita fotogramas   interpola hasta 240 fps    HEVC Main10, 240 fps,
            fragmento  repetidos, marca cortes     (VTFrameRateConversion)    5 capas temporales
                       de escena                   + codificador por capas    (igual que Apple)
```

1. **Fragmento**: `[fondo → fin] + fundido + [inicio → fondo]`, así el vídeo empieza y termina en el mismo fotograma.
2. **Escalado**: 3840×2160 llenando la pantalla. `mpdecimate` quita los fotogramas repetidos (comunes en anime) y la detección de escenas marca los cortes, donde la app no interpola.
3. **Codificación** (`TemporalEncoder.swift`): `VTFrameRateConversion` de Apple genera los fotogramas intermedios hasta 240 fps, y `VTCompressionSession` escribe HEVC Main10 con capa base a 15 fps (240/15 = 2⁴ → 5 capas temporales).

## 🌍 Idiomas

La app sigue el idioma del sistema: **English** (predeterminado), **Español** y **Português (Brasil)**.
Para usar otro idioma solo en Motion Wall: Ajustes del Sistema › General › Idioma y región › Aplicaciones.

Los textos están en inglés en el código y se traducen en
`Resources/Localization/<idioma>.lproj/Localizable.strings`. Para añadir un idioma, copia
`en.lproj`, traduce los valores y ejecuta `./scripts/check-localization.py`, que comprueba que
todos los textos del código estén traducidos y que los especificadores de formato coincidan.

## ⚠️ Limitaciones

- **Al desbloquear, el vídeo se detiene donde terminó el frenado**, igual que los vídeos de Apple. El fotograma elegido vuelve cuando el fondo se recarga (al reiniciar, por ejemplo).
- **Solo se puede sustituir un aerial ya descargado** en Ajustes del Sistema › Fondo de pantalla, y tiene que estar seleccionado allí.
- **Las actualizaciones de macOS** pueden volver a descargar el vídeo original. Si pasa, basta con aplicarlo de nuevo.
- **Los vídeos HDR** no se convierten. La descarga desde la app ya prefiere la versión SDR.

## ⚖️ Aviso

Motion Wall no es oficial ni está relacionado con Apple. Modifica archivos de fondo de pantalla en
tu carpeta `~/Library`, siempre guardando una copia del original. Descargar vídeos de YouTube puede
infringir los términos de servicio de YouTube. Úsalo con contenido que tengas derecho a usar, para uso personal.

## 📄 Licencia

[MIT](LICENSE) © 2026 Rafael Ferreira
