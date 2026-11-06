"""Build selected campaign recordings: trim empty edges, loop and match volume.

Full PCM originals are retained. Only edge cuts, a tail-to-body crossfade and
constant gain are applied. No denoising, EQ, pitch/tempo edits or compression.
"""
import argparse
import hashlib
import json
import re
from pathlib import Path
import subprocess
import tempfile
import wave

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / 'art_source/audio/campaign/chapter5_recordings.json'
MANIFEST = ROOT / 'resources/config/campaign_music.json'


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(ffmpeg, args):
    return subprocess.run([ffmpeg, '-hide_banner', '-nostdin', '-y', *args],
                          capture_output=True, check=True)


def loop_import(output, offset):
    sidecar = output.with_suffix('.ogg.import')
    if sidecar.exists():
        content = sidecar.read_text(encoding='utf-8')
        if 'loop=false' not in content and 'loop=true' not in content:
            raise ValueError('Unexpected import metadata: ' + str(sidecar))
        content = re.sub(r'^loop_offset=.*$', f'loop_offset={offset:.8f}', content, flags=re.MULTILINE)
        sidecar.write_text(content.replace('loop=false', 'loop=true'), encoding='utf-8')
        return
    source = 'res://' + output.relative_to(ROOT).as_posix()
    imported = 'res://.godot/imported/' + output.name + '-' + hashlib.md5(source.encode()).hexdigest() + '.oggvorbisstr'
    sidecar.write_text(f'[remap]\n\nimporter="oggvorbisstr"\ntype="AudioStreamOggVorbis"\npath="{imported}"\n\n[deps]\n\nsource_file="{source}"\ndest_files=["{imported}"]\n\n[params]\n\nloop=true\nloop_offset={offset:.8f}\nbpm=0\nbeat_count=0\nbar_beats=4\n', encoding='utf-8')


def measure(ffmpeg, path):
    log = run(ffmpeg, ['-i', str(path), '-af',
              'loudnorm=I=-24:TP=-4:LRA=15:print_format=json', '-f', 'null', '-']).stderr.decode(errors='replace')
    return json.JSONDecoder().raw_decode(log[log.rfind('{'):])[0]


