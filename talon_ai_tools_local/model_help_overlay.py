# Local override: `model help` opens a Talon-style on-screen overlay (imgui) instead of a browser page.
# Lives in its own file so updates to talon-ai-tools (git pull) don't overwrite it.
import os

from talon import Context, Module, actions, imgui

mod = Module()
ctx = Context()
mod.tag("model_help_open", desc="Active while the model help overlay is visible")

LISTS_DIR = os.path.join(os.path.dirname(__file__), "GPT", "lists")
MAX_DESC = 70

_state = {"page": 0, "pages": []}


def _read(name: str) -> list[str]:
    with open(os.path.join(LISTS_DIR, name), "r", encoding="utf-8") as f:
        return f.read().splitlines()


def _entries(lines: list[str]) -> list[tuple[str, str]]:
    """Parse `name: value` rows, skipping comments and the list header."""
    out = []
    for line in lines:
        if not line.strip() or line.lstrip().startswith("#") or line.startswith("list:"):
            continue
        if line.strip() == "-" or ":" not in line:
            continue
        name, _, value = line.partition(":")
        out.append((name.strip(), value.strip()))
    return out


def _short(text: str) -> str:
    return text if len(text) <= MAX_DESC else text[: MAX_DESC - 3].rstrip() + "..."


def _build_pages() -> list[tuple[str, list[str]]]:
    pages: list[tuple[str, list[str]]] = [
        (
            "How to use",
            [
                "Say:  model [and] <prompt> [source] [destination]",
                "",
                "No source -> uses your selection.  No destination -> replaces it.",
                "  model fix grammar            (replace selection)",
                "  model fix grammar below      (paste below, keep original)",
                "  model and explain            (continue last conversation)",
                "  model summarize clip to window",
                "",
                "Other:  model take response  |  model apply clip",
                "        model that was <text>  |  model clear context",
                "        model all caps  |  lower case  |  sentence case  (no AI)",
                "        model start debug  |  model stop debug",
            ],
        ),
        (
            "Sources / Destinations",
            ["SOURCES (what the prompt reads)"]
            + [f"  {n}: {_short(v)}" for n, v in _entries(_read("modelSource.talon-list"))]
            + ["", "DESTINATIONS (where the result goes)"]
            + [f"  {n}" for n, _ in _entries(_read("modelDestination.talon-list"))],
        ),
    ]

    # Prompt categories come from the `## HEADING` lines in staticPrompt.talon-list
    title, rows = None, []
    for line in _read("staticPrompt.talon-list"):
        if line.startswith("##"):
            if title is not None:
                pages.append((title, rows))
            title, rows = line.lstrip("# ").strip().title(), []
        elif title is not None and ":" in line and not line.startswith("#"):
            name, _, desc = line.partition(":")
            rows.append(f"{name.strip()}  -  {_short(desc.strip())}")
    if title is not None:
        pages.append((title, rows))
    return pages


@imgui.open()
def help_gui(gui: imgui.GUI):
    pages = _state["pages"]
    if not pages:
        gui.text("No help content found")
        return
    i = _state["page"] % len(pages)
    title, rows = pages[i]

    gui.text(f"Model help  ({i + 1}/{len(pages)})  -  {title}")
    gui.line()
    for row in rows:
        gui.text(row) if row else gui.spacer()
    gui.line()
    gui.text("Say: model help next / back / close")
    if gui.button("Back"):
        actions.user.model_help_page(-1)
    if gui.button("Next"):
        actions.user.model_help_page(1)
    if gui.button("Close"):
        actions.user.model_help_close()


@mod.action_class
class Actions:
    def model_help_page(step: int):
        """Move the model help overlay to the next or previous page"""
        _state["page"] = (_state["page"] + step) % max(len(_state["pages"]), 1)

    def model_help_close():
        """Close the model help overlay"""
        help_gui.hide()
        ctx.tags = []


ctx_override = Context()


@ctx_override.action_class("user")
class OverrideActions:
    def gpt_help():
        """Show the model help overlay"""
        _state["pages"] = _build_pages()
        _state["page"] = 0
        ctx.tags = ["user.model_help_open"]
        help_gui.show()
