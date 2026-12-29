"""Generate original, royalty-free demo tracks and cover art for Lune Music.

Run from the project root: python tool/gen_demo_assets.py
Requires numpy, Pillow and ffmpeg on PATH.
"""
import math
import os
import subprocess
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "demo")
TMP = os.path.join(os.path.dirname(__file__), "_tmp")
os.makedirs(TMP, exist_ok=True)


def midi(n):
    return 440.0 * (2 ** ((n - 69) / 12))


def adsr(n, a=0.01, d=0.1, s=0.7, r=0.2):
    env = np.ones(n)
    an, dn, rn = int(a * SR), int(d * SR), int(r * SR)
    an, dn, rn = min(an, n), min(dn, max(0, n - an)), min(rn, n)
    if an:
        env[:an] = np.linspace(0, 1, an)
    if dn:
        env[an:an + dn] = np.linspace(1, s, dn)
    env[an + dn:] = s
    if rn:
        env[-rn:] *= np.linspace(1, 0, rn)
    return env


def pluck(freq, dur, bright=0.5):
    n = int(dur * SR)
    t = np.arange(n) / SR
    osc = np.sin(2 * np.pi * freq * t)
    osc += 0.35 * bright * np.sin(2 * np.pi * freq * 2 * t)
    osc += 0.18 * bright * np.sin(2 * np.pi * freq * 3 * t)
    env = np.exp(-t * (4.5 + 2 * (1 - bright)))
    env[:int(0.004 * SR)] *= np.linspace(0, 1, int(0.004 * SR))
    return osc * env


def pad(freqs, dur, detune=0.006):
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for f in freqs:
        for d in (-detune, 0, detune):
            out += np.sin(2 * np.pi * f * (1 + d) * t + np.random.rand() * 0.2)
            out += 0.25 * np.sin(2 * np.pi * f * 2 * (1 + d) * t)
    env = adsr(n, 0.9, 1.2, 0.8, 1.4)
    return out / (len(freqs) * 3) * env


def bass(freq, dur):
    n = int(dur * SR)
    t = np.arange(n) / SR
    sig = np.sin(2 * np.pi * freq * t) + 0.3 * np.sin(2 * np.pi * 2 * freq * t)
    env = adsr(n, 0.01, 0.18, 0.65, 0.08)
    return sig * env


