# Talon AI Tools: local (offline) setup

Written 2026-11-18. Records what was installed and changed so the setup can be rebuilt or debugged.

Goal: select text anywhere, say `model fix grammar`, and have a local open-source model (Ollama) rewrite it. No internet and no API key once the model is downloaded. Background: [Talon AI Tools + Claude Desktop Setup Handoff.md](../Talon%20AI%20Tools%20%2B%20Claude%20Desktop%20Setup%20Handoff.md), Path B. Claude (Path A) is not set up.

## How it fits together

```
voice -> Talon -> talon-ai-tools -> llm.exe -> llm-ollama plugin -> Ollama (localhost:11434) -> llama3.2
```

talon-ai-tools starts a new `llm.exe` process for every request. The status pill (below) uses that to show when a request is running.

## What was installed

| Item | Where | Notes |
|---|---|---|
| talon-ai-tools | `%APPDATA%\Talon\user\talon-ai-tools\` | `git clone https://github.com/C-Loftus/talon-ai-tools`. Talon loads it automatically. |
| pipx | user Python 3.12 (`pip install --user`) | Used to install `llm`. |
| llm 0.38 | `C:\Users\br435t\.local\bin\llm.exe` | `pipx install llm`. `llm logs off` was run so prompts aren't logged. |
| llm-ollama 0.20 | inside the llm environment | `llm install llm-ollama` |
| Ollama 0.40.16 | `%LOCALAPPDATA%\Programs\Ollama` | `winget install Ollama.Ollama --scope user`. No admin rights. |
| llama3.2 model | Ollama model store | `ollama pull llama3.2`. The only step that needs internet. |

### Gotchas hit during install

- **pip SSL errors** (`CERTIFICATE_VERIFY_FAILED`): probably corporate TLS inspection. Fix: set `PIP_USE_FEATURE=truststore` (or pass `--use-feature=truststore`) so pip uses the Windows certificate store. Needed again for any future `llm install ...`.
- **Model name:** `llm` knows the model as `ollama/llama3.2` (alias for `ollama/llama3.2:latest`). A bare `llama3.2` gives "Unknown model". List names with `llm models`.
- **Talon may not see your shell PATH,** so the settings file uses the full path to `llm.exe`.

## Talon settings

[talon_ai_tools_local/talon-ai-settings.talon](../talon_ai_tools_local/talon-ai-settings.talon) (live copy: `%APPDATA%\Talon\user\talon-ai-tools\talon-ai-settings.talon`):

| Setting | Value | Why |
|---|---|---|
| `user.model_endpoint` | `"llm"` | Route requests through the `llm` CLI. |
| `user.model_llm_path` | full path to `llm.exe` | Talon can't find `llm` on PATH. |
| `user.model_default` | `"ollama/llama3.2"` | The default model for the word `model`. Change this to switch models. |
| `user.model_verbose_notifications` | `true` | Windows toasts for task started/completed. Set `false` if Windows throttles them. |
| `user.model_system_prompt` | "output only the result..." | Stops preambles such as "Here is the rewritten text". Small models may still ignore it; a 7-8B model follows it better. |

The OpenAI model names in `GPT/lists/model.talon-list` (`four o`, `four o mini`) don't work offline.

## Voice commands

Pattern: `model [and] <prompt> [source] [destination]`. No source means the selection. No destination means paste over it. Full prompt, source and destination lists are in `GPT/lists/` of talon-ai-tools, or say `model help`.

Standalone: `model take response`, `model apply clip`, `model that was <text>`, `model pass <source/destination>`, `model clear context`, `model start debug`, `model stop debug`, `model shell <text>`, `model sql <text>`.

## Local customizations

These are separate files, not edits to the cloned repo, so `git pull` in talon-ai-tools won't overwrite them. Backups are in [talon_ai_tools_local/](../talon_ai_tools_local/). **The live copies in `%APPDATA%` are what Talon runs;** if you edit a backup, copy it back (and vice versa).

### `model help` overlay

