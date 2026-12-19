# Lumen Frames

Healer-first party frames for World of Warcraft retail (Midnight, 12.x).

## What the MVP does

- Replaces Blizzard's party frames with clean frames (you + 4 party members), sorted tank, healer, DPS.
- Shows debuffs **you can dispel right now** as large centred icons, and colours the whole frame by dispel type.
- Shows **your own** buffs and HoTs on each frame (top-right row).
- Out of combat, shows a faded icon when someone is missing your group buff (Fortitude, Mark of the Wild, Arcane Intellect, Battle Shout, Skyfury).
- Range fading, class-coloured health, role icons, Offline/Dead text, health percent.
- Works with Clique for click-casting. Left click targets, right click opens the unit menu.

## Install for testing

Copy the `LumenFrames` folder into `World of Warcraft/_forever_/Interface/AddOns/` (WoW Forever) or `_retail_`, then `/reload`.

Check the Interface number matches your client: `/dump select(4, GetBuildInfo())` and update `## Interface:` in `LumenFrames.toc` if needed.

## Settings

`/lumen` opens the settings panel (also under Esc > Options > AddOns > Lumen Frames). It covers:

- **Layout:** unlock and move, reset position, vertical or horizontal, width, height, spacing, show your own frame, sort by role.
- **Health:** missing health (default, big red "-12.3k"), percent, current or none; red missing-health area; small total health; class colors; out-of-range opacity.
- **Name and roles:** level before the name, role icon size, blue/green edge for tanks and healers, optional damage icon.
- **Aggro:** red outer border when a unit has aggro, optionally on tanks too.
- **Debuffs:** only dispellable or all, dispel-colored border, icon size, max icons (up to 6).
- **Your buffs:** icon size, max icons (0 to 8), missing group buff reminder.
- **Blizzard frames:** hide or keep Blizzard's party frames.

Icon and color changes apply straight away, even in combat. Layout changes (size, direction, spacing) wait until combat ends, because the game locks secure frames during combat.

## Commands

| Command | Effect |
|---|---|
| `/lumen` | Open the settings panel |
| `/lumen unlock` / `lock` | Show the drag handle (also previews your frame while solo) |
| `/lumen reset` | Reset position |
| `/lumen size 120 48` | Frame width and height |
| `/lumen dispels` | Print the dispel types your current spec and talents give you |
| `/lumen all` | Toggle: only dispellable debuffs, or all debuffs with dispellable ones highlighted |
| `/lumen player` | Toggle your own frame |
| `/lumen blizzard` | Toggle hiding Blizzard's party frames |

## Midnight API notes (why it is built this way)

In combat, most unit and aura data is "secret": addons can show it but cannot compare or calculate with it.

- **Dispellable debuffs** come from the game's own aura filter (`HARMFUL|RAID_PLAYER_DISPELLABLE`, falling back to `HARMFUL|RAID`), so they stay correct in combat. Our own spell/talent detection (`Dispels.lua`) is used for `/lumen dispels` and as a fallback.
- **Your buffs** use the `HELPFUL|PLAYER` filter, which also works in combat.
- **Missing-buff reminders only work out of combat**, because spell IDs are secret in combat.
- **Dispel colours in combat** use the 12.x colour-curve API when available; otherwise a single gold highlight is used.
- **No addon can decide in combat** "this debuff is dangerous, show it bigger" from spell ID or name. Priority lists like that are not possible any more.

## In-game test checklist

1. `/lumen dispels` on each healer spec, with and without the "Improved" dispel talent. Spell IDs in `Dispels.lua` may have changed in 12.x.
2. In a dungeon, confirm dispellable debuffs appear in combat and non-dispellable ones do not.
3. Confirm the frame border colour in combat (Magic blue, Curse purple, Poison green, Disease brown). Gold means the colour API fallback kicked in.
4. Confirm HoT/shield icons and their swipe timers in combat.
5. Confirm range fading in combat.
6. Join and leave groups in and out of combat; no "action blocked" errors.
7. Missing-health text in combat: it should hide at full health. If it shows "-0" at full health, the curve API isn't available and needs a different approach.
8. Aggro border in combat when a non-tank pulls threat.
9. Open `/lumen`, change every setting, and check that each one applies. Change a layout setting in combat and confirm it applies when combat ends.

## Releasing on CurseForge

1. Push this folder to a GitHub repo.
2. Create the project on CurseForge, then add `## X-Curse-Project-ID: <id>` to the TOC.
3. Add a repo secret `CF_API_KEY` (CurseForge API token).
4. Tag a release: `git tag v0.1.0 && git push --tags`. The workflow in `.github/workflows/release.yml` packages with `.pkgmeta` and uploads.
