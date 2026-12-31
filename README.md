<img src="images/logo.png" width="96" align="left" alt="">

# CookieLock

Warlock healthstone tracker for World of Warcraft: Forever. See who needs a new healthstone (a "cookie") after each pull, then click their name to hand one over.

<br clear="left">

![The cookies window: green has a healthstone, red needs one](images/window.png)

- **Tracks everyone** in your party or raid, including people you never traded with.
- **Hands them out fast.** Click a name and the trade opens with the healthstone already in it.
- **Stays small.** A mini icon shows how many people need one, and everything hides in combat.
- **Syncs with other warlocks** who use CookieLock, so you both see who has one.
- **Stays quiet.** It never writes in chat, and only you press Trade.

## Install

1. Copy the `CookieLock` folder into `World of Warcraft\_forever_\Interface\AddOns`.
2. Restart the game.
3. Keep WoW's built-in damage meter on. CookieLock reads it to see who used a healthstone.

Type `/cookie test` to try it with a made-up raid. If you use another addon that puts healthstones in trades, turn that part off.

## Examples

![Click a red name, press Trade, and they turn green](images/trade.png)

**A new group.** Everyone starts as Not sure, so the mini icon is gray. Trade with people as usual and each one turns green. When someone uses theirs, they turn red after the pull, even if you never traded with them.

**After a pull.** The mini icon comes back with a red 2. Click it to open the window: a tank and a healer are red. Click each name and press Trade.

**You're out of healthstones.** Click the red name anyway. That click makes one, and the trade opens when it's ready. Click your own name to make one for yourself. Your Soul Shards are counted at the bottom of the window.

**Someone opens a trade with you.** If they need a healthstone, it goes in by itself. If they already have one, you get a note and the trade stays empty.

**Another warlock refilled someone.** If they use CookieLock too, you see it within a second or two, along with their Soul Shards and soulstone timer. If they don't, that person stays red until you right-click their name and pick **Has one**. To change the whole group at once, right-click the window away from the names and pick **Set everyone to assumed** or **Clear**.

## Colors

| Row | Meaning | Gets a healthstone in a trade |
| --- | --- | --- |
| Bright green | Has one | No |
| Dark green | Assumed: most likely has one | No |
| Red | Needs one | Yes |
| Pale, with ? | Not sure | Yes |
| Gray, with lines | Ignored, such as other warlocks | No |

The mini icon shows the most important thing first:

1. **Red** or **yellow:** someone needs one. Red for a tank or healer, yellow for damage. You can change this in the settings.
2. **Gray:** nobody is known to need one, but some are Not sure.
3. **Green:** everyone has one.

## Commands

| Command | What it does |
| --- | --- |
| `/cookie` | Opens or hides the window |
| `/cookie test` | Made-up raid on or off |
| `/cookie report` | Who used theirs, and who died with one |
| `/cookie settings` | Colors, trading, raid frames, size and more |
| `/cookie reset` | Puts the windows back where they started |
| `/cookie status` | What WoW lets CookieLock see, for bug reports |
| `/cookie debug` | Starts or stops a log of sync messages, for bug reports |
| `/cookie log` | Shows that log, ready to copy |

## Good to know

- Uses show up a few seconds after your whole group leaves combat. WoW hides them during a fight.
- Sync uses hidden addon messages to your party or raid. While WoW blocks those, the window says Sync restricted. You can turn sync off in the settings.
- It only runs on warlocks.

## Development

`lua tests/run.lua` runs the tests with Lua 5.1 or newer, without WoW. Please keep saved data and real screenshots out of this repo, because they show other players' names.

[MIT license](LICENSE) · [Changes](CHANGELOG.md)