[model_help_overlay.py](../talon_ai_tools_local/model_help_overlay.py), [model_help_overlay.talon](../talon_ai_tools_local/model_help_overlay.talon)

- Overrides `user.gpt_help` so `model help` opens a Talon-style on-screen overlay (imgui) instead of a browser page.
- Pages: how to use; sources and destinations; one page per prompt category. Built from `GPT/lists/*.talon-list` each time it opens.
- Voice: `model help next`, `model help back` (or `previous`), `model help close` (or `hide`). Buttons work too.

### `model fix grammar` confirmation pop-up

[fix_confirm_overlay.py](../talon_ai_tools_local/fix_confirm_overlay.py), [fix_confirm_overlay.talon](../talon_ai_tools_local/fix_confirm_overlay.talon)

- Overrides `user.gpt_apply_prompt`. For `fix grammar` and `fix grammar formally` with no source and no destination, it shows ORIGINAL and FIXED text instead of pasting.
- Voice: `model accept` pastes the fix over the selection; `model reject` discards it. Buttons work too.
- Any other prompt, or `fix grammar` with a destination (`below`, `to clip`, ...), behaves as normal.
- To add more prompts to the pop-up, add the start of their prompt text to `CONFIRM_PREFIXES` in the `.py` file.
- Caveat: Accept pastes over whatever is selected at that moment. If the selection changes while the pop-up is open, the fix lands in the wrong place.

### `model all caps` / `model lower case` / `model sentence case`

[model_all_caps.py](../talon_ai_tools_local/model_all_caps.py), [model_all_caps.talon](../talon_ai_tools_local/model_all_caps.talon)

- Uppercases (`all caps`), lowercases (`lower case`) or sentence-cases (`sentence case`) the selected text and pastes it back over the selection.
- Sentence case lowercases everything, then capitalizes the first letter of the text, of each line, and after `.` `!` `?`, plus the word "I". Names and acronyms come out lowercase. It runs in Python, with no model call, so it is instant and can't reword anything.
- With nothing selected it shows a notification and does nothing.

## AI status pill

[AI_Indicator/](../AI_Indicator/) is an always-on-top PowerShell/WinForms overlay in the style of the CapsLockIndicator tool. It polls for running `llm` and `ollama` processes (no Talon changes needed).

| Pill | Meaning |
|---|---|
| grey `AI idle` | nothing running |
| orange `AI working 3s` | an `llm` request is in flight |
| green `AI done 4.2s` | just finished (4 seconds) |
| red `Ollama OFF` | the Ollama server isn't running |

A cheat sheet of common `model` commands sits above the pill. Right-click and choose Cheat sheet to hide or show it; the list itself is `$sheetText` in `AI_Indicator.ps1`.

Drag to move; right-click, Exit to close. Start it with `AI_Indicator\Start-AI_Indicator.bat`.

**Autostart:** `AI Indicator.lnk` in `shell:startup` (`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup`). It targets `cmd.exe /c "<path to the .bat>"`, minimized, so it breaks if the `AI_Indicator` folder moves. Delete the shortcut to turn autostart off.

## Known limitations

- talon-ai-tools waits for the model on Talon's main thread, so Talon can freeze briefly during a request (the log shows a `SpeechSystem.engine_event` watchdog warning). The first request after boot is slowest because Ollama loads the model.
- Verified working by voice (2026-11-18): `model fix grammar`, the `model help` overlay, the accept/reject pop-up and the status pill.
- Thread continuation (`model and ...`) only works in `llm` mode, which is what this setup uses.

## Troubleshooting

- **Nothing happens:** say `model start debug`, retry, and read Talon menu, Scripting, View Log.
- **"Unknown model":** use the exact name from `llm models` (`ollama/...`).
- **Ollama errors / red pill:** start the Ollama app; test with `ollama run llama3.2`.
- **No toasts:** Windows throttled them. Set `user.model_verbose_notifications = false`, or rely on the pill.
- **Test the stack outside Talon:** `llm -m ollama/llama3.2 "Say hi in five words"`.
