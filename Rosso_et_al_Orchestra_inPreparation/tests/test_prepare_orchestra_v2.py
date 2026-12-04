"""Preserve original data and derive continuous-motion bounds from frame IDs."""
import csv
import importlib.util
from pathlib import Path
import tempfile
import unittest
import wave

MODULE = Path(__file__).resolve().parents[1] / 'prepare_orchestra_v2.py'
SPEC = importlib.util.spec_from_file_location('prepare_orchestra_v2', MODULE)
prepare_v2 = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(prepare_v2)


class PrepareV2Tests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.study = Path(temporary.name)
        self.dataset = self.study / 'concertproject_kiersten_v2'
        annotations = self.study / 'Sections_annotations'
        annotations.mkdir()
        (annotations / 'tidy_subgroups.csv').write_text(
            'Piece,SectionNr,TempoBPM\n'+''.join(
                f'{composer},{section},120\n' for composer in prepare_v2.PIECES for section in (1, 2)))
        (self.study / 'orchestra_provisional_labels.csv').write_text('track_id,label\n1,provisional\n')
        self.full = self.dataset / 'full-piece-data/Bizet/rehearsal/example'
        self.section = self.dataset / 'sections-piece-data/Bizet/rehearsal/example/S02'
        for folder in (self.full, self.section):
            folder.mkdir(parents=True)
            with wave.open(str(folder / 'audio.wav'), 'wb') as stream:
                stream.setparams((1, 2, 1000, 0, 'NONE', 'not compressed'))
                stream.writeframes(b'\x01\x00' * 100)
        self.rows = ['frame,1x,1y\n']+[f'{i},{i*.25},{i*.5}\n' for i in range(1, 11)]
        (self.full / 'movement.csv').write_text(''.join(self.rows))
        (self.section / 'movement.csv').write_text(self.rows[0]+''.join(self.rows[4:7]))
        self.manifest = self.dataset / 'data/segment-piece-data-fixed-despiked/carmen/example/segments_manifest.csv'

    def prepare(self, **kwargs):
        return prepare_v2.prepare(self.study, self.dataset, **kwargs)

    def test_exact_slice_bounds_missing_section_and_internal_links(self):
        before = prepare_v2.sha256_file(self.section / 'movement.csv')
        report = self.prepare()
        with self.manifest.open() as stream:
            rows = list(csv.DictReader(stream))
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[0]['source_status'], 'missing_source')
        self.assertEqual(rows[0]['start_row_index'], '')
        self.assertFalse((self.manifest.parent / 'S01.csv').exists())
        self.assertEqual([rows[1][key] for key in ('score_section', 'start_row_index', 'end_row_index_exclusive', 'frames')],
                         ['2', '3', '6', '3'])
        self.assertEqual(float(rows[1]['implied_frame_rate_hz']), 30)
        self.assertEqual(float(rows[1]['motion_duration_at_configured_rate_s']), .12)
        self.assertEqual(report['configured_motion_srate'], 25)
        self.assertFalse(report['full_analysis_ready'])
        self.assertEqual(len(report['missing_sections']), 1)
        link = self.manifest.parent / 'S02.csv'
        self.assertTrue(link.is_symlink())
        self.assertEqual(link.resolve(), (self.section / 'movement.csv').resolve())
        self.assertEqual(before, prepare_v2.sha256_file(link))
        self.assertEqual((self.dataset / 'annotations/tidy_subgroups.csv').read_bytes(),
                         (self.study / 'Sections_annotations/tidy_subgroups.csv').read_bytes())
        timestamp = self.manifest.stat().st_mtime_ns
        self.prepare()
        self.assertEqual(timestamp, self.manifest.stat().st_mtime_ns)

    def test_changed_motion_slice_fails_before_creating_adapter(self):
        (self.section / 'movement.csv').write_text('frame,1x,1y\n4,99,2\n5,1.25,2.5\n6,1.5,3\n')
        with self.assertRaisesRegex(ValueError, 'exact full-motion slice'):
            self.prepare()
        self.assertFalse((self.dataset / 'data').exists())

    def test_nonconsecutive_or_nonfinite_motion_is_rejected(self):
        for bad_rows in ('4,1,2\n6,1.5,3\n', '4,nan,2\n5,1.25,2.5\n'):
            with self.subTest(bad_rows=bad_rows):
                (self.section / 'movement.csv').write_text('frame,1x,1y\n'+bad_rows)
                with self.assertRaisesRegex(ValueError, 'finite data with consecutive'):
                    self.prepare()

    def test_unknown_section_cannot_be_assigned_to_score(self):
        self.section.rename(self.section.with_name('S99'))
        with self.assertRaisesRegex(ValueError, 'unannotated section'):
            self.prepare()

    def test_changed_metadata_requires_explicit_overwrite(self):
        self.prepare()
        with self.assertRaisesRegex(FileExistsError, '--overwrite'):
            self.prepare(configured_srate=30)
        self.assertIn('0.12', self.manifest.read_text())
        report = self.prepare(configured_srate=30, overwrite=True)
        self.assertEqual(report['configured_motion_srate'], 30)
        self.assertFalse(report['full_analysis_ready'])

    def test_existing_adapter_file_is_preserved(self):
        self.manifest.parent.mkdir(parents=True)
        original = self.manifest.parent / 'S02.csv'
        original.write_text('user file')
        with self.assertRaisesRegex(FileExistsError, 'existing file'):
            self.prepare(overwrite=True)
        self.assertEqual(original.read_text(), 'user file')

    def test_provisional_subgroups_preserve_assumptions_and_threshold_complements(self):
        annotations = self.study / 'Sections_annotations'
        (annotations / 'tidy_subgroups.csv').write_text(
            'Piece,SectionNr,TempoBPM,Subgroup,Prop\n'+''.join(
                f'{composer},{section},120,{group},{value}\n'
                for composer in prepare_v2.PIECES for section in (1, 2)
                for group, value in [('Violin 1', .2), ('Flutes', .199)]))
        (self.study / 'orchestra_provisional_labels.csv').write_text(
            'track_id,label\n1,Conductor L\n2,ViolinA 1\n3,Flute 2\n4,Harp 1\n')
        rows = ['frame,1x,1y,2x,2y,3x,3y,4x,4y\n']+[
            str(frame)+',1,2,3,4,5,6,7,8\n' for frame in range(1, 11)]
        (self.full / 'movement.csv').write_text(''.join(rows))
        (self.section / 'movement.csv').write_text(rows[0]+''.join(rows[4:7]))
        self.prepare()
        catalog = prepare_v2.prepare_provisional_activity(self.dataset)
        self.assertFalse(catalog['reviewed'])
        self.assertEqual(catalog['assignment_policy'], 'provisional_subgroup')
        self.assertEqual(len(catalog['observations']), 2)  # Missing source remains explicit.
        row = catalog['observations'][1]
        self.assertEqual(row['status'], 'provisional')
        self.assertEqual(row['playing_proportion'], [1, .2, .199, 0])
        self.assertEqual(row['track_ids'], [1, 2, 3, 4])
        self.assertIn('absent_from_piece_score', row['track_assignments'][3])
        self.assertEqual(row['manifest_sha256'], prepare_v2.sha256_file(self.manifest))
        playing = [value >= .2 for value in row['playing_proportion']]
        silent = [value < .2 for value in row['playing_proportion']]
        self.assertEqual(playing, [True, True, False, False])
        self.assertTrue(all(active != inactive for active, inactive in zip(playing, silent)))
        labels_file = self.dataset / 'annotations/orchestra_provisional_labels.csv'
        labels_file.write_text(labels_file.read_text()+'2,ViolinB 1\n')
        with self.assertRaisesRegex(ValueError, 'unique trajectory IDs'):
            prepare_v2.prepare_provisional_activity(self.dataset)


if __name__ == '__main__':
    unittest.main()
