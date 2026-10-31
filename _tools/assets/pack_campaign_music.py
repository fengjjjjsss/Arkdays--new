"""Reuse retained CC0 originals as percussion-reduced ambient campaign loops.

Requires ffmpeg with rubberband; pass --ffmpeg explicitly or put it on PATH.
Analysis and intermediate PCM stay outside the project tree.
"""
import argparse
import hashlib
import html
import json
import re
import shutil
import subprocess
import urllib.request
from pathlib import Path
import numpy as np
from scipy import signal, ndimage

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art_source/audio/campaign"
RUNTIME = ROOT / "resources/audio/campaign"
PAGE = "https://opengameart.org/content/t-t-free-cyberpunk-pack-2"
LICENSE = "https://creativecommons.org/publicdomain/zero/1.0/"
FILES = {
    "floor4_normal": "new_factory_129bpm_0.ogg",
    "floor4_hidden": "strange_experiments_80bpm.ogg",
    "floor4_boss": "system_overload_154bpm.ogg",
    "floor1_normal": "jumping_cyborg_110bpm.ogg",
    "floor2_normal": "ai_fight_120bpm.ogg",
    "floor3_normal": "electric_stream_180bpm.ogg",
    "shop_relaxed": "furniture_shop_loop.ogg",
    "safe_relaxed": "003_Vaporware_2.mp3",
}
TITLES = ["New Factory", "Strange Experiments", "System Overload", "Jumping Cyborg", "AI Fight", "Electric Stream", "Furniture Shop", "Vaporware"]
TEMPOS = {"floor1_normal": 0.72, "floor2_normal": 0.70, "floor3_normal": 0.68, "floor4_normal": 0.72, "floor4_hidden": 0.80, "floor4_boss": 0.78, "shop_relaxed": 1.0, "safe_relaxed": 1.0}
RELAXED = {"shop_relaxed": ("https://opengameart.org/content/furniture-shop", "SkyleTheFrench"), "safe_relaxed": ("https://opengameart.org/content/calm-piano-1-vaporware", "The Cynic Project / cynicmusic.com / pixelsphere.org")}
TONE_FILTER = "rubberband=pitch=0.9438743127:tempo={tempo},highpass=f=55,lowpass=f=4200,bass=g=-3:f=140:t=q:w=0.707"
TARGET_LUFS = -24.0
TARGET_TRUE_PEAK = -4.0


def reduce_percussion(samples, residual=0.02):
    """Median-filter HPSS retains sustained harmony, rejecting short drum attacks.

    A common stereo mask preserves imaging. This is conservative source
    separation, not perfect isolated stems; sustained cymbals can remain.
    """
    channels = []
    for channel in samples.T:
        _, _, spectrum = signal.stft(channel, fs=44100, nperseg=2048, noverlap=1536)
        channels.append(spectrum)
    magnitude = (np.abs(channels[0]) + np.abs(channels[1])) * 0.5
    harmonic = ndimage.median_filter(magnitude, size=(1, 31), mode="reflect")
    percussive = ndimage.median_filter(magnitude, size=(31, 1), mode="reflect")
    mask = harmonic ** 2 / (harmonic ** 2 + (3.0 * percussive) ** 2 + 1e-12)
    mask = residual + (1.0 - residual) * mask
    drum_bins = percussive > harmonic * 1.5
    before = float(np.sum(magnitude[drum_bins] ** 2))
    after = float(np.sum((magnitude[drum_bins] * mask[drum_bins]) ** 2))
    result = []
    for spectrum in channels:
        _, channel = signal.istft(spectrum * mask, fs=44100, nperseg=2048, noverlap=1536)
        result.append(channel[:len(samples)])
    total_retention = float(np.sum((magnitude * mask) ** 2) / max(np.sum(magnitude ** 2), 1e-30))
    # Normalize by total retained energy: this is a spectral balance change,
    # independent of the later master gain / LUFS target.
    relative_reduction = 10.0 * np.log10(max(after, 1e-30) / max(before, 1e-30) / max(total_retention, 1e-30))
    return np.stack(result, axis=1), relative_reduction


