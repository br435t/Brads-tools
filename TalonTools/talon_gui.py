"""Talon command editor.

Pick a program (one .talon file per folder), then add voice phrases bound to
key(...), insert(...) or custom scripts. Edits the .talon files directly and
preserves anything it does not understand (comments, blank lines, headers).

    python talon_gui.py            open the editor
    python talon_gui.py --selftest verify every .talon file round-trips unchanged
"""
import copy
import functools
import os
import re
import subprocess
import sys
import textwrap
import tkinter as tk
from pathlib import Path
from tkinter import messagebox, simpledialog, ttk

ROOT = Path(__file__).resolve().parent
DATA_DIR = ROOT / "custom_talon_files"  # all .talon files live here
DEPLOY_DEST = Path(os.environ.get("APPDATA", "")) / "talon" / "user" / "my_talon" / "custom_talon_files"
TOAST_DIR = ROOT / "talon_command_toast"  # command confirmation toast plugin
TOAST_DEST = DEPLOY_DEST.parent / "command_toast"

SECTION_RE = re.compile(r"^###\s+\S")
SEP_RE = re.compile(r"^-+\s*$")
CMD_RE = re.compile(r"^([^\s#:](?:\([^)]*\)|[^:])*?)\s*:(.*)$")  # colons allowed inside (...)
KEY_RE = re.compile(r"^key\((.*)\)$")
INSERT_RE = re.compile(r'^insert\("((?:[^"\\]|\\.)*)"\)$')
RULE_RE = {
    "exe": re.compile(r"^(app\.exe)\s*:\s*(.*?)\s*$"),
    "title": re.compile(r"^((?:win\.)?title)\s*:\s*(.*?)\s*$"),
}

MODIFIERS = ("ctrl", "alt", "shift", "super")
NAMED_KEYS = (
    [chr(c) for c in range(ord("a"), ord("z") + 1)]
    + [str(d) for d in range(10)]
    + [f"f{n}" for n in range(1, 25)]
    + ["enter", "escape", "tab", "space", "backspace", "delete", "insert", "home", "end",
       "pageup", "pagedown", "up", "down", "left", "right",
       "minus", "equal", "comma", "period", "slash", "backslash", "semicolon"]
)
KEYSYM_TO_TALON = {
    "Return": "enter", "Escape": "escape", "BackSpace": "backspace", "Delete": "delete",
    "Tab": "tab", "ISO_Left_Tab": "tab", "space": "space", "Up": "up", "Down": "down",
    "Left": "left", "Right": "right", "Home": "home", "End": "end", "Prior": "pageup",
    "Next": "pagedown", "Insert": "insert", "minus": "minus", "equal": "equal",
    "comma": "comma", "period": "period", "slash": "slash", "backslash": "backslash",
    "semicolon": "semicolon",
}
MODIFIER_KEYSYMS = {"Shift_L", "Shift_R", "Control_L", "Control_R", "Alt_L", "Alt_R",
                    "Win_L", "Win_R", "Caps_Lock", "Num_Lock", "Meta_L", "Meta_R"}


# --------------------------------------------------------------------------
# Model
# --------------------------------------------------------------------------
class Cmd:
    """One voice command: `phrase: action` or `phrase:` plus an indented body."""

    def __init__(self, phrase, inline="", body=None, lines=None):
        self.phrase = phrase
        self.inline = inline
        self.body = body or []
        self.lines = lines  # original text, reused until the command is edited

    @classmethod
    def parse(cls, lines):
        m = CMD_RE.match(lines[0])
        body = textwrap.dedent("\n".join(lines[1:])).split("\n") if len(lines) > 1 else []
        return cls(m.group(1).strip(), m.group(2).strip(), body, list(lines))

    @property
    def kind(self):
        if self.body:
            return "custom"
        if KEY_RE.match(self.inline):
            return "key"
        if INSERT_RE.match(self.inline):
            return "insert"
        return "custom"

    @property
    def value(self):
        if self.kind == "key":
            return KEY_RE.match(self.inline).group(1)
        if self.kind == "insert":
            return re.sub(r"\\(.)", r"\1", INSERT_RE.match(self.inline).group(1))
        return "\n".join(self.body) if self.body else self.inline

    def set(self, phrase, kind, value):
        self.phrase, self.lines, self.body, self.inline = phrase, None, [], ""
        if kind == "key":
            self.inline = f"key({value})"
        elif kind == "insert":
            self.inline = 'insert("%s")' % value.replace("\\", "\\\\").replace('"', '\\"')
        else:
            text = value.strip("\n").split("\n")
            if len(text) == 1:
                self.inline = text[0].strip()
            else:
                self.body = text

    def render(self):
        if self.lines is not None:
            return list(self.lines)
        if self.body:
            return [f"{self.phrase}:"] + [("    " + l) if l.strip() else "" for l in self.body]
        return [f"{self.phrase}: {self.inline}"]

    def alternates(self):
        return {p.strip().lower() for p in self.phrase.split("|") if p.strip()}


class Section:
    """A `### name` block. title_line is None for lines before the first one."""

    def __init__(self, title_line, nodes=None):
        self.title_line = title_line
        self.nodes = nodes or []  # str (verbatim line) or Cmd

    @property
    def name(self):
        if self.title_line is None:
            return "(top)"
        return re.sub(r"^###\s*", "", self.title_line).strip()

    def cmds(self):
        return [n for n in self.nodes if isinstance(n, Cmd)]


