#!/usr/bin/env python3
"""Validate the v2 delivery and build the existing MATLAB input layout.

Original CSV/WAV files stay untouched. Relative links remain inside the v2
package; manifests use the CSV's original frame indices, never audio-derived
motion bounds. Requires numpy/pandas. This prepares inputs, not an analysis
approval: the configured motion clock and track/score-part mapping remain
unresolved. Changed generated files require an explicit --overwrite.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import os
from pathlib import Path
import re
import wave

import numpy as np
import pandas as pd


PIECES = {'Barber': 'strings', 'Bizet': 'carmen', 'Rossini': 'siviglia',
          'Saeverud': 'giant', 'Tchaikovsky': 'juliet'}
MANIFEST_FIELDS = ['index', 'label', 'score_section', 'start_row_index',
                   'end_row_index_exclusive', 'frames', 'file', 'audio_file',
                   'source_status', 'motion_sha256', 'audio_sha256',
                   'audio_duration_s', 'motion_duration_at_configured_rate_s',
                   'implied_frame_rate_hz', 'audio_motion_alignment_status']


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def read_motion(path):
    data = pd.read_csv(path, float_precision='round_trip')
    columns = list(data.columns)
    if len(columns) < 3 or columns[0] != 'frame' or (len(columns)-1) % 2:
        raise ValueError(f'Expected frame plus ordered numeric XY pairs: {path}')
    tracks = [re.fullmatch(r'([1-9]\d*)x', name) for name in columns[1::2]]
    if (not all(tracks) or len({match[1] for match in tracks}) != len(tracks)
            or columns[2::2] != [match[1]+'y' for match in tracks]):
        raise ValueError(f'Invalid or repeated XY track IDs: {path}')
    values = data.to_numpy(dtype=float)  # [time x (frame + XY channels)].
    frames = values[:, 0]
    if (not len(frames) or not np.isfinite(values).all()
            or not np.all(frames == np.floor(frames)) or frames[0] < 1
            or not np.all(np.diff(frames) == 1)):
        raise ValueError(f'Expected finite data with consecutive positive integer frames: {path}')
    return columns, values


def audio_info(path):
    with wave.open(str(path)) as stream:
        npnts, srate = stream.getnframes(), stream.getframerate()
        if npnts == 0:
            raise ValueError(f'Empty WAV: {path}')
        return {'audio_duration_s': npnts/srate, 'audio_npnts': npnts,
                'audio_srate': srate, 'audio_channels': stream.getnchannels()}


def prepare(study, dataset, configured_srate=25, overwrite=False):
    study, dataset = Path(study).resolve(), Path(dataset).resolve()
    if not np.isfinite(configured_srate) or configured_srate <= 0:
        raise ValueError('Configured sampling rate must be finite and positive.')
    annotations = study / 'Sections_annotations'
    priors = pd.read_csv(annotations / 'tidy_subgroups.csv')
    expected = {}
    for composer in PIECES:
        ids = priors.loc[priors.Piece == composer, 'SectionNr'].to_numpy(dtype=float)
        if not len(ids) or not np.isfinite(ids).all() or not np.all((ids > 0) & (ids == np.floor(ids))):
            raise ValueError(f'Missing or invalid score sections for {composer}.')
        expected[composer] = sorted(set(ids.astype(int)))

    # Validate all sources before writing manifests or links. No new clock or
    # section boundaries are inferred. Sxx is the delivered score-section ID.
    full_files = sorted((dataset / 'full-piece-data').glob('*/*/*/movement.csv'))
    if not full_files:
        raise ValueError('No v2 full-piece movement.csv files found.')
    links, files, records, sections, missing, seen = {}, {}, [], [], [], set()
    for full_file in full_files:
        composer, condition, recording = full_file.relative_to(dataset / 'full-piece-data').parts[:3]
        piece = PIECES[composer]
        if (piece, recording) in seen:
            raise ValueError(f'Duplicate recording: {piece}/{recording}')
        seen.add((piece, recording))
        columns, full_values = read_motion(full_file)
        if full_values[0, 0] != 1:
            raise ValueError(f'Full recording must begin at frame 1: {full_file}')
        full_audio = full_file.with_name('audio.wav')
        record = dict(piece=piece, composer=composer, condition=condition, recording=recording,
                      source=str(full_file.relative_to(dataset)), sha256=sha256_file(full_file),
                      frames=len(full_values), tracks=(len(columns)-1)//2,
                      audio_source=str(full_audio.relative_to(dataset)),
                      audio_sha256=sha256_file(full_audio), **audio_info(full_audio))
        records.append(record)
        links[dataset / 'data/full-piece-data-fixed-despiked' / piece / (recording+'.csv')] = full_file
        section_root = dataset / 'sections-piece-data' / composer / condition / recording
        section_dirs = sorted(path for path in section_root.iterdir() if path.is_dir())
        provided = {}
        for folder in section_dirs:
            match = re.fullmatch(r'S(\d+)', folder.name)
            if not match or int(match[1]) not in expected[composer] or int(match[1]) in provided:
                raise ValueError(f'Invalid, duplicate or unannotated section folder: {folder}')
            provided[int(match[1])] = folder
        output = dataset / 'data/segment-piece-data-fixed-despiked' / piece / recording
        manifest_rows, previous_end = [], 0
        for section in expected[composer]:
            label = f'S{section:02d}'
            row = dict(index=int(section), label=label, score_section=int(section),
                       file=label+'.csv', audio_file=label+'.wav',
                       source_status='missing_source', audio_motion_alignment_status='unresolved')
            if section not in provided:
                missing.append(dict(piece=piece, recording=recording, score_section=int(section)))
                manifest_rows.append(row)
                continue
            folder = provided[section]
            motion, audio = folder / 'movement.csv', folder / 'audio.wav'
            section_columns, values = read_motion(motion)
            start, end = int(values[0, 0])-1, int(values[-1, 0])
            if (section_columns != columns or start < previous_end or end > len(full_values)
                    or not np.array_equal(values, full_values[start:end, :])):
                raise ValueError(f'Section must be an ordered, non-overlapping exact full-motion slice: {motion}')
            previous_end = end
            wav = audio_info(audio)
            row.update(start_row_index=start, end_row_index_exclusive=end, frames=len(values),
                       source_status='available', motion_sha256=sha256_file(motion),
                       audio_sha256=sha256_file(audio), audio_duration_s=wav['audio_duration_s'],
                       motion_duration_at_configured_rate_s=len(values)/configured_srate,
                       implied_frame_rate_hz=len(values)/wav['audio_duration_s'])
            manifest_rows.append(row)
            sections.append(dict(piece=piece, recording=recording, **row))
            links[output / row['file']] = motion
            links[output / row['audio_file']] = audio
        buffer = io.StringIO(newline='')
        writer = csv.DictWriter(buffer, fieldnames=MANIFEST_FIELDS)
        writer.writeheader()
        writer.writerows(manifest_rows)
        files[output / 'segments_manifest.csv'] = buffer.getvalue().encode('utf-8')

    # Catch deliveries that contain sections for a missing/misnamed recording.
    discovered = {folder.parent for folder in (dataset / 'sections-piece-data').glob('*/*/*/S*') if folder.is_dir()}
    if discovered != {dataset / 'sections-piece-data' / row['composer'] / row['condition'] / row['recording'] for row in records}:
        raise ValueError('Full-piece and section recording directories do not correspond.')
    provenance = []
    for source in sorted(annotations.iterdir()) + [study / 'orchestra_provisional_labels.csv']:
        if not source.is_file() or source.name.startswith('.'):
            continue
        target = dataset / 'annotations' / source.name
        files[target] = source.read_bytes()
        provenance.append(dict(file=str(target.relative_to(dataset)), source=str(source), sha256=sha256_file(source)))
    errors = [abs(row['motion_duration_at_configured_rate_s']-row['audio_duration_s']) for row in sections]
    diagnostic_30 = [abs(row['frames']/30-row['audio_duration_s']) for row in sections]
    report = dict(contract_version=1, configured_motion_srate=configured_srate,
                  full_recordings=records, available_sections=sections, missing_sections=missing,
                  annotation_provenance=provenance,
                  annotation_status='Copies of existing PK tables/report; no revised annotations supplied in v2.',
                  section_id_source='Explicit delivered Sxx folders; PK accepted section audio on 2026-12-04.',
                  motion_bounds_source='Original CSV frame column; zero-based start, exclusive end in manifests.',
                  audio_motion_alignment_status='unresolved',
                  median_duration_difference_at_configured_rate_s=float(np.median(errors)),
                  median_duration_difference_at_diagnostic_30hz_s=float(np.median(diagnostic_30)),
                  sections_within_50ms_at_diagnostic_30hz=int(np.sum(np.array(diagnostic_30) <= .05)),
                  full_analysis_ready=False,
                  blockers=['Resolve effective trajectory sampling rate and recording-specific audio/motion correspondence.',
                            'Resolve missing score-section pairs listed in missing_sections.',
                            'Verify numeric track identities and map them to score parts before Playing/Silent runs.'])
    files[dataset / 'documentation/input_readiness.json'] = (json.dumps(report, indent=2, allow_nan=False)+'\n').encode('utf-8')
    # Refuse replacing originals, foreign links or changed generated metadata
    # unless explicitly requested. Unchanged reruns preserve timestamps.
    for target, source in links.items():
        if not source.resolve().is_relative_to(dataset):
            raise ValueError(f'Adapter links must remain inside v2: {source}')
        if target.is_symlink():
            if target.resolve() != source.resolve():
                raise FileExistsError(f'Conflicting adapter link: {target}')
        elif target.exists():
            raise FileExistsError(f'Adapter would replace an existing file: {target}')
    for target, content in files.items():
        if target.is_symlink():
            raise FileExistsError(f'Generated metadata must not replace a symlink: {target}')
        if target.exists() and target.read_bytes() != content and not overwrite:
            raise FileExistsError(f'Changed generated file; inspect before --overwrite: {target}')
    for target, source in links.items():
        if not target.is_symlink():
            target.parent.mkdir(parents=True, exist_ok=True)
            target.symlink_to(os.path.relpath(source, target.parent))
    for target, content in files.items():
        if not target.exists() or target.read_bytes() != content:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(content)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--study', type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument('--dataset', type=Path)
    parser.add_argument('--configured-srate', type=float, default=25)
    parser.add_argument('--overwrite', action='store_true')
    parser.add_argument('--provisional-activity', action='store_true',
                        help='Apply the user-approved provisional subgroup assignments; never mark them reviewed.')
    args = parser.parse_args()
    report = prepare(args.study, args.dataset or args.study / 'concertproject_kiersten_v2',
                     args.configured_srate, args.overwrite)
    print(json.dumps({key: len(report[key]) for key in ('full_recordings', 'available_sections', 'missing_sections')}))
    print('Input layout prepared. Full rerun readiness: unresolved; inspect documentation/input_readiness.json.')
    if args.provisional_activity:
        catalog = prepare_provisional_activity(args.dataset or args.study / 'concertproject_kiersten_v2', args.overwrite)
        print(f"Provisional activity catalog: {len(catalog['observations'])} sections; review still required.")


def prepare_provisional_activity(dataset, overwrite=False):
    """Apply the explicit exploratory mapping approved on 4 December 2026.

    Strings/single instruments use their score subgroup; ambiguous numbered
    winds/brass/percussion use that subgroup's mean across score parts. A
    subgroup absent from the entire piece is assumed not playing. The two
    conductor tracks are active. These assumptions are never human review.
    """
    dataset = Path(dataset).resolve()
    annotations = dataset / 'annotations'
    labels_file = annotations / 'orchestra_provisional_labels.csv'
    proportions_file = annotations / 'tidy_subgroups.csv'
    with labels_file.open(newline='') as stream:
        label_rows = list(csv.DictReader(stream))
    labels = {int(row['track_id']): row['label'] for row in label_rows}
    if not labels or len(labels) != len(label_rows):
        raise ValueError(f'Provisional labels must contain unique trajectory IDs: {labels_file}')
    groups = {'ViolinA': 'Violin 1', 'ViolinB': 'Violin 2', 'Viola': 'Viola',
              'Cello': 'Cello', 'Bass': 'Bass', 'Harp': 'Harp', 'Flute': 'Flutes',
              'Oboe': 'Oboes', 'Clarinet': 'Clarinets', 'Bassoon': 'Bassoons',
              'Horn': 'Horns', 'Trumpet': 'Trumpets', 'Trombone': 'Trombones',
              'Tuba': 'Tuba', 'Timpani': 'Timpani', 'Percussion': 'Auxiliary Percussion'}
    lookup, piece_groups = {}, {}
    with proportions_file.open(newline='') as stream:
        for row in csv.DictReader(stream):
            key = row['Piece'], int(row['SectionNr']), row['Subgroup']
            value = float(row['Prop'])
            if not np.isfinite(value) or not 0 <= value <= 1:
                raise ValueError(f'Invalid bars-played fraction: {key}')
            if key in lookup and lookup[key] != value:
                raise ValueError(f'Conflicting subgroup fractions: {key}')
            lookup[key] = value
            piece_groups.setdefault(row['Piece'], set()).add(row['Subgroup'])
    composers = {piece: composer for composer, piece in PIECES.items()}
    observations = []
    for manifest in sorted((dataset / 'data/segment-piece-data-fixed-despiked').glob('*/*/segments_manifest.csv')):
        piece, recording = manifest.parent.parent.name, manifest.parent.name
        composer = composers[piece]
        full_motion = dataset / 'data/full-piece-data-fixed-despiked' / piece / (recording+'.csv')
        with full_motion.open(newline='') as stream:
            columns = next(csv.reader(stream))
        track_ids = [int(name[:-1]) for name in columns[1::2]]
        manifest_hash = sha256_file(manifest)
        with manifest.open(newline='') as stream:
            rows = list(csv.DictReader(stream))
        for row in rows:
            section = int(row['score_section'])
            proportions, assignments = [], []
            for track in track_ids:
                label = labels[track]  # Missing identities error; they never become silent zeros.
                if label.startswith('Conductor '):
                    proportions.append(1.0)
                    assignments.append('conductor_assumed_active')
                    continue
                stem = re.sub(r' \d+$', '', label)
                group = groups[stem]
                if group not in piece_groups[composer]:
                    proportions.append(0.0)
                    assignments.append(group+': absent_from_piece_score_assumed_not_playing')
                else:
                    proportions.append(lookup[(composer, section, group)])
                    assignments.append(group+': score_subgroup_proportion')
            observations.append(dict(piece=piece, recording=recording,
                segment_index=int(row['index']), segment_label=row['label'], score_section=section,
                manifest_sha256=manifest_hash, status='provisional', track_ids=track_ids,
                playing_proportion=proportions, proportion_basis='bars_played',
                annotation_source='PK tidy_subgroups.csv; user-approved provisional track/subgroup mapping 2026-12-04',
                track_assignments=assignments, source_status=row['source_status']))
    if not observations:
        raise ValueError('Prepared movement manifests are required before activity assignment.')
    catalog = dict(contract_version=2, analysis_unit='existing_movement_segment',
                   assignment_policy='provisional_subgroup', reviewed=False,
                   authorization='User approved exploratory subgroup mapping on 2026-12-04',
                   labels_sha256=sha256_file(labels_file), annotations_sha256=sha256_file(proportions_file),
                   assumptions=['Violin A/B = score Violin 1/2.',
                                'Ambiguous individual parts use the instrument-subgroup mean.',
                                'Conductor tracks are active; score-absent subgroups are not playing.',
                                'Playing >=20% and Silent <20% are exact complements; proportions measure bars, not time.'],
                   observations=observations)
    target = annotations / 'provisional_activity_catalog.json'
    content = (json.dumps(catalog, indent=2, allow_nan=False)+'\n').encode('utf-8')
    if target.exists() and target.read_bytes() != content and not overwrite:
        raise FileExistsError(f'Changed activity catalog; inspect before --overwrite: {target}')
    if not target.exists() or target.read_bytes() != content:
        target.write_bytes(content)
    return catalog


if __name__ == '__main__':
    main()
