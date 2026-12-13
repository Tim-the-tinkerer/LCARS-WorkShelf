# LCARS Calculator

Standalone LCARS scientific calculator for macOS. Computation panel in the same TNG/Voyager chrome family as Stardate Clock and LCARS Terminal.

## Features

- Basic arithmetic: `+ − × ÷`, percent, sign toggle, backspace
- Scientific functions: sin / cos / tan (and inverses), ln, log, eˣ, 10ˣ, √, ³√, x², x³, xʸ, ʸ√x, 1/x, n!, |x|, π, e, random
- Degrees / radians
- Memory: MC, MR, M+, M−
- Computation log — tap an entry to recall the result
- Keyboard input (digits, operators, Enter, Escape, Delete)
- Copy result / paste a number
- Live stardate in the header
- Red-alert display for divide-by-zero and domain errors

## Controls

| Action | How |
|--------|-----|
| Scientific / basic | Sidebar **SCI / BASIC**, or **View → Toggle Scientific** (`⌘S`) |
| Degrees / radians | Sidebar **DEG / RAD**, or `⌘D` |
| Secondary functions | **2ND** (ASIN, eˣ, n!, …) |
| Computation log | Sidebar **SHOW LOG**, or `⌘L` |
| Copy result | Click the readout, sidebar **COPY**, or `⌘C` |
| All clear | **AC**, Escape, or `⌘K` |

Settings (mode, angle unit, log visibility) are saved between launches.

## Requirements

- macOS 13.0+
- Xcode command-line tools / Swift 5.9+

## Build & run

```bash
./build-app.sh
```

Build without launching:

```bash
./build-app.sh --no-launch
```

The app bundle is `LCARSCalculator.app` in this directory.