class Doc:
    def __init__(self, path):
        self.path = Path(path)
        self.dirty = False
        self.bom = False
        self.eol = "\r\n"
        self.final_eol = True
        self.header = []
        self.sections = [Section(None)]
        if self.path.exists():
            self._load()

    @classmethod
    def new(cls, path, exe, title=""):
        doc = cls(path)
        doc.header = ["#### header", f"app.exe: {exe}"]
        if title:
            doc.header.append(f"win.title: {title}")
        doc.header += ["--", ""]
        doc.dirty = True
        return doc

    @property
    def name(self):
        return self.path.stem

    def _load(self):
        raw = self.path.read_bytes()
        self.bom = raw.startswith(b"\xef\xbb\xbf")
        text = raw.decode("utf-8-sig")
        self.eol = "\n" if text and "\r\n" not in text else "\r\n"
        self.final_eol = text.endswith("\n") or not text
        lines = text.splitlines()
        sep = next((i for i, l in enumerate(lines) if SEP_RE.match(l)), None)
        body = lines
        if sep is not None:
            self.header, body = lines[: sep + 1], lines[sep + 1:]
        self._parse_body(body)

    def _parse_body(self, body):
        cur = Section(None)
        self.sections = [cur]
        i = 0
        while i < len(body):
            line = body[i]
            if SECTION_RE.match(line):
                cur = Section(line)
                self.sections.append(cur)
            elif CMD_RE.match(line):
                j = i + 1
                while j < len(body) and body[j][:1] in (" ", "\t") and body[j].strip():
                    j += 1
                cur.nodes.append(Cmd.parse(body[i:j]))
                i = j
                continue
            else:
                cur.nodes.append(line)
            i += 1

    def render(self):
        lines = list(self.header)
        for s in self.sections:
            if s.title_line is not None:
                lines.append(s.title_line)
            for n in s.nodes:
                lines.extend(n.render() if isinstance(n, Cmd) else [n])
        if not lines:
            return ""
        return self.eol.join(lines) + (self.eol if self.final_eol else "")

    def render_bytes(self):
        data = self.render().encode("utf-8")
        return (b"\xef\xbb\xbf" + data) if self.bom else data

    def save(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.path.write_bytes(self.render_bytes())
        self.dirty = False

    # -- context rules (app.exe / title) ------------------------------------
    def get_rule(self, key):
        for line in self.header:
            m = RULE_RE[key].match(line)
            if m:
                return m.group(2)
        return ""

    def set_rule(self, key, value):
        value = value.strip()
        if value == self.get_rule(key):
            return
        for i, line in enumerate(self.header):
            m = RULE_RE[key].match(line)
            if m:
                if value:
                    self.header[i] = f"{m.group(1)}: {value}"
                else:
                    del self.header[i]
                self.dirty = True
                return
        new = f"{'app.exe' if key == 'exe' else 'win.title'}: {value}"
        if self.header:
            self.header.insert(len(self.header) - 1, new)
        else:
            self.header = [new, "--"]
        self.dirty = True

    def all_cmds(self):
        return [c for s in self.sections for c in s.cmds()]

    # -- command / section edits ---------------------------------------------
    def add_cmd(self, section, cmd):
        nodes = section.nodes
        idx = max((i for i, n in enumerate(nodes) if isinstance(n, Cmd)), default=None)
        if idx is None:
            idx = len(nodes) - 1
            while idx >= 0 and nodes[idx] == "":
                idx -= 1
        nodes.insert(idx + 1, cmd)
        self.dirty = True

    def add_section(self, name):
        prev = self.sections[-1]
        if prev.nodes and prev.nodes[-1] != "":
            prev.nodes.append("")
        sec = Section(f"### {name}", ["# talon commands"])
        self.sections.append(sec)
        self.dirty = True
        return sec


def find_docs():
    return [Doc(p) for p in sorted(DATA_DIR.glob("*.talon"), key=lambda p: p.name.lower())]


# --------------------------------------------------------------------------
# Key capture helper
# --------------------------------------------------------------------------
def talon_key_from_event(event):
    """(modifiers, key name) for a Tk KeyPress, or None for a bare modifier."""
    if event.keysym in MODIFIER_KEYSYMS:
        return None
    mods = []
    if event.state & 0x4:
        mods.append("ctrl")
    if event.state & 0x20000:
        mods.append("alt")
    if event.state & 0x1:
        mods.append("shift")
    key = KEYSYM_TO_TALON.get(event.keysym)
    if key is None and re.fullmatch(r"F\d{1,2}", event.keysym):
        key = event.keysym.lower()
    if key is None and (0x30 <= event.keycode <= 0x39 or 0x41 <= event.keycode <= 0x5A):
        key = chr(event.keycode).lower()  # Windows virtual-key code, ignores shift state
    if key is None:
        key = event.keysym.lower() if len(event.keysym) > 1 else event.char
    return mods, key


# --------------------------------------------------------------------------
# Dialogs
# --------------------------------------------------------------------------
class CmdDialog(tk.Toplevel):
    def __init__(self, parent, doc, cmd=None):
        super().__init__(parent)
        self.doc, self.cmd, self.result, self.capturing = doc, cmd, None, False
        self.title("Edit command" if cmd else "New command")
        self.transient(parent)
        self.resizable(False, False)

        self.phrase = tk.StringVar(value=cmd.phrase if cmd else "")
        self.kind = tk.StringVar(value=cmd.kind if cmd else "key")
        self.chain = tk.StringVar(value=cmd.value if cmd and cmd.kind == "key" else "")
        self.insert = tk.StringVar(value=cmd.value if cmd and cmd.kind == "insert" else "")
        self.mod_vars = {m: tk.BooleanVar() for m in MODIFIERS}
        self.key_var = tk.StringVar()

        pad = {"padx": 8, "pady": 4}
        top = ttk.Frame(self, padding=8)
        top.pack(fill="both", expand=True)

        ttk.Label(top, text="Voice phrase(s)").grid(row=0, column=0, sticky="w", **pad)
        parts = [p.strip() for p in self.phrase.get().split("|")]
        parts = parts[:2] + [" | ".join(parts[2:])] if len(parts) > 3 else parts
        self.phrase_lines = [tk.StringVar(value=(parts[i] if i < len(parts) else ""))
                             for i in range(3)]
        lines = ttk.Frame(top)
        lines.grid(row=0, column=1, sticky="ew", **pad)
        entries = [ttk.Entry(lines, textvariable=v, width=52) for v in self.phrase_lines]
        for e in entries:
            e.pack(fill="x", pady=1)
        phrase = entries[0]
        for v in self.phrase_lines:
            v.trace_add("write", lambda *_: self._join_phrase())
        ttk.Label(top, text='Up to 3 alternates, one per line (joined with "|" automatically)',
                  foreground="gray40").grid(row=1, column=1, sticky="w", padx=8)

        kinds = ttk.Frame(top)
        kinds.grid(row=2, column=0, columnspan=2, sticky="w", **pad)
        for text, val in (("Hotkey  key(...)", "key"), ("Insert text  insert(...)", "insert"),
                          ("Custom script", "custom")):
            ttk.Radiobutton(kinds, text=text, value=val, variable=self.kind,
                            command=self._show_kind).pack(side="left", padx=(0, 16))

        self.panel = ttk.Frame(top)
        self.panel.grid(row=3, column=0, columnspan=2, sticky="ew", **pad)
        self._build_key_panel()
        self._build_insert_panel()
        self._build_custom_panel()

        ttk.Label(top, text="Result").grid(row=4, column=0, sticky="w", **pad)
        self.preview = ttk.Label(top, font=("Consolas", 10), wraplength=480, justify="left")
        self.preview.grid(row=4, column=1, sticky="w", **pad)

        btns = ttk.Frame(top)
        btns.grid(row=5, column=0, columnspan=2, sticky="e", **pad)
        ttk.Button(btns, text="OK", command=self._ok).pack(side="left", padx=4)
        ttk.Button(btns, text="Cancel", command=self.destroy).pack(side="left")

        for var in (self.phrase, self.kind, self.chain, self.insert):
            var.trace_add("write", lambda *_: self._update_preview())
        self.bind("<KeyPress>", self._on_key)
        self.bind("<Escape>", lambda _e: self.destroy())
        self._show_kind()
        phrase.focus_set()
        self.grab_set()
        self.wait_visibility()

    # -- panels --------------------------------------------------------------
    def _build_key_panel(self):
        f = self.key_panel = ttk.LabelFrame(self.panel, text="Hotkey", padding=8)
        ttk.Label(f, text="Keys").grid(row=0, column=0, sticky="w")
        ttk.Entry(f, textvariable=self.chain, width=44).grid(row=0, column=1, columnspan=5,
                                                             sticky="ew", pady=2)
        ttk.Label(f, text="Space = sequence (left left), :N = repeat (enter:2)",
                  foreground="gray40").grid(row=1, column=1, columnspan=5, sticky="w")
        for i, m in enumerate(MODIFIERS):
            ttk.Checkbutton(f, text=m, variable=self.mod_vars[m]).grid(row=2, column=1 + i,
                                                                      sticky="w", pady=(8, 0))
        ttk.Label(f, text="Key").grid(row=3, column=0, sticky="w", pady=4)
        ttk.Combobox(f, textvariable=self.key_var, values=NAMED_KEYS, width=14).grid(
            row=3, column=1, columnspan=2, sticky="w", pady=4)
        ttk.Button(f, text="Add to keys", command=self._add_token).grid(row=3, column=3, padx=4)
        self.capture_btn = ttk.Button(f, text="Capture keypress", command=self._start_capture)
        self.capture_btn.grid(row=3, column=4, padx=4)
        ttk.Button(f, text="Clear", command=lambda: self.chain.set("")).grid(row=3, column=5)

    def _build_insert_panel(self):
        f = self.insert_panel = ttk.LabelFrame(self.panel, text="Text typed when spoken", padding=8)
        ttk.Entry(f, textvariable=self.insert, width=56).pack(fill="x")

    def _build_custom_panel(self):
        f = self.custom_panel = ttk.LabelFrame(
            self.panel, text="Talon script (one action per line, runs top to bottom)", padding=8)
        self.line_var = tk.StringVar()
        entry = ttk.Entry(f, textvariable=self.line_var, font=("Consolas", 10), width=56)
        entry.grid(row=0, column=0, columnspan=2, sticky="ew", pady=(0, 4))
        entry.bind("<Return>", lambda _e: self._line_add())

        self.stack = tk.Listbox(f, height=8, width=56, font=("Consolas", 10),
                                activestyle="none", exportselection=False)
        self.stack.grid(row=1, column=0, sticky="nsew")
        self.stack.bind("<<ListboxSelect>>", self._line_pick)
        self.stack.bind("<Delete>", lambda _e: self._line_delete())
        if self.cmd and self.cmd.kind == "custom":
            for l in self.cmd.value.split("\n"):
                self.stack.insert("end", l)

        side = ttk.Frame(f)
        side.grid(row=1, column=1, sticky="n", padx=(6, 0))
        for text, fn in (("Add", self._line_add), ("Update", self._line_update),
                         ("Delete", self._line_delete), ("Move up", lambda: self._line_move(-1)),
                         ("Move down", lambda: self._line_move(1))):
            ttk.Button(side, text=text, command=fn).pack(fill="x", pady=1)
        f.columnconfigure(0, weight=1)

    # -- script line stack ---------------------------------------------------
    def _line_sel(self):
        sel = self.stack.curselection()
        return sel[0] if sel else None

    def _line_add(self):
        text = self.line_var.get().rstrip()
        if not text.strip():
            return
        i = self._line_sel()
        at = "end" if i is None else i + 1  # insert below the selection
        self.stack.insert(at, text)
        self._line_select(self.stack.size() - 1 if at == "end" else at)
        self.line_var.set("")
        self._update_preview()

    def _line_update(self):
        i = self._line_sel()
        if i is None or not self.line_var.get().strip():
            return
        self.stack.delete(i)
        self.stack.insert(i, self.line_var.get().rstrip())
        self._line_select(i)
        self._update_preview()

    def _line_delete(self):
        i = self._line_sel()
        if i is None:
            return
        self.stack.delete(i)
        self.line_var.set("")
        if self.stack.size():
            self._line_select(min(i, self.stack.size() - 1))
        self._update_preview()

    def _line_move(self, step):
        i = self._line_sel()
        if i is None or not 0 <= i + step < self.stack.size():
            return
        text = self.stack.get(i)
        self.stack.delete(i)
        self.stack.insert(i + step, text)
        self._line_select(i + step)
        self._update_preview()

    def _line_select(self, i):
        self.stack.selection_clear(0, "end")
        self.stack.selection_set(i)
        self.stack.activate(i)
        self.stack.see(i)

    def _line_pick(self, _event=None):
        i = self._line_sel()
        if i is not None:
            self.line_var.set(self.stack.get(i))

    def _show_kind(self):
        for p in (self.key_panel, self.insert_panel, self.custom_panel):
            p.pack_forget()
        {"key": self.key_panel, "insert": self.insert_panel,
         "custom": self.custom_panel}[self.kind.get()].pack(fill="x")
        self._update_preview()

    # -- key building --------------------------------------------------------
    def _token(self):
        key = self.key_var.get().strip()
        if not key:
            return ""
        return "-".join([m for m in MODIFIERS if self.mod_vars[m].get()] + [key])

    def _add_token(self):
        tok = self._token()
        if tok:
            cur = self.chain.get().strip()
            self.chain.set(f"{cur} {tok}".strip())

    def _start_capture(self):
        self.capturing = True
        self.capture_btn.configure(text="Press keys...")
        self.focus_force()

    def _on_key(self, event):
        if not self.capturing:
            return None
        got = talon_key_from_event(event)
        if got is None:
            return "break"
        mods, key = got
        for m in MODIFIERS:
            self.mod_vars[m].set(m in mods)
        self.key_var.set(key)
        self._add_token()
        self.capturing = False
        self.capture_btn.configure(text="Capture keypress")
        return "break"

    # -- result --------------------------------------------------------------
    def _value(self):
        kind = self.kind.get()
        if kind == "key":
            return self.chain.get().strip()
        if kind == "insert":
            return self.insert.get()
        return "\n".join(self.stack.get(0, "end"))

    def _join_phrase(self):
        self.phrase.set(" | ".join(s for s in (v.get().strip() for v in self.phrase_lines) if s))

    def _update_preview(self):
        value = self._value()
        probe = Cmd("")
        probe.set(self.phrase.get().strip(), self.kind.get(), value)
        text = "\n".join(probe.render()) if (value or self.phrase.get()) else ""
        self.preview.configure(text=text)

    def _ok(self):
        phrase, kind, value = self.phrase.get().strip(), self.kind.get(), self._value()
        if not phrase:
            messagebox.showwarning("Missing phrase", "Enter the voice phrase.", parent=self)
            return
        if not value.strip():
            messagebox.showwarning("Missing action", "Enter the keys, text or script.", parent=self)
            return
        mine = Cmd(phrase).alternates()
        clash = sorted({a for c in self.doc.all_cmds() if c is not self.cmd
                        for a in (c.alternates() & mine)})
        if clash and not messagebox.askyesno(
                "Duplicate phrase",
                f"Already used in this program: {', '.join(clash)}\n\nSave anyway?", parent=self):
            return
        self.result = (phrase, kind, value)
        self.destroy()


def list_windows():
    """[(exe name, window title)] for visible top-level windows (Windows only)."""
    import ctypes
    from ctypes import wintypes

    user32, kernel32 = ctypes.windll.user32, ctypes.windll.kernel32
    dwmapi = ctypes.windll.dwmapi
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    kernel32.CloseHandle.argtypes = (wintypes.HANDLE,)
    kernel32.QueryFullProcessImageNameW.argtypes = (
        wintypes.HANDLE, wintypes.DWORD, wintypes.LPWSTR, ctypes.POINTER(wintypes.DWORD))
    user32.GetWindowTextW.argtypes = (wintypes.HWND, wintypes.LPWSTR, ctypes.c_int)
    user32.IsWindowVisible.argtypes = (wintypes.HWND,)
    user32.GetWindowThreadProcessId.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.DWORD))

    found = set()

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def visit(hwnd, _lparam):
        if not user32.IsWindowVisible(hwnd):
            return True
        buf = ctypes.create_unicode_buffer(512)
        user32.GetWindowTextW(hwnd, buf, 512)
        title = buf.value.strip()
        cloaked = ctypes.c_int(0)  # hidden UWP shells report visible but cloaked
        dwmapi.DwmGetWindowAttribute(hwnd, 14, ctypes.byref(cloaked), ctypes.sizeof(cloaked))
        if not title or cloaked.value:
            return True
        pid = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        handle = kernel32.OpenProcess(0x1000, False, pid.value)  # QUERY_LIMITED_INFORMATION
        if not handle:
            return True
        try:
            path = ctypes.create_unicode_buffer(1024)
            size = wintypes.DWORD(1024)
            if kernel32.QueryFullProcessImageNameW(handle, 0, path, ctypes.byref(size)):
                found.add((os.path.basename(path.value), title))
        finally:
            kernel32.CloseHandle(handle)
        return True

    user32.EnumWindows(visit, 0)
    return sorted(found, key=lambda t: (t[0].lower(), t[1].lower()))


