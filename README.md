# Rested Reminder

A small WoW Forever addon that reminds you to log out at an inn so you build up rested XP.

![Rested Reminder popup under the logout timer](screenshot.png)

## What it does

When you type `/logout` or `/quit` (or hit Log Out / Exit Game from the menu) and the 20 second countdown starts, the addon checks if you're in a rested area. If you're not, a popup shows up right under the logout timer:

> **Not in a rested area**
> Log out at an Inn to earn rested XP.
> [Dismiss]

On its own, it never stops or delays your logout. You can:

- **Click Dismiss** to close it
- **Just ignore it** and let the logout finish like normal
- **Cancel the logout** (click Cancel or move your character) and the popup closes by itself
- **Click Waypoint** (when the nearest inn is shown) to get directions to the inn and cancel the logout in one click

If you're already in an inn or a capital city, you won't see anything, since you're resting there already.

### Nearest inn (needs QuestieDB)

If you have **QuestieDB** enabled, the popup also tells you where the closest friendly inn is. You don't need the full Questie addon (or its quest tracker), just the QuestieDB database:

> Nearest inn: **Innkeeper Farley**, Elwynn Forest
> 842 yards, about 2m 00s running

- Only inns your faction can use are counted, and only ones on the continent you're on
- Distance is a straight line ("as the crow flies"), so real travel is usually a bit longer because of roads, hills and walls
- Time is worked out from your run speed (7 yards a second on foot). If you're moving faster right now (mounted, speed buff), it shows that time too
- Click **Waypoint** to get directions to the inn. It also cancels the logout and closes the logout timer for you, so you can start running there right away

Without QuestieDB the popup still works, it just says to enable QuestieDB instead of showing the inn.

### Directions with Polestar

If you have **Polestar** installed, Waypoint hands the inn to Polestar instead of dropping a plain map pin. You get Polestar's arrow, its route lines on the map and its dotted ground trail, all leading to the inn, the same as when you Shift-click a spot on the map in Polestar.

