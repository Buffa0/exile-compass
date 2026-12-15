# Gearvag

**Created by Buffa.**

A small helper window for **Path of Exile 2** that sits next to the game and tells you what to do next. It runs your character through **Path of Building (PoE2)** in the background, so the numbers are the same ones PoB shows.

> Unofficial. Not affiliated with or approved by Grinding Gear Games. It never presses buttons in the game. It only reads the game's log file and your clipboard.

![Now tab](docs/screenshots/now.png)

## What it does

- **Now** - a short "Do now" list: the next passive, the item worth swapping first, and what your guide says you are missing. Your total DPS sits below it.
- **Compare items** - hover an item in the game and press `Ctrl+C`. Gearvag shows what changes (damage, survivability, resistances, Spirit) and gives a quick verdict.
- **Character** - resistances, total DPS per minion or per skill, a Spirit overview with skeleton suggestions, and your stats.
- **Gear** - to-do list from your guide, which slots to upgrade next, next passives (guide order and PoB's own calculation side by side), and what to look for on each slot.
- **Minion builds and attack builds** - minion builds are measured on the minions you have. Other builds use PoB's *Full DPS* for the skills you mark in PoB (Ctrl + right-click a skill), or the main skill if none is marked.
- **Guides** - reads Maxroll `.build` files, so the checklist follows the guide you are playing.

| Character | Gear |
| --- | --- |
| ![Character tab](docs/screenshots/character.png) | ![Gear tab](docs/screenshots/gear.png) |

## Requirements

- Windows 10 or 11 (Windows PowerShell 5.1, already included).
- [Path of Building Community (PoE2)](https://pathofbuilding.community) installed and opened at least once.
- A character imported in PoB2 (Import/Export Build, log in, fetch the character list once).

## Install

**One line (PowerShell):**

```powershell
irm https://raw.githubusercontent.com/OWNER/REPO/main/install.ps1 | iex
```

**Or from a download:** click **Code > Download ZIP**, unpack the whole folder and double-click `Install.cmd`.

The installer:

1. Checks that Path of Building (PoE2) is installed. If it is not, it shows the official installer from the [Path of Building Community releases](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases) (about 360 MB), asks you first, checks the file against GitHub's checksum and starts it.
2. Copies Gearvag to `Documents\Gearvag` (an older version is saved in a `version-...` folder) and puts a shortcut on your desktop.
3. Starts Gearvag. Follow the **Get started** box.

You still need to open Path of Building once and log in under *Import/Export Build*, so Gearvag can fetch your character.

If Windows warns about a file, only continue if you got it from a source you trust.
## Adding a guide

Gearvag reads guides as `.build` files from `Documents\My Games\Path of Exile 2\BuildPlanner`.

1. Open a build guide on [Maxroll](https://maxroll.gg/poe2/build-guides) and use its **Build File Export** section (beta) to download the `.build` file.
2. In Gearvag open **Settings** and click **Add file...**, or copy the file into the folder above yourself.
3. Pick the guide under **Settings > Guide for this profile**.

Without a guide you still get resistance advice, item comparison, DPS and PoB's passive calculation.

## Privacy

Gearvag talks to pathofexile.com only through the login that Path of Building already saved, to fetch your character. It stores its settings and a log in its own folder. Nothing is sent anywhere else.

## Development

Tests: `powershell -NoProfile -STA -ExecutionPolicy Bypass -File tests\run-tests.ps1` (takes a few minutes). The tests expect a Maxroll guide at `tests\fixtures\guide.build`; it is not included, so copy any guide `.build` file there first. Some tests assume the minion guide's structure.

## Credits

- Created by **Buffa**.
- All numbers come from [Path of Building Community (PoE2)](https://pathofbuilding.community) and its contributors.
- Guides are Maxroll's build guides, written by their authors. Gearvag only reads the `.build` files you download yourself and does not include any guide.
- Path of Exile is a trademark of Grinding Gear Games. Gearvag is an unofficial fan tool.