def fetch(url, path):
    if not path.exists():
        request = urllib.request.Request(url, headers={"User-Agent": "ARKdays asset preparation/1.0"})
        with urllib.request.urlopen(request, timeout=120) as response:
            path.write_bytes(response.read())


def run(ffmpeg, args):
    result = subprocess.run([ffmpeg, "-hide_banner", "-nostdin", "-y", *args], capture_output=True, text=True, check=True)
    return result.stderr


def snapshot(url, path):
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(request, timeout=60) as response:
        raw = response.read().decode("utf-8")
    raw = re.sub(r"<(script|style)\b[^>]*>.*?</\1>", "", raw, flags=re.S | re.I)
    text = html.unescape(re.sub(r"<[^>]*>", "\n", raw))
    text = "\n".join(line.strip() for line in text.splitlines() if line.strip())
    path.write_text(f"Source: {url}\nRetrieved: 2026-10-16\n\n{text}\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ffmpeg", default=shutil.which("ffmpeg"))
    parser.add_argument("--work", type=Path, default=Path(r"D:\myproject\_artifacts\early_route_guarantees_audio"))
    parser.add_argument("--local-only", action="store_true", help="Use retained originals and license records without network access or rewriting source material")
    parser.add_argument("--tracks", nargs="+", choices=FILES, help="Only remake selected tracks; retain other active manifest entries")
    args = parser.parse_args()
    if not args.ffmpeg:
        parser.error("ffmpeg is required; pass --ffmpeg")
    SOURCE.mkdir(parents=True, exist_ok=True)
    RUNTIME.mkdir(parents=True, exist_ok=True)
    args.work.mkdir(parents=True, exist_ok=True)
    if not args.local_only:
        snapshot(PAGE, SOURCE / "source_notice.txt")
        snapshot(LICENSE, SOURCE / "cc0_deed.txt")
        snapshot(LICENSE + "legalcode.txt", SOURCE / "cc0_legalcode.txt")
    manifest_path = ROOT / "resources/config/campaign_music.json"
    existing = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.exists() else {}
    # Preserve independently maintained selections such as fifth-floor recordings.
    tracks = {key: value for key, value in existing.get("tracks", {}).items() if key not in FILES}
    for (key, filename), title in zip(FILES.items(), TITLES):
        # User-selected recordings have their own trim/loop/volume recipe.
        selected = existing.get("tracks", {}).get(key, {})
        if selected.get("source_kind") == "user_supplied_recording":
            tracks[key] = selected
            continue
        if args.tracks and key not in args.tracks:
            prior = existing.get("tracks", {}).get(key)
            if not prior or not prior.get("active"):
                raise ValueError("Unselected track needs an active retained manifest entry: " + key)
            tracks[key] = prior
            continue
        url = "https://opengameart.org/sites/default/files/" + filename
        original = SOURCE / filename
        page, author = RELAXED.get(key, (PAGE, "Alexander Ehlers (tricksntraps)"))
        if args.local_only:
            if not original.is_file():
                raise FileNotFoundError(original)
        else:
            fetch(url, original)
            if key in RELAXED:
                snapshot(page, SOURCE / (key + "_source_notice.txt"))
        item = {"title": title, "author": author, "source_page": page,
                "download_url": url, "license": "CC0-1.0", "license_url": LICENSE,
                "attribution_required": False, "credit": "Music by " + author + " (CC0)",
                "original": "art_source/audio/campaign/" + filename,
                "source_sha256": hashlib.sha256(original.read_bytes()).hexdigest(),
                "active": True}
        if item["active"]:
            # Rubber Band edits pitch/tempo after HPSS. Circular overlap-add
            # shortens by 0.25 seconds, blends the musical tail into the head,
            # and removes the discontinuity at the actual loop wrap.
            raw_source = subprocess.run([args.ffmpeg, "-v", "error", "-i", str(original), "-ar", "44100", "-ac", "2", "-f", "f32le", "-"], capture_output=True, check=True).stdout
            source_samples = np.frombuffer(raw_source, dtype="<f4").reshape(-1, 2)
            residual = 0.08 if key == "floor4_boss" else 0.02
            separated, reduction_db = (source_samples, 0.0) if key in RELAXED else reduce_percussion(source_samples, residual)
            harmonic_path = args.work / (key + "_harmonic.f32")
            harmonic_path.write_bytes(separated.astype("<f4").tobytes())
            pcm = args.work / (key + ".wav")
            filter_chain = "anull" if key in RELAXED else TONE_FILTER.format(tempo=TEMPOS[key])
            run(args.ffmpeg, ["-f", "f32le", "-ar", "44100", "-ac", "2", "-i", str(harmonic_path), "-af", filter_chain, "-c:a", "pcm_f32le", str(pcm)])
            # ffmpeg supplies exact duration of decoded samples without ffprobe.
            raw = subprocess.run([args.ffmpeg, "-v", "error", "-i", str(pcm), "-f", "f32le", "-acodec", "pcm_f32le", "-"], capture_output=True, check=True).stdout
            samples = np.frombuffer(raw, dtype="<f4").reshape(-1, 2).copy()
            audible = np.flatnonzero(np.max(np.abs(samples), axis=1) > 0.003)
            start = max(0, int(audible[0]) - 882)
            end = min(len(samples), int(audible[-1]) + 883)
            trimmed_start = start / 44100
            trimmed_end = (len(samples) - end) / 44100
            samples = samples[start:end]
            overlap = 11025
            ramp = np.linspace(0.0, 1.0, overlap, dtype=np.float32)[:, None]
            mixed = samples[-overlap:] * (1.0 - ramp) + samples[:overlap] * ramp
            loop = np.concatenate((mixed, samples[overlap:-overlap]))
            intermediate = args.work / (key + ".f32")
            intermediate.write_bytes(loop.astype("<f4").tobytes())
            # Measure the complete edited loop, then use a fixed linear gain.
            # This preserves the remaining musical dynamics instead of adding
            # loudnorm's dynamic compression. Peak headroom wins if necessary.
            measure = run(args.ffmpeg, ["-f", "f32le", "-ar", "44100", "-ac", "2", "-i", str(intermediate), "-af", "loudnorm=I=-21:TP=-4:LRA=15:print_format=json", "-f", "null", "-"])
            measured, _ = json.JSONDecoder().raw_decode(measure[measure.rfind("{"):])
            gain_db = min(TARGET_LUFS - float(measured["input_i"]), TARGET_TRUE_PEAK - float(measured["input_tp"]))
            output = RUNTIME / (key + ".ogg")
            run(args.ffmpeg, ["-f", "f32le", "-ar", "44100", "-ac", "2", "-i", str(intermediate), "-af", "volume=%.6fdB" % gain_db, "-c:a", "libvorbis", "-q:a", "5", "-metadata", "ARTIST=" + author, "-metadata", "LICENSE=CC0-1.0", "-metadata", "TITLE=" + title + " (ARKdays ambient loop)", str(output)])
            sidecar = output.with_suffix(".ogg.import")
            if sidecar.exists():
                sidecar.write_text(sidecar.read_text(encoding="utf-8").replace("loop=false", "loop=true"), encoding="utf-8")
            else:
                source_path = "res://resources/audio/campaign/" + output.name
                imported = "res://.godot/imported/" + output.name + "-" + hashlib.md5(source_path.encode()).hexdigest() + ".oggvorbisstr"
                sidecar.write_text('[remap]\n\nimporter="oggvorbisstr"\ntype="AudioStreamOggVorbis"\npath="' + imported + '"\n\n[deps]\n\nsource_file="' + source_path + '"\ndest_files=["' + imported + '"]\n\n[params]\n\nloop=true\nloop_offset=0\nbpm=0\nbeat_count=0\nbar_beats=4\n', encoding="utf-8")
            decoded_raw = subprocess.run([args.ffmpeg, "-v", "error", "-i", str(output), "-f", "f32le", "-acodec", "pcm_f32le", "-"], capture_output=True, check=True).stdout
            decoded = np.frombuffer(decoded_raw, dtype="<f4").reshape(-1, 2)
            decoded_peak = float(np.max(np.abs(decoded)))
            seam = float(np.max(np.abs(decoded[0] - decoded[-1])))
            assert decoded_peak < 0.98, (key, decoded_peak)
            assert seam < 0.06, (key, seam)
            analysis = run(args.ffmpeg, ["-i", str(output), "-af", "loudnorm=I=-21:TP=-4:LRA=15:print_format=json", "-f", "null", "-"])
            loudness, _ = json.JSONDecoder().raw_decode(analysis[analysis.rfind("{"):])
            item.update({"runtime": "res://resources/audio/campaign/" + key + ".ogg", "semitones": 0 if key in RELAXED else -1,
                         "tempo_ratio": TEMPOS[key], "loop": True, "crossfade_seconds": 0.25,
                         "percussion_residual": residual, "percussive_bin_reduction_db": float(reduction_db),
                         "percussive_measurement": "HPSS percussive-dominant-bin power fraction change relative to total power; independent of master gain",
                         "trimmed_leading_seconds": trimmed_start, "trimmed_trailing_seconds": trimmed_end,
                         "duration_seconds": len(decoded) / 44100, "peak_linear": decoded_peak,
                         "seam_delta": seam, "integrated_lufs": float(loudness["input_i"]),
                         "true_peak_dbtp": float(loudness["input_tp"]),
                         "linear_gain_db": gain_db, "loudness_range_lu": float(loudness["input_lra"]),
                         "runtime_sha256": hashlib.sha256(output.read_bytes()).hexdigest(),
                         "modifications": "Existing CC0 original; stereo-linked median HPSS harmonic mask (2048 FFT, 512 hop, 31-bin medians, margin 3); percussion residual %.2f; Rubber Band -1 semitone / tempo %.2f; 55Hz highpass / 4200Hz lowpass / 140Hz shelf -3dB; 250ms circular crossfade; constant gain to -24 LUFS; single Vorbis encode" % (residual, TEMPOS[key])})
            if key in RELAXED:
                item["percussion_residual"] = 1.0
                item["modifications"] = "Existing finished relaxed CC0 composition; original pitch and tempo, no source separation; edge silence trim; 250ms circular crossfade; constant gain to -24 LUFS; single Vorbis encode"
            assert float(loudness["input_i"]) <= -20.5, (key, loudness)
            print(key, item["duration_seconds"], "seconds; LUFS", item["integrated_lufs"], "peak", decoded_peak, "seam", seam, flush=True)
        tracks[key] = item
    manifest = {"schema_version": 1, "verified_on": "2026-10-16", "early_floors_active": True,
                "tracks": tracks, "processing": {"pitch_engine": "ffmpeg rubberband", "target_lufs": TARGET_LUFS,
                "target_true_peak_dbtp": TARGET_TRUE_PEAK, "sample_rate": 44100, "channels": 2,
                "percussion_separation": {"method": "stereo-linked median HPSS", "fft_size": 2048, "hop": 512, "median_bins": 31, "harmonic_margin": 3.0},
                "loudness_method": "measured constant linear gain; no dynamic loudnorm", "filter_chain": TONE_FILTER}}
    (ROOT / "resources/config/campaign_music.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print("Prepared eight active campaign tracks (retaining unselected runtime tracks).")


if __name__ == "__main__":
    main()
