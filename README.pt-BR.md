<div align="center">

[English](README.md) · **Português** · [Español](README.es.md)

<img src="docs/icon.png" width="128" alt="Ícone do Motion Wall">

# Motion Wall

**Qualquer vídeo como papel de parede animado na tela de bloqueio do macOS.**

Uma cena de anime, um clipe, um vídeo seu: ele toca na tela de bloqueio, desacelera
suavemente quando você desbloqueia e vira o papel de parede do desktop.

![macOS 15.4+](https://img.shields.io/badge/macOS-15.4%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-blue)
![Idiomas](https://img.shields.io/badge/idiomas-EN%20%C2%B7%20ES%20%C2%B7%20PT--BR-purple)
![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-green)

<img src="docs/pt-BR/screenshot.png" width="720" alt="Motion Wall com um vídeo aberto">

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
- 🌍 **Inglês, espanhol e português**, de acordo com o idioma do sistema.

<div align="center">
<img src="docs/pt-BR/screenshot-empty.png" width="560" alt="Tela inicial do Motion Wall">
</div>

## 🚀 Instalação

Precisa de **macOS 15.4 ou mais novo** em **Apple Silicon**, e do [Homebrew](https://brew.sh) com
`ffmpeg` e `yt-dlp` (o app usa os dois pra ler, converter e baixar os vídeos):

```sh
brew install ffmpeg yt-dlp
```

### Baixar pronto

1. Baixe o **`MotionWall-<versão>.dmg`** da [versão mais recente](https://github.com/rbferreira/motion-wall/releases/latest).
2. Abra e arraste o **Motion Wall** pra pasta **Aplicativos**.
3. Na primeira vez, o macOS bloqueia o app porque ele não é notarizado pela Apple. Abra
   **Ajustes do Sistema › Privacidade e Segurança**, role até o fim e clique em **Abrir Mesmo Assim**
   (ou rode `xattr -dr com.apple.quarantine "/Applications/Motion Wall.app"`).

### Compilar do código

Precisa também das [Command Line Tools](https://developer.apple.com/xcode/resources/):

```sh
xcode-select --install          # se ainda não tiver

git clone https://github.com/rbferreira/motion-wall.git
cd motion-wall
./scripts/build-app.sh          # gera build/MotionWall.app
open build/MotionWall.app
```

Quer deixar na pasta Aplicativos? `cp -R build/MotionWall.app /Applications/`

## 🎮 Como usar

1. Em **Ajustes do Sistema › Papel de Parede**, escolha um dos papéis de parede animados da Apple (ex.: *Tahoe Day*) e espere baixar. É ele que vai tocar o seu vídeo.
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

## 🌍 Idiomas

O app segue o idioma do sistema: **English** (padrão), **Español** e **Português (Brasil)**.
Pra usar outro idioma só no Motion Wall: Ajustes do Sistema › Geral › Idioma e Região › Aplicativos.

Os textos ficam em inglês no código e são traduzidos em
`Resources/Localization/<idioma>.lproj/Localizable.strings`. Pra adicionar um idioma, copie
`en.lproj`, traduza os valores e rode `./scripts/check-localization.py`, que confere se todos os
textos do código estão traduzidos e se os marcadores de formato batem.

## ⚠️ Limitações

- **Ao desbloquear, o vídeo para onde a desaceleração terminou**, como acontece com os vídeos da Apple. O quadro escolhido volta quando o papel de parede recarrega (ao reiniciar, por exemplo).
- **Só dá pra substituir um aerial que já foi baixado** em Ajustes do Sistema › Papel de Parede, e ele precisa estar selecionado lá.
- **Atualizações do macOS** podem baixar o vídeo original de novo. Se isso acontecer, é só aplicar outra vez.
- **Vídeos HDR** não são convertidos. O download pelo app já prefere a versão normal (SDR).

## ⚖️ Aviso

O Motion Wall não é oficial e não tem relação com a Apple. Ele altera arquivos de papel de parede
na sua pasta `~/Library`, sempre guardando um backup do original. Baixar vídeos do YouTube pode
violar os termos de uso do YouTube. Use com conteúdo que você tem direito de usar, para uso pessoal.

## 📄 Licença

[MIT](LICENSE) © 2026 Rafael Ferreira
