# Quick Notes

![Quick Notes popup](preview.png)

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

The file is the source of truth: edits made elsewhere show up automatically, and the list is only redrawn from a completed load of the file.

- **Add** appends one line (`>>`) and never rewrites the file, so it cannot overwrite changes made elsewhere. The input is cleared only once the note is saved.
- **Delete** removes the selected line only if the file still holds exactly that text on that line, and replaces the file in one step. Otherwise nothing is deleted and an error is shown.
- **Delete** also checks that the file did not change while the copy was made; if it did, nothing is replaced and an error is shown.
- Changes run one at a time, in order, and take an exclusive `flock` on `~/.quicknotes.txt.lock` first, so every widget instance (and any tool that takes the same lock) is serialised.
- Changes run one at a time, in order. A failed change shows an error in the popup and the typed text is kept.
- Every other line is left exactly as it was, including blank lines. The popup shows the newest 1,000 notes; older ones stay in the file untouched.

Changes are made with `sh`, `awk`, `mktemp`, `flock` and GNU `stat`/`chmod`/`mv`, which an Arch-based Omarchy install already has.

### Privacy and limits

- Note text is passed to the helper over stdin, never on the command line, so it does not show up in the process list.
- A notes file (and lock file) the plugin creates is owner-only (mode 600). An existing notes file keeps the permissions it already has; run `chmod 600 ~/.quicknotes.txt` if you want it private.
- An editor that saves the file without taking the lock can still write in the instant between the final change check and the rename of a delete. That cannot be closed from outside the editor; the plugin detects every change that happens earlier and refuses the delete.

A note is one line of at most 500 characters.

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
