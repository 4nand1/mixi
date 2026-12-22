# Design rules for the small Mac tools

Mixi · TextCrop · Usgeer · Shahagch · Bileg. One tool, one annoyance, one glance.

## Principles
1. **Zero setup.** The main thing is visible the moment the app opens. No tutorial, no account.
2. **Plain words.** Mongolian or English by system language (`text(mn, en)`). Say what to do, not what is wrong.
3. **Every action answers.** Within 1.5 s the user sees a result: a menu bar icon flips to a check or a cross, or the row shows the outcome.
4. **Empty states teach.** Nothing to show? Say the one step that makes something appear.
5. **Offline, no extra permissions** unless the tool cannot work without them, and then explain why before the system asks.

## Look
- Menu bar tools: a panel 300 pt wide, 14 pt padding, 12 pt between sections. Window tool: 380 pt wide, 16 pt padding.
- System font, system accent colour, SF Symbols, automatic dark mode. Red only for holidays and errors.
- App icon: an SF Symbol on a two-colour gradient.

## Footer (same in every tool)
One divider, then one row: `Open at login` switch on the left, `Quit` on the right.
Tools built on a plain menu keep the same order: main action, divider, Open at login, Quit.

## README (same in every tool)
Icon · one-line promise in Mongolian and English · screenshot · three bullets · four install steps
(download, unzip, move, Open Anyway) · what was tested and what was not · build line · other tools.
