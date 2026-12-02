<div align="center">

<img src="docs/icon.png" width="128" alt="Ícone do Motion Wall">

# Motion Wall

**Qualquer vídeo como papel de parede animado na tela de bloqueio do macOS.**

Uma cena de anime, um clipe, um vídeo seu: ele toca na tela de bloqueio, desacelera
suavemente quando você desbloqueia e vira o papel de parede do desktop.

![macOS 15.4+](https://img.shields.io/badge/macOS-15.4%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-blue)
![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-green)

<img src="docs/screenshot.png" width="720" alt="Motion Wall com um vídeo aberto">

</div>

---

## ✨ O que ele faz

- 🎬 **Qualquer vídeo**: mp4, mov, mkv, webm…, em qualquer resolução ou duração. Ele recorta pra preencher a tela, sem barra preta.
- 🔗 **Baixa direto do YouTube**: cole o link e pronto. Pega a melhor qualidade disponível (até 8K), só o vídeo.
- ✂️ **Escolha o trecho** numa barra de tempo com miniaturas, ajustando quadro a quadro.
- 🖼️ **Escolha o quadro do papel de parede**: o vídeo começa e termina nele, então o loop não pula.
- 👀 **Prévia** do resultado em loop, do jeito que vai ficar na tela de bloqueio.
- 🐢 **Desaceleração suave** ao desbloquear, igual aos papéis de parede da Apple: o app cria quadros intermediários por interpolação de movimento.
- ↩️ **Restaurar original**: o vídeo da Apple fica guardado e volta com um clique.

<div align="center">
<img src="docs/screenshot-empty.png" width="560" alt="Tela inicial do Motion Wall">
</div>

## 🚀 Instalação

Precisa de **macOS 15.4 ou mais novo** (Apple Silicon recomendado), das
[Command Line Tools](https://developer.apple.com/xcode/resources/) e do [Homebrew](https://brew.sh).

```sh
brew install ffmpeg yt-dlp
xcode-select --install          # se ainda não tiver as Command Line Tools

git clone https://github.com/rbferreira/motion-wall.git
cd motion-wall
./scripts/build-app.sh          # gera build/MotionWall.app
open build/MotionWall.app
```

Quer deixar na pasta Aplicativos? `cp -R build/MotionWall.app /Applications/`

## 🎮 Como usar

1. Em **Ajustes › Papel de Parede**, escolha um dos papéis de parede animados da Apple (ex.: *Tahoe Day*) e espere baixar. É ele que vai tocar o seu vídeo.
2. Abra o **Motion Wall**. Arraste um vídeo, clique em **Abrir…** ou cole um link do YouTube.
3. Na barra de tempo, arraste as **bordas amarelas** pra escolher o trecho e o **marcador branco** pro quadro que fica no desktop. As setas ◀ ▶ andam quadro a quadro.
4. Clique em **Ver prévia** se quiser conferir antes.
5. Clique em **Aplicar na tela de bloqueio** e depois em **Bloquear tela pra ver** (ou ⌃⌘Q).

Pra desfazer: **Restaurar original**.

## 🔬 Como funciona por dentro

Desde o Sonoma, os papéis de parede animados da Apple ("Aerials") são arquivos `.mov` em
`~/Library/Application Support/com.apple.wallpaper/aerials/videos/<ID>.mov`. O Motion Wall
converte o seu vídeo pro mesmo formato e coloca no lugar de um deles. O original vai pra
`~/Library/Application Support/MotionWall/backup/`.

O difícil é fazer o macOS aceitar o vídeo. Isto é o que os logs do `WallpaperAerialsExtension` mostram:

| O que o macOS faz | Consequência |
|---|---|
| O papel de parede parado é o **quadro do tempo zero** (`Generating image of video at time 'zero'`) | o vídeo gerado **começa** no quadro escolhido |
| Na tela de bloqueio o vídeo toca e **repete sozinho** quando acaba | ele também **termina** nesse quadro, pro loop não pular |
| Ao desbloquear ele **desacelera** decodificando mais camadas temporais (`RAMP-DOWN switch from level 1 to level 2…`) | o HEVC precisa de **camadas temporais** (quadros TSA), como na câmera lenta do iPhone |
| Sem essas camadas a leitura falha (`VideoSampleReadingErrors Code=4`) | o papel de parede ficava **preto** ao desbloquear |
| Na câmera lenta, quadros repetidos aparecem como **trancos** | os 240 fps precisam de quadros **diferentes**, criados por interpolação |

Por isso a conversão tem três etapas:

```
seu vídeo ──► ffmpeg ──► ffmpeg ──────────────► VideoToolbox ──────────────► .mov do aerial
             monta o    4K 16:9, tira quadros   interpola até 240 fps       HEVC Main10, 240 fps,
             trecho     repetidos, marca os     (VTFrameRateConversion)     5 camadas temporais
                        cortes de cena          + encoder com camadas       (igual aos da Apple)
```

1. **Trecho**: `[papel de parede → fim] + fade + [início → papel de parede]`, assim o vídeo começa e termina no mesmo quadro.
2. **Ajuste**: 3840×2160 preenchendo a tela. O `mpdecimate` tira os quadros repetidos (comuns em anime) e a detecção de cena marca os cortes, onde o app não interpola.
3. **Gravação** (`TemporalEncoder.swift`): o `VTFrameRateConversion` da Apple cria os quadros intermediários até 240 fps, e o `VTCompressionSession` grava em HEVC Main10 com camada base a 15 fps (240/15 = 2⁴ → 5 camadas temporais).

## 🗂️ Estrutura

```
Sources/MotionWall/
├── MotionWallApp.swift       app e janela
├── ContentView.swift         interface
├── Theme.swift               cores e estilos de botão
├── WindowConfigurator.swift  barra de título unificada
├── AppModel.swift            estado da tela
├── VideoConverter.swift      ffmpeg: leitura, montagem do trecho, prévia, miniaturas
├── TemporalEncoder.swift     VideoToolbox: interpolação + HEVC com camadas temporais
├── AerialStore.swift         lê, troca e restaura os vídeos dos aerials
├── YouTubeDownloader.swift   download via yt-dlp
├── PreviewPlayer.swift       player da prévia em loop
└── LockScreen.swift          botão "bloquear tela"
scripts/
├── build-app.sh              compila e monta o .app
├── make-icon.sh              gera o ícone (desenhado em SwiftUI)
├── snapshot.sh               renderiza a janela num PNG (pra revisar o visual)
└── demo-video.sh             gera um vídeo de demonstração sem direitos autorais
```

## ⚠️ Limitações

- **A conversão é demorada**: cerca de 5 minutos pra 15 segundos de vídeo, por causa da interpolação em 4K a 240 fps.
- **Ao desbloquear, o vídeo para onde a desaceleração terminou**, como acontece com os vídeos da Apple. O quadro escolhido volta quando o papel de parede recarrega (ao reiniciar, por exemplo).
- **Só dá pra substituir um aerial que já foi baixado** em Ajustes › Papel de Parede, e ele precisa estar selecionado lá.
- **Atualizações do macOS** podem baixar o vídeo original de novo. Se isso acontecer, é só aplicar outra vez.
- **Vídeos HDR** não são convertidos. O download pelo app já prefere a versão normal (SDR).

## ⚖️ Aviso

O Motion Wall não é oficial e não tem relação com a Apple. Ele altera arquivos de papel de parede
na sua pasta `~/Library`, sempre guardando um backup do original. Baixar vídeos do YouTube pode
violar os termos de uso do YouTube. Use com conteúdo que você tem direito de usar, para uso pessoal.

## 📄 Licença

[MIT](LICENSE) © 2026 Rafael Ferreira

---

<details>
<summary>🇺🇸 English</summary>

**Motion Wall** turns any video into an animated macOS lock screen wallpaper. Drop a file
or paste a YouTube link, pick the segment and the frame that stays on the desktop, and apply.

It replaces the `.mov` of one of Apple's downloaded Aerial wallpapers with your video, re-encoded
to match Apple's format: HEVC Main10, 240 fps, with **HEVC temporal sub-layers (TSA)**. macOS
needs these layers for the slow-down ramp when you unlock; without them it fails with
`VideoSampleReadingErrors Code=4` and the wallpaper goes black. Intermediate frames are
synthesized with VideoToolbox's `VTFrameRateConversion`, so the slow-motion ramp stays smooth.

Requires macOS 15.4+, Command Line Tools, `brew install ffmpeg yt-dlp`. Build with
`./scripts/build-app.sh`. MIT licensed. Not affiliated with Apple.

</details>