- When you reach a rested area (the inn, or a capital city on the way), Polestar's arrow goes back to your guide by itself
- If you picked a different target in Polestar in the meantime, that one is left alone
- Without Polestar (or if Polestar can't take the spot), you get the game's own map pin and on-screen marker like before

The first time you log in (and after QuestieDB updates), the addon scans QuestieDB for innkeepers in the background, spread out so it doesn't lag. It takes a few seconds and the result is saved, so after that it's instant. If you log out during those first few seconds, the popup says the inn list is still loading.

### Glowey's Recipes pins go to Polestar too

If you use **Glowey's Recipes** and **Polestar**, any map pin Glowey's Recipes sets (clicking where to get a recipe, a trainer or a vendor) is also handed to Polestar, so you get Polestar's arrow, route lines and dotted ground trail to that spot, labelled with the name Glowey's Recipes gives it.

- Only Glowey's Recipes' pins are passed on. Pins you place yourself on the world map, or other addons' pins, are left alone
- Glowey's own pin stays on your map and minimap like normal
- Clearing the pin (Glowey's **Clear Pin**, or right clicking it on the map) lets Polestar's arrow go back to your guide
- Turn it off or on with `/rr glowey` (`/rr glowey off`, `/rr glowey on`)

How: Rested Reminder watches the game's map pin call (`C_Map.SetUserWaypoint`) and only acts when the call comes from Glowey's Recipes' folder. It doesn't change or copy anything of Glowey's Recipes, and talks to Polestar only through its public `Polestar.Nav.API`.

If you'd rather have Polestar follow *every* map pin (yours and any addon's), Polestar has its own option for that (follow the game's user waypoint) and you can turn this one off.

### OneMoreQuest places go to Polestar too

If you use **OneMoreQuest** and **Polestar**:

- **Place links in the quest pages** (like "Feralas 62, 51" under an objective): left click one and, along with OneMoreQuest turning the map there, Polestar's arrow, route lines and ground trail point you to that exact spot, labelled with the quest's name
- **"Set a waypoint"** in OneMoreQuest's tracker menu and its **keep a waypoint on the focused quest** setting use Polestar's arrow too. Rested Reminder adds Polestar as one of OneMoreQuest's waypoint arrows (it shows in OneMoreQuest's integrations list as "Polestar (via Rested Reminder)"), the same way OneMoreQuest plugs in TomTom
- Turn it off or on with `/rr omq` (`/rr omq off`, `/rr omq on`)

How: it registers through OneMoreQuest's public API (`OneMoreQuestAPI`) and, for the place links, reads the quest and spot from the link you clicked and checks it against OneMoreQuest's `GetQuestPlaces`. Nothing of OneMoreQuest is changed.

### RestedXP guides with Polestar's navigation

If you use **RestedXP** and **Polestar**:

- RestedXP decides what to do next, Polestar gets you there. Each time RestedXP's arrow moves to a new spot (a new step, the next objective, the next NPC), that spot goes to Polestar's arrow, route lines and ground trail, labelled with the step
- Polestar plans the trip, so long runs use flight paths, boats and the best path instead of a straight line
- RestedXP's guide window, step list and checkoffs keep working like normal
- When you're dead it leaves Polestar alone (RestedXP points at your corpse or a spirit healer), then picks back up when you're alive again
- Tips: turn off RestedXP's own arrow in its settings so you only see Polestar's, and don't run a Polestar guide at the same time or the two will swap the arrow back and forth
- `/rr rxp` (or `on` / `off`) turns it on or off, `/rr rxp now` sends the current step again

How: it hooks RestedXP's own map and arrow updates (the same ones WaypointUI uses) and reads the spot off RestedXP's arrow. No guide text is copied, only the live step's spot and its title. Nothing of RestedXP is changed.

### Wuber shortcut on long trips

If you use **Polestar** and **Wuber**:

- When Polestar's route to where you're going would take a while, Rested Reminder checks the Warlocks open on Wuber
- If getting summoned to one of them and going the rest of the way is a lot faster, a small box shows up under Polestar's arrow with both options:
  - **Polestar route:** how long the normal way takes
  - **Wuber to <place>:** how long the summon way takes, what it costs, and how much time it saves (up to two places)
- Each Wuber line also says if the place you land is **Safe**, **OK**, **Risky** or **Dangerous** at your level (from the zone's level range)
- The first time a good shortcut shows up for a destination, a toast pops up at the top of the screen with a sound: where, time saved, cost and how safe it is. Click it to open the place in Wuber, right click to dismiss, hover to keep it up
- Hover a Wuber line for the full breakdown: Polestar route vs the Wuber way and the time saved, the Warlock's wait, your place in their queue, the summon and loading screen, **the walk from the summon spot to your Polestar destination**, the cost and cost per minute saved, where you land and why it's safe or not, and a warning if the Warlock says it's dangerous there right now
- Click a Wuber line and Wuber opens on that place, where you book the ride like normal
- It only shows when it saves at least 3 minutes. Change that with `/rr wuber 5` (minutes)
- Hidden in combat, in dungeons and on flights. After 20 seconds (hovering keeps it up) it shrinks to a small Wuber icon in the same spot, showing the time saved. Hover the icon for the options, click it to open the box again if you decide to take the ride, right click it to dismiss it for this trip. The icon goes away by itself if the ride stops being worth it, and a new destination shows the full box again. `/rr wuber fade 30` changes the time, `/rr wuber fade 0` keeps the full box up. The X hides it right away until Polestar picks a new target. Shift drag to move it, `/rr wuber reset` to put it back under the arrow
- `/rr wuber test` shows a sample box, `/rr wuber` (or `on` / `off`) turns it on or off

Times are estimates: Polestar's own travel time for each part, plus the Warlock's average summon time (45 seconds if they don't share one), 30 seconds for each rider ahead of you in their queue, and 30 seconds for the summon itself (accepting, loading screen, getting moving).

It stays quiet unless the ride clearly pays off. A Warlock is skipped when:

- the summon spot isn't a lot closer to where Polestar is sending you (at most 75% of your own distance)
- you're already on the target's continent and the summon spot is on another one
- Polestar couldn't plan a real route from the summon spot (it fell back to a straight line guess), or the numbers don't add up
- the ride doesn't save both your minimum (3 minutes by default) and at least a quarter of the route time

How: it reads Polestar's public API (`Polestar.Nav.API`: Target, Estimate, Follow) and Wuber's public `WuberAPI.Drivers()`. Opening the place uses Wuber's own `/wuber <place>`. Nothing of either addon is changed, and a ride always needs your own click in Wuber.

### Rested XP on all your characters

Every character saves its rested XP when you log in, gain XP, level up, step in or out of an inn, and log out. From that, the addon works out how much rested each alt has built up since, so you can check them all without logging in.

There are three ways to see it:

- **On your info bar.** Rested Reminder adds a data text called **Rested Reminder** that works with DaylightUI's info panel (or any LibDataBroker display). The bar shows the current character's rested %, and hovering shows every character on your realm, like the Gold tooltip does. Click opens the full list, right click opens the options page
- **`/rr alts`** opens a window with every character: name, level, a rested bar, bubbles, when they'll be full, and whether they logged out in an inn. Hover a row for details. Shift + right click a row to remove an old character
- **Options > AddOns > Rested Reminder** shows the same list

How it's estimated, using the game's rested rules:

| | Rested gained |
|---|---|
| Logged out in an inn or city | 1 bubble (5% of a level) every 8 hours |
| Logged out anywhere else | a quarter of that, 1 bubble every 32 hours |
| Max | 150% of a level (30 bubbles), then it stops |

The character you're on always shows the game's real number. Alts are estimates from their last login, so log in on each one once to get them on the list. WoW doesn't run addons on the character select screen, so the list can only be shown once you're in game.

To add it to DaylightUI's bar, open DaylightUI's info panel options, pick a data text slot and choose **Rested Reminder** from the list.

## How it works

The addon listens for three game events:

| Event | When it fires | What the addon does |
|---|---|---|
| `PLAYER_CAMPING` | The `/logout` countdown starts | Shows the popup if you're not resting |
| `PLAYER_QUITING` | The `/quit` countdown starts | Same thing |
| `LOGOUT_CANCEL` | You cancel the countdown | Hides the popup |

To tell if you're resting, it uses `IsResting()`, the same check that puts the "zzz" on your character portrait. If that's true, the addon stays quiet.

When the popup shows, it also plays the raid warning sound so you notice it, even if you're tabbed out or looking somewhere else. You can turn the sound off (see the commands below).

For directions, it calls Polestar's public navigation API (`Polestar.Nav.API.Navigate`) when Polestar is installed, and lets go of it (`Cancel`) once you're resting. Otherwise it uses the game's own user waypoint (`C_Map.SetUserWaypoint`).

For the nearest inn, it reads QuestieDB's NPC data through its public API (`GetLibQuestieDB`), finds every innkeeper your faction can use, turns each innkeeper's map coordinates into world coordinates with `C_Map.GetWorldPosFromMapPos`, does the same for your position, and picks the closest one on your continent.

It doesn't read any combat data, so the Midnight/Forever addon restrictions (secret values) don't affect it.

## Install

1. Download the latest zip: [RestedReminder-v1.11.1.zip](https://github.com/265ada/RestedReminder/raw/main/downloads/RestedReminder-v1.11.1.zip) (or use the green **Code** button, then **Download ZIP**)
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
| `/rr inn` | Prints the nearest inn in chat and sets a waypoint on it, through Polestar if you have it (works any time, no logout needed) |
| `/rr alts` | Opens the list of all your characters and how much rested XP each has |
| `/rr glowey` | Turns passing Glowey's Recipes' map pins to Polestar on or off (`/rr glowey on`, `/rr glowey off`) |
| `/rr omq` | Turns OneMoreQuest place links and waypoints going to Polestar on or off (`/rr omq on`, `/rr omq off`) |
| `/rr rxp` | Turns RestedXP steps going to Polestar on or off (`on`, `off`), `/rr rxp now` sends the current step again |
| `/rr wuber` | Turns the Wuber shortcut box on or off (`on`, `off`), `/rr wuber 5` sets the minimum time saved in minutes, `/rr wuber test` shows a sample, `/rr wuber fade 20` sets how long before it shrinks to the icon, in seconds (0 = never), `/rr wuber reset` moves it back under the arrow |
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
- Uses **Polestar** for directions when it's installed (its public `Polestar.Nav.API`), optional

If an update changes the interface number and the addon shows up as "out of date", tick **Load out of date AddOns** on the AddOns screen, or change the `## Interface:` line in `RestedReminder.toc` to the new number. To get the current number, type this in game:

```
/dump select(4, GetBuildInfo())
```

## Troubleshooting

- **Popup never shows up:** Run `/rr test`. If nothing happens, the addon isn't loading. Check that it's enabled in the AddOns list and that the folder structure matches the Install section.
- **It doesn't show when I log out:** You're probably in a rested area already (inn or capital city). Check for the "zzz" on your portrait.
- **I want it quieter:** `/rr sound` turns the alert sound off.

## Older versions

Every previous release is kept in the [`versions`](versions) folder, so if an update breaks something you can roll back:

1. Grab the zip for that version from the [`downloads`](downloads) folder (or open `versions/<version>/RestedReminder`)
2. Copy that `RestedReminder` folder over the one in your AddOns folder
3. `/reload`

The installed addon also keeps a copy of each older version in `AddOns\RestedReminder\_versions\`. WoW ignores that folder, it's just there so you can copy the files back without downloading anything.

| Version | What changed |
|---|---|
| 1.11.1 (current) | The Wuber shortcut box and icon sit below Polestar's travel button (Hearth, Astral Recall and so on) instead of under it |
| 1.11.0 | After 20 seconds the Wuber shortcut box shrinks to a small Wuber icon instead of going away: hover for the options, click to open the box again, right click to dismiss |
| 1.10.2 | The Wuber shortcut box fades after 20 seconds (hover keeps it up) and comes back for the next destination (`/rr wuber fade`) |
| 1.10.1 | Bigger, easier to read text on the Wuber shortcut toast and box, and both size themselves to fit the text |
| 1.10.0 | RestedXP guide steps go to Polestar's arrow, route lines and ground trail (`/rr rxp`) |
| 1.9.0 | Wuber shortcut: safe at your level rating, full hover breakdown (walk time after the summon, cost per minute saved, danger warning), toast with a sound when a shortcut shows up |
| 1.8.3 | Stricter Wuber shortcut: only shows rides that clearly save time (closer summon spot, real Polestar route from it, 30s added for the summon, must save a quarter of the trip) |
| 1.8.2 | Each rider ahead in a Wuber queue adds 30 seconds (was 45) |
| 1.8.1 | Summon wait guess is 45 seconds (was 2 minutes), and 45 seconds per rider ahead in the queue (was a minute) |
| 1.8.0 | On long Polestar trips, a box under the arrow compares the route with a Wuber summon: time, price and time saved, click to open it in Wuber (`/rr wuber`) |
| 1.7.0 | OneMoreQuest place links and waypoints go to Polestar's arrow, route and ground trail (`/rr omq` to toggle) |
| 1.6.0 | Glowey's Recipes map pins are handed to Polestar's arrow, route and ground trail (`/rr glowey` to toggle) |
| 1.5.0 | Rested XP for all your characters: info bar data text with a per character tooltip, `/rr alts` window, and a page under Options > AddOns |
| 1.4.0 | With Polestar installed, Waypoint gives you Polestar's arrow, route lines and dotted ground trail to the inn, and lets go once you're resting |
| 1.3.0 | Waypoint button now also cancels the logout and closes the logout timer so you can move right away |
| 1.2.0 | Works with just QuestieDB, no full Questie needed. Inn list is built in the background and cached |
| 1.1.0 | Nearest inn distance, travel time and Waypoint button (uses Questie), `/rr inn` |
| 1.0.0 | First release: logout reminder popup, `/rr test`, `/rr sound`, `/rr reset` |
