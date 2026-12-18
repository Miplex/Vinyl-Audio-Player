#!/usr/bin/env python3
"""Optional synthetic QA media for exercising album covers. Not product data.

    python3 scripts/qa_sleeves.py /tmp/album-art-samples
Uses FFmpeg (with SVG input and MP3 encoder); tracks are local test tones.
"""
from pathlib import Path
import argparse
import subprocess as sp
import tempfile

SLEEVES = [
    ("Afterglow", "Orbit", "f4f0e9", "b9624e", "302741"),
    ("Bloom", "Ultraviolet", "dde0e7", "6678ae", "0a1835"),
    ("Collapse", "Meridian", "f0f1f0", "ffffff", "242730"),
    ("Daybreak", "Spiral", "161823", "f1efd7", "fbdb39"),
    ("Echo Field", "Arc Light", "131313", "c4c4c4", "f8f8f8"),
    ("First Light", "Stereo", "eddfe7", "7d5c79", "180d16"),
    ("Gravity", "Zenith", "ede5d8", "91734b", "022a39"),
    ("Horizon", "Cycle", "e4eff5", "5b878d", "1f2636"),
    ("Infinity", "Coda", "172435", "f48067", "d8e6ea"),
]


def covers(folder):
    folder.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as temp:
        for i, (title, artist, background, glow, ink) in enumerate(SLEEVES):
            layer = ''.join(
                f'<ellipse cx="180" cy="{145+j*3}" rx="{18+j*5}" ry="{107-j*2}" '
                f'transform="rotate({j*(i+2)},180,180)" stroke="#{ink}" '
                f'stroke-width="{3+i%4}" fill="none"/>'
                for j in range(29))
            artwork = Path(temp) / "cover.svg"
            artwork.write_text(
                f'<svg width="360" height="360" xmlns="http://www.w3.org/2000/svg">'
                f'<rect width="360" height="360" fill="#{background}"/>'
                f'<circle cx="{130+(i%3)*50}" cy="205" r="145" fill="#{glow}"/>'
                f'{layer}<g transform="rotate({-45+(i%4)*30} 180 180)">'
                f'<rect x="20" y="150" width="320" height="60" fill="#{ink}" rx="30"/>'
                f'<text x="180" y="192" font-family="sans-serif" font-size="32" '
                f'text-anchor="middle" font-weight="bold" fill="#{background}">'
                f'{title.upper()}</text></g></svg>', encoding='utf-8')
            path = folder / f"{title}.mp3"
            sp.run([
                "ffmpeg", "-nostdin", "-v", "error",
                "-f", "lavfi", "-i", f"sine=frequency={245+i*40}:duration={50+i*8},"
                "volume=0.5+0.26*sin(t*1.93)+0.2*cos(t*0.61):eval=frame",
                "-i", artwork, "-map", "0:a", "-map", "1:v", "-c:a", "libmp3lame",
                "-b:a", "64k", "-c:v", "png",
                "-disposition:v", "attached_pic", "-id3v2_version", "3",
                "-metadata:s:v", "comment=Cover (front)", "-metadata", f"title={title}",
                "-metadata", f"artist={artist}", "-metadata", "genre=Test",
                "-metadata", "album=Vinyl QA (synthetic tones)", path
            ], check=True)
    print(f"Wrote {len(SLEEVES)} MP3 test files with embedded cover art to {folder}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    covers(parser.parse_args().folder)
