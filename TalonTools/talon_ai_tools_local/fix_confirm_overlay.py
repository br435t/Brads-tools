# Local override: `model fix grammar` (and `fix grammar formally`) shows a before/after pop-up
# with Accept / Reject instead of pasting immediately. If you name a destination
# (e.g. `model fix grammar below`) the normal behavior is kept.
# Lives in its own file so updates to talon-ai-tools (git pull) don't overwrite it.
import textwrap

from talon import Context, Module, actions, imgui, settings

from .lib.modelHelpers import extract_message, format_message, send_request
from .lib.modelState import GPTState

# Prompts that need confirmation (matched against the start of the expanded prompt text)
CONFIRM_PREFIXES = ("Fix any mistakes or irregularities in grammar",)

mod = Module()
tag_ctx = Context()
mod.tag("model_fix_confirm_open", desc="Active while the fix-grammar confirmation pop-up is open")

_pending = {"original": "", "result": ""}


def _wrap(text: str) -> list[str]:
    width = settings.get("user.model_window_char_width") or 100
    lines: list[str] = []
    for paragraph in text.split("\n"):
        lines.extend(textwrap.wrap(paragraph, width) or [""])
    return lines


@imgui.open()
def fix_confirm_gui(gui: imgui.GUI):
    gui.text("Accept this change?")
    gui.line()
    gui.text("ORIGINAL")
    for line in _wrap(_pending["original"]):
        gui.text(line)
    gui.spacer()
    gui.line()
    gui.text("FIXED")
    for line in _wrap(_pending["result"]):
        gui.text(line)
    gui.spacer()
    gui.line()
    gui.text("Say: model accept / model reject")
    if gui.button("Accept (replace text)"):
        actions.user.fix_confirm_accept()
    if gui.button("Reject (keep original)"):
        actions.user.fix_confirm_reject()


@mod.action_class
class Actions:
    def fix_confirm_accept():
        """Replace the selected text with the fixed version"""
        text = _pending["result"]
        fix_confirm_gui.hide()
        tag_ctx.tags = []
        if text:
            GPTState.last_response = text
            GPTState.last_was_pasted = True
            actions.user.paste(text)

    def fix_confirm_reject():
        """Discard the fixed version and keep the original text"""
        fix_confirm_gui.hide()
        tag_ctx.tags = []


override_ctx = Context()


@override_ctx.action_class("user")
class OverrideActions:
    def gpt_apply_prompt(
        prompt: str,
        model: str,
        thread: str,
        source: str = "",
        destination: str = "",
    ):
        """Apply an arbitrary prompt to arbitrary text"""
        wants_confirm = (
            destination == ""
            and source in ("", "selection")
            and prompt.startswith(CONFIRM_PREFIXES)
        )
        original = actions.edit.selected_text() if wants_confirm else ""
        if not original:
            return actions.next(prompt, model, thread, source, destination)

        response = send_request(
            format_message(prompt), format_message(original), model, thread, destination
        )
        result = extract_message(response)
        GPTState.last_response = result
        _pending["original"] = original
        _pending["result"] = result
        tag_ctx.tags = ["user.model_fix_confirm_open"]
        fix_confirm_gui.show()
        return response
