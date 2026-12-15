# Command toast: after Talon runs a command, the HUD (Brads-tools\HUD) shows it as its own row
# ("● copy that") for a moment. Talon sends the text to the HUD over a local UDP socket, so
# nothing shows if the HUD isn't running.
# Dictation and speech heard while asleep are skipped.
# Source of truth: Brads-tools\TalonTools\talon_command_toast (deployed to my_talon\command_toast).
import socket

from talon import Context, Module, actions, scope, settings, speech_system

mod = Module()
mod.setting("command_toast_show", type=bool, default=True, desc="Show a toast in the HUD after each Talon command")
mod.setting("command_toast_ms", type=int, default=1500, desc="How long the command toast stays in the HUD (ms)")

toggle_ctx = Context()

HUD_ADDR = ("127.0.0.1", 47311)  # must match $toastPort in HUD.ps1
MAX_CHARS = 40

_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)


def _send(ms: int, text: str):
    # Message: "<ms>\t<text>". ms = 0 clears the toast.
    _sock.sendto(f"{ms}\t{text}".encode("utf-8"), HUD_ADDR)


def show_toast(text: str):
    if len(text) > MAX_CHARS:
        text = text[: MAX_CHARS - 1] + "…"
    _send(settings.get("user.command_toast_ms"), text)


def _skip(phrase) -> bool:
    words = phrase.get("phrase")
    parsed = phrase.get("parsed")
    if not words or not parsed:
        return True
    if "dictation" in scope.get("mode", set()):
        return True
    # While asleep, Talon still matches a catch-all <phrase> rule; don't toast it.
    # (Same check as community's subtitles skip_phrase_in_sleep.)
    if (
        not actions.speech.enabled()
        and len(parsed) == 1
        and getattr(parsed[0], "_name", "") == "___ltphrase_gt__"
    ):
        return True
    return False


def on_phrase(phrase):
    try:
        if not settings.get("user.command_toast_show") or _skip(phrase):
            return
        show_toast(" ".join(phrase["phrase"]))
    except Exception as e:  # never let the toast break speech handling
        print(f"command_toast: {e!r}")


speech_system.register("post:phrase", on_phrase)


@mod.action_class
class Actions:
    def command_toast_enable(on: int):
        """Turn the command toast on or off"""
        toggle_ctx.settings = {"user.command_toast_show": bool(on)}
        if not on:
            try:
                _send(0, "")
            except Exception:
                pass
