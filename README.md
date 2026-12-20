# Quick Notes

![Quick Notes popup](screenshot.png)

An Omarchy shell bar widget to view, add and delete one-line notes stored in plain text in `~/.quicknotes.txt`.

## Install

```bash
omarchy plugin add https://github.com/ejh68/simple_notes_plugin.git --enable
```

## Use

- Click the note icon in the bar (the number is the note count), or bind a key (see below).
- Type a note and press Enter. It is appended as `[YYYY-MM-DD HH:MM] text`.
- Down / Up walk through the notes (newest first). `d` or Delete removes the selected note, with no confirmation.
- Up on the first note or Tab returns to the input. Esc closes.

The file is the source of truth: edits made elsewhere show up automatically. It is rewritten on every change, without empty lines. A note is one line of at most 500 characters.

## Hotkey

Add to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + N", "Quick notes", { panel = "eric.quicknotes" })
```

After installing or updating the plugin, run `omarchy restart shell` so the bar loads the new version.

## Languages

English and Dutch (`i18n/en.json`, `i18n/nl.json`). Other languages fall back to English.

## License

MIT
