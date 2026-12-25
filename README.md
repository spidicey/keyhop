# Keyhop

Click anything on your Mac from the keyboard. Inspired by [Neverclick](https://www.neverclick.com/) (Windows only, closed source); shares no code with it.

## Install

Run `./build.sh`, open `Keyhop.dmg` and drag Keyhop to Applications. Open it and allow it under System Settings > Privacy & Security, in both **Accessibility** and **Screen Recording**, then quit and reopen it.

Keyhop turns on "Start Keyhop when you log in" the first time it runs from Applications. Change that and the shortcut, labels and defaults in **Settings…** from the menu bar icon, or by opening Keyhop again while it is running.

After a rebuild macOS may ask for both permissions again. Set `SIGN_ID` to a code signing identity to avoid that. The package is not notarized, so other Macs will block it until the user allows it.

## Learn it

Open `tutorial/index.html` in a browser for nine short exercises that tick themselves off.

## Keys

Press <kbd>Ctrl</kbd> + <kbd>Enter</kbd>, press a number to choose a tool, then type a label. Without a number, Keyhop moves the pointer there; choose a different starting tool in Settings. The tools and their numbers show in an empty part of the screen, and shrink to a small pill when there is no room. Press `/` for all the keys.

| Tool | |
|---|---|
| `1` `2` `3` `4` | Left click, right click, double-click, middle click |
| `5` | Drag: type the start label, then the end label |
| `6` | Select text from one label to another |
| `7` | Move the pointer without clicking |
| `8` | Command-click, for example to add files to a selection |

| Picking | |
|---|---|
| `Ctrl+D` | Click two labels |
| `Ctrl+M` | Pick several items, then choose what to do with them |
| `Ctrl+P` | Pick everything along a path, then choose what to do |
| `Ctrl+S` | Keep the labels up after each click |
| Arrow keys | Aim at an edge of the item |
| `Shift+1` to `Shift+9` | Aim part-way across it; `Shift+0` returns to the centre |
| `Backspace`, `Esc` | Undo, cancel |

**With several items picked** (`Ctrl+M` or `Ctrl+P`):

| Key | Does |
|---|---|
| `Enter` | Click them all |
| `2`, `3`, `4`, `8` | Right-click, double-click, middle-click or Command-click them |
| `Cmd+C` | Copy their text, one item per line |
| `Cmd+X` | Cut their text, where the app allows editing |
| `'` or `6` | Label single words instead of chunks, or back |

Copying uses the app's own text where it can. Otherwise Keyhop reads the text from the screen and says so.

Picked labels turn white, and a ring shows where each click lands. Words that sit close together share one label. Press `'` to give every word its own label, for example to reach a link inside a sentence, and again to go back. Settings has a choice for which one to start with.

**After Move pointer (`7`)** the pointer sits on the item and you can adjust it before clicking:

| Key | Does |
|---|---|
| `Enter` | Left click there; `1`-`4` and `8` use that click instead |
| `Enter` twice | Double-click there |
| Left, right arrow | Jump to the start or end |
| `Shift` + left, right arrow | Go through a sentence word by word |
| `Shift+1` to `Shift+9` | Part-way across |
| Any other key | Closes Keyhop and goes to the app |

To click where the pointer already is, press the shortcut and then `Enter`, or `Enter` twice to double-click.

| Moving around | |
|---|---|
| `Space`, `Shift+Space` | Scroll down, up |
| `Shift+W/A/S/D` | Window above, left, below, right |
| `Shift+Q`, `Shift+E` | Cycle through overlapping windows |
| `Shift+Z` | Window behind this one |
| `'` | Label every word, or chunks of words |
| `` ` `` | Show crowded labels one part at a time, so none hides another or your text |
| `Tab` | Front window or whole screen |
| `[` | Accessibility mode: controls reported by the app |
| `;` | Grid mode: evenly spaced labels |

Not included: changing the keys used while labels are up, and moving windows between displays or desktops.

Everything runs on your Mac. Keyhop makes no network requests and saves no screenshots.
