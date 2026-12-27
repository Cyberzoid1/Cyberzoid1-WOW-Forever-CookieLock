# CookieLock

Warlock healthstone tracker that shows who needs a new one after each pull and opens the trade with one click. For World of Warcraft: Forever.

**This is a draft that is still being tried out in the game, and there is no release.**

## What it does

- Shows your raid in a small window: green has a healthstone (a "cookie"), red needs one.
- Keeps a mini icon on screen that counts who needs one, colored by role: red for a tank or healer, yellow for damage. Click it to open or hide the window.
- Marks anyone who needs one on Blizzard's raid and party frames.
- Click a name to open a trade. If you have no healthstone, the same click makes one first.
- Puts the healthstone in when a trade opens with someone who needs one, whoever started it. You always press Trade yourself.
- Right-click a name to correct someone or ignore them. Other warlocks start out ignored, since they make their own (there is a setting for that).
- Makes a healthstone for yourself when you click your own name without one, or with the **Create stone** button.
- Keeps a cookie report for fun: who used theirs, and who died with one. It clears when you reload or log out.
- Hides in combat, and only opens again after a pull if someone needs one.
- Never sends chat messages.

CookieLock learns from your own trades and from WoW's built-in damage meter, which has to be on. During a fight WoW hides which spells other players cast, so CookieLock leaves the meter alone until the pull is over and then reads it once. It can't see trades made by a second warlock.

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

A trade gets a stone when the other person is **Needs one** or **Not sure**. It stays empty if they are **Has one**, **Assumed** or ignored, if they aren't in your party or raid (there is a setting for that), or if you already put something in. A stone you take out stays out.

Turn off other addons that place healthstones, so that two of them don't try at once.

## Still to check in the game

- [ ] The windows, icons and settings page load and look right
- [ ] Other raiders' cookies show up after a pull, inside a raid
- [ ] Cookies eaten between pulls show up after the next pull
- [ ] Uses and deaths still show up after you die early
- [ ] Create stone makes a healthstone, and causes no blocked-action errors around fights
- [ ] With no healthstone, one click on a name makes one and then opens the trade
- [ ] Clicking a name opens a trade without targeting them
- [ ] The stone goes in when you click a name, when you start the trade yourself, and when they start it
- [ ] The stone goes in inside a raid, between pulls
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
