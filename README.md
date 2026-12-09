# CooldawnBuffTracker

An addon for tracking buffs and cooldowns in ArcheAge Classic.

## Description

CooldawnBuffTracker shows the remaining time of your buffs and debuffs and the
cooldown of the skills you choose, on panels you place anywhere on screen. It
tracks the **Player**, the **Mount** and your current **Target** at the same
time, each with its own panel and settings.

## What's new in 2.0.0

- **Several panels per unit.** Player, mount and target can each have more
  than one panel. Every panel has its own position, size, colours and list of
  tracked entries.
- **Three kinds of entries.** Track a buff or debuff by its id, a skill by the
  name the combat log uses, or a mount skill by the mana it costs. You pick
  the kind once, when you create the entry.
- **Target overlay.** Draw a compact row of buffs right at your target, in
  addition to the floating panel. It works together with TrackThatPlease.
- **Effective cooldowns.** For target entries you can describe what shortens a
  cooldown — flat seconds, a percentage, or a full reset when a certain buff
  appears — and the addon applies it for you.
- **Skill icons.** Icons for the skills of all ten class trees are available in
  the icon search, so you can pick one by name.
- **Four languages.** English, Русский, Türkçe and 한국어. The interface,
  hints and chat messages switch immediately, without reloading.
- **Hints everywhere.** Every button, field and list row explains itself when
  you hover it.
- **Readable chat output.** Every message from the addon is coloured and starts
  with `[CBT]`.
- **Presets and file import/export** for the whole configuration.
- **No other addon required.** The addon works on its own.

Your settings from 1.5.0 are carried over automatically: existing entries keep
working, and the old single layout becomes your first panel.

## Installation

1. Copy the `CooldawnBuffTracker` folder into `Documents\AAClassic\Addon\`, so
   that this file exists: `Addon\CooldawnBuffTracker\main.lua`.
2. Add one line to `Documents\AAClassic\Addon\addons.txt`:

   ```
   CooldawnBuffTracker
   ```

3. Restart the client or run `/reload`.

Keep the folder name exactly `CooldawnBuffTracker` — it is also the name the
addon uses to store your settings.

Open the settings from the in-game Addon Manager (Options), from the ESC
menu's Addon Options panel, or from the ESCMenu addon if you have it.

## Quick start

1. Open **Settings** and choose a unit: **Mount**, **Player** or **Target**.
2. Choose or create a **Canvas** — this is one panel of that unit.
3. Add an entry under **Custom entries**, then add it to the tracked list of
   the panel.
4. Drag the panel where you want it. Position, size and colours are saved
   automatically.

## Features

### Panels

- **Any number of panels** per unit; switch, add, rename or delete them in the
  Canvas row.
- **Grid** — columns × rows, maximum icons, icon size and spacing.
- **Drag and lock** — move a panel by its handle, lock it to keep it in place.
- **Names and timers** — an optional name under each icon and the remaining
  time, each with its own size and colour.
- **Colour-coded status** — green while active, red on cooldown, white when
  ready.
- **Layering** — panels stay below the game's own windows, so they never cover
  your inventory or auction.

### Custom entries

- **Buff/Debuff** — id, name, cooldown and duration. The addon reads the real
  remaining time from the game.
- **Skill** — the spell name from the combat log and its cooldown. Works for
  instant skills that leave no buff behind.
- **Mana skill** — a mount skill, detected by the mana it spends.
- **Icon** is optional: the addon finds one by id or name, or you can pick any
  icon from the search.
- **Mirror** (target only) shows a buff or debuff from the player on the
  target panel.
- Removing an entry also removes it from every tracked list; removing it only
  from a list keeps the entry for later.

### Target

- Buffs and debuffs of your current target are tracked in real time.
- Switching targets keeps the last state; coming back to a target restores its
  real remaining time.
- **Overlay around target** draws an extra compact row at the target's
  position.
- **Hide target canvas** hides the floating target panel only — tracking and
  the overlay keep working.

### Effective cooldowns

Available for target entries. For each entry you can add your own modifiers:

- **Flat** — seconds, taken off first;
- **Percent** — percentages, applied after the flat part;
- **Reset** — the timer drops to zero when the chosen buff appears.

A modifier can count always, or only while its buff is on the target. The
addon can also learn the percentage by itself when you reuse a skill earlier
than its cooldown predicted.

### Languages

The **Language** control in the settings header switches between English,
Русский, Türkçe and 한국어. The choice is saved immediately and rebuilds the
open windows.

### Configuration management

- **Presets** — save the whole configuration (units, panels, layouts, tracked
  entries, colours) under a name and load it later.
- **Import / Export to file** — share your configuration as a file.

### Debugging

- **Debug mode** — print buff ids to chat to find new buffs to track.

## Using Import / Export

Open the settings window and click the Import/Export button.

- **Export your setup:** click **"Save my config to a file"**. The addon writes
  `cbt_config_<character>_<id>.txt` into the `CooldawnBuffTracker` folder and
  shows the path. Hand that file to anyone.
- **Import someone's setup:** put the received file into the
  `CooldawnBuffTracker` folder, type its name into the field (extension
  optional), and click **"Load config from file"**.

An exported file contains your custom entries and the tracked lists for player,
mount and target.

## Compatibility and limitations

- Built for AAC client patch 293. A later client build may change how the game
  reports buffs.
- Skills are recognised by the name the combat log prints, so two enemies with
  the same name share one timer.
- A skill that leaves no buff and prints nothing in the combat log can only be
  tracked as a mount skill, by its mana cost.
- The target overlay uses TrackThatPlease's own row when that addon is
  loaded; otherwise it places itself.
- Korean may appear as boxes if the client font has no Korean glyphs.
- The settings window is wide and designed for the usual 1920×1080 layout.

## Version

**Current Version:** 2.0.0

## Credits

- **Adfazer** - Original author
- **Claude** - Co-developer and contributor

## License

This project is distributed under the [MIT License](LICENSE), which allows you
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the software, subject to the conditions in the license.
