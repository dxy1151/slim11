"""qmp.py -- drive a QEMU guest over QMP: screenshot, OCR, type text.

Why this exists: when you iterate on a Windows image you spend all your time in
the installer. VNC is fine for a human, but you want to assert things in a loop
("did the partition page come up?", "is Setup still at 0%?"). QMP gives you the
framebuffer and the keyboard without a GUI toolkit.

Typing over QMP is scancode-level, so the *guest* input method still applies:
on a Chinese Windows an English sentence typed this way can be swallowed by the
IME and turned into pinyin candidates. `Ctrl+Space` disables the IME; the helper
below does that and probes with a throwaway token until Latin text really lands.

Usage:
    python3 qmp.py shot                    # screenshot -> PNG, print OCR text
    printf 'dir\\r\\n' | python3 qmp.py type
    python3 qmp.py key ctrl+space          # send a chord

Requires: qemu with -qmp unix:... and, for OCR, tesseract (see bootstrap.sh ocr).
"""

import json
import os
import socket
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
QMP = os.environ.get('WINSLIM_QMP', os.path.join(HERE, 'qmp.sock'))
PREFIX = os.environ.get('WINSLIM_PREFIX', os.path.join(ROOT, 'tools'))
PPM = os.path.join(HERE, '_shot.ppm')
PNG = os.path.join(HERE, '_shot.png')

SPECIAL = {
    ':': [('', 'semicolon')], ';': [('', 'semicolon')],
    '\\': [('', 'backslash')], '/': [('', 'slash')],
    ' ': [('', 'spc')], '.': [('', 'dot')], ',': [('', 'comma')],
    '-': [('', 'minus')], '=': [('', 'equal')], '_': [('shift', 'minus')],
    '(': [('shift', '9')], ')': [('shift', '0')], '*': [('shift', '8')],
    '&': [('shift', '7')], '^': [('shift', '6')], '%': [('shift', '5')],
    '$': [('shift', '4')], '#': [('shift', '3')], '@': [('shift', '2')],
    '!': [('shift', '1')], '+': [('shift', 'equal')], '~': [('shift', 'graveaccent')],
    '"': [('shift', 'apostrophe')], "'": [('', 'apostrophe')],
    '<': [('shift', 'comma')], '>': [('shift', 'dot')],
    '[': [('', 'bracketleft')], ']': [('', 'bracketright')],
    '{': [('shift', 'bracketleft')], '}': [('shift', 'bracketright')],
    '|': [('shift', 'backslash')], '`': [('', 'graveaccent')],
    '?': [('shift', 'slash')], '\\': [('', 'backslash')],
}

CHORDS = {
    'ctrl+space': ['ctrl', 'spc'],
    'ctrl+c': ['ctrl', 'c'],
    'alt+f4': ['alt', 'f4'],
    'alt+y': ['alt', 'y'],
    'win+r': ['meta_l', 'r'],
    'win+x': ['meta_l', 'x'],
    'win+e': ['meta_l', 'e'],
}


# QEMU qcodes have no entry for ':' etc. -- they are Shift+<key>. Without this
# map `type("D:\\x")` silently sends 'D;\x' and every path is wrong.
COMPOSE = {
    ':': ('shift', 'semicolon'), ';': (None, 'semicolon'),
    '"': ('shift', 'apostrophe'), "'": (None, 'apostrophe'),
    '@': ('shift', '2'), '!': ('shift', '1'), '#': ('shift', '3'),
    '$': ('shift', '4'), '%': ('shift', '5'), '^': ('shift', '6'),
    '&': ('shift', '7'), '*': ('shift', '8'), '(': ('shift', '9'),
    ')': ('shift', '0'), '_': ('shift', 'minus'), '-': (None, 'minus'),
    '+': ('shift', 'equal'), '=': (None, 'equal'),
    '{': ('shift', 'bracket_left'), '}': ('shift', 'bracket_right'),
    '[': (None, 'bracket_left'), ']': (None, 'bracket_right'),
    '|': ('shift', 'backslash'), '\\': (None, 'backslash'),
    '/': (None, 'slash'), '?': ('shift', 'slash'),
    '.': (None, 'dot'), ',': (None, 'comma'),
    '<': ('shift', 'comma'), '>': ('shift', 'dot'),
    '~': ('shift', 'grave_accent'), '`': (None, 'grave_accent'),
    ' ': (None, 'spc'), '\t': (None, 'tab'), '\n': (None, 'ret'),
}


