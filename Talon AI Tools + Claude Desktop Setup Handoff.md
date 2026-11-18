# Talon AI Tools + Claude: Desktop Setup Handoff

Nov 18, 2026 · @bt1002

## Overview

Route talon-ai-tools through the `llm` command-line tool, with the Anthropic plugin for Claude and the Ollama plugin for local open-source models. Then one Talon setting switches between them, and no OpenAI account is needed.

When you're done, you can select text anywhere on your desktop, say a command like `model fix grammar below`, and Claude (or a local model) will rewrite it in place.

- **Path A (main):** Claude through the Claude API, using `llm` + `llm-anthropic`.
- **Path B (offline/free):** open-source models through Ollama, using `llm` + `llm-ollama`.
- **Fallback:** both Claude and Ollama also offer OpenAI-compatible URLs, so talon-ai-tools can call them without `llm`. The catch is that follow-up threads (`model and …`) only work in `llm` mode ([modelHelpers.py](https://raw.githubusercontent.com/C-Loftus/talon-ai-tools/main/lib/modelHelpers.py)).

## Prerequisites

You need four things before starting. The one that trips people up is the API key: a claude.ai Pro/Max subscription does **not** include API access.

- [ ] Talon installed and running ([talon.wiki](https://talon.wiki) quickstart). Most people also have the [talonhub/community](https://github.com/talonhub/community) command set in their user folder.
- [ ] Python 3 with `pipx` or `uv`, so `llm` installs as a standalone tool.
- [ ] For Path A: a Claude API key from the [Claude Console](https://platform.claude.com/settings/keys). This is pay-as-you-go billing, separate from any claude.ai plan.
- [ ] For Path B: [Ollama](https://ollama.com) installed, plus enough RAM/VRAM for the model you pick.

## Step 1: Install talon-ai-tools

Clone the repo into your Talon user folder. Talon loads it automatically.

| OS | Talon user folder |
| --- | --- |
| macOS / Linux | `~/.talon/user/` |
| Windows | `%APPDATA%\Talon\user\` |

```bash
cd ~/.talon/user
git clone https://github.com/C-Loftus/talon-ai-tools
```

On Windows, run the same `git clone` from `%APPDATA%\Talon\user`. You can also download the ZIP and unzip it there.

## Step 2A: Claude through llm

Install `llm`, add the Anthropic plugin, and store your key once. Talon then calls `llm` behind the scenes.

```bash
pipx install llm          # or: uv tool install llm
llm install llm-anthropic
llm keys set anthropic    # paste your Claude API key
llm logs off              # optional: llm logs every prompt locally by default
```

Then find the exact model names your plugin version exposes, and test one from the terminal:

```bash
llm models | grep -i claude      # Windows: llm models | findstr /i claude
llm -m claude-haiku-5-5 "Say hi in five words"
```

Which model to use:

- **Haiku** is the fastest and cheapest, and the best default for quick voice edits like fixing grammar.
- **Sonnet** is better for longer rewrites and code.
- **Opus** is the strongest, and the slowest.

The IDs above are the current Claude API names ([Claude docs](https://platform.claude.com/docs/en/cli-sdks-libraries/libraries/openai-sdk)). If `llm models` shows a different alias, use what it shows.

Last, note where `llm` is installed. Run `which llm` (macOS/Linux) or `where llm` (Windows). On macOS especially, Talon doesn't see your shell's PATH, so you'll need this path in Step 3.

## Step 2B: Local open-source models through Ollama

Install Ollama, pull a model, and add the `llm-ollama` plugin so the same `llm` setup can reach it.

```bash
ollama pull llama3.2          # or qwen2.5, gemma3, mistral, etc.
llm install llm-ollama
llm ollama models             # list what's available
llm -m llama3.2 "Say hi in five words"
```

The plugin makes a short alias for `:latest` tags, so `gemma3` works the same as `gemma3:latest` ([llm-ollama](https://github.com/taketwo/llm-ollama)). Keep the Ollama app running in the background whenever you use local models.

For voice commands, start with a small 3B–8B model. Large models feel slow when you're waiting on every command.

### Installing Ollama without admin rights

Windows needs no admin rights. On Mac and Linux, put Ollama in your own folders and skip the steps that write to system folders.

| OS | How |
| --- | --- |
| Windows | Run `OllamaSetup.exe` as normal. It installs to `%LOCALAPPDATA%\Programs\Ollama` and adds itself to your user PATH, with no admin prompt ([Ollama Windows docs](https://docs.ollama.com/windows)). |
| macOS | Put `Ollama.app` in `~/Applications`, then decline "Move to Applications?" and the request to link into `/usr/local/bin`. The CLI is at `Ollama.app/Contents/Resources/ollama`: add that folder to your PATH or use the full path ([Ollama macOS docs](https://docs.ollama.com/macos)). |
| Linux | The official steps extract into `/usr` with sudo ([Ollama Linux docs](https://docs.ollama.com/linux)). Instead, extract the same `ollama-linux-amd64.tar.zst` into your home folder (`tar x -C ~/.local`), add `~/.local/bin` to your PATH, and run `ollama serve`. This route isn't officially documented. |

The direct-URL setup in Step 3 only talks to `localhost:11434`, so it works however Ollama was installed. On a work machine, security software may still block programs you installed yourself. Models also take several GB each, so check disk space. If the machine is locked down on purpose, ask IT first.

## Step 3: Configure Talon

Copy `talon-ai-settings.talon.example` from the repo into your Talon user folder, rename it `talon-ai-settings.talon`, and set these values.

**Recommended (llm, Claude by default):**

```
settings():
    user.model_endpoint = "llm"
    user.model_default = "claude-haiku-5-5"
    # Needed if Talon can't find llm (use your path from Step 2A):
    user.model_llm_path = "/Users/YOU/.local/bin/llm"
```

To switch to a local model, change `user.model_default` to `"llama3.2"` (or whichever model you pulled). Nothing else changes. With `llm`, no `OPENAI_API_KEY` is needed.

**Optional: a voice name for each model.** Copy `models.json.example` to `models.json`. Give each entry a `name` and a `model_id` (for example `sonnet` → `claude-sonnet-5-5`), then add that name to the repo's model list so you can say it in place of `model` ([models.json.example](https://raw.githubusercontent.com/C-Loftus/talon-ai-tools/main/models.json.example)). Remove all comments from the file, because JSON doesn't allow them.

**Fallback: direct URL, no llm.** Point `user.model_endpoint` at an OpenAI-compatible URL. Then put a key in a `.py` file in your Talon user folder, because talon-ai-tools always sends `OPENAI_API_KEY` as a Bearer token:

| Backend | `user.model_endpoint` | `OPENAI_API_KEY` value |
| --- | --- | --- |
| Claude API | `https://api.anthropic.com/v1/chat/completions` | your Claude API key |
| Ollama (local) | `http://localhost:11434/v1/chat/completions` | any placeholder, e.g. `ollama` |

```python
# e.g. ~/.talon/user/ai_keys.py  -- never commit this file
import os
os.environ["OPENAI_API_KEY"] = "sk-ant-..."
```

Anthropic describes its OpenAI-compatible layer as meant for testing, not long-term production use ([Claude docs](https://platform.claude.com/docs/en/cli-sdks-libraries/libraries/openai-sdk)). Ollama needs a key value there but ignores it ([Ollama docs](https://docs.ollama.com/api/openai-compatibility)).

## Step 4: Test it by voice

Restart Talon (or let it reload). Then open any text editor, type a sentence with a mistake, select it, and work through these commands ([gpt.talon](https://raw.githubusercontent.com/C-Loftus/talon-ai-tools/main/GPT/gpt.talon)):

| Say | What happens |
| --- | --- |
| `model help` | Shows every prompt you can use |
| `model fix grammar below` | Pastes a corrected version under the selection |
| `model explain this` | Explains the selected text |
| `model and explain this` | Continues the last conversation (llm mode only) |
| `model apply clip` | Uses the clipboard text as the prompt, applied to the selection |
| `model take response` | Selects the last response so you can edit it |
| `model start debug` / `model stop debug` | Turns detailed logging on or off |

## Troubleshooting

Most failures come from Talon not finding `llm`, a model name that doesn't match, or a missing key. Check the Talon log first (Talon menu → Scripting → View Log).

- **Nothing happens / "llm not found":** set `user.model_llm_path` to the full path from `which llm` / `where llm`.
- **Model not found:** copy the name exactly as `llm models` or `llm ollama models` prints it.
- **Auth error with Claude:** run `llm keys set anthropic` again, and check that the key has billing in the Console.
- **"OPENAI\_API\_KEY" error:** this only happens in direct-URL mode. Add the `.py` key file, or switch back to `user.model_endpoint = "llm"`.
- **Ollama errors:** make sure the Ollama app is running, and test with `ollama run llama3.2`.
- **Windows notifications stop showing:** turn verbose notifications off in the settings file, since Windows throttles them.
- **Still stuck:** say `model start debug`, retry the command, and read what was sent in the log.

## Sources

- [talon-ai-tools repo](https://github.com/C-Loftus/talon-ai-tools) and [quickstart](https://colton.place/talon-ai-tools/guides/quickstart/)
- [gpt.talon (voice commands)](https://raw.githubusercontent.com/C-Loftus/talon-ai-tools/main/GPT/gpt.talon)
- [modelHelpers.py (endpoint and key handling)](https://raw.githubusercontent.com/C-Loftus/talon-ai-tools/main/lib/modelHelpers.py)
- [models.json.example](https://raw.githubusercontent.com/C-Loftus/talon-ai-tools/main/models.json.example)
- [talon-ai-settings.talon.example](https://raw.githubusercontent.com/C-Loftus/talon-ai-tools/main/talon-ai-settings.talon.example)
- [llm-anthropic plugin](https://pypi.org/project/llm-anthropic/0.26/)
- [llm-ollama plugin](https://github.com/taketwo/llm-ollama)
- [Claude API: OpenAI SDK compatibility](https://platform.claude.com/docs/en/cli-sdks-libraries/libraries/openai-sdk)
- [Ollama: OpenAI compatibility](https://docs.ollama.com/api/openai-compatibility)
