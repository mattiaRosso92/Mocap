"""Source-pinned blind audio packets; no tempo estimation or acceptance."""
import csv
import importlib.util
import json
from pathlib import Path
import struct
import tempfile
import unittest
import wave

MODULE_FILE = Path(__file__).resolve().parents[1] / 'build_orchestra_tempo_review.py'
SPEC = importlib.util.spec_from_file_location('orchestra_tempo_review', MODULE_FILE)
review = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(review)


class TempoReviewPacketTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.study = Path(self.directory.name)
        self.audio = self.study / 'clip.wav'
        with wave.open(str(self.audio), 'wb') as stream:
            stream.setparams((1, 2, 8000, 0, 'NONE', 'not compressed'))
            stream.writeframes(struct.pack('<' + 'h' * 800, *([1] * 800)))
        self.motion = self.study / 'clip.csv'
        self.motion.write_text('x,y\n1,2\n')
        self.manifest = self.study / 'manifest.csv'
        self.manifest.write_text('index,label,file,audio_file\n1,A,clip.csv,clip.wav\n')
        self.observation = dict(piece='carmen', recording='D1R1', segment_index=1,
            segment_label='A', audio_file=str(self.audio),
            audio_sha256=review.sha256_file(self.audio), audio_duration_s=.1,
            manifest_file=str(self.manifest), manifest_sha256=review.sha256_file(self.manifest),
            source_csv=str(self.motion), status='needs_review', eligible_flag=False,
            tempo_bpm=None, beat_hz=None, screening_pass_flag=False,
            review_reasons=['competing_periodicity_peaks'], whole_candidate_bpm=[60, 120, 180],
            whole_candidate_strength=[.8, .7, .6], candidate_bpm=[[], [], []],
            candidate_strength=[[], [], []], frame_times_s=[], window_start_s=[], window_end_s=[])
        self.catalog = self.study / 'candidates.json'
        self.output = self.study / 'packet'
        self.write_catalog()

    def write_catalog(self, observations=None, **kwargs):
        self.catalog.write_text(json.dumps(dict(observations=observations or [self.observation], **kwargs)))

    def build(self, **kwargs):
        return review.build(self.catalog, self.output, self.study, **kwargs)

    def read_references(self):
        with (self.output / 'manual_reference_template.csv').open(newline='') as stream:
            return list(csv.DictReader(stream))

    def write_references(self, rows):
        with (self.output / 'manual_reference_template.csv').open('w', newline='') as stream:
            writer = csv.DictWriter(stream, fieldnames=review.REFERENCE_FIELDS)
            writer.writeheader()
            writer.writerows(rows)

    def test_blind_packet_preserves_exact_sources_and_blank_human_fields(self):
        packet = self.build()
        html = (self.output / 'index.html').read_text()
        self.assertIn('<details class="machine">', html)
        self.assertNotIn('<details class="machine" open', html)
        self.assertLess(html.index('<audio controls'), html.index('<details class="machine">'))
        self.assertIn('No complete analysis windows', html)
        self.assertIn('not normalize FREQ-NESS', html)
        self.assertEqual(packet['clips'], 1)
        self.assertTrue(packet['candidate_only'])
        row = self.read_references()[0]
        self.assertEqual(row['source_catalog_sha256'], review.sha256_file(self.catalog))
        self.assertEqual(row['source_csv_sha256'], review.sha256_file(self.motion))
        self.assertEqual(row['manifest_sha256'], review.sha256_file(self.manifest))
        self.assertEqual(row['audio_file'], 'clip.wav')
        for field in review.REFERENCE_FIELDS[review.REFERENCE_FIELDS.index('reference_status'):]:
            self.assertEqual(row[field], '')

    def test_rebuild_preserves_human_entries_and_rejects_changed_source_identity(self):
        self.build()
        rows = self.read_references()
        rows[0].update(reference_status='accepted', reference_bpm='120', reviewer='Human')
        self.write_references(rows)
        before = (self.output / 'manual_reference_template.csv').read_bytes()
        self.build()
        self.assertEqual((self.output / 'manual_reference_template.csv').read_bytes(), before)
        self.motion.write_text('x,y\n2,3\n')
        with self.assertRaisesRegex(ValueError, 'pins different sources'):
            self.build()
        self.assertEqual((self.output / 'manual_reference_template.csv').read_bytes(), before)

    def test_stale_wav_manifest_and_mapping_are_rejected(self):
        self.audio.write_bytes(self.audio.read_bytes() + b'changed')
        with self.assertRaisesRegex(ValueError, 'WAV no longer matches'):
            self.build()
        self.observation['audio_sha256'] = review.sha256_file(self.audio)
        self.write_catalog()
        self.manifest.write_text('index,label,file,audio_file\n1,B,clip.csv,clip.wav\n')
        with self.assertRaisesRegex(ValueError, 'Manifest no longer matches'):
            self.build()
        self.observation['manifest_sha256'] = review.sha256_file(self.manifest)
        self.write_catalog()
        with self.assertRaisesRegex(ValueError, 'mapping disagrees'):
            self.build()

    def test_accepted_scalar_and_duplicate_keys_never_enter_candidate_packet(self):
        self.observation['beat_hz'] = 2
        self.write_catalog()
        with self.assertRaisesRegex(ValueError, 'candidate-only'):
            self.build()
        self.observation['beat_hz'] = None
        self.write_catalog([self.observation, dict(self.observation)])
        with self.assertRaisesRegex(ValueError, 'segment keys must be unique'):
            self.build()
        self.observation['segment_index'] = 1.5
        self.write_catalog()
        with self.assertRaisesRegex(ValueError, 'positive integer'):
            self.build()

    def test_unselected_rows_are_counted_without_inventing_reviewable_audio(self):
        missing = dict(self.observation, status='not_selected', segment_index=2, segment_label='B')
        unmapped = dict(self.observation, status='needs_section_mapping', segment_index=3, segment_label='C')
        unannotated = dict(self.observation, status='needs_score_annotation', segment_index=4, segment_label='D')
        self.write_catalog([self.observation, missing, unmapped, unannotated])
        packet = self.build()
        self.assertEqual(packet['clips'], 1)
        self.assertEqual(packet['unavailable_or_unselected'], 3)
        self.assertEqual(len(self.read_references()), 1)

    def test_original_plots_require_verified_selection_order(self):
        plots = self.study / 'plots'
        plots.mkdir()
        (plots / 'pilot_01.png').write_bytes(b'fixture: not rendered')
        with self.assertRaisesRegex(ValueError, 'matching pilot selection'):
            self.build(plots_dir=plots)
        selection = [dict(wav_file=str(self.audio), piece='carmen', recording='D1R1', segment_label='A')]
        self.write_catalog(selection=selection)
        self.build(plots_dir=plots)
        html = (self.output / 'index.html').read_text()
        self.assertIn('../plots/pilot_01.png', html)
        self.assertLess(html.index('<details class="machine">'), html.index('../plots/pilot_01.png'))

    def test_invalid_candidate_shapes_fail_instead_of_changing_dimensions(self):
        self.observation.update(frame_times_s=[4, 5], candidate_bpm=[[60, 61], [120]],
                                candidate_strength=[[1, 1], [.5, .5]])
        self.write_catalog()
        with self.assertRaisesRegex(ValueError, 'candidate x window'):
            self.build()

    def test_edge_interval_is_visible_without_changing_original_audio_or_human_times(self):
        self.observation.update(edge_exclusion_seconds=.01, usable_duration_s=.08,
                                usable_start_s=.01, usable_end_s=.09)
        self.write_catalog(estimation_contract_version=4)
        audio_before = self.audio.read_bytes()
        self.build()
        html = (self.output / 'index.html').read_text()
        self.assertIn('10 ms per end', html)
        self.assertIn('0.01–0.09 s (0.08 s usable)', html)
        self.assertIn('Whole analysed interval candidates', html)
        self.assertIn('player retains the complete source audio', html)
        self.assertEqual(self.audio.read_bytes(), audio_before)
        self.assertEqual(self.read_references()[0]['early_beat_times_s'], '')

    def test_empty_and_malformed_edge_intervals_are_distinguished(self):
        self.observation.update(edge_exclusion_seconds=.05, usable_duration_s=0,
                                usable_start_s=None, usable_end_s=None,
                                whole_candidate_bpm=[None]*3, whole_candidate_strength=[None]*3)
        self.write_catalog(estimation_contract_version=4)
        self.build()
        self.assertIn('empty; no audio remains for MIR estimation',
                      (self.output / 'index.html').read_text())
        self.observation.update(usable_duration_s=.05, usable_start_s=.08, usable_end_s=.03)
        self.write_catalog(estimation_contract_version=4)
        with self.assertRaisesRegex(ValueError, 'Invalid usable WAV interval'):
            self.build()
        del self.observation['usable_start_s']
        self.write_catalog(estimation_contract_version=4)
        with self.assertRaisesRegex(ValueError, 'interval metadata'):
            self.build()


if __name__ == '__main__':
    unittest.main()
