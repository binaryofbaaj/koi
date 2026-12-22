# koi 鯉

**A koi pond in your terminal. The fish are calm when you are.**

Leave koi open in a corner while you work. When your hands are still, the fish drift slowly around the pond and light ripples across the stones on the bottom. When you're typing fast and clicking around, they get skittish and dart for the edges. Stop for a minute and they settle again.

The pond lives on between visits. A new fry hatches every few days until there are nine, each fish grows over the weeks, and the ones you feed grow a little faster.

![a pond a month old: kohaku, sanke, showa, ogon, asagi, tancho and chagoi](docs/preview.png)

![a new pond on the first day · the same pond a month later, at night](docs/weeks.png)

## Install

**macOS 13 or later**, Apple Silicon or Intel, in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/binaryofbaaj/koi/main/install.sh | sh
koi
```

**Windows 10 or 11**, in PowerShell or Windows Terminal:

```powershell
irm https://raw.githubusercontent.com/binaryofbaaj/koi/main/install.ps1 | iex
```

**From source:** `git clone https://github.com/binaryofbaaj/koi && cd koi && make install` (on Windows, with [Swift](https://www.swift.org/install/windows/) installed: `.\build.ps1`)

**Uninstall:** `rm ~/.local/bin/koi && rm -rf ~/.local/state/koi` (on Windows: `Remove-Item -Recurse $env:LOCALAPPDATA\Programs\koi`)

## Use

| | |
|---|---|
| `f` | scatter some food |
| click the water | a ripple; nearby fish dart away |
| `q` | leave the pond |

```sh
koi --once      # print the pond once
koi --release   # let the fish go and start a new pond
```

It looks best in a terminal with 24-bit colour (iTerm2, Ghostty, WezTerm, kitty, and Terminal.app on macOS 26). Elsewhere it falls back to 256 colours.

## The fish

Each fish is one of eight traditional varieties, with its own pattern from its own seed:

| | |
|---|---|
| 紅白 **kohaku** | red patches on white |
| 三色 **sanke** | red and white, with small black spots |
| 昭和 **showa** | black, red and white |
| 黄金 **ogon** | metallic gold |
| 浅黄 **asagi** | a blue-grey net of scales, red along the sides |
| 丹頂 **tancho** | white, with a single red crown |
| 茶鯉 **chagoi** | bronze-brown, the friendly one |
| 黄鯉 **kigoi** | yellow |

A new pond starts with three. Every three and a half days another hatches, until there are nine.

## How it knows you're busy

koi never reads your keys. macOS keeps a single number for the whole system, the seconds since the last key press or mouse move, and koi watches it go back to zero. The more often it resets, the busier you are. That needs no permissions and records nothing. The pond (varieties, ages, meals) is kept in `~/.local/state/koi/pond.json`.

## Build

```sh
make            # .build/koi
make install    # ~/.local/bin/koi
make dist       # universal release package: dist/koi-macos.tar.gz
.\build.ps1 -Package   # Windows release package: dist\koi-windows-x64.zip
```
