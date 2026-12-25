# Keyhop design (approved in chat, 2026-12-24)

**Why:** click anything on a Mac without touching the mouse. Neverclick does this on Windows, but is closed source, so this is a new app that uses none of its code, name or artwork.

**Goals**
- Menu bar app. Ctrl+Enter in any app puts short letter labels over clickable things.
- Typing a label left-clicks it. Other keys switch to right-click or double-click. Esc cancels.
- Default detection reads the screen image (text and shapes). Planned with Apple's Vision framework; changed to our own contrast detector, which measured faster and found more. `[` switches to accessibility data, `;` to an even grid.
- Tab switches between the current window and the full screen.
- Everything runs locally, with no network access.

**Added 2026-12-25 at the user's request:** drag, text selection, multi-select, path, sticky labels, aiming, scrolling, window switching, middle and Command click.

**Also added 2026-12-25:** settings window, custom shortcut, start at login, .dmg package.

**Not included:** changing the keys used while labels are up, moving windows between displays or desktops.

**Constraints:** needs Accessibility and Screen Recording permission. Measure detection speed early.

**Approaches**
1. Native Swift app (picked): direct access to capture, Vision, accessibility and hotkeys; no dependencies.
2. Electron or Python: still needs native code for all of the above, and is heavier.
3. Accessibility data only: simpler, but misses items in apps with poor accessibility support.

**Left to the builder:** label letters, mode keys, detection tuning, visuals.
