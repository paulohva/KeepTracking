# Keep Tracking

*Part of [Zul's Toolkit](https://www.curseforge.com/wow/addons/zuls-toolkit), a set of small quality-of-life addons.*

A small addon for **WoW: Forever**: keeps the tracking you choose always on. Whenever it goes off
(you died, a loading screen...), it's turned back on as soon as you are alive and out of combat.
Find Herbs, Find Minerals, Find Treasure, a hunter's Track Beasts: any tracking that comes from a
spell.

- Type `/ktr` and check the tracking to keep on. The list shows only the tracking spells your
  character knows.
- Checked tracking is turned back on whatever turned it off, even a click in the minimap's menu.
  To turn one off for good, uncheck it.
- The first time a character logs in with the addon, the tracking that is on is checked for you.
- Waits while you are in combat, on a flight or casting, and tries again when that's over.
- A line in the chat says when a tracking is back on.
- If only one tracking can be on at a time and two are checked, the addon keeps the last one it
  turned on and tells you.

## Options

`/ktr config` (or the gear in the `/ktr` window, or Options > AddOns > Keep Tracking; with
[Zul's Toolkit](https://www.curseforge.com/wow/addons/zuls-toolkit) installed, Options > AddOns > Zul's Toolkit > Keep Tracking):

- **Turn it back on by itself** (on by default). Turned off, a button with the tracking's icon
  shows up instead, and one click on it turns the tracking back on. Right-click it to stop keeping
  that tracking; Shift-drag it to move it. The button also shows up if the game ever refuses to let
  the addon turn tracking on by itself.
- **Say so in the chat** (on by default).

## Commands

| Command | What it does |
|---|---|
| `/ktr` | Open the window to choose the tracking to keep on |
| `/ktr config` | Open the options |
| `/ktr status` | Print the tracking being kept, and whether it's on |

## Install

Extract the `KeepTracking` folder into `World of Warcraft\_forever_\Interface\AddOns\`.

## Languages

English and Português (Brasil).

## License

[MIT](LICENSE)
