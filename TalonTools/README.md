# Talon custom commands

Per-application voice commands for [Talon Voice](https://talon.wiki), edited with a small desktop GUI.

## Layout

| Path | Purpose |
|---|---|
| `talon_gui.py` | The editor. Python 3.12, standard library only (tkinter). |
| `custom_talon_files\*.talon` | The command files, one per program, no subfolders. This is the source of truth. |
| `ARCHIVE\` | Retired files: the old Excel sheets and the old per-app folders. Not used any more. |
| `export_talon.ps1` | Legacy Excel-to-`.talon` exporter. Only for the archived sheets; don't run it over `custom_talon_files`. |
| `talon_command_toast\` | Talon plugin that shows a short confirmation after each voice command. |
| `talon_cheat_sheet.pdf`, `talon_user_backup.zip` | Reference sheet and a backup of the Talon user directory. |

## Run the editor

```
python talon_gui.py
```

Check that every file loads and saves back unchanged:

```
python talon_gui.py --selftest
```

## Using it

1. **Program (left):** pick a file. "New program..." creates `custom_talon_files\<name>.talon`.
2. **Target bar:** set the `app.exe` the commands apply to. "Pick window..." lists open windows and fills it in. The optional window title is a Talon title matcher such as `/Maple Flow/`. Leave both empty for global commands.
3. **Section (middle):** the `### name` groups inside the file. Add, rename or delete them.
4. **Commands (right):** Add, Edit (or double-click), Duplicate, Delete, Move up/down.
5. **Preview (far right):** the exact `.talon` text that will be saved.
6. **Save** writes the current file; **Save all** writes every changed file (changed ones are marked `*`).
7. **Deploy to Talon** copies the `.talon` files to Talon (see below).

### Command types

| Type | Written as | Example |
|---|---|---|
| Hotkey | `phrase: key(...)` | `file save: key(ctrl-s)` |
| Insert text | `phrase: insert("...")` | `pi \| pie: insert("pi")` |
| Custom script | multi-line body | `zoom in:` then indented `key(alt-w)`, `sleep(10ms)`, `key(e)` |

- Alternate phrases are separated by `|`.
- Hotkeys: modifiers are `ctrl`, `alt`, `shift`, `super`, joined with `-`. Use a space for a sequence (`left left`) and `:N` to repeat (`enter:2`). Build one with the checkboxes and key list, or press **Capture keypress** (it can't detect the Windows key; tick `super` by hand).
- You get a warning if a phrase is already used in the same program.

Format reference: <https://talon.wiki/Customization/talon-files>

## Deploying to Talon

Deploy copies `custom_talon_files\` to:

```
%APPDATA%\talon\user\my_talon\custom_talon_files\
```

Talon reloads `.talon` files when they change, so no restart is needed. Only `.talon` files are copied; nothing is deleted at the destination.

If older copies of the same files still exist in `my_talon\` (for example `my_talon\EDGE\edge.talon`), Talon loads both and every command is defined twice. Delete the old copies.

## Command toast

After Talon runs a command (for example "copy that"), a small pill such as `● copy that` appears in the bottom-right of the main screen, above the HUD, for about 1.5 seconds. Each new command replaces the previous pill. Dictation mode and speech heard while Talon is asleep don't show a toast.

- Source: `talon_command_toast\`. **Deploy to Talon** copies it to `%APPDATA%\talon\user\my_talon\command_toast\`.
- Say `toast off` / `toast on` to turn it off or on. It turns back on when Talon restarts.
- Settings (change them in a `settings():` block): `user.command_toast_ms` (default 1500), `user.command_toast_y_offset` (default 220 px from the bottom), `user.command_toast_x_offset` (default 20 px from the right), `user.command_toast_show`.

## Local AI (talon-ai-tools + Ollama)

Offline voice editing with a local model (`model fix grammar`, `model help`, and more), plus an on-screen status pill. See [docs/Talon AI Tools - Local Setup.md](docs/Talon%20AI%20Tools%20-%20Local%20Setup.md). Backups of the custom Talon files are in `talon_ai_tools_local\`; the status pill is part of the [HUD](../HUD/).

## Notes

- The editor keeps everything it doesn't understand (comments, blank lines, headers such as the `# web:` link), so saving an untouched file changes nothing.
- Files use the `--` header separator, matching the existing files; the Talon docs show a single `-`.
- Windows only (the window picker uses the Win32 API).
