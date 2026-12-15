# Command toast: after Talon runs a command, the HUD (Brads-tools\HUD) shows it as its own row
# ("● copy that") for a moment. Talon sends the text to the HUD over a local UDP socket, so
# nothing shows if the HUD isn't running.
# Dictation and speech heard while asleep are skipped.
# It also tells the HUD whether Talon is awake or asleep, and takes "sleep" / "wake" back from
# the HUD's Talon button (the HUD replies to the port this socket reports, so no fixed port is needed).
# Source of truth: Brads-tools\TalonTools\talon_command_toast (deployed to my_talon\command_toast).
import socket
import time

from talon import Context, Module, actions, cron, scope, settings, speech_system

mod = Module()
mod.setting("command_toast_show", type=bool, default=True, desc="Show a toast in the HUD after each Talon command")
mod.setting("command_toast_ms", type=int, default=1500, desc="How long the command toast stays in the HUD (ms)")

toggle_ctx = Context()

HUD_ADDR = ("127.0.0.1", 47311)  # must match $toastPort in HUD.ps1
MAX_CHARS = 40

_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
_sock.bind(("127.0.0.1", 0))  # so the HUD can reply to us
_sock.setblocking(False)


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


# --- Sleep state for the HUD's Talon button ---
# Talon -> HUD: "talon\tawake\t<port>" / "talon\tasleep\t<port>", on every change and once a second
# as a heartbeat. <port> is this socket's port, where the HUD sends its replies.
# HUD -> Talon: "sleep" / "wake".
_last_state = None
_last_sent = 0.0


def _poll_hud():
    global _last_state, _last_sent
    try:
        while True:
            try:
                data, _ = _sock.recvfrom(256)
            except BlockingIOError:
                break
            except ConnectionResetError:  # Windows: an earlier send found no HUD listening
                continue
            cmd = data.decode("utf-8", "ignore").strip()
            if cmd == "sleep":
                actions.speech.disable()
            elif cmd == "wake":
                actions.speech.enable()
        state = "awake" if actions.speech.enabled() else "asleep"
        now = time.monotonic()
        if state != _last_state or now - _last_sent >= 1:
            port = _sock.getsockname()[1]
            _sock.sendto(f"talon\t{state}\t{port}".encode("utf-8"), HUD_ADDR)
            _last_state, _last_sent = state, now
    except Exception as e:
        print(f"command_toast: {e!r}")


cron.interval("200ms", _poll_hud)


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
