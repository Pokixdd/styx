#!/usr/bin/env python3
"""Rendert jeden Sound aus sounds.lua in 8 Richtungen nach sounds/3d/<name>_<n>.ogg.

n = 1..8 -> (n-1) * 45 Grad gegen den Uhrzeigersinn von vorne (1 vorne, 3 links, 5 hinten, 7 rechts),
passend zu pick_variant() in Soundboard.lua. Braucht ffmpeg und oggenc (vorbis-tools).

  python3 tools/make_3d_sounds.py            fehlende/veraltete Varianten rendern
  python3 tools/make_3d_sounds.py --force    alle neu rendern
  python3 tools/make_3d_sounds.py a.ogg ...  nur diese Sounds
"""
import math
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ADDON = Path(__file__).resolve().parent.parent
SOUNDS = ADDON / "sounds"
OUT = SOUNDS / "3d"
DIRECTIONS = 8
RATE = 32000
WIDTH = 0.6
ITD_SECONDS = 0.0006
REAR_CUT_DB = 10
REAR_SHELF_HZ = 3000
QUALITY = "1"
MONO = f"aresample={RATE},aformat=channel_layouts=stereo,pan=mono|c0=0.5*c0+0.5*c1"
ANGLES = [2 * math.pi * i / DIRECTIONS for i in range(DIRECTIONS)]


def gains(angle):
    t = math.pi / 4 * (1 - WIDTH * math.sin(angle))
    return math.sqrt(2) * math.cos(t), math.sqrt(2) * math.sin(t)


def sound_files():
    text = (SOUNDS / "sounds.lua").read_text(encoding="utf-8")
    return sorted(set(re.findall(r'sounds(?:\\\\|/)([^"\\/]+\.ogg)"', text)))


def chain(angle):
    gl, gr = gains(angle)
    lateral = math.sin(angle)
    delay = round(abs(lateral) * ITD_SECONDS * RATE)
    left_delay, right_delay = (0, delay) if lateral > 0 else (delay, 0)
    parts = [MONO, f"pan=stereo|c0={gl:.4f}*c0|c1={gr:.4f}*c0",
             f"adelay=delays={left_delay}S|{right_delay}S:all=0"]
    rear = -math.cos(angle)
    if rear > 0.01:
        parts.append(f"treble=g={-REAR_CUT_DB * rear:.1f}:f={REAR_SHELF_HZ}")
    parts.append("asetpts=N/SR/TB")
    return ",".join(parts)


def render(src, angle, dest):
    decode = subprocess.Popen(
        ["ffmpeg", "-nostdin", "-loglevel", "error", "-i", str(src), "-af", chain(angle), "-map_metadata", "-1",
         "-fflags", "+bitexact", "-f", "wav", "-c:a", "pcm_f32le", "-"], stdout=subprocess.PIPE)
    encode = subprocess.Popen(["oggenc", "-Q", "-q", QUALITY, "-o", str(dest), "-"], stdin=decode.stdout)
    decode.stdout.close()
    if encode.wait() or decode.wait():
        dest.unlink(missing_ok=True)
        raise RuntimeError(f"{dest.name} fehlgeschlagen")


def process(name, force):
    src = SOUNDS / name
    targets = [OUT / f"{src.stem}_{n}.ogg" for n in range(1, DIRECTIONS + 1)]
    newest = max(src.stat().st_mtime, Path(__file__).stat().st_mtime)
    if not force and all(t.exists() and t.stat().st_mtime >= newest for t in targets):
        return 0
    for angle, dest in zip(ANGLES, targets):
        render(src, angle, dest)
    return 1


def main():
    force = "--force" in sys.argv
    only = {a for a in sys.argv[1:] if not a.startswith("--")}
    names = [n for n in sound_files() if not only or n in only]
    missing = [n for n in names if not (SOUNDS / n).exists()]
    if missing or not names:
        sys.exit("Keine Sounds gefunden" if not names else "Fehlen in sounds/: " + ", ".join(missing))
    OUT.mkdir(exist_ok=True)
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        rendered = sum(pool.map(lambda n: process(n, force), names))
    expected = {f"{Path(n).stem}_{i}.ogg" for n in sound_files() for i in range(1, DIRECTIONS + 1)}
    files = list(OUT.glob("*.ogg"))
    stale = sorted(f.name for f in files if f.name not in expected)
    size = sum(f.stat().st_size for f in files)
    print(f"{rendered} Sounds neu gerendert, {len(files)} Dateien, {size / 1e6:.1f} MB in sounds/3d")
    if stale:
        print("Ohne Sound in sounds.lua (loeschen?): " + ", ".join(stale))


if __name__ == "__main__":
    main()