def prepare(samples, rate, spec):
    """Keep the opening once; tail overlaps a body segment before looping onward."""
    first = round(spec['trim_start_seconds'] * rate)
    last = round(spec['trim_end_seconds'] * rate)
    result = samples[first:last].copy()
    overlap = round(spec['crossfade_seconds'] * rate)
    entry = round(spec['loop_entry_seconds'] * rate)
    if not (0 <= first < last <= len(samples) and 0 < overlap < len(result) // 4
            and 0 <= entry < len(result) - 2 * overlap):
        raise ValueError('Invalid trim or loop settings')
    phase = np.linspace(0.0, np.pi / 2, overlap, dtype=np.float64)[:, None]
    result[-overlap:] = result[-overlap:] * np.cos(phase) + result[entry:entry + overlap] * np.sin(phase)
    # The overlap already plays entry..entry+overlap, so resume after that section.
    return result, (entry + overlap) / rate


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ffmpeg', required=True)
    parser.add_argument('--work', type=Path, required=True, help='Temporary PCM work directory outside the checkout')
    parser.add_argument('--tracks', nargs='*', help='Rebuild only these recording keys')
    args = parser.parse_args()
    if args.work.resolve().is_relative_to(ROOT):
        parser.error('--work must be outside the checkout')
    args.work.mkdir(parents=True, exist_ok=True)
    sources = json.loads(SOURCES.read_text(encoding='utf-8'))['recordings']
    # Check every retained input before changing any runtime selection.
    for key, record in sources.items():
        original = ROOT / record['original']
        if sha256(original) != record['source_sha256']:
            raise ValueError('Retained source checksum mismatch: ' + key)
    manifest = json.loads(MANIFEST.read_text(encoding='utf-8'))
    prepared = {}
    for key, record in sources.items():
        if not record['active'] or (args.tracks and key not in args.tracks):
            continue
        original = ROOT / record['original']
        output = ROOT / record['runtime'].removeprefix('res://')
        with wave.open(str(original), 'rb') as reader:
            rate, channels, frames = reader.getframerate(), reader.getnchannels(), reader.getnframes()
            raw = np.frombuffer(reader.readframes(frames), dtype='<i2').reshape(-1, channels).astype(np.float64) / 32768
        spec = record['processing']
        loop, offset = prepare(raw, rate, spec)
        with tempfile.TemporaryDirectory(dir=args.work) as directory:
            pcm_path = Path(directory) / 'loop.f32'
            pcm_path.write_bytes(loop.astype('<f4').tobytes())
            loop_wav = Path(directory) / 'loop.wav'
            run(args.ffmpeg, ['-f', 'f32le', '-ar', str(rate), '-ac', str(channels), '-i', str(pcm_path),
                             '-c:a', 'pcm_f32le', str(loop_wav)])
            before = measure(args.ffmpeg, loop_wav)
            gain = min(spec['target_lufs'] - float(before['input_i']), -4.0 - float(before['input_tp']))
            run(args.ffmpeg, ['-i', str(loop_wav), '-map_metadata', '-1', '-af', f'volume={gain:.8f}dB',
                             '-c:a', 'libvorbis', '-q:a', '10', '-metadata', 'TITLE=' + record['title'],
                             '-metadata', 'COMMENT=User supplied recording; edge cuts, loop overlap and fixed gain', str(output)])
        loop_import(output, offset)
        pcm = run(args.ffmpeg, ['-v', 'error', '-i', str(output), '-c:a', 'pcm_f32le', '-f', 'f32le', '-']).stdout
        samples = np.frombuffer(pcm, dtype='<f4').reshape(-1, channels)
        if abs(len(samples) - len(loop)) > 16:
            raise ValueError('Encoded duration differs from prepared loop: ' + key)
        loudness = measure(args.ffmpeg, output)
        seam = float(np.max(np.abs(samples[-1] - samples[round(offset * rate)])))
        peak = float(np.max(np.abs(samples)))
        if peak >= 0.98 or seam > 0.06 or float(loudness['input_tp']) >= 0.0:
            raise ValueError('Unsafe peak or discontinuous loop: ' + key)
        prepared[key] = {
            **record, 'license': 'user-supplied-unspecified', 'author': 'Unspecified',
            'attribution_required': None, 'credit': 'User-supplied recording; authorship and license unspecified',
            'source_kind': 'user_supplied_recording', 'source_manifest': SOURCES.relative_to(ROOT).as_posix(),
            'runtime_sha256': sha256(output), 'sample_rate': rate, 'channels': channels,
            'duration_seconds': len(samples) / rate, 'semitones': 0, 'tempo_ratio': 1.0,
            'source_duration_seconds': frames / rate,
            'linear_gain_db': gain, 'loop': True, 'loop_offset_seconds': offset,
            'loop_duration_seconds': len(samples) / rate - offset,
            'crossfade_seconds': spec['crossfade_seconds'],
            'trimmed_leading_seconds': spec['trim_start_seconds'],
            'trimmed_trailing_seconds': frames / rate - spec['trim_end_seconds'],
            'peak_linear': peak, 'seam_delta': seam,
            'integrated_lufs': float(loudness['input_i']), 'true_peak_dbtp': float(loudness['input_tp']),
            'modifications': 'Trim recorded empty edges; equal-power tail-to-body overlap; intro plays once, looping resumes after overlap; fixed linear gain; Vorbis q10; no denoise, EQ, resampling, pitch/tempo or dynamic compression',
        }
        print(key, 'seconds', len(samples) / rate, 'loop offset', offset, 'gain', round(gain, 2),
              'LUFS', loudness['input_i'], 'peak', loudness['input_tp'], 'seam', seam, flush=True)
    manifest['tracks'].update(prepared)
    MANIFEST.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


if __name__ == '__main__':
    main()
