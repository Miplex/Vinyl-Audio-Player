#!/usr/bin/env python3
"""Native Linux integration: no inherited audio server, no real microphone.

Run after flutter pub get, with a display (Xvfb is fine):
    python3 scripts/qa_linux_audio.py
Only create test data in a NEW folder, e.g. for an Android test device:
    python3 scripts/qa_linux_audio.py --fixtures-only /tmp/vinyl-test-data
"""
import argparse
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess as sp
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
CASES = [
    ("01 Ночь #1 + 50%.mp3", "libmp3lame", "mp3"),
    ("02.wav", "pcm_s16le", "pcm_s16le"),
    ("03.flac", "flac", "flac"),
    ("04.aac", "aac", "aac"),
    ("05.m4a", "aac", "aac"),
    ("06.ogg", "libvorbis", "vorbis"),
    ("07.opus", "libopus", "opus"),
    ("08.wma", "wmav2", "wmav2"),
    ("09.aiff", "pcm_s16be", "pcm_s16be"),
    ("10-alac.m4a", "alac", "alac"),
]


def fixtures(folder):
    folder.mkdir(parents=True, exist_ok=False)
    manifest = []
    for index, (filename, encoder, codec) in enumerate(CASES):
        hz, path = 300 + index * 60, folder / filename
        args = ["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi",
                "-i", f"sine=frequency={hz}:duration=6:sample_rate=48000",
                "-c:a", encoder, "-map_metadata", "-1", "-fflags", "+bitexact"]
        if index != 1:  # Deliberately leave the PCM WAV untagged.
            args += ["-metadata", f"title=Probe {hz} Hz", "-metadata",
                     "artist=Vinyl QA", "-metadata", "album=Signal paths",
                     "-metadata", "genre=Test", "-metadata", "date=2026"]
        sp.run([*args, path], check=True)
        probe = json.loads(sp.check_output([
            "ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries",
            "stream=codec_name,sample_rate:format=duration", "-of", "json", path]))
        info = probe["streams"][0]
        if (info["codec_name"] != codec or int(info["sample_rate"]) != 48000
                or abs(float(probe["format"]["duration"]) - 6) > 0.5):
            raise RuntimeError(f"Fixture verification failed for {path}: {probe}")
        manifest.append({"file": filename, "hz": hz, "codec": codec})
    (folder / "corrupt.mp3").write_bytes(b"Not a valid MP3.\n" * 24)
    (folder / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    print(f"Verified {len(manifest)} audio fixtures via ffprobe: {folder}", flush=True)


def run_probe(root, executable, use_test_bus):
    music = root / "audio"
    fixtures(music)
    cookie = root / "cookie"
    cookie.write_bytes(secrets.token_bytes(256))
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    env = dict(os.environ, PULSE_SERVER=f"tcp:127.0.0.1:{port}",
               PULSE_COOKIE=str(cookie), PULSE_RUNTIME_PATH=str(root / "pulse"),
               PULSE_SINK="vinylqa", PULSE_SOURCE="vinylqa.monitor",
               VINYL_FIXTURES=str(music), XDG_RUNTIME_DIR=str(root),
               NO_AT_BRIDGE="1", GSETTINGS_BACKEND="memory",
               XDG_DATA_HOME=str(root / "data"), XDG_CACHE_HOME=str(root / "cache"),
               XDG_CONFIG_HOME=str(root / "config"))
    # Private null sink only. Nothing is sent to a user's headset; parec
    # explicitly reads this sink's monitor, never an input device.
    with (root / "pulse.log").open("w") as log:
        audio = sp.Popen([
            "pulseaudio", "-n", "--daemonize=no", "--exit-idle-time=-1",
            "--log-target=stderr", "--use-pid-file=no",
            f"--load=module-native-protocol-tcp listen=127.0.0.1 port={port} auth-cookie={cookie}",
            "--load=module-null-sink sink_name=vinylqa rate=48000 channels=2",
        ], env=env, stdout=log, stderr=log)
        try:
            for _ in range(60):
                sinks = sp.run(["pactl", "list", "short", "sinks"],
                               env=env, capture_output=True, timeout=2)
                if sinks.returncode == 0 and b'vinylqa' in sinks.stdout:
                    break
                if audio.poll() is not None:
                    break
                time.sleep(0.05)
            else:
                raise RuntimeError("Private audio server did not start")
            if audio.poll() is not None:
                raise RuntimeError((root / "pulse.log").read_text())
            launcher = (["dart", "--packages=.dart_tool/package_config.json",
                         "scripts/qa_private_bus.dart"] if use_test_bus
                        else ["dbus-run-session", "--"])
            sp.run([*launcher, str(executable)], cwd=ROOT, env=env, timeout=180,
                   check=True)
        finally:
            audio.terminate()
            audio.wait(timeout=5)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixtures-only", type=Path)
    parser.add_argument("--executable", type=Path,
                        help="Skip build; run this previously built integration target")
    parser.add_argument("--isolated-ci-bus", action="store_true",
                        help="Use a Dart localhost test bus only in a disposable single-user CI container")
    args = parser.parse_args()
    if args.fixtures_only:
        fixtures(args.fixtures_only.resolve())
        return
    if not args.executable:
        sp.run(["flutter", "build", "linux", "--no-pub", "--debug",
                f"--dart-define=VINYL_MPRIS_TEST_LOOPBACK={str(args.isolated_ci_bus).lower()}",
                "-t", "test/integration_desktop.dart"], cwd=ROOT, check=True)
    executable = args.executable or ROOT / "build/linux/x64/debug/bundle/vinyl_audio_player"
    with tempfile.TemporaryDirectory(prefix="vinyl-it-") as tmp:
        run_probe(Path(tmp), executable.resolve(strict=True), args.isolated_ci_bus)


if __name__ == "__main__":
    main()
