<div align="center">

# 🧭 Exile Compass

**Compare any item in Path of Exile 2 with the one you wear. Plus a Path of Exile 2 helper that tells you what to do next.**

Found a new item? **Hover over it in the game, press `Ctrl+C`, and Exile Compass tells you if it is better than what you wear.** It uses the real numbers from Path of Building, so you do not have to open it.

Created by [**Buffa0**](https://github.com/Buffa0)

![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078d6?logo=windows&logoColor=white)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391fe?logo=powershell&logoColor=white)
![Powered by](https://img.shields.io/badge/numbers%20by-Path%20of%20Building-c8a24a)

<img src="docs/screenshots/compare.png" alt="Comparing two items: Torment Hold gloves against the worn Cataclysm Touch gloves" width="320">

<sub>**Comparing two items:** the Torment Hold gloves against the Cataclysm Touch gloves you wear. Exile Compass shows which is better and what changes.</sub>

</div>

> **Unofficial.** Not affiliated with or approved by Grinding Gear Games. Exile Compass never presses buttons in the game. It only reads the game's log file and your clipboard.

## Compare an item in three steps

1. In the game, **hover over the item** (in a stash, a shop, on the ground or in a trade window).
2. Press **`Ctrl+C`**. The game copies the item text.
3. Look at Exile Compass. The answer appears within moments.

**What you see:**

- **A verdict:** *Take the new one*, *Keep the old one*, *Almost equal* or *Mixed, you choose*.
- **A quick pop-up** with a one-word verdict, so you can decide without leaving the game.
- **Three numbers:** how much the item changes your **damage**, your **survivability** and your **movement speed**.
- **A short reason** in plain words, for example *Raises your weakest resistance: Cold -30 % to -2 %*.
- **A warning** when the item would drop a resistance far below the cap.
- **What changes:** a table with life, energy shield, resistances, attributes, Spirit and more, before and after.
- **A trade button** that opens a price check for the item.

It compares against the item you wear in the same slot. Nothing is changed in the game or in Path of Building.
## ✨ Features

| | |
| --- | --- |
| 🎯 **Next steps** | The **Now** tab shows your three most important steps, warnings first. Click one to see why; the rest are folded away. Resistances sit above. |
| 🧭 **Guide steps you skipped** | Shows the whole group, with your total DPS from and to if you take them. |
| ⏳ **What is coming up** | Six levels ahead: the next part of your guide, Spirit you would lose in the swap, and what your third and fourth ascendancy need. |
| ✋ **Gems that can wait** | A warning when a support from the guide would lower your total DPS right now. |
| ⚖️ **Compare items** | The main feature, see above. |
| 📖 **Follows your guide** | Reads Maxroll `.build` files, so the checklist matches the guide you are playing. |
| 🧙 **Minion and attack builds** | Minion builds are measured on the minions you have. For other builds, tick the skills you use together under *Choose skills for Full DPS* on the Character tab. Nothing is changed in Path of Building. |
| 🔄 **No need to open PoB** | Exile Compass fetches your character itself and renews the saved login when it expires (see Privacy). An *Open PoB2* button is there when you do want PoB. |
| 🏹 **Damage per skill** | For builds without minions: click a skill on the Character tab to see damage per hit, uses per second, crit chance, DPS from hits, poison, bleed and ignite. Skills with several parts (an arrow and the burst it leaves) show each part. |
| 🛡️ **Character** | Resistances with a clear red warning when one is low, plus trade-site buttons (ring, belt, boots, gloves, helmet) to find the missing resistance. Stats, DPS per minion or skill, Spirit overview with skeleton suggestions, and a history of what each sync changed. |
| 👥 **Several characters** | One profile per character. Switch in the list at the top, or let it follow the character you play. |
| 🔔 **Sound** | A short sound when a copied item is worth a look, so you do not have to watch the window. Can be turned off. |
| 🔄 **Updates** | Checks at start and then every hour if a new version exists and shows a bar with *Update now*. *Check for updates* under the gear button asks right away. Nothing is installed until you click it, the old files are kept in update-backup. Can be turned off. |
| 🧰 **Gear** | Slots to upgrade next with a Trade button, and what to look for on each slot. |
| 🗺️ **Guide** | Next passives (guide order next to PoB's own calculation), a to-do list, what your guide changes next and pictures. |

<table>
  <tr>
    <td align="center"><b>Now</b></td>
    <td align="center"><b>Character</b></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/now.png" alt="Now tab" width="320"></td>
    <td><img src="docs/screenshots/character.png" alt="Character tab" width="320"></td>
  </tr>
  <tr>
    <td align="center"><b>Gear</b></td>
    <td align="center"><b>Guide</b></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/gear.png" alt="Gear tab" width="320"></td>
    <td><img src="docs/screenshots/guide.png" alt="Guide tab" width="320"></td>
  </tr>
</table>

## 🚀 Install

**One line in PowerShell:**

```powershell
irm https://raw.githubusercontent.com/Buffa0/exile-compass/main/install.ps1 | iex
```

**Or from a download:** click **Code → Download ZIP**, unpack the whole folder and double-click `Install.cmd`.

The installer will:

1. Check for [Path of Building Community (PoE2)](https://pathofbuilding.community). If it is missing, it shows the official installer from the [PoB releases](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases) (about 360 MB), **asks you first**, verifies the checksum and starts it.
2. Copy Exile Compass to `Documents\Exile Compass` (an older version is kept in a `version-...` folder) and add a desktop shortcut.
3. Start it. Follow the **Get started** box.

Open Path of Building once and log in under *Import/Export Build*, so Exile Compass can fetch your character.

If Windows warns about a file, only continue if you got it from a source you trust.

### Requirements

- Windows 10 or 11 (Windows PowerShell 5.1 is already included)
- Path of Building Community (PoE2), opened at least once
- A character imported in PoB2

## 📖 Adding a guide

Exile Compass reads `.build` files from `Documents\My Games\Path of Exile 2\BuildPlanner`.

1. Open a build guide on [Maxroll](https://maxroll.gg/poe2/build-guides) and download the `.build` file from its **Build File Export** section (beta).
2. In Exile Compass open **the gear button → Add file...** (or copy the file into the folder yourself).
3. Pick it under **the gear button → Guide for this profile**.

No guide? You still get resistance advice, item comparison, DPS and PoB's passive calculation.

## 🏆 Quest rewards

The game does not tell tools which quest rewards you have taken. Open **the gear button → Quest rewards** and tick them once for each character, or your resistances, Spirit and more will be shown too low.

## 🔒 Privacy

Exile Compass talks to pathofexile.com only through the login Path of Building already saved, to fetch your character. Settings and a log stay in its own folder. Nothing is sent anywhere else.

**Update check:** at start and then every hour Exile Compass reads one small file (`version.txt`) from this GitHub repository. It sends nothing about you or your character. *Update now* downloads the program files over https, checks that they are valid, keeps a copy of the old ones in `update-backup` and only then replaces them. Your profiles and settings are never touched. Turn the check off under the gear button.

**Login renewal:** the saved login expires after some hours. When that happens, and Path of Building is closed, Exile Compass renews it the same way PoB does and writes the new values into PoB's `Settings.xml`. A copy of the previous file is kept as `Settings.xml.exile-compass.bak`. If renewing does not work, you are asked to log in again in PoB.

## 🛠️ Development

```powershell
powershell -NoProfile -STA -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

Takes a few minutes. The tests expect a Maxroll guide at `tests\fixtures\guide.build`. It is not included, so copy any guide `.build` file there first. Some tests assume the minion guide's structure.

## 🙏 Credits

- Created by **[Buffa0](https://github.com/Buffa0)**.
- All numbers come from [Path of Building Community (PoE2)](https://pathofbuilding.community) and its contributors.
- Guides are Maxroll's, written by their authors. Exile Compass only reads `.build` files you download yourself and includes none.
- Path of Exile is a trademark of Grinding Gear Games. Exile Compass is an unofficial fan tool.

## License

[MIT](LICENSE), Copyright (c) 2026 Buffa0.
