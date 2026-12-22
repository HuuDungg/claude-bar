# claude-bar

A Touch Bar dashboard for Claude. It shows your **real plan usage** (5-hour session and weekly limits), and which **Claude tasks are running**, what step each one is on, and whether they have finished, all on the MacBook Pro Touch Bar.

![preview](docs/preview.png)

> Unofficial personal project. Not affiliated with or endorsed by Anthropic. "Claude" and the Claude mascot are trademarks of Anthropic.

## Features

- **Real quota, not a guess.** The 5H and 7D gauges show the same percentages as `claude.ai/settings/usage`, plus time left in the session and the weekly reset time.
- **Pace marker.** A thin white tick on each gauge shows how far through the window you are in time. If the fill is ahead of the tick you are burning quota faster than the clock; behind it, you have room to spare.
- **Pace badge.** Projected usage at reset (used share ÷ elapsed share): `FAST` (red) above 105%, `PACE` (green) otherwise, and on the 7-day gauge `UNDER` (yellow) below 75%. Hidden during the first 10% of a window, and while only an estimate is available.
- **Plan badge.** Shows `PRO`, `MAX 5x`, `MAX 20x`, and so on, read from your Claude Code login.
- **Task tracking** for Claude Desktop and Claude Code CLI sessions:
  - running tasks get an animated pixel mascot, finished ones get a check mark and "Done 2m ago"
  - current step (`Editing invoice.py`, `Running command`, or the active todo item) and todo progress such as `3/5`
  - scales to any number of tasks: one card rotates through them, with a `1/12` counter. Tap the card to jump to the next one.
- **Always reachable.** A small control-strip button opens the full bar. Left-click the menu bar icon to show or hide it, right-click for the menu.
- **Auto-show when idle.** After a few seconds without keyboard or mouse input the bar opens itself, and it reclaims the Touch Bar after the Mac wakes up.
- **Pet (optional).** A small animated character that lives in the empty space of the bar. See [Pet](#pet).
- **Fully themeable** through one JSON file that reloads live.

## Requirements

- A MacBook Pro with a Touch Bar
- macOS 12 or later
- Swift toolchain (Xcode or Command Line Tools)
- Claude Desktop or Claude Code, signed in (needed for real quota numbers)

## Install

```bash
git clone https://github.com/HuuDungg/claude-bar.git
cd claude-bar
swift build -c release
.build/release/claude-bar
```

To install as an app and start at login (builds `Claude Bar.app` into `/Applications`, or `~/Applications` if that is not writable, and registers a launch agent):

```bash
./install.sh             # install or update
./install.sh --uninstall # remove
```

Choosing Quit from the menu stops the app until the next login; it only restarts automatically if it crashes.

Quick checks without a Touch Bar:

```bash
.build/release/claude-bar --dump              # print quota, estimate and running tasks
.build/release/claude-bar --preview out.png   # render the UI with sample data
```

## Usage

| Action | Result |
| --- | --- |
| Left-click menu bar icon | Show / hide the Touch Bar |
| Right-click (or Ctrl-click) menu bar icon | Menu: Show/Hide, Open Config, Quit |
| Tap the small button on the control strip | Open the full bar |
| Tap the close icon on the bar | Hide it (it comes back the next time you are idle) |
| Tap a gauge | Open the usage page on claude.ai |
| Tap the task card | Next task |

## Configuration

On first launch `~/.config/claude-bar/config.json` is created. Edit it and save; the bar updates immediately. Missing keys fall back to defaults.

| Key | Default | Meaning |
| --- | --- | --- |
| `segments` | `["5h","7d","tasks","flex","plan"]` | Order of items. Available: `5h`, `7d`, `tasks`, `plan`, `tag`, and `flex` (flexible spacer) |
| `startExpanded` | `true` | Open the full bar at launch |
| `autoShow` | `true` | Open the bar automatically when you are idle |
| `idleSeconds` | `10` | Seconds without input that count as idle |
| `reassertOnAppSwitch` | `false` | Re-open the bar after switching apps, if another app covers it |
| `refreshSeconds` | `5` | Data refresh interval |
| `userTag` | `"ME"` | Text of the optional `tag` item (add `"tag"` to `segments`) |
| `tagIcon` | `"shield"` | `shield`, `terminal`, `user`, or `image` |
| `tagImage` | `~/.config/claude-bar/tag.png` | PNG with transparency, tinted with the accent color, used when `tagIcon` is `image` |
| `taskWidth`, `gaugeWidth`, `cornerRadius`, `fontSize` | | Sizes |
| `rotateSeconds` | `4` | Seconds each task card stays before rotating |
| `doneVisibleSeconds` | `180` | How long a finished task stays visible |
| `warnAt`, `dangerAt` | `0.7`, `0.9` | Thresholds where gauges turn amber and red |
| `colors` | Claude palette | `background`, `text`, `muted`, `accent`, `done`, `ok`, `warn`, `danger` (hex) |
| `limit5hUSD`, `limit7dUSD`, `pricingPerMTok` | | Only used for the offline fallback estimate (see below) |

## Pet

Put [shimeji](https://en.wikipedia.org/wiki/Shimeji_(software)) frames named `shime1.png`, `shime2.png`, … (square PNGs with transparency, facing left) in `~/.config/claude-bar/pet/`, then restart the app. No artwork ships with this repo, and the folder being empty simply means no pet. Check the terms of any character pack you download.

| Situation | Frames used |
| --- | --- |
| Idle: strolls, sits, then naps with `Zzz`, staying around the middle | 1–3, 11, 20–21 |
| A task is running: reads | 31–33 |
| A badge says `FAST`: runs around in a panic | 7–8 |
| A task just finished | 28–29 |
| You tap it | 35, 37 |
| You drag it (it stays put for 30 s, then walks back) | 5–6 |

The pet takes exactly the free space between the task card and the items on the right.

## How it works

- **Quota:** calls `https://api.anthropic.com/api/oauth/usage`, the endpoint behind the usage page, at most once a minute. An expired login is renewed by running `claude -p /usage`. The last good reading (percentages, reset times, plan name) is cached for 30 minutes so a restart does not lose it. If the endpoint is unreachable for longer the gauges fall back to an estimate computed from local transcripts and are labelled `est.`
- **Tasks:** reads `~/.claude/sessions/*.json` for busy/idle state. Step and progress come from the tail of each session's transcript in `~/.claude/projects`.
- **Touch Bar:** presents a system-modal Touch Bar through the private `DFRFoundation` framework, loaded at runtime. Nothing is injected into other apps.

## Privacy and security

- To fetch real quota, the app reads the Claude Code OAuth token from your login Keychain (service `Claude Code-credentials`) using `/usr/bin/security`. macOS may ask you to allow this the first time.
- The token is held in memory only, never written to disk or logged, and is sent only to `api.anthropic.com`.
- Everything else is read locally from `~/.claude`. Nothing is uploaded anywhere.
- No analytics, no other network calls.
- Revoking access: do not allow the Keychain prompt, and the app simply runs in estimate mode.

## Caveats

- Relies on a **private macOS API** for the Touch Bar and an **undocumented Anthropic endpoint** for quota. Either can change in an OS or service update.
- The estimate fallback uses editable list prices and is only a rough guide.
- Tested on Apple Silicon (M1 MacBook Pro 2020).

## Project layout

```
Sources/CTouchBar   Objective-C bridge to the private Touch Bar API
Sources/ClaudeBar   Swift app: config, quota, usage, sessions, views, controller
install.sh          build + package as Claude Bar.app + launch-at-login
```