def kick(dur=0.4, punch=1.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    freq = 48 + 90 * np.exp(-t * 28)
    phase = 2 * np.pi * np.cumsum(freq) / SR
    return np.sin(phase) * np.exp(-t * 10) * punch


def snare(dur=0.22, seed=1):
    n = int(dur * SR)
    rng = np.random.default_rng(seed)
    t = np.arange(n) / SR
    noise = rng.normal(0, 1, n)
    noise = np.convolve(noise, np.ones(6) / 6, mode="same")
    body = np.sin(2 * np.pi * 185 * t) * np.exp(-t * 24)
    return (noise * 0.5 + body * 0.5) * np.exp(-t * 17)


def hat(dur=0.07, seed=2, gain=0.25):
    n = int(dur * SR)
    rng = np.random.default_rng(seed)
    t = np.arange(n) / SR
    noise = rng.normal(0, 1, n)
    noise = np.diff(noise, prepend=0)
    noise = np.diff(noise, prepend=0)
    return noise * np.exp(-t * 55) * gain


def add(buf, sig, at, gain=1.0, pan=0.0):
    start = int(at * SR)
    end = min(len(buf), start + len(sig))
    if end <= start:
        return
    l = gain * (1 - max(0, pan)) ** 0.5
    r = gain * (1 + min(0, pan)) ** 0.5
    buf[start:end, 0] += sig[:end - start] * l
    buf[start:end, 1] += sig[:end - start] * r


def reverb(buf, mix=0.25, decay=0.42):
    out = buf.copy()
    for delay, gain in [(0.11, 0.5), (0.19, 0.38), (0.31, 0.28), (0.47, 0.2)]:
        d = int(delay * SR)
        echo = np.zeros_like(buf)
        echo[d:] = buf[:-d] * gain * decay
        out += echo * mix
    return out


def master(buf, fade=1.8, drive=1.15):
    buf = reverb(buf)
    peak = np.max(np.abs(buf)) + 1e-9
    buf = np.tanh(buf / peak * drive) / np.tanh(drive)
    buf *= 0.86
    f = int(fade * SR)
    buf[:f] *= np.linspace(0, 1, f)[:, None]
    buf[-f:] *= np.linspace(1, 0, f)[:, None]
    return buf


def write_wav(path, buf):
    data = np.clip(buf, -1, 1)
    pcm = (data * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def make_cover(name, palette, style, sub):
    size = 720
    img = Image.new("RGB", (size, size), palette[0])
    # vertical gradient
    top = np.array(palette[0], dtype=float)
    bottom = np.array(palette[1], dtype=float)
    grad = np.linspace(0, 1, size)[:, None, None]
    arr = (top[None, None, :] * (1 - grad) + bottom[None, None, :] * grad)
    arr = np.repeat(arr, size, axis=1)
    img = Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")
    overlay = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)
    if style == "sun":
        d.ellipse((170, 120, 550, 500), fill=palette[2] + (235,))
        for i in range(7):
            y = 370 + i * 24
            d.rectangle((0, y, size, y + 9), fill=palette[0] + (170,))
        d.ellipse((90, 520, 630, 820), fill=(15, 12, 30, 80))
        d.polygon([(0, 640), (220, 470), (430, 650), (600, 520), (720, 630), (720, 720), (0, 720)], fill=(24, 18, 44, 180))
    elif style == "bloom":
        for i, (cx, cy, r) in enumerate([(150, 170, 240), (560, 220, 210), (380, 520, 280), (640, 600, 150)]):
            d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=palette[2] + (110 if i % 2 == 0 else 70,))
        d.rounded_rectangle((90, 110, 630, 610), radius=180, outline=(255, 255, 255, 70), width=3)
    elif style == "rain":
        d.ellipse((140, 140, 580, 580), outline=palette[2] + (150,), width=3)
        for i in range(6):
            r = 70 + i * 42
            d.arc((360 - r, 360 - r, 360 + r, 360 + r), 200, 340, fill=palette[2] + (120,), width=3)
        for x, y, r in [(250, 250, 9), (420, 210, 6), (500, 330, 11), (330, 470, 7), (220, 410, 5)]:
            d.ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, 150))
        d.ellipse((0, 560, 720, 980), fill=palette[2] + (60,))
    else:  # arch / morning
        d.pieslice((160, 90, 560, 490), 180, 360, fill=palette[2] + (210,))
        d.rectangle((160, 290, 560, 610), fill=palette[2] + (210,))
        d.rectangle((342, 110, 378, 610), fill=palette[0] + (160,))
        d.rectangle((160, 330, 560, 360), fill=palette[0] + (160,))
        for i, x in enumerate([90, 630]):
            d.ellipse((x - 70, 360, x + 70, 620), fill=palette[2] + (120,))
    overlay = overlay.filter(ImageFilter.GaussianBlur(0.6))
    img = Image.alpha_composite(img, overlay).convert("RGB")
    d = ImageDraw.Draw(img)
    try:
        f_title = ImageFont.truetype("C:/Windows/Fonts/segoeuib.ttf", 58)
        f_small = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 25)
    except Exception:
        f_title = ImageFont.load_default()
        f_small = ImageFont.load_default()
    # footer typography
    d.rectangle((0, 590, size, size), fill=(12, 12, 16, 0))
    d.text((58, 606), name, font=f_title, fill=(255, 255, 255))
    d.text((61, 676), sub.upper(), font=f_small, fill=(255, 255, 255, 210))
    return img