class WindowPicker(tk.Toplevel):
    """Lists open windows; result is (exe, title) or None."""

    def __init__(self, parent):
        super().__init__(parent)
        self.title("Pick a window")
        self.geometry("720x460")
        self.transient(parent)
        self.result = None
        self.windows = []
        self.filter = tk.StringVar()
        self.use_title = tk.BooleanVar(value=False)

        top = ttk.Frame(self, padding=8)
        top.pack(fill="both", expand=True)
        bar = ttk.Frame(top)
        bar.pack(fill="x")
        ttk.Label(bar, text="Filter").pack(side="left")
        entry = ttk.Entry(bar, textvariable=self.filter)
        entry.pack(side="left", fill="x", expand=True, padx=6)
        ttk.Button(bar, text="Refresh", command=self._refresh).pack(side="left")

        cols = ttk.Frame(top)
        cols.pack(fill="both", expand=True, pady=6)
        self.tree = ttk.Treeview(cols, columns=("exe", "title"), show="headings",
                                 selectmode="browse")
        self.tree.heading("exe", text="Process")
        self.tree.heading("title", text="Window title")
        self.tree.column("exe", width=180)
        self.tree.column("title", width=480)
        sb = ttk.Scrollbar(cols, command=self.tree.yview)
        self.tree.configure(yscrollcommand=sb.set)
        self.tree.pack(side="left", fill="both", expand=True)
        sb.pack(side="right", fill="y")

        foot = ttk.Frame(top)
        foot.pack(fill="x")
        ttk.Checkbutton(foot, text="Also fill window title", variable=self.use_title).pack(
            side="left")
        ttk.Button(foot, text="Cancel", command=self.destroy).pack(side="right")
        ttk.Button(foot, text="Select", command=self._ok).pack(side="right", padx=4)

        self.filter.trace_add("write", lambda *_: self._fill())
        self.tree.bind("<Double-1>", lambda _e: self._ok())
        self.bind("<Return>", lambda _e: self._ok())
        self.bind("<Escape>", lambda _e: self.destroy())
        self._refresh()
        entry.focus_set()
        self.grab_set()

    def _refresh(self):
        try:
            self.windows = list_windows()
        except Exception as e:  # non-Windows or API failure
            messagebox.showerror("Can't list windows", str(e), parent=self)
            self.windows = []
        self._fill()

    def _fill(self):
        self.tree.delete(*self.tree.get_children())
        needle = self.filter.get().strip().lower()
        for i, (exe, title) in enumerate(self.windows):
            if needle in exe.lower() or needle in title.lower():
                self.tree.insert("", "end", iid=str(i), values=(exe, title))

    def _ok(self):
        sel = self.tree.selection()
        if not sel:
            return
        exe, title = self.windows[int(sel[0])]
        self.result = (exe, title if self.use_title.get() else "")
        self.destroy()