def scancodes(ch):
    if ch in COMPOSE:
        mod, code = COMPOSE[ch]
        out = []
        if mod:
            out.append({'type': 'qcode', 'data': mod})
        out.append({'type': 'qcode', 'data': code})
        return out
    if ch in SPECIAL:
        out = []
        for mod, code in SPECIAL[ch]:
            if mod:
                out.append({'type': 'qcode', 'data': mod})
            out.append({'type': 'qcode', 'data': code})
        return out
    if ch.isupper():
        return [{'type': 'qcode', 'data': 'shift'},
                {'type': 'qcode', 'data': ch.lower()}]
    return [{'type': 'qcode', 'data': ch}]


class QMPClient:
    def __init__(self, path=QMP, timeout=120):
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(timeout)
        s.connect(path)
        self.f = s.makefile('rwb')
        self.f.readline()
        self.cmd({'execute': 'qmp_capabilities'})

    def cmd(self, obj):
        self.f.write((json.dumps(obj) + '\n').encode())
        self.f.flush()
        while True:
            line = self.f.readline()
            if not line:
                return None
            msg = json.loads(line)
            if 'return' in msg or 'error' in msg:
                return msg

    def key(self, codes):
        self.cmd({'execute': 'send-key', 'arguments': {'keys': codes}})

    def chord(self, name):
        self.key([{'type': 'qcode', 'data': c} for c in CHORDS[name]])

    def type(self, text, delay=0.06):
        for ch in text:
            self.key(scancodes(ch))
            time.sleep(delay)

    def enter(self, wait=2.0):
        self.key([{'type': 'qcode', 'data': 'ret'}])
        time.sleep(wait)

    def line(self, text, wait=3.0, delay=0.06):
        self.type(text, delay)
        self.enter(wait)

    def shot(self):
        from PIL import Image
        self.cmd({'execute': 'screendump', 'arguments': {'filename': PPM}})
        Image.open(PPM).convert('RGB').save(PNG)
        return PNG


def ocr(path=PNG, lang='chi_sim+eng'):
    env = dict(os.environ)
    env.setdefault('LD_LIBRARY_PATH', os.path.join(PREFIX, 'usr/lib/x86_64-linux-gnu'))
    for cand in (os.path.join(PREFIX, 'usr/share/tesseract-ocr/5/tessdata'),
                 os.path.join(PREFIX, 'usr/share/tesseract-ocr/4.00/tessdata')):
        if os.path.isdir(cand):
            env.setdefault('TESSDATA_PREFIX', cand)
            break
    exe = os.path.join(PREFIX, 'usr/bin/tesseract')
    exe = exe if os.path.exists(exe) else 'tesseract'
    r = subprocess.run([exe, path, 'stdout', '-l', lang, '--psm', '6'],
                       capture_output=True, text=True, env=env)
    return '\n'.join(l for l in r.stdout.split('\n') if l.strip())


def ensure_latin_input(q, probe='zzq', tries=6):
    """Disable the guest IME and confirm typed Latin text actually appears."""
    for _ in range(tries):
        q.chord('ctrl+space')
        time.sleep(0.9)
        q.type(probe, 0.15)
        time.sleep(0.4)
        q.enter(1.5)
        if probe in ocr().lower():
            return True
    return False


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else 'shot'
    q = QMPClient()
    if mode == 'shot':
        q.shot()
        print(ocr())
    elif mode == 'key':
        q.chord(sys.argv[2])
        q.shot()
        print(ocr())
    elif mode == 'type':
        if not ensure_latin_input(q):
            print('warning: could not confirm Latin input; continuing', file=sys.stderr)
        for raw in sys.stdin.read().split('\n'):
            if raw.strip():
                q.line(raw)
        q.shot()
        print(ocr())
    else:
        print(__doc__)


if __name__ == '__main__':
    main()
