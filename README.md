# Rested Reminder

A small WoW Forever addon that reminds you to log out at an inn so you build up rested XP.

![Rested Reminder popup under the logout timer](screenshot.png)

## What it does

When you type `/logout` or `/quit` (or hit Log Out / Exit Game from the menu) and the 20 second countdown starts, the addon checks if you're in a rested area. If you're not, a popup shows up right under the logout timer:

> **Not in a rested area**
> Log out at an Inn to earn rested XP.
> [Dismiss]

That's it. It doesn't stop or delay your logout. You can:

- **Click Dismiss** to close it
- **Just ignore it** and let the logout finish like normal
- **Cancel the logout** (click Cancel or move your character) and the popup closes by itself

If you're already in an inn or a capital city, you won't see anything, since you're resting there already.

## How it works

The addon listens for three game events:

| Event | When it fires | What the addon does |
|---|---|---|
| `PLAYER_CAMPING` | The `/logout` countdown starts | Shows the popup if you're not resting |
| `PLAYER_QUITING` | The `/quit` countdown starts | Same thing |
| `LOGOUT_CANCEL` | You cancel the countdown | Hides the popup |

To tell if you're resting, it uses `IsResting()`, the same check that puts the "zzz" on your character portrait. If that's true, the addon stays quiet.

When the popup shows, it also plays the raid warning sound so you notice it, even if you're tabbed out or looking somewhere else. You can turn the sound off (see the commands below).

It doesn't read any combat data, so the Midnight/Forever addon restrictions (secret values) don't affect it.

## Install

1. Download this repo (green **Code** button, then **Download ZIP**) or grab the zip from Releases
2. Copy the `RestedReminder` folder (the one with `RestedReminder.toc` inside) into:
   ```
   C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\
   ```
   You should end up with `...\AddOns\RestedReminder\RestedReminder.toc`. If you used Download ZIP, make sure you don't end up with an extra `RestedReminder-main` folder wrapped around it.
3. Log in, or type `/reload` if you're already in game
4. Check that **Rested Reminder** is ticked in the AddOns list on the character select screen

## Commands

You can use `/rr` or `/restedreminder`.

| Command | What it does |
|---|---|
| `/rr test` | Shows the popup right now so you can see what it looks like and move it |
| `/rr sound` | Toggles the alert sound on or off (it's on by default) |
| `/rr reset` | Puts the popup back in its default spot |
| `/rr` | Lists the commands in chat |

## Positioning the popup

By default it sits near the top middle of the screen, just under the logout timer box.

To move it:

1. Type `/rr test` so the popup shows up
2. Left click and drag it where you want it
3. Click **Dismiss**

It saves the position for you, so it'll show up in the same place every time from then on. If you lose it off screen or just want the default spot back, type `/rr reset`.

## Settings are saved

Your sound setting and popup position are saved in `RestedReminderDB` under your WTF folder. WoW only writes this file when you `/reload` or log out, so if the game crashes right after you change something, the change might not stick.

## Compatibility

- Built for **WoW Forever** (interface `16001`)
- Works with UI skins. Skin addons like DaylightUI will restyle the popup to match the rest of your UI

If an update changes the interface number and the addon shows up as "out of date", tick **Load out of date AddOns** on the AddOns screen, or change the `## Interface:` line in `RestedReminder.toc` to the new number. To get the current number, type this in game:

```
/dump select(4, GetBuildInfo())
```

## Troubleshooting

- **Popup never shows up:** Run `/rr test`. If nothing happens, the addon isn't loading. Check that it's enabled in the AddOns list and that the folder structure matches the Install section.
- **It doesn't show when I log out:** You're probably in a rested area already (inn or capital city). Check for the "zzz" on your portrait.
- **I want it quieter:** `/rr sound` turns the alert sound off.
