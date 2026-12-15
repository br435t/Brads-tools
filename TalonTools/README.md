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

## Excel function commands

`custom_talon_files\excel.talon` is generated; don't edit it by hand or in the GUI. Edit `excel_commands\excel_functions.xlsx` instead:

- **Include** (Yes/No dropdown): whether the function gets commands.
- **Spoken**: what you say after `function` / `formula`, alternatives separated by `|`. Lower-case words only, numbers spelled out.
- **Category**: the `###` section it goes in.

Each included row gives `function <spoken>` → `NAME(` and `formula <spoken>` → `=NAME(`. Save the sheet, then double-click `excel_commands\build_excel_talon.bat` to rebuild `excel.talon` and deploy it. Duplicate or invalid phrases are listed and nothing is written. Needs `openpyxl` (`pip install openpyxl`).

### Cell names

`custom_talon_files\excel_cells.talon` is hand-written (edit it normally) and is deployed by `build_excel_talon.bat` too. Column letters use the Talon alphabet:

| Say | Types |
|---|---|
| cell bat nine | `B9` |
| cell air bat twelve | `AB12` |
| cell bat nine through bat twenty | `B9:B20` |
| absolute cell bat nine (… through …) | `$B$9` (`$B$9:$D$20`) |
| toggle absolute | F4 (cycles `$` on the reference at the cursor) |
| column bat (through drum) | `B:B` (`B:D`) |
| row nine (through twelve) | `9:9` (`9:12`) |
| go cell bat nine (through …) | jumps to / selects it via Ctrl+G |

"to" works in place of "through".

Table selection (cursor inside a formatted table; single presses stay inside the table):

| Say | Key | Selects |
|---|---|---|
| grab / select column | Ctrl+Space | the table column's data |
| grab / select full column | Ctrl+Space ×2 | the column plus header/total |
| grab / select row | Shift+Space | the table row |
| grab / select table | Ctrl+A | the table data |
| grab / select full table | Ctrl+A ×2 | the table plus headers/totals |

### Custom functions (LAMBDAs)

`excel_commands\excel_lambdas.txt` lists custom functions as named LAMBDAs, one per line: `NAME | description | =LAMBDA(...)`. A LAMBDA lives inside the workbook, so files stay `.xlsx` and work for anyone who opens them.

- Say **add custom functions** in Excel to add (or update) all of them in the active workbook. This runs `excel_commands\add_excel_lambdas.ps1`.
- New workbooks (Ctrl+N) already have them, from `XLSTART\Book.xltx`. After you edit the list, rebuild that template with `powershell -ExecutionPolicy Bypass -File excel_commands\add_excel_lambdas.ps1 -Template`.
- Add a row to `excel_functions.xlsx` too, so that `formula <spoken>` types it.

| Function | Returns |
|---|---|
| `SHOWFORMULA(ref)` | the formula in `ref`, `INPUT` if it's a typed value, blank if it's empty |

## Deploying to Talon

Deploy copies `custom_talon_files\` to:

```
%APPDATA%\talon\user\my_talon\custom_talon_files\
```

Talon reloads `.talon` files when they change, so no restart is needed. Only `.talon` files are copied; nothing is deleted at the destination.

If older copies of the same files still exist in `my_talon\` (for example `my_talon\EDGE\edge.talon`), Talon loads both and every command is defined twice. Delete the old copies.

## Command toast

After Talon runs a command (for example "copy that"), the [HUD](../HUD/README.md) shows it as its own row at the top, such as `● copy that`, for about 1.5 seconds. Each new command replaces the previous one. Dictation mode and speech heard while Talon is asleep don't show a toast. The plugin sends the text to the HUD over UDP on `127.0.0.1:47311`, so nothing shows if the HUD isn't running.

The plugin also powers the HUD's Talon button: about once a second, and whenever it changes, it sends the HUD whether Talon is awake or asleep, and when you click the button the HUD replies `sleep` or `wake` to the same socket.

- Source: `talon_command_toast\`. **Deploy to Talon** copies it to `%APPDATA%\talon\user\my_talon\command_toast\`.
- Say `toast off` / `toast on` to turn it off or on. It turns back on when Talon restarts.
- Settings (change them in a `settings():` block): `user.command_toast_ms` (default 1500), `user.command_toast_show`.

## Local AI (talon-ai-tools + Ollama)

Offline voice editing with a local model (`model fix grammar`, `model help`, and more), plus an on-screen status pill. See [docs/Talon AI Tools - Local Setup.md](docs/Talon%20AI%20Tools%20-%20Local%20Setup.md). Backups of the custom Talon files are in `talon_ai_tools_local\`; the status pill is part of the [HUD](../HUD/).

## Notes

- The editor keeps everything it doesn't understand (comments, blank lines, headers such as the `# web:` link), so saving an untouched file changes nothing.
- Files use the `--` header separator, matching the existing files; the Talon docs show a single `-`.
- Windows only (the window picker uses the Win32 API).
