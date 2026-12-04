#!/usr/bin/env python3
"""Build a blind-listening packet from a candidate tempo catalog or pilot bundle.

The WAV files are referenced in place. Human reference fields start blank;
an existing reference CSV is never replaced, including on HTML rebuilds.
Optional existing pilot plots are linked in observation order; no scientific
analysis or plot recomputation occurs here.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import html
import json
import math
import os
from pathlib import Path
from urllib.parse import quote


REFERENCE_FIELDS = [
    'pilot_id', 'piece', 'recording', 'segment_index', 'segment_label',
    'audio_file', 'audio_sha256', 'source_catalog_sha256', 'manifest_file',
    'manifest_sha256', 'source_csv', 'source_csv_sha256', 'reference_status', 'reference_bpm',
    'reference_bpm_early', 'reference_bpm_middle', 'reference_bpm_late',
    'early_beat_times_s', 'middle_beat_times_s', 'late_beat_times_s',
    'beat_level', 'reviewer', 'review_date', 'reference_method', 'review_evidence', 'notes',
]


def esc(value):
    return html.escape(str(value), quote=True)


def sequence(value):
    if value is None:
        return []
    return value if isinstance(value, list) else [value]


def vector(value):
    result = []
    for item in sequence(value):
        result.extend(vector(item) if isinstance(item, list) else [item])
    return result


def number(value, digits=3):
    if isinstance(value, (int, float)) and math.isfinite(value):
        return f'{value:.{digits}f}'.rstrip('0').rstrip('.')
    return 'unavailable'


def candidate_rows(value, nframes):
    rows = sequence(value)
    if not rows:
        return []
    if all(not isinstance(row, list) for row in rows):
        rows = [[value] for value in rows] if nframes == 1 else [rows]
    if any(not isinstance(row, list) or len(row) != nframes for row in rows):
        raise ValueError('Candidate arrays must have shape [candidate x window].')
    return rows


def source_path(value, study):
    path = Path(value)
    path = path if path.is_absolute() else study / path
    path = path.resolve()
    if not path.is_relative_to(study):
        raise ValueError(f'Audio must remain within the configured study directory: {path}')
    return path


def local_url(path, output):
    return quote(os.path.relpath(path, output), safe='/')


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def whole_table(observation):
    bpms = vector(observation.get('whole_candidate_bpm'))
    strengths = vector(observation.get('whole_candidate_strength'))
    if len(bpms) != len(strengths):
        raise ValueError('Whole-clip BPM and strength arrays have different lengths.')
    rows = ''.join(
        f'<tr><td>{rank}</td><td>{number(bpm)}</td><td>{number(strength, 6)}</td></tr>'
        for rank, (bpm, strength) in enumerate(zip(bpms, strengths), 1)
    )
    return ('<table><thead><tr><th>Rank</th><th>Candidate BPM</th>'
            '<th>MIR strength</th></tr></thead><tbody>' + rows + '</tbody></table>')


def window_table(observation):
    times = vector(observation.get('frame_times_s'))
    bpms = candidate_rows(observation.get('candidate_bpm'), len(times))
    strengths = candidate_rows(observation.get('candidate_strength'), len(times))
    if len(bpms) != len(strengths):
        raise ValueError('Window BPM and strength arrays have different candidate counts.')
    if not times:
        return '<p>No complete analysis windows are available for this clip.</p>'
    starts = vector(observation.get('window_start_s'))
    ends = vector(observation.get('window_end_s'))
    bounds = len(starts) == len(times) and len(ends) == len(times)
    header = '<th>Window</th><th>Centre (s)</th>'
    if bounds:
        header += '<th>Interval (s)</th>'
    header += ''.join(f'<th>Rank {rank + 1}: BPM / strength</th>' for rank in range(len(bpms)))
    rows = []
    for index, time in enumerate(times):
        cells = f'<td>{index + 1}</td><td>{number(time)}</td>'
        if bounds:
            cells += f'<td>{number(starts[index])}–{number(ends[index])}</td>'
        cells += ''.join(f'<td>{number(bpm[index])} / {number(strength[index], 6)}</td>'
                         for bpm, strength in zip(bpms, strengths))
        rows.append('<tr>' + cells + '</tr>')
    return '<div class="table-scroll"><table><thead><tr>' + header + '</tr></thead><tbody>' + ''.join(rows) + '</tbody></table></div>'


def build(results_file, output, study, plots_dir=None):
    results_file, output, study = (Path(path).resolve() for path in (results_file, output, study))
    data = json.loads(results_file.read_text(encoding='utf-8'))
    source_catalog_sha256 = sha256_file(results_file)
    plots_dir = Path(plots_dir).resolve() if plots_dir else None
    observations = sequence(data.get('observations'))
    selection = sequence(data.get('selection'))
    if not observations or not all(isinstance(item, dict) for item in observations):
        raise ValueError('The source must contain a nonempty observations array.')
    unavailable_statuses = ('not_selected', 'missing_audio', 'needs_section_mapping', 'needs_score_annotation')
    unavailable = [o for o in observations if o.get('status') in unavailable_statuses]
    observations = [o for o in observations if o.get('status') not in unavailable_statuses]
    if not observations:
        raise ValueError('No analyzed, available WAV candidates to review.')
    if plots_dir and (not selection or len(selection) != len(observations)):
        raise ValueError('Existing numbered plots require a matching pilot selection bundle.')
    selected_by_audio = {}
    for item in selection:
        key = source_path(item.get('wav_file', item.get('audio_file', '')), study)
        if key in selected_by_audio:
            raise ValueError(f'Duplicate selected audio source: {key}')
        selected_by_audio[key] = item

    cards, nav, reference_rows = [], [], []
    seen_audio, seen_keys = set(), set()
    for index, observation in enumerate(observations, 1):
        segment_index = observation['segment_index']
        if isinstance(segment_index, bool) or not isinstance(segment_index, (int, float)) or not math.isfinite(segment_index) or segment_index < 1 or segment_index != int(segment_index):
            raise ValueError('Candidate segment_index must be a positive integer.')
        segment_index = int(segment_index)
        key = (str(observation['piece']).lower(), str(observation['recording']), segment_index, str(observation['segment_label']))
        if key in seen_keys:
            raise ValueError('Candidate segment keys must be unique.')
        seen_keys.add(key)
        audio = source_path(observation['audio_file'], study)
        if audio in seen_audio:
            raise ValueError(f'Duplicate observation audio source: {audio}')
        seen_audio.add(audio)
        if not audio.is_file() or audio.suffix.lower() != '.wav':
            raise ValueError(f'Original WAV is unavailable: {audio}')
        audio_sha256 = str(observation.get('audio_sha256', '')).lower()
        if len(audio_sha256) != 64 or sha256_file(audio) != audio_sha256:
            raise ValueError(f'Original WAV no longer matches analysis SHA-256: {audio}')
        accepted_scalar = any(isinstance(observation.get(field), (int, float)) and
                              math.isfinite(observation[field])
                              for field in ('tempo_bpm', 'beat_hz'))
        if observation.get('status') == 'accepted' or bool(observation.get('eligible_flag', False)) or accepted_scalar:
            raise ValueError('Review packet accepts candidate-only observations, not accepted tempo values.')
        manifest = source_path(observation['manifest_file'], study)
        source_csv = source_path(observation['source_csv'], study)
        if not manifest.is_file() or not source_csv.is_file():
            raise ValueError('Candidate manifest or motion CSV is unavailable.')
        manifest_sha256 = str(observation.get('manifest_sha256', '')).lower()
        if len(manifest_sha256) != 64 or sha256_file(manifest) != manifest_sha256:
            raise ValueError(f'Manifest no longer matches its analysis hash: {manifest}')
        with manifest.open(newline='', encoding='utf-8-sig') as stream:
            manifest_rows = list(csv.DictReader(stream))
        matched = [row for row in manifest_rows if str(row.get('index')) == str(segment_index) and row.get('label') == str(observation['segment_label'])]
        if len(matched) != 1 or (manifest.parent / matched[0]['file']).resolve() != source_csv or (manifest.parent / matched[0]['audio_file']).resolve() != audio:
            raise ValueError('Candidate index/label/audio/CSV mapping disagrees with the manifest.')
        source_csv_sha256 = sha256_file(source_csv)
        selected = selected_by_audio.get(audio, {})
        for field in ('piece', 'recording', 'segment_label'):
            if field in selected and str(selected[field]) != str(observation[field]):
                raise ValueError(f'Source identity differs between selection and results: {field}, {audio}')
        pilot_id = f'{index:02d}'
        title = f'{observation["piece"].title()} · {observation["recording"]} · {observation["segment_label"]}'
        nav.append(f'<a href="#clip-{pilot_id}">{pilot_id} · {esc(observation["piece"].title())} {esc(observation["segment_label"])}</a>')
        reasons = vector(observation.get('review_reasons'))
        reason_list = ''.join(f'<li>{esc(reason)}</li>' for reason in reasons)
        if not reason_list:
            reason_list = '<li>No automatic review reason recorded; human review is still required.</li>'
        relative_audio = audio.relative_to(study)
        source_url = local_url(audio, output)
        plot_html = ''
        if plots_dir:
            if source_path(selection[index-1].get('wav_file', selection[index-1].get('audio_file', '')), study) != audio:
                raise ValueError('Existing plot order differs from observation/selection order.')
            plot_file = plots_dir / f'pilot_{pilot_id}.png'
            if not plot_file.is_file():
                raise ValueError(f'Expected original candidate plot: {plot_file}')
            plot_html = f'<img src="{esc(local_url(plot_file, output))}" alt="Unaccepted tempo candidates for clip {pilot_id}" loading="lazy">'
        screen = 'passed screening only' if observation.get('screening_pass_flag') else 'did not pass screening'
        interval_html = ''
        whole_heading = 'Whole-clip candidates'
        if 'edge_exclusion_seconds' in observation or data.get('estimation_contract_version', 0) >= 4:
            fields = ('edge_exclusion_seconds', 'usable_duration_s', 'usable_start_s', 'usable_end_s')
            if not all(field in observation for field in fields):
                raise ValueError('Edge-excluded candidates need the usable WAV interval metadata.')
            margin, duration, start, end = (observation[field] for field in fields)
            if any(isinstance(value, bool) or not isinstance(value, (int, float)) or
                   not math.isfinite(value) or value < 0 for value in (margin, duration)):
                raise ValueError('Edge exclusion and usable duration must be finite and nonnegative.')
            if duration > 0:
                if any(isinstance(value, bool) or not isinstance(value, (int, float)) or
                       not math.isfinite(value) for value in (start, end)) or not 0 <= start < end or not math.isclose(end-start, duration, abs_tol=1e-8):
                    raise ValueError('Invalid usable WAV interval for edge-excluded candidates.')
                interval_text = f'{number(start, 6)}–{number(end, 6)} s ({number(duration, 6)} s usable)'
            else:
                interval_text = 'empty; no audio remains for MIR estimation'
            interval_html = (f'<p>Requested edge exclusion: {number(margin*1000)} ms per end. '
                             f'Analysed interval: {interval_text}. Times refer to the original WAV; '
                             'the player retains the complete source audio.</p>')
            whole_heading = 'Whole analysed interval candidates'
        reference_row = {field: '' for field in REFERENCE_FIELDS}
        reference_row.update({
            'pilot_id': pilot_id, 'piece': observation['piece'], 'recording': observation['recording'],
            'segment_index': segment_index,
            'segment_label': observation['segment_label'], 'audio_file': str(relative_audio),
            'audio_sha256': audio_sha256, 'source_catalog_sha256': source_catalog_sha256,
            'manifest_file': str(manifest.relative_to(study)), 'manifest_sha256': manifest_sha256,
            'source_csv': str(source_csv.relative_to(study)), 'source_csv_sha256': source_csv_sha256,
        })
        reference_rows.append(reference_row)
        cards.append(f'''<article id="clip-{pilot_id}" class="clip">
<div class="clip-heading"><span class="number">{pilot_id}</span><h2>{esc(title)}</h2><a href="#top">Top ↑</a></div>
<p>Original audio · {number(observation.get('audio_duration_s'))} s · all player times are relative to this WAV.</p>
<audio controls preload="metadata" aria-label="Original audio for clip {pilot_id}"><source src="{esc(source_url)}" type="audio/wav">Your browser cannot play this WAV. <a href="{esc(source_url)}">Open the original audio</a>.</audio>
<p class="source">Source: <a href="{esc(source_url)}">{esc(relative_audio)}</a><br>Analysis SHA-256, verified against the original file: <code>{esc(audio_sha256)}</code></p>
<p class="review-prompt">Listen first. Record a beat reference near the beginning, middle and end, or note that there is no clear beat. Then compare with the candidates below.</p>
<details class="machine"><summary>Reveal machine candidates after recording your independent reference</summary>
<p class="status">Candidate-only · no accepted beat · {esc(screen)}. Screening is not human validation.</p>
{interval_html}
{plot_html}
<h3>Review reasons</h3><ul>{reason_list}</ul>
<p>Selection context: {esc(selected.get('pilot_selection_reason', 'not supplied'))}.</p>
<h3>{whole_heading}</h3>{whole_table(observation)}
<p class="muted">MIR strength is the reported candidate score, not a probability. Rank does not establish the musical beat level.</p>
<details><summary>Exact candidate values in each audio window</summary>{window_table(observation)}</details>
</details></article>''')

    document = '''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Orchestra · Independent tempo review</title><style>
:root{font-family:system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;color:#172a40;background:#f1f4f8;line-height:1.55}*{box-sizing:border-box}body{margin:0}main{max-width:1120px;margin:auto;padding:26px 22px 64px}h1{font-size:2rem;margin:.2em 0}h2{font-size:1.08rem;margin:0;overflow-wrap:anywhere}h3{font-size:1rem;margin-top:1.4em}p{margin:.7em 0}a{color:#185c98}code,.source{overflow-wrap:anywhere}.eyebrow{font-size:.8rem;letter-spacing:.08em;text-transform:uppercase;color:#516d85}.banner{border-left:4px solid #b47413;background:#fff6e7;padding:12px 16px}.instructions,.clip{background:#fff;border:1px solid #d7e0e9;border-radius:12px;padding:22px;margin:22px 0}.instructions li{margin:.4em 0}.clip{scroll-margin-top:18px}.clip-heading{display:flex;align-items:flex-start;gap:12px}.clip-heading h2{flex:1}.clip-heading>a{white-space:nowrap;font-size:.85rem}.number{background:#223f5c;color:#fff;border-radius:6px;padding:2px 8px;font-weight:650}.source,.muted{color:#52697e;font-size:.83rem}.source code{font-size:.75rem}audio{width:100%;margin:10px 0}.review-prompt{font-size:.93rem}.machine{margin-top:18px;border-top:1px solid #dce4eb;padding-top:14px}summary{cursor:pointer;color:#195a91;font-weight:600;padding:6px 0}details[open]>summary{margin-bottom:14px}.status{background:#f1f5fa;padding:10px 14px;border-radius:6px}img{display:block;max-width:100%;height:auto;margin:20px auto}table{border-collapse:collapse;min-width:380px;font-size:.85rem}th,td{padding:8px 12px;text-align:left;border-bottom:1px solid #dce4eb;white-space:nowrap}th{background:#f2f5f8}.table-scroll{overflow-x:auto}nav{display:flex;flex-wrap:wrap;gap:7px;margin:18px 0}nav a{padding:5px 9px;border:1px solid #c9d7e3;border-radius:6px;text-decoration:none;background:#fff;font-size:.86rem}.download{display:inline-block;padding:8px 14px;background:#223f5c;color:#fff;border-radius:7px;text-decoration:none}footer{font-size:.82rem;color:#52697e}@media(max-width:650px){main{padding:16px 12px 36px}.instructions,.clip{padding:15px}.clip-heading{gap:8px}h1{font-size:1.65rem}table{min-width:300px}}
</style></head><body><main id="top"><p class="eyebrow">Orchestra study · Audio review</p><h1>Tempo: independent listening review</h1>
<div class="banner"><strong>Candidate-only results. No beat has been accepted.</strong><br>Audio timing has not been mapped to the motion-capture clock or Peter Keller’s newer score sections. This packet does not normalize FREQ-NESS frequencies.</div>
<section class="instructions"><h2>How to review</h2><ol>
<li>Listen to the original WAV before opening its machine-candidate panel. The plots, candidate values and automatic screening flags start hidden.</li>
<li>Identify the beat you hear near the beginning, middle and end. Record several consecutive beat timestamps in seconds from the start of this WAV, separated by semicolons. Note the beat level you chose. Replay or seek with the audio player as needed.</li>
<li>Fill in your independently measured BPM if available. Use the early/middle/late fields when the tempo changes; leave an overall BPM blank when one number would be misleading.</li>
<li>Use <code>accepted</code> only for a stable beat you independently established, <code>variable</code> for changing tempo, <code>rejected</code> for an unsuitable clip, or <code>unresolved</code> when undecided. Blank remains unresolved. A missing or ambiguous beat is a valid outcome; do not force a number.</li>
<li>Record your name, review date (YYYY-MM-DD), beat level, evidence and reference method (<code>manual_listening</code>, <code>manual_tapping</code>, <code>manual_counting</code> or <code>score_and_listening</code>), then reveal the candidates to compare. Tapping decisions require at least three recorded beat timestamps. Final decisions also require the pinned source fields in the template. Candidate agreement is not a substitute for the independent listening reference.</li></ol>
<a class="download" href="manual_reference_template.csv" download>Download blank manual-reference CSV</a>
<p class="muted">The template contains source identity only. Every reference, reviewer and notes field starts blank. Save your completed copy separately; this HTML page does not save listening judgments.</p></section>
<nav aria-label="Audio clips">''' + ''.join(nav) + '</nav>' + ''.join(cards) + '''
<footer>Original WAV files remain in place. Use the local server rooted at the study directory so the relative audio links resolve. The reference CSV is applied separately by <code>FREQNESS_Orchestra_TempoReview.m</code>; this page does not accept or normalize any tempo. Optional plots remain original MATLAB exports.</footer>
</main></body></html>'''
    output.mkdir(parents=True, exist_ok=True)
    csv_file = output / 'manual_reference_template.csv'
    if not csv_file.exists():
        with csv_file.open('w', encoding='utf-8', newline='') as stream:
            writer = csv.DictWriter(stream, fieldnames=REFERENCE_FIELDS)
            writer.writeheader()
            writer.writerows(reference_rows)
        template_status = 'created blank template'
    else:
        with csv_file.open(newline='', encoding='utf-8-sig') as stream:
            reader = csv.DictReader(stream)
            existing_fields, existing_rows = reader.fieldnames or [], list(reader)
        identity_fields = REFERENCE_FIELDS[:REFERENCE_FIELDS.index('reference_status')]
        if not set(REFERENCE_FIELDS).issubset(existing_fields) or len(existing_rows) != len(reference_rows):
            raise ValueError('Existing reference template has a different schema/selection; use a new output directory. It was preserved.')
        if any(any(old.get(field, '') != str(new[field]) for field in identity_fields)
               for old, new in zip(existing_rows, reference_rows)):
            raise ValueError('Existing reference template pins different sources; use a new output directory. It was preserved.')
        template_status = 'preserved existing template without overwriting review entries'
    html_file = output / 'index.html'
    temporary = output / '.index.html.tmp'
    temporary.write_text(document, encoding='utf-8')
    temporary.replace(html_file)
    packet_manifest = {
        'source_catalog': str(results_file), 'source_catalog_sha256': source_catalog_sha256,
        'clips': len(observations), 'unavailable_or_unselected': len(unavailable),
        'candidate_only': True, 'references_prepopulated': False,
        'reference_csv': str(csv_file), 'html_file': str(html_file),
        'template_status': template_status,
    }
    (output / 'packet_manifest.json').write_text(json.dumps(packet_manifest, indent=2), encoding='utf-8')
    return packet_manifest



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--results', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--study-root', type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument('--plots-dir', type=Path, help='Optional original pilot_01.png etc.; requires the matching pilot bundle.')
    args = parser.parse_args()
    print(json.dumps(build(args.results.resolve(), args.output_dir.resolve(), args.study_root.resolve(), args.plots_dir), indent=2))


if __name__ == '__main__':
    main()
