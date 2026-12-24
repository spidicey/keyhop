# Keyhop

Click anything on your Mac from the keyboard. Inspired by [Neverclick](https://www.neverclick.com/) (Windows only, closed source); shares no code with it.

## Install

Run `./build.sh`, move `Keyhop.app` to Applications and open it. Allow it under System Settings > Privacy & Security, in both **Accessibility** and **Screen Recording**, then quit and reopen it.

After a rebuild macOS may ask for both permissions again. Set `SIGN_ID` to a code signing identity to avoid that.

## Keys

Press <kbd>Ctrl</kbd> + <kbd>Enter</kbd>, then type a label to click it.

| Key | Does |
|---|---|
| `1` `2` `3` | Left click, right click, double-click |
| `Tab` | Front window or whole screen |
| `[` | Accessibility mode: controls reported by the app |
| `;` | Grid mode: evenly spaced labels |
| `Backspace` | Undo a letter |
| `Esc` | Cancel |

Everything runs on your Mac. Keyhop makes no network requests and saves no screenshots.