class NewProgramDialog(simpledialog.Dialog):
    def body(self, master):
        self.title("New program")
        self.vars = {k: tk.StringVar() for k in ("name", "exe", "title")}
        rows = (("name", "Name (file)", "e.g. Chrome"),
                ("exe", "Executable", "e.g. chrome.exe"),
                ("title", "Window title (optional)", "regex such as /Maple Flow/"))
        for r, (key, label, hint) in enumerate(rows):
            ttk.Label(master, text=label).grid(row=r, column=0, sticky="w", padx=4, pady=4)
            ttk.Entry(master, textvariable=self.vars[key], width=30).grid(row=r, column=1, padx=4)
            ttk.Label(master, text=hint, foreground="gray40").grid(row=r, column=2, sticky="w")
        ttk.Button(master, text="Pick window...", command=self._pick).grid(row=1, column=3, padx=4)
        return master

    def _pick(self):
        dlg = WindowPicker(self)
        self.wait_window(dlg)
        if dlg.result:
            exe, title = dlg.result
            self.vars["exe"].set(exe)
            if title:
                self.vars["title"].set(title)
            if not self.vars["name"].get().strip():
                self.vars["name"].set(os.path.splitext(exe)[0].capitalize())

    def validate(self):
        name = self.vars["name"].get().strip()
        if not name or not self.vars["exe"].get().strip():
            messagebox.showwarning("Missing field", "Name and executable are required.", parent=self)
            return False
        if re.search(r'[\\/:*?"<>|]', name):
            messagebox.showwarning("Invalid name", "Name can't contain \\ / : * ? \" < > |", parent=self)
            return False
        return True

    def apply(self):
        self.result = tuple(self.vars[k].get().strip() for k in ("name", "exe", "title"))


