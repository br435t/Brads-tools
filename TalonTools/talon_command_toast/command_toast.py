# Command toast: after Talon runs a command, show a small pill near the bottom-right
# of the main screen ("● copy that") that disappears after a moment.
# Dictation and speech heard while asleep are skipped.
# Source of truth: Brads-tools\TalonTools\talon_command_toast (deployed to my_talon\command_toast).
from talon import Context, Module, actions, app, cron, scope, settings, speech_system, ui
from talon.canvas import Canvas
from talon.skia.canvas import Canvas as SkiaCanvas
from talon.types import Rect

mod = Module()
mod.setting("command_toast_show", type=bool, default=True, desc="Show a toast after each Talon command")
mod.setting("command_toast_ms", type=int, default=1500, desc="How long the command toast stays on screen (ms)")
mod.setting("command_toast_y_offset", type=int, default=220, desc="Toast distance from the bottom of the screen (px, before scaling)")
mod.setting("command_toast_x_offset", type=int, default=20, desc="Toast distance from the right edge of the screen (px, before scaling)")

toggle_ctx = Context()

MAX_CHARS = 40
CANVAS_W = 700  # wide enough for MAX_CHARS; the pill is right-aligned inside it
CANVAS_H = 60
FONT_SIZE = 18
BG = "222222e6"
FG = "ffffff"
DOT = "4caf50"

_canvas: Canvas | None = None
_job = None


def _close():
    global _canvas, _job
    if _job:
        cron.cancel(_job)
        _job = None
    if _canvas:
        _canvas.close()
        _canvas = None


def _draw(c: SkiaCanvas, text: str, scale: float):
    pad = 12 * scale
    dot_r = 5 * scale
    c.paint.textsize = FONT_SIZE * scale
    c.paint.antialias = True
    tw = c.paint.measure_text(text)[1].width
    h = 34 * scale
    w = pad + dot_r * 2 + pad * 0.75 + tw + pad
    x = c.rect.right - w
    y = c.rect.bot - h
    pill = Rect(x, y, w, h)

    c.paint.style = c.paint.Style.FILL
    c.paint.color = BG
    try:
        from talon.skia import RoundRect

        c.draw_rrect(RoundRect.from_rect(pill, x=h / 2, y=h / 2))
    except Exception:
        c.draw_rect(pill)

    c.paint.color = DOT
    c.draw_circle(x + pad + dot_r, y + h / 2, dot_r)

    c.paint.color = FG
    c.draw_text(text, x + pad + dot_r * 2 + pad * 0.75, y + h / 2 + c.paint.textsize * 0.35)


def show_toast(text: str):
    global _canvas, _job
    _close()
    if len(text) > MAX_CHARS:
        text = text[: MAX_CHARS - 1] + "…"
    screen = ui.main_screen()
    scale = screen.scale if app.platform != "mac" else 1
    r = screen.visible_rect
    w, h = CANVAS_W * scale, CANVAS_H * scale
    x = r.right - w - settings.get("user.command_toast_x_offset") * scale
    y = r.bot - h - settings.get("user.command_toast_y_offset") * scale
    _canvas = Canvas.from_rect(Rect(x, y, w, h))
    _canvas.register("draw", lambda c: _draw(c, text, scale))
    _canvas.freeze()
    _job = cron.after(f"{settings.get('user.command_toast_ms')}ms", _close)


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
            _close()
