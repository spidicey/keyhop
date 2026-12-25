# Keyhop

Click anything on your Mac from the keyboard. Inspired by [Neverclick](https://www.neverclick.com/) (Windows only, closed source); shares no code with it.

## Install

Run `./build.sh`, move `Keyhop.app` to Applications and open it. Allow it under System Settings > Privacy & Security, in both **Accessibility** and **Screen Recording**, then quit and reopen it.

After a rebuild macOS may ask for both permissions again. Set `SIGN_ID` to a code signing identity to avoid that.

## Learn it

Open `tutorial/index.html` in a browser for eight short exercises that tick themselves off.

## Keys

Press <kbd>Ctrl</kbd> + <kbd>Enter</kbd>, choose a tool if you want something other than a left click, then type a label. The tools and their numbers stay on screen while the labels are up; press `/` for the rest of the keys.

| Tool | |
|---|---|
| `1` `2` `3` `4` | Left click, right click, double-click, middle click |
| `5` | Drag: type the start label, then the end label |
| `6` | Select text from one label to another |
| `7` | Move the pointer without clicking |
| `8` | Command-click, for example to add files to a selection |

| Picking | |
|---|---|
| `Ctrl+D` | Use the tool on two labels |
| `Ctrl+M` | Use it on many labels; `Enter` finishes |
| `Ctrl+P` | Use it on every label along a path; `Enter` finishes |
| `Ctrl+S` | Keep the labels up after each click |
| Arrow keys | Aim at an edge of the item |
| `Shift+1` to `Shift+9` | Aim part-way across it; `Shift+0` returns to the centre |
| `Backspace`, `Esc` | Undo, cancel |

| Moving around | |
|---|---|
| `Space`, `Shift+Space` | Scroll down, up |
| `Shift+W/A/S/D` | Window above, left, below, right |
| `Shift+Q`, `Shift+E` | Cycle through overlapping windows |
| `Shift+Z` | Window behind this one |
| `Tab` | Front window or whole screen |
| `[` | Accessibility mode: controls reported by the app |
| `;` | Grid mode: evenly spaced labels |

Not included: a settings window, custom hotkeys, and moving windows between displays or desktops.

Everything runs on your Mac. Keyhop makes no network requests and saves no screenshots.
