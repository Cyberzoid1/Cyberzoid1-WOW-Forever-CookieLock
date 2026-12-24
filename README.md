# CookieLock

Warlock healthstone tracker that shows who needs a new one after each pull and opens the trade with one click. For World of Warcraft: Forever.

**This is a draft that is still being tried out in the game, and there is no release.**

## What it does

- Shows your raid in a small window: green has a healthstone (a "cookie"), red needs one.
- Keeps a mini icon on screen that counts who needs one, colored by role: red for a tank or healer, yellow for damage. Click it to open or hide the window.
- Marks anyone who needs one on Blizzard's raid and party frames.
- Click a name to open a trade. If you have no healthstone, the same click makes one first.
- Right-click a name to correct someone or ignore them.
- Makes a healthstone for yourself with the **Create stone** button.
- Keeps a cookie report for fun: who used theirs, and who died with one. It clears when you reload or log out.
- Hides in combat, and only opens again after a pull if someone needs one.
- Never sends chat messages.

CookieLock learns from your own trades and from cast events. It can't see trades made by a second warlock.

**Being tried out:** reading WoW's damage meter after each pull is switched off, to see whether cast events are enough. WoW may hide other players' casts during a fight, and then a healthstone used in a fight is missed. To switch the meter back on, set `Game.readsMeter` to `true` in `CookieLock/Game.lua`.

## Trying it out

1. Copy the `CookieLock` folder into WoW Forever's `Interface\AddOns` folder.
2. Restart the game, or type `/reload` if it was already installed.
3. Type `/cookie test` for a made-up raid. Type it again to stop.

In a real raid, press **Everyone has one** before the first pull.

| Command | What it does |
| --- | --- |
| `/cookie` | Opens or hides the window |
| `/cookie test` | Made-up raid on or off |
| `/cookie report` | Cookie report on or off |
| `/cookie settings` | Opens the settings (also under Esc, Options, AddOns) |
| `/cookie reset` | Puts the windows back where they started |
| `/cookie status` | Shows what the game lets CookieLock see |

Trades work best with an addon that places the stone for you, such as Auto Healthstone Trader. Without one, drag it in. You always press Trade yourself.

## Still to check in the game

- [ ] The windows, icons and settings page load and look right
- [ ] Other raiders' cookies show up after a pull, inside a raid
- [ ] Cookies eaten between pulls show up at once
- [ ] What `/cookie status` says about other players' healthstone casts
- [ ] Uses and deaths still show up after you die early
- [ ] Create stone makes a healthstone, and causes no blocked-action errors around fights
- [ ] With no healthstone, one click on a name makes one and then opens the trade
- [ ] Clicking a name opens a trade without targeting them
- [ ] Auto Healthstone Trader places the stone inside a raid
- [ ] Raiders have roles set
- [ ] A second cookie is refused with "Your trade partner has too many of a unique item."

`/cookie status` right after a pull helps with most of these.

## Tests

```
lua tests/run.lua
```

This needs only Lua 5.1 or newer, not WoW. GitHub runs the same tests on every push.

- `tests/model_spec.lua` covers the rules in `CookieLock/Model.lua`.
- `tests/addon_spec.lua` loads the whole addon into a stand-in for WoW and takes it through a raid.

## Please keep out of this repo

Saved data (`CookieLock.lua` from the `WTF` folder) and real screenshots hold other players' names.
