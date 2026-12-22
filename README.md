# wsfx

Workspaces on a map. wsfx treats the virtual workspaces of the [Rift](https://github.com/acsandmann/rift) window manager as a 2D grid and animates your moves across it on macOS: transitions, a live overview map and a parallax wallpaper. It runs alongside Rift without replacing it, and SIP stays enabled.

[中文说明](README.zh-CN.md)

![Switching workspaces: the windows slide, the overview map follows, the wallpaper shifts](docs/demo.gif)

For scrolling workspaces, Peek clips windows to the screen. A small accent bar shows the position and proportion of the visible columns. It disappears when the whole strip fits.

## What you get

**Moving around a grid.** 5×5 by default, in four directions. Every effect knows which way you are going.

**Six transitions**, each with its own duration and timing curve:

| Effect | |
|---|---|
| `slide` | the grid pans under a camera, with a gap of wallpaper between workspaces |
| `dissolve` | one workspace fades into the other |
| `blinds` | slats open onto the new one, upright or flat to match the direction |
| `cover` | the new one comes in on top while the old one draws back |
| `circle` | the new one grows out of a circle, from the leading edge or the middle |
| `cube` | the two turn like neighbouring faces of a cube |

**Taking a window along.** The focused window stays on screen while the workspaces change behind it, then glides to its new place and size as the windows there make room.

**Key presses that keep up.** Press again mid-way and the animation heads for the new target (`slide` turns smoothly, `dissolve` blends on, the others start over from the last target). Rift is sent one switch at a time; presses that outrun it move the destination instead of queueing.

**Overview map.** The whole grid with window thumbnails appears on every change and nudges when you push past an edge.

**Parallax wallpaper.** An enlarged picture shifts with your position on the grid, whatever the transition. The picture can be a video: it repeats without sound and keeps playing during a switch.

**Particles.** Bubbles, snow or fireflies drift over the wallpaper, a little nearer than the picture: they shift further with the parallax.

**A settings panel.** A floating translucent panel: pick an effect and tune it, drag the curve, choose the wallpaper, and see a timing chart of recent switches. Each part can be turned off.

![The settings panel stays on top while the slide plays, here with the overview map turned off](docs/panel.gif)

## What to expect

- Transitions are drawn from **still images** of your windows (ScreenCaptureKit), so video and animations pause while one plays.
- They play for the neighbour bindings handled by `wsfx-switch`, with or without a window. `wsfx-switch goto <number>` plays one transition straight to that workspace. A switch made without it, by `rift-cli` or a Rift binding, updates the map and wallpaper only.
- **Video wallpapers and particles** use power all the time they move, as every step redraws the desktop and the blurred windows over it. For particles the frame rate is what counts, not how many there are. Both pause while the screen is locked or asleep, in Low Power Mode and when a full screen window hides the desktop, and on battery if you ask for it. For a video, 30 frames per second and no more than the screen's resolution are enough; the overview map shows its first frame.
- Only the **main display** is handled. Multiple displays are untested.
- JankyBorders' window borders are captured with their windows. Other programs' borders are not in the images, and neither are borders on a window being moved or resized along: those appear when the transition ends.
- While a moved window changes size, its old capture is shown at its own size until a new one arrives.
- With Rift up to 0.8.7, windows left behind by a move-and-follow are only resized when you return to their workspace. This is fixed upstream ([rift#726](https://github.com/acsandmann/rift/pull/726)), for releases after those.
- It uses **private SkyLight and Core Animation calls** (window positions, panel blur, one wallpaper shown in two windows), which a macOS update may break.
- Developed and tested on one machine: macOS 15.7 on Apple Silicon, with a fork of Rift 0.8.5. Only `rift-cli query workspaces`, `execute workspace switch`, `execute workspace move-window` and `subscribe` are used.

## Install

Requirements: macOS 14 or later, Swift 5.9 or later (the Xcode Command Line Tools are enough), and Rift with `rift-cli` installed by Homebrew or cargo.

```sh
git clone https://github.com/0bkoi/wsfx && cd wsfx
./build-app.sh                                  # builds everything and signs wsfx-peek.app
ln -s "$PWD/wsfx" ~/.local/bin/wsfx             # optional: any directory on your PATH
./wsfx wallpaper ~/Pictures/your-wallpaper.jpg
./wsfx restart
```

On first launch, allow **Screen Recording** for wsfx-peek in System Settings → Privacy & Security, then run `./wsfx restart` again. `build-app.sh` signs with your first "Apple Development" certificate; without one it signs ad hoc, and macOS may ask for the permission again after each rebuild.

Then, in `~/.config/rift/config.toml` (replace `/path/to/wsfx`):

```toml
[settings]
# Relaunch wsfx whenever Rift starts.
run_on_start = ["/path/to/wsfx/wsfx restart"]

[virtual_workspaces]
default_workspace_count = 25   # columns × rows

[keys]
"Meta + Ctrl + H" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "left"] }
"Meta + Ctrl + L" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "right"] }
"Meta + Ctrl + K" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "up"] }
"Meta + Ctrl + J" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "down"] }
# With "move", the focused window comes along.
"Meta + Ctrl + Shift + H" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "move", "left"] }
"Meta + Ctrl + Shift + L" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "move", "right"] }
"Meta + Ctrl + Shift + K" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "move", "up"] }
"Meta + Ctrl + Shift + J" = { exec = ["/path/to/wsfx/.build/release/wsfx-switch", "move", "down"] }
```

If wsfx-peek is not running, `wsfx-switch` still switches, just without effects.

## Commands

| Command | |
|---|---|
| `wsfx start` / `stop` / `restart` | wallpaper, slide and overview map |
| `wsfx status` | whether it is running, and which files it reads |
| `wsfx wallpaper [file]` | change the wallpaper, an image or a video (`.mp4`, `.mov`), or print the current one |
| `wsfx toggle-peek` | Pin or dismiss the overview. Workspace keys keep working. This also works with automatic previews disabled. |
| `wsfx panel` | open the settings panel |
| `wsfx log` | recent anomalies from the run log |
| `wsfx mark [note]` | note "I just saw it flicker" in the log |

## Settings

`~/.config/wsfx/peek.json`, plain JSON, one object per part. [config/peek.json](config/peek.json) lists every setting with its default; copy what you want to change. The panel edits the same file and its changes apply at once or from the next switch; edits by hand apply from the next switch. The grid size needs `wsfx restart`. `colors.background` (`"#RRGGBB"`, unset by default) tints the overview map and the panel; with a light one, text and edges turn dark. The panel reads colors when it opens. Files written by earlier versions, with all keys at the top level, are still read and are regrouped the next time something is saved.

| Setting | Default | Meaning |
|---|---|---|
| `grid.columns`, `grid.rows` | 5, 5 | the grid, read row by row from Rift's workspaces |
| `slide.enabled`, `overview.enabled`, `wallpaper.parallax` | 1 | turn each effect off with 0 |
| `overview.wallpaper` | 1 | 0: the cells of the map have a plain background |
| `wallpaper.enabled` | 1 | 0: wsfx sets no wallpaper (so no parallax) and your macOS one stays; the slide draws a capture of it |
| `slide.effect` | `slide` | `slide`, `dissolve`, `blinds`, `cover`, `circle` or `cube` |
| `slide.durationMs` | 260 | duration of `slide`, 80–800. 0 replaces all effects with a short fade of the whole desktop |
| `slide.curve` | `[0.45, 0, 0.25, 1]` | timing of `slide`: cubic bezier control points, as in CSS or Hyprland |
| `slide.gapPoints` | 96 | wallpaper shown between workspaces in `slide`, 0–800 |
| `slide.dragFollowPercent` | 100 | how far the desktop goes along with a four-finger drag before release, in `slide`; about 10 only leans that way, 0 moves only the map |
| `swipe.mode` | `drag` | Command + four fingers: `drag` goes to any workspace and switches on release; `step` switches to the neighbour as soon as the stroke is half a cell long, once per stroke |
| `<effect>.durationMs`, `<effect>.curve` | | the other effects keep their own timing, in a group named after each |
| `blinds.slats`, `blinds.direction` | 12, `follow` | 4–30; `follow`, `horizontal` or `vertical` |
| `circle.origin` | `edge` | `edge` (the side the switch heads for) or `center` |
| `slide.switchLeadMs` | 60 | head start of the picture before Rift switches underneath, 0–250 |
| `slide.startFromOldCapture` | 0 | 1: never wait for a fresh capture. Starts sooner after a pause (about 0.1 s on the test machine), but content may jump as the new image arrives |
| `slide.transitionMs`, `slide.transitionDistance` | 160, 96 | the fade used when `durationMs` is 0; `transitionMs` 0 disables both transitions |
| `wallpaper.image` | | path of the image or video; `wsfx wallpaper` and the panel write it |
| `wallpaper.zoomPercent` | 112 | how far the picture is enlarged, 100–130. The margin is what parallax moves through |
| `wallpaper.particles` | `off` | `off`, `bubbles`, `snow` or `fireflies` |
| `wallpaper.particleAmount`, `wallpaper.particleRate` | 100, 20 | how many, 20–300 percent; and steps per second, 10–60 |
| `wallpaper.pauseOnBattery` | 0 | 1: video and particles stand still on battery |
| `overview.highlightSpeed`, `overview.highlightDamping` | 1.45, 0.78 | spring of the highlight on the overview map |
| `overview.edgeBumpPoints`, `overview.edgeBumpMs`, `overview.edgePeak` | 10, 220, 0.35 | the nudge at the edge of the grid |
| `panel.opacity`, `panel.blur` | 55, 12 | the panel's own looks |
| `debug.recordWindowMoves` | 0 | 1: log how real windows move around each switch, to chase flicker |

## How it works

| Program | Role |
|---|---|
| `wsfx-switch` | what a key binding runs; passes the direction or workspace number to wsfx-peek |
| `wsfx-peek` | the one resident program: draws the wallpaper, decides the target, plays the slide, shows the map, tells Rift to switch |
| `wsfx-panel` | the settings panel |

A switch: wsfx-peek asks Rift where you are, covers the screen below the bar with a picture of that workspace, starts the effect, then has Rift switch underneath, and removes the picture once the real windows are in place.

Each workspace is drawn as a page. `WindowSlide` fills the pages and deals with captures and Rift; a `SwitchEffect` only places and animates them, so a new transition is a small class plus its entry in `SwitchStyle`, which also declares the settings the panel shows for it. The decisions that do not need a screen live in `Sources/WSCore` and are covered by `swift test`. The floating window shell in `Sources/FloatKit` does not depend on the rest.

The run log is `~/Library/Logs/wsfx.log`.

## License

[MIT](LICENSE)