# --------------------------------------------------------------------------
# Main window
# --------------------------------------------------------------------------
def undoable(fn):
    """Snapshot the current program before `fn`; drop it again if `fn` changed nothing."""
    @functools.wraps(fn)
    def wrapper(self, *args, **kwargs):
        snap = self._snapshot()
        before = snap and snap[0].render()
        result = fn(self, *args, **kwargs)
        if snap and self.doc is snap[0] and self.doc.render() == before:
            return result
        if snap:
            self.undo_stack.append(snap)
            del self.undo_stack[:-100]
            self._update_undo_btn()
        return result
    return wrapper


class App(tk.Tk):
    def report_callback_exception(self, exc, val, tb):
        import traceback
        messagebox.showerror("Error", "".join(traceback.format_exception(exc, val, tb)))

    def __init__(self):
        super().__init__()
        self.title("Talon commands")
        self.geometry("1500x700")
        self.docs = find_docs()
        self.doc = None
        self.section = None
        self.undo_stack = []
        self.exe_var, self.title_var = tk.StringVar(), tk.StringVar()
        self._build()
        self.refresh_programs()
        if self.docs:
            self.prog_list.selection_set(0)
            self._select_program()
        self.protocol("WM_DELETE_WINDOW", self._close)

    def _build(self):
        panes = ttk.PanedWindow(self, orient="horizontal")
        panes.pack(fill="both", expand=True, padx=6, pady=6)

        left = ttk.LabelFrame(panes, text="Program", padding=4)
        self.prog_list = tk.Listbox(left, exportselection=False, width=22)
        self.prog_list.pack(fill="both", expand=True)
        self.prog_list.bind("<<ListboxSelect>>", lambda _e: self._select_program())
        ttk.Button(left, text="New program...", command=self._new_program).pack(fill="x", pady=(4, 0))
        panes.add(left, weight=0)

        mid = ttk.LabelFrame(panes, text="Section", padding=4)
        self.sec_list = tk.Listbox(mid, exportselection=False, width=22)
        self.sec_list.pack(fill="both", expand=True)
        self.sec_list.bind("<<ListboxSelect>>", lambda _e: self._select_section())
        row = ttk.Frame(mid)
        row.pack(fill="x", pady=(4, 0))
        for text, fn in (("Add", self._add_section), ("Rename", self._rename_section),
                         ("Delete", self._delete_section)):
            ttk.Button(row, text=text, command=fn, width=7).pack(side="left", expand=True, fill="x")
        panes.add(mid, weight=0)

        right = ttk.Frame(panes)
        target = ttk.LabelFrame(right, text="Target (applies to this whole file)", padding=6)
        target.pack(fill="x")
        ttk.Label(target, text="app.exe").grid(row=0, column=0, sticky="w")
        ttk.Entry(target, textvariable=self.exe_var, width=24).grid(row=0, column=1, padx=6)
        ttk.Button(target, text="Pick window...", command=self._pick_window).grid(row=0, column=2)
        ttk.Label(target, text="window title").grid(row=0, column=3, sticky="w", padx=(10, 0))
        ttk.Entry(target, textvariable=self.title_var, width=24).grid(row=0, column=4, padx=6)
        ttk.Button(target, text="Apply", command=self._apply_target).grid(row=0, column=5)
        ttk.Label(target, text="Leave both empty for global commands.",
                  foreground="gray40").grid(row=1, column=0, columnspan=6, sticky="w", pady=(4, 0))

        bar = ttk.Frame(right)
        bar.pack(fill="x", pady=6)
        for text, fn in (("Add", self._add_cmd), ("Edit", self._edit_cmd),
                         ("Duplicate", self._dup_cmd), ("Delete", self._del_cmd),
                         ("Move up", lambda: self._move(-1)), ("Move down", lambda: self._move(1))):
            ttk.Button(bar, text=text, command=fn).pack(side="left", padx=(0, 4))
        self.undo_btn = ttk.Button(bar, text="Undo", command=self._undo, state="disabled")
        self.undo_btn.pack(side="left", padx=(12, 0))
        self.bind("<Control-z>", self._undo_key)

        cols = ttk.Frame(right)
        cols.pack(fill="both", expand=True)
        self.tree = ttk.Treeview(cols, columns=("phrase", "type", "action"), show="headings",
                                 selectmode="browse")
        for col, text, width in (("phrase", "Voice phrase(s)", 260), ("type", "Type", 70),
                                 ("action", "Action", 340)):
            self.tree.heading(col, text=text)
            self.tree.column(col, width=width)
        sb = ttk.Scrollbar(cols, command=self.tree.yview)
        self.tree.configure(yscrollcommand=sb.set)
        self.tree.pack(side="left", fill="both", expand=True)
        sb.pack(side="right", fill="y")
        self.tree.bind("<Double-1>", lambda _e: self._edit_cmd())
        self.tree.bind("<Delete>", lambda _e: self._del_cmd())

        foot = ttk.Frame(right)
        foot.pack(fill="x", pady=(6, 0))
        ttk.Button(foot, text="Save", command=self._save).pack(side="left")
        ttk.Button(foot, text="Save all", command=self._save_all).pack(side="left", padx=4)
        ttk.Button(foot, text="Deploy to Talon", command=self._deploy).pack(side="left")
        self.status = ttk.Label(foot, foreground="gray30")
        self.status.pack(side="right")
        panes.add(right, weight=1)

        pv = ttk.LabelFrame(panes, text=".talon file preview", padding=4)
        self.preview = tk.Text(pv, width=48, font=("Consolas", 9), state="disabled", wrap="none")
        pv_y = ttk.Scrollbar(pv, command=self.preview.yview)
        pv_x = ttk.Scrollbar(pv, orient="horizontal", command=self.preview.xview)
        self.preview.configure(yscrollcommand=pv_y.set, xscrollcommand=pv_x.set)
        pv_x.pack(side="bottom", fill="x")
        pv_y.pack(side="right", fill="y")
        self.preview.pack(side="left", fill="both", expand=True)
        panes.add(pv, weight=1)

    # -- refresh helpers -----------------------------------------------------
    def refresh_programs(self):
        sel = self.docs.index(self.doc) if self.doc in self.docs else None
        self.prog_list.delete(0, "end")
        for d in self.docs:
            exe = d.get_rule("exe")
            self.prog_list.insert("end", f"{'* ' if d.dirty else ''}{d.name}"
                                  + ("" if exe else "  (global)"))
        if sel is not None:
            self.prog_list.selection_set(sel)
        dirty = sum(d.dirty for d in self.docs)
        self.title("Talon commands" + (f" - {dirty} unsaved" if dirty else ""))

    def _select_program(self):
        sel = self.prog_list.curselection()
        if not sel:
            return
        self.doc = self.docs[sel[0]]
        self.exe_var.set(self.doc.get_rule("exe"))
        self.title_var.set(self.doc.get_rule("title"))
        self.sec_list.delete(0, "end")
        shown = [s for s in self.doc.sections if s.title_line is not None or s.cmds()]
        self.sec_names = shown
        for s in shown:
            self.sec_list.insert("end", s.name)
        self.section = shown[0] if shown else None
        if shown:
            self.sec_list.selection_set(0)
        self.refresh_commands()

    def _select_section(self):
        sel = self.sec_list.curselection()
        if sel:
            self.section = self.sec_names[sel[0]]
            self.refresh_commands()

    def refresh_commands(self, select=None):
        self.tree.delete(*self.tree.get_children())
        if self.section:
            for i, n in enumerate(self.section.nodes):
                if isinstance(n, Cmd):
                    action = n.value.split("\n")[0] + (" ..." if "\n" in n.value else "")
                    self.tree.insert("", "end", iid=str(i), values=(n.phrase, n.kind, action))
        if select is not None and self.tree.exists(str(select)):
            self.tree.selection_set(str(select))
            self.tree.see(str(select))
        self.preview.configure(state="normal")
        self.preview.delete("1.0", "end")
        if self.doc:
            self.preview.insert("1.0", self.doc.render().replace("\r\n", "\n"))
        self.preview.configure(state="disabled")
        self.refresh_programs()

    def _selected(self):
        sel = self.tree.selection()
        if not sel:
            return None, None
        i = int(sel[0])
        return i, self.section.nodes[i]

    # -- undo ----------------------------------------------------------------
    def _snapshot(self):
        d = self.doc
        if not d:
            return None
        sec = d.sections.index(self.section) if self.section in d.sections else 0
        return (d, copy.deepcopy(d.header), copy.deepcopy(d.sections), d.dirty, sec)

    def _update_undo_btn(self):
        self.undo_btn.configure(state="normal" if self.undo_stack else "disabled")

    def _undo_key(self, event):
        if event.widget.winfo_class() in ("Entry", "TEntry", "Text", "TCombobox"):
            return None
        self._undo()
        return "break"

    def _undo(self):
        if not self.undo_stack:
            return
        doc, header, sections, dirty, sec = self.undo_stack.pop()
        doc.header, doc.sections, doc.dirty = header, sections, dirty
        self.doc = doc
        self.refresh_programs()
        self._select_program()
        self._reselect_section(doc.sections[sec] if sec < len(doc.sections) else None)
        self._update_undo_btn()

    # -- commands ------------------------------------------------------------
    @undoable
    def _add_cmd(self):
        if not self.section:
            messagebox.showinfo("No section", "Add a section first.")
            return
        dlg = CmdDialog(self, self.doc)
        self.wait_window(dlg)
        if dlg.result:
            cmd = Cmd("")
            cmd.set(*dlg.result)
            self.doc.add_cmd(self.section, cmd)
            self.refresh_commands(select=self.section.nodes.index(cmd))

    @undoable
    def _edit_cmd(self):
        i, cmd = self._selected()
        if cmd is None:
            return
        dlg = CmdDialog(self, self.doc, cmd)
        self.wait_window(dlg)
        if dlg.result:
            cmd.set(*dlg.result)
            self.doc.dirty = True
            self.refresh_commands(select=i)

    @undoable
    def _dup_cmd(self):
        i, cmd = self._selected()
        if cmd is None:
            return
        copy = Cmd(cmd.phrase, cmd.inline, list(cmd.body), None)
        self.section.nodes.insert(i + 1, copy)
        self.doc.dirty = True
        self.refresh_commands(select=i + 1)
        self._edit_cmd()

    @undoable
    def _del_cmd(self):
        i, cmd = self._selected()
        if cmd is None:
            return
        if messagebox.askyesno("Delete", f"Delete '{cmd.phrase}'?"):
            del self.section.nodes[i]
            self.doc.dirty = True
            self.refresh_commands()

    @undoable
    def _move(self, step):
        i, cmd = self._selected()
        if cmd is None:
            return
        idx = [k for k, n in enumerate(self.section.nodes) if isinstance(n, Cmd)]
        pos = idx.index(i) + step
        if 0 <= pos < len(idx):
            j = idx[pos]
            nodes = self.section.nodes
            nodes[i], nodes[j] = nodes[j], nodes[i]
            self.doc.dirty = True
            self.refresh_commands(select=j)

    # -- sections ------------------------------------------------------------
    def _reselect_section(self, section):
        self._select_program()
        if section in self.sec_names:
            k = self.sec_names.index(section)
            self.sec_list.selection_clear(0, "end")
            self.sec_list.selection_set(k)
            self._select_section()

    @undoable
    def _add_section(self):
        name = simpledialog.askstring("New section", "Section name:", parent=self)
        if name and name.strip():
            self._reselect_section(self.doc.add_section(name.strip()))

    @undoable
    def _rename_section(self):
        s = self.section
        if not s or s.title_line is None:
            return
        name = simpledialog.askstring("Rename section", "Section name:", initialvalue=s.name,
                                      parent=self)
        if name and name.strip():
            s.title_line = f"### {name.strip()}"
            self.doc.dirty = True
            self._reselect_section(s)

    @undoable
    def _delete_section(self):
        s = self.section
        if not s or s.title_line is None:
            return
        n = len(s.cmds())
        if messagebox.askyesno("Delete section", f"Delete '{s.name}' and its {n} command(s)?"):
            self.doc.sections.remove(s)
            self.doc.dirty = True
            self._select_program()

    # -- program / file ------------------------------------------------------
    @undoable
    def _apply_target(self):
        if not self.doc:
            return
        self.doc.set_rule("exe", self.exe_var.get())
        self.doc.set_rule("title", self.title_var.get())
        self.refresh_commands()

    def _pick_window(self):
        if not self.doc:
            return
        dlg = WindowPicker(self)
        self.wait_window(dlg)
        if dlg.result:
            exe, title = dlg.result
            self.exe_var.set(exe)
            if title:
                self.title_var.set(title)
            self._apply_target()

    def _new_program(self):
        dlg = NewProgramDialog(self)
        if not dlg.result:
            return
        name, exe, title = dlg.result
        path = DATA_DIR / f"{name.lower().replace(' ', '_')}.talon"
        if path.exists():
            messagebox.showerror("Exists", f"{path} already exists.")
            return
        doc = Doc.new(path, exe, title)
        sec = doc.add_section("general")
        doc.save()
        self.docs.append(doc)
        self.docs.sort(key=lambda d: d.name.lower())
        self.doc = doc
        self.refresh_programs()
        self._select_program()
        self._reselect_section(sec)

    def _save(self):
        if self.doc:
            self.doc.save()
            self.status.configure(text=f"Saved {self.doc.path.relative_to(ROOT)}")
            self.refresh_programs()

    def _save_all(self):
        n = 0
        for d in self.docs:
            if d.dirty:
                d.save()
                n += 1
        self.status.configure(text=f"Saved {n} file(s)")
        self.refresh_programs()

    def _deploy(self):
        if any(d.dirty for d in self.docs):
            if not messagebox.askyesno("Unsaved changes", "Save all changes before deploying?"):
                return
            self._save_all()
        if not messagebox.askyesno("Deploy", f"Copy all .talon files to\n{DEPLOY_DEST}\n\nContinue?"):
            return
        jobs = [["robocopy", str(DATA_DIR), str(DEPLOY_DEST), "*.talon", "/R:2", "/W:2", "/NP"]]
        if TOAST_DIR.is_dir():
            jobs.append(["robocopy", str(TOAST_DIR), str(TOAST_DEST), "*.py", "*.talon", "/R:2", "/W:2", "/NP"])
        for cmd in jobs:
            try:
                r = subprocess.run(cmd, capture_output=True, text=True,
                                   creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            except OSError as e:
                messagebox.showerror("Deploy failed", str(e))
                return
            if r.returncode >= 8:  # robocopy: 0-7 are success codes
                messagebox.showerror("Deploy failed", (r.stdout + r.stderr)[-1500:])
                return
        self.status.configure(text="Deployed to Talon (it reloads files automatically)")

    def _close(self):
        if any(d.dirty for d in self.docs):
            ans = messagebox.askyesnocancel("Unsaved changes", "Save changes before closing?")
            if ans is None:
                return
            if ans:
                self._save_all()
        self.destroy()


def selftest():
    bad = 0
    for d in find_docs():
        ok = d.render_bytes() == d.path.read_bytes()
        bad += not ok
        print(f"{'ok  ' if ok else 'FAIL'} {d.path.relative_to(ROOT)}  "
              f"({len(d.all_cmds())} commands, app.exe={d.get_rule('exe') or '-'})")
    return 1 if bad else 0


if __name__ == "__main__":
    if "--selftest" in sys.argv:
        sys.exit(selftest())
    App().mainloop()