def encode(name, wav_path, cover_path, title, artist, album, track):
    mp3_path = os.path.join(OUT, name + ".mp3")
    cmd = [
        "ffmpeg", "-y", "-loglevel", "error",
        "-i", wav_path, "-i", cover_path,
        "-map", "0:a", "-map", "1:v", "-c:a", "libmp3lame", "-b:a", "160k",
        "-c:v", "mjpeg", "-id3v2_version", "3",
        "-metadata", f"title={title}", "-metadata", f"artist={artist}",
        "-metadata", f"album={album}", "-metadata", f"track={track}",
        "-metadata", "date=2026", "-metadata", "genre=Ambient Pop",
        "-metadata:s:v", "title=Album cover", "-metadata:s:v", "comment=Cover (front)",
        mp3_path,
    ]
    subprocess.run(cmd, check=True)
    print("wrote", mp3_path, os.path.getsize(mp3_path) // 1024, "KB")


def render_after_hours():
    bpm = 96
    beat = 60 / bpm
    bars = 20
    total = bars * 4 * beat + 2.2
    buf = np.zeros((int(total * SR), 2))
    prog = [(57, 60, 64, 67), (53, 57, 60, 64), (48, 52, 55, 59), (55, 59, 62, 66)]
    for bar in range(bars):
        t0 = bar * 4 * beat
        chord = prog[bar % 4]
        add(buf, pad([midi(n) for n in chord], 4 * beat + 0.8), t0, 0.30)
        if bar >= 2:
            add(buf, bass(midi(chord[0] - 12), beat * 0.9), t0, 0.42)
            add(buf, bass(midi(chord[0] - 12), beat * 0.45), t0 + beat * 1.5, 0.3)
            add(buf, bass(midi(chord[0] - 12), beat * 0.9), t0 + beat * 2, 0.38)
        if bar >= 4:
            for b in range(4):
                add(buf, kick(punch=0.9), t0 + b * beat, 0.55)
                if b % 2 == 1:
                    add(buf, snare(seed=bar * 4 + b), t0 + b * beat, 0.24, 0.1)
                for half in range(2):
                    add(buf, hat(seed=bar * 8 + b * 2 + half), t0 + (b + half * 0.5) * beat, 0.3, -0.2 if half else 0.2)
        if bar >= 3:
            arp = [0, 1, 2, 3, 2, 1, 2, 3]
            for i, idx in enumerate(arp):
                note = chord[idx] + 12
                add(buf, pluck(midi(note), beat * 0.9, 0.7), t0 + i * beat * 0.5, 0.22, -0.35 if i % 2 else 0.35)
    buf = master(buf)
    wav = os.path.join(TMP, "after_hours.wav")
    write_wav(wav, buf)
    return wav


def render_quiet_rooms():
    bpm = 78
    beat = 60 / bpm
    bars = 16
    total = bars * 4 * beat + 2.4
    buf = np.zeros((int(total * SR), 2))
    prog = [(53, 57, 60, 64), (52, 55, 59, 62), (50, 53, 57, 60), (48, 52, 55, 59)]
    melody = [76, 74, 72, 71, 72, 74, 76, 79]
    for bar in range(bars):
        t0 = bar * 4 * beat
        chord = prog[bar % 4]
        add(buf, pad([midi(n) for n in chord], 4 * beat + 1.0, 0.004), t0, 0.34)
        add(buf, bass(midi(chord[0] - 12), beat * 1.6), t0, 0.36)
        add(buf, bass(midi(chord[0] - 12), beat * 0.9), t0 + beat * 2.5, 0.26)
        for i, off in enumerate([0, 1.5, 2.5, 3.25]):
            n = chord[(i + bar) % 4] + 12
            add(buf, pluck(midi(n), beat * 1.4, 0.28), t0 + off * beat, 0.25, -0.25 if i % 2 else 0.25)
        if bar >= 2:
            for b in range(4):
                add(buf, kick(dur=0.32, punch=0.75), t0 + b * beat, 0.40)
                add(buf, hat(seed=bar * 4 + b, gain=0.16), t0 + (b + 0.5) * beat, 0.22, 0.3)
            if bar % 2 == 1:
                add(buf, snare(seed=bar, dur=0.18), t0 + 3 * beat, 0.12, -0.1)
        if bar >= 4 and bar % 2 == 0:
            for i, n in enumerate(melody):
                add(buf, pluck(midi(n), beat * 1.1, 0.35), t0 + i * beat, 0.16, 0.15 * math.sin(i))
    buf = master(buf, drive=1.05)
    wav = os.path.join(TMP, "quiet_rooms.wav")
    write_wav(wav, buf)
    return wav


def render_petrichor():
    bpm = 68
    beat = 60 / bpm
    bars = 16
    total = bars * 4 * beat + 3.0
    buf = np.zeros((int(total * SR), 2))
    prog = [(50, 57, 62, 65), (48, 55, 60, 64), (46, 53, 58, 62), (45, 52, 57, 60)]
    motif = [0, 2, 3, 2, 1, 3, 2, 0]
    for bar in range(bars):
        t0 = bar * 4 * beat
        chord = prog[bar % 4]
        add(buf, pad([midi(n) for n in chord], 4 * beat + 1.4, 0.008), t0, 0.30)
        if bar >= 1:
            for i in range(8):
                idx = motif[(i + bar) % len(motif)]
                n = chord[idx] + 12
                add(buf, pluck(midi(n), beat * 1.6, 0.45), t0 + i * beat * 0.5, 0.20 + 0.05 * (i % 2), -0.4 + 0.1 * i)
        if bar >= 4:
            add(buf, kick(dur=0.4, punch=0.6), t0, 0.28)
            add(buf, kick(dur=0.4, punch=0.5), t0 + 2.5 * beat, 0.2)
            for b in range(4):
                add(buf, hat(seed=bar * 4 + b, gain=0.1, dur=0.12), t0 + (b + 0.75) * beat, 0.22, -0.3)
        if bar >= 8:
            add(buf, bass(midi(chord[0] - 12), beat * 2.6), t0, 0.24)
    # soft rain texture
    rng = np.random.default_rng(42)
    rain = rng.normal(0, 0.018, len(buf))
    rain = np.convolve(rain, np.ones(10) / 10, mode="same")
    buf[:, 0] += rain
    buf[:, 1] += np.roll(rain, 900)
    buf = master(buf, fade=2.2, drive=1.0)
    wav = os.path.join(TMP, "petrichor.wav")
    write_wav(wav, buf)
    return wav


def render_morning_light():
    bpm = 104
    beat = 60 / bpm
    bars = 18
    total = bars * 4 * beat + 2.2
    buf = np.zeros((int(total * SR), 2))
    prog = [(60, 64, 67, 71), (55, 59, 62, 66), (57, 60, 64, 67), (53, 57, 60, 64)]
    for bar in range(bars):
        t0 = bar * 4 * beat
        chord = prog[bar % 4]
        add(buf, pad([midi(n) for n in chord], 4 * beat + 0.8, 0.003), t0, 0.22)
        if bar >= 1:
            add(buf, bass(midi(chord[0] - 24), beat * 1.2), t0, 0.34)
            add(buf, bass(midi(chord[0] - 24), beat * 0.8), t0 + 2 * beat, 0.28)
        pattern = [0, 1, 2, 3, 2, 1, 2, 1]
        if bar >= 2:
            for i, idx in enumerate(pattern):
                n = chord[idx] + 12
                add(buf, pluck(midi(n), beat * 0.8, 0.85), t0 + i * beat * 0.5, 0.26, -0.3 + 0.08 * i)
        if bar >= 4:
            for b in range(4):
                add(buf, kick(punch=0.7), t0 + b * beat, 0.38)
                add(buf, hat(seed=bar * 4 + b), t0 + (b + 0.5) * beat, 0.26, 0.25)
            add(buf, snare(seed=bar, dur=0.16), t0 + 2 * beat, 0.14, -0.15)
            add(buf, snare(seed=bar + 9, dur=0.16), t0 + 3 * beat, 0.10, 0.15)
    buf = master(buf, drive=1.1)
    wav = os.path.join(TMP, "morning_light.wav")
    write_wav(wav, buf)
    return wav


def main():
    np.random.seed(7)
    specs = [
        ("midnight_drive", "Midnight Drive", "Lune Studio", "After Hours", 1, "sun",
         [(255, 138, 117), (88, 62, 150), (255, 214, 156)]),
        ("soft_focus", "Soft Focus", "Mira Chen", "Quiet Rooms", 2, "bloom",
         [(150, 190, 176), (34, 88, 94), (236, 226, 196)]),
        ("after_the_rain", "After the Rain", "Noah Vale", "Petrichor", 3, "rain",
         [(52, 74, 132), (24, 26, 58), (170, 190, 255)]),
        ("sunlit_window", "Sunlit Window", "Lune Studio", "Morning Light", 4, "arch",
         [(255, 196, 132), (226, 118, 92), (255, 236, 204)]),
    ]
    renderers = {
        "midnight_drive": render_after_hours,
        "soft_focus": render_quiet_rooms,
        "after_the_rain": render_petrichor,
        "sunlit_window": render_morning_light,
    }
    for key, title, artist, album, track, style, palette in specs:
        cover = os.path.join(TMP, key + ".png")
        make_cover(title, palette, style, f"{artist} · {album}").save(cover)
        wav = renderers[key]()
        encode(key, wav, cover, title, artist, album, track)


if __name__ == "__main__":
    main()
