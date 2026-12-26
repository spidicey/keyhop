<div align="center">
<h1>
<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/images/logo-dark.png">
<img src="docs/images/logo-light.png" width="420" alt="Keyhop">
</picture>
</h1>

**Click, drag, select and scroll on your Mac without touching the mouse.**

[Download](../../releases/latest) · [Quick start](#quick-start) · [All the keys](#all-the-keys) · [Build it](#build-it-yourself)
</div>

![A mail window where every item has a small lettered label beside it, with a bar of numbered tools below](docs/images/labels.png)

Press a shortcut and everything you can click gets a label. Type the label, and the pointer goes there.

## Quick start

1. Download `Keyhop.dmg` from the [latest release](../../releases/latest), open it and drag Keyhop to Applications.
2. Open Keyhop and allow it under **System Settings > Privacy & Security**, in both **Accessibility** and **Screen Recording**. Then quit and reopen it.
3. Press <kbd>Ctrl</kbd> + <kbd>Enter</kbd> and type a label. The pointer moves there.
4. Press <kbd>Enter</kbd> to click, or <kbd>Enter</kbd> twice to double-click.

To click straight away, press <kbd>1</kbd> before the label. Press <kbd>/</kbd> at any time to see all the keys.

> Keyhop needs macOS 14 or later on Apple silicon. It is not notarized, so macOS blocks it the first time on a new Mac. Allow it under **Privacy & Security**.

**Want to practise?** Download this repository and open `tutorial/index.html` in a browser for nine short exercises that tick themselves off.

## What it can do

### Pick several things, then act on them

Press <kbd>Ctrl</kbd> + <kbd>M</kbd> and type the labels you want. Then click them all, copy their text with <kbd>Cmd</kbd> + <kbd>C</kbd>, or cut it with <kbd>Cmd</kbd> + <kbd>X</kbd>.

![Three items in a list are highlighted, and the bar offers click, right click, double-click, copy text and cut text](docs/images/multi-select.png)

### Label chunks or single words

Words that sit close together share one label, which keeps the screen calm. Press <kbd>'</kbd> to label every word, for example to reach a link inside a sentence.

| Chunks | Words |
|---|---|
| ![One label per line of text](docs/images/chunks.png) | ![One label per word](docs/images/words.png) |

### Reveal crowded labels

When labels cover each other or your text, press <kbd>`</kbd> to see them one part at a time. Nothing in a part hides anything else in it.

<img src="docs/images/reveal.png" width="420" alt="Only some words have labels, each outlined and fully readable">

### Select text and copy it

Press <kbd>6</kbd> and type the label of the first word. Then stretch the highlight with <kbd>Shift</kbd> and the arrow keys, or type the label of the last word. When it covers what you want, press <kbd>Cmd</kbd> + <kbd>C</kbd> to copy it. Nothing in the app changes until then.

### Choose a panel and keep scrolling

Press <kbd>9</kbd> and every panel gets one big letter. Type it, then scroll with the arrow keys, or <kbd>H</kbd> <kbd>J</kbd> <kbd>K</kbd> <kbd>L</kbd> as in vi, for as long as you like. Hold a key to keep going, press <kbd>Tab</kbd> for the next panel, or <kbd>Enter</kbd> to get the labels back.

### Aim exactly

After the pointer lands, <kbd>←</kbd> and <kbd>→</kbd> jump to the start or end of the item, <kbd>Option</kbd> with an arrow goes word by word, and <kbd>Shift</kbd> + <kbd>1</kbd> to <kbd>9</kbd> goes part-way across. Then press <kbd>Enter</kbd> to click.

Or act on the text right there: copy, cut, paste, replace, delete or select it.

### Zoom where the pointer is

Press <kbd>+</kbd> or <kbd>-</kbd> to zoom like a trackpad pinch, and hold it to keep going. It works right after the pointer lands on a label, while the labels are up, and while scrolling a panel. The app has to support pinching.

### Make it yours

Open **Settings…** from the menu bar icon to change the shortcut, the starting tool, the label size and letters, and whether Keyhop starts when you log in. In this picture the shortcut has been changed to <kbd>Cmd</kbd> + <kbd>Enter</kbd>.

<img src="docs/images/settings.png" width="360" alt="The Keyhop Settings window">

## All the keys

Use these while the labels are showing.

### Tools

Press a number, then type a label.

| Key | Does |
|---|---|
| <kbd>1</kbd> <kbd>2</kbd> <kbd>3</kbd> <kbd>4</kbd> | Left click, right click, double-click, middle click |
| <kbd>5</kbd> | Drag: type the start label, then the end label |
| <kbd>6</kbd> | Select text: type the label of the first word, then stretch |
| <kbd>7</kbd> | Move the pointer. This is where Keyhop starts; Settings can change it |
| <kbd>8</kbd> | Command-click, for example to add files to a selection |
| <kbd>9</kbd> | Scroll: type the letter of a panel. With only one panel it starts right away |

### At the pointer

| Key | Does |
|---|---|
| <kbd>+</kbd> <kbd>-</kbd> | Zoom in, out; hold to keep going |
| <kbd>Enter</kbd> | Click where the pointer is |
| <kbd>Enter</kbd> <kbd>Enter</kbd> | Double-click there |
| <kbd>←</kbd> <kbd>→</kbd> | Start or end of the item |
| <kbd>↑</kbd> <kbd>↓</kbd> | Top or bottom of the item |
| <kbd>Option</kbd> + <kbd>←</kbd> <kbd>→</kbd> | Word by word, after moving to a label; hold to keep going |
| <kbd>Shift</kbd> + <kbd>1</kbd> to <kbd>9</kbd> | Part-way across; <kbd>Shift</kbd> + <kbd>0</kbd> is the centre |

After the pointer has moved to a label, you can also act on what it landed on:

| Key | Does |
|---|---|
| <kbd>Cmd</kbd> + <kbd>C</kbd>, <kbd>Cmd</kbd> + <kbd>X</kbd> | Copy or cut its text |
| <kbd>Cmd</kbd> + <kbd>V</kbd> | Click there and paste |
| <kbd>Shift</kbd> + <kbd>Cmd</kbd> + <kbd>V</kbd> | Replace its text with the clipboard |
| <kbd>Backspace</kbd> | Delete its text |
| <kbd>6</kbd>, or <kbd>Shift</kbd> with an arrow | Select its text and stretch from there |
| <kbd>5</kbd> | Start a drag there; then type the end label |

Any other key closes Keyhop and goes to the app.

### Selecting text

| Key | Does |
|---|---|
| <kbd>Shift</kbd> + <kbd>←</kbd> <kbd>→</kbd> | One word less or more |
| <kbd>Shift</kbd> + <kbd>↑</kbd> <kbd>↓</kbd> | One line less or more |
| A label | Reach to that word |
| <kbd>Cmd</kbd> + <kbd>C</kbd>, <kbd>Cmd</kbd> + <kbd>X</kbd> | Copy or cut the highlighted text |
| <kbd>Shift</kbd> + <kbd>Cmd</kbd> + <kbd>V</kbd>, <kbd>Backspace</kbd> | Replace it with the clipboard, or delete it |
| <kbd>Enter</kbd> | Just select it in the app |
| <kbd>Esc</kbd> | Cancel, with nothing changed |

Hold an arrow to keep going. This works for text you can see. The highlight is Keyhop's best guess, so in tables and columns the app may select something slightly different.

### Scrolling a panel

| Key | Does |
|---|---|
| <kbd>←</kbd> <kbd>↓</kbd> <kbd>↑</kbd> <kbd>→</kbd>, or <kbd>H</kbd> <kbd>J</kbd> <kbd>K</kbd> <kbd>L</kbd> | A little; hold to keep going |
| <kbd>Space</kbd>, <kbd>Shift</kbd> + <kbd>Space</kbd> | Most of a page down, up |
| <kbd>Tab</kbd>, <kbd>Shift</kbd> + <kbd>Tab</kbd> | Next, previous panel |
| <kbd>9</kbd> | Choose another panel |
| <kbd>Enter</kbd> | Back to the labels |
| <kbd>Esc</kbd> | Done |

If you hold two keys, the newer one wins, and letting go of it goes back to the other.

Keyhop finds panels by the lines and colour changes between them. Panels with nothing visible between them count as one, a small box inside a page may be missed, and some panels with a letter cannot scroll. To choose between windows, press <kbd>Tab</kbd> for the whole screen first.

### Several items

| Key | Does |
|---|---|
| <kbd>Ctrl</kbd> + <kbd>D</kbd> | Click two labels |
| <kbd>Ctrl</kbd> + <kbd>M</kbd> | Pick several items |
| <kbd>Ctrl</kbd> + <kbd>P</kbd> | Pick everything along a path |
| <kbd>Enter</kbd>, <kbd>2</kbd>, <kbd>3</kbd>, <kbd>4</kbd>, <kbd>8</kbd> | Click, right-click, double-click, middle-click or Command-click the picks |
| <kbd>Cmd</kbd> + <kbd>C</kbd> | Copy their text, one item per line |
| <kbd>Cmd</kbd> + <kbd>X</kbd> | Cut their text, where the app allows editing |
| <kbd>Ctrl</kbd> + <kbd>S</kbd> | Keep the labels up after each click |

Copying uses the app's own text where it can. Otherwise Keyhop reads the text from the screen and says so.

### Getting around

| Key | Does |
|---|---|
| <kbd>Space</kbd>, <kbd>Shift</kbd> + <kbd>Space</kbd> | Scroll once and show the labels again. <kbd>9</kbd> keeps scrolling one panel |
| <kbd>Tab</kbd> | Label the front window or the whole screen |
| <kbd>'</kbd> | Chunks or single words |
| <kbd>`</kbd> | Reveal crowded labels, one part at a time |
| <kbd>[</kbd> | Use the controls the app reports |
| <kbd>;</kbd> | Even grid, for empty areas |
| <kbd>Shift</kbd> + <kbd>W</kbd> <kbd>A</kbd> <kbd>S</kbd> <kbd>D</kbd> | Window above, left, below, right |
| <kbd>Shift</kbd> + <kbd>Q</kbd> <kbd>E</kbd> | Cycle through overlapping windows |
| <kbd>Shift</kbd> + <kbd>Z</kbd> | Window behind this one |
| <kbd>Backspace</kbd>, <kbd>Esc</kbd> | Undo, cancel |

## Privacy

Everything runs on your Mac. Keyhop makes no network requests and saves no screenshots. It needs Screen Recording to find what is on screen, and Accessibility to read your keys while labels are showing and to click for you.

## Build it yourself

You need Xcode. This makes `Keyhop.app` and `Keyhop.dmg`:

```bash
./build.sh
```

macOS may ask for both permissions again after each build. Set `SIGN_ID` to a code signing identity to avoid that. Run the tests with `swift test`.

## Not included yet

Changing the keys used while labels are up, and moving windows between displays or desktops.

## Thanks

Inspired by [Neverclick](https://www.neverclick.com/) for Windows. Keyhop is a separate app and shares no code with it.

## License

[MIT](LICENSE). You can use, change and share Keyhop as long as you keep the copyright notice.
