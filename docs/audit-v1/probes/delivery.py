"""Offline observations for the Arclight release audit. Requires Metal, Python 3 and ffprobe.
Run python3 docs/audit-v1/probes/delivery.py /absolute/path/to/arclight
All writes, including intentional destination collisions, use a fresh temporary directory.
"""
import json
import math
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import wave


def run(*args, data=None):
    return subprocess.run([cli, *args], cwd=root, env=env, input=data,
                          capture_output=True, text=True, timeout=60)


def show(label, *args):
    p = run(*args)
    note = (p.stdout + p.stderr).replace(str(root), ".").strip().splitlines()
    print(label, "exit", p.returncode, " | ".join(note[-3:]))
    return p


def tracks(movie):
    if not movie.exists():
        return "absent"
    r = subprocess.run(["ffprobe", "-v", "error", "-show_entries",
                        "stream=codec_name,duration,nb_frames", "-of", "json", movie],
                       capture_output=True, text=True, timeout=15)
    return json.loads(r.stdout)["streams"] if not r.returncode else "unreadable"


def fixture(label, order=("a",), project=None, scene=None):
    p = root / (label + ".arclight")
    (p / "assets").mkdir(parents=True)
    (p / "scenes").mkdir()
    record = dict(name=label, size=[320, 180], fps=30, scenes=order)
    record.update(project or {})
    (p / "project.json").write_text(json.dumps(record))
    for name in order:
        s = dict(id=name, duration=0.51, background="#114499", nodes=[])
        s.update(scene or {})
        (p / "scenes" / (name + ".json")).write_text(json.dumps(s))
    return p


def mcp_export(p):
    requests = [
        {"id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18",
         "capabilities": {}, "clientInfo": {"name": "audit", "version": "1"}}},
        {"method": "notifications/initialized"},
        {"id": 2, "method": "tools/call", "params": {"name": "export",
         "arguments": {"scenes": ["b"], "format": "mp4"}}},
    ]
    data = "".join(json.dumps(dict(r, jsonrpc="2.0")) + "\n" for r in requests)
    proc = run("mcp", "--project", p, data=data)
    result = next((x for x in map(json.loads, proc.stdout.splitlines()) if x.get("id") == 2), {})
    print("MCP b", result.get("result", {}).get("content", result), tracks(p / "exports/b.mp4"))


def probe():
    show("version", "--version")
    p = fixture("missing", scene={"audio": {"src": "voice.wav"}})
    show("missing voice", "check", p)
    show("missing voice", "export", p)
    print("missing voice movie", tracks(p / "exports/a.mp4"))

    q = fixture("campaign", ("a", "b"), {"soundtrack": [{"role": "music", "src": "bed.wav"}]})
    show("missing bed", "check", q)
    out = q / "exports/campaign.mp4"
    out.parent.mkdir()
    # Seed a real movie with different timing. A failed job must preserve the bytes.
    prior = fixture("prior", scene={"duration": 1, "background": "#aa3311"})
    show("prior master", "export", prior, "--join").check_returncode()
    shutil.copyfile(prior / "exports/prior.mp4", out)
    before = out.read_bytes()
    print("prior destination", tracks(out))
    show("failed replacement", "export", q, "--join")
    print("original preserved", out.exists() and out.read_bytes() == before,
          "destination now", tracks(out))
    with wave.open(str(q / "assets/bed.wav"), "wb") as audio:
        audio.setparams((1, 2, 48000, 0, "NONE", ""))
        audio.writeframes(b"".join(struct.pack("<h", int(4000 * math.sin(i * math.tau * 440 / 48000)))
                                   for i in range(96000)))
    show("CLI b", "export", q, "--scene", "b", "--out", root / "cli")
    print("CLI b", tracks(root / "cli/b.mp4"))
    mcp_export(q)
    show("joined control", "export", q, "--join", "--out", root / "master")
    print("joined", tracks(root / "master/campaign.mp4"))

    r = fixture("sequence", ("shot.v1", "shot.v2"))
    keep = r / "exports/shot_png/keep.txt"
    keep.parent.mkdir(parents=True)
    keep.write_text("unrelated")
    show("two dotted IDs", "export", r, "--format", "png")
    print("unrelated file preserved", keep.exists(), "PNG counts by ID",
          [len(list((r / "exports").rglob(name + "_*.png"))) for name in ["shot.v1", "shot.v2"]])

    s = fixture("partial", ("a", "b"))
    (s / "scenes/b.json").unlink()
    show("missing indexed scene", "check", s)
    show("short master", "export", s, "--join")
    print("short master", tracks(s / "exports/partial.mp4"))
    t = fixture("local", scene={"theme": {"sky": "#114499"}, "background": "$sky"})
    show("local token", "check", t)
    show("local token render", "render", t, "--out", root / "local.png")
    u = fixture("empty", ())
    show("empty batch", "export", u)
    long_title = "Starten Sie Ihre kostenlose Testversion noch heute"
    title = dict(type="text", id="cta", x=20, y=85, size=32, color="#ffffff",
                 font="Helvetica", text="Start")
    v = fixture("variant", project={"language": "de", "languages": {
        "de": {"text": {"Start": long_title}, "images": {}}}}, scene={"nodes": [title]})
    title["text"] = long_title
    w = fixture("literal", scene={"nodes": [title]})
    for source in (v, w):
        show(source.stem, "critique", source, "--strict")
        rendered = show(source.stem, "render", source, "--out", root / (source.stem + ".png"))
        rendered.check_returncode()
    print("variant and literal PNGs identical",
          (root / "variant.png").read_bytes() == (root / "literal.png").read_bytes())


if __name__ == "__main__":
    cli = Path(sys.argv[1]).resolve(strict=True)
    if not shutil.which("ffprobe"):
        sys.exit("ffprobe is required")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp).resolve()
        (root / "home").mkdir()
        (root / "presence").mkdir()
        env = dict(os.environ, CFFIXED_USER_HOME=str(root / "home"),
                   ARCLIGHT_PRESENCE_DIR=str(root / "presence"))
        probe()
