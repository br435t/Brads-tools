# Local addition: `model all caps` / `model lower case` / `model sentence case`
# change the case of the selected text.
# Done in Python (no LLM call) so it is instant and never rewords anything.
# Lives in its own file so updates to talon-ai-tools (git pull) don't overwrite it.
import re

from talon import Module, actions

mod = Module()


@mod.action_class
class Actions:
    def model_all_caps():
        """Replace the selected text with an ALL CAPS version"""
        text = actions.edit.selected_text()
        if not text:
            actions.app.notify("model all caps: nothing selected")
            return
        actions.user.paste(text.upper())

    def model_lower_case():
        """Replace the selected text with an all lowercase version"""
        text = actions.edit.selected_text()
        if not text:
            actions.app.notify("model lower case: nothing selected")
            return
        actions.user.paste(text.lower())

    def model_sentence_case():
        """Replace the selected text with a sentence case version"""
        text = actions.edit.selected_text()
        if not text:
            actions.app.notify("model sentence case: nothing selected")
            return
        actions.user.paste(sentence_case(text))


def sentence_case(text: str) -> str:
    """Lowercase everything, then capitalize sentence starts and the word "I"."""
    text = text.lower()
    # First letter of the text, of each line, and after . ! ?
    text = re.sub(r"(^\s*|[.!?]\s+|\n\s*)([a-z])", lambda m: m.group(1) + m.group(2).upper(), text)
    # Standalone "i" (also i'm, i'll), but not "i.e."
    return re.sub(r"\bi\b(?!\.)", "I", text)
