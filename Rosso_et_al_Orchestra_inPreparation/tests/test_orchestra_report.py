"""Verify that explorer selections route to actual independent estimates."""
import importlib.util
import copy
import json
import tempfile
import unittest
from pathlib import Path

MODULE = Path(__file__).resolve().parents[1] / 'build_orchestra_report.py'
spec = importlib.util.spec_from_file_location('orchestra_report', MODULE)
report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(report)


class ReportTest(unittest.TestCase):
    def make_catalog(self, root, calibration, context='cropped_segment'):
        path = root / calibration / '03_Visualization' / 'magnitude'
        stage = path / 'segment_piece'
        stage.mkdir(parents=True)
        files = []
        for name in ['matrix', 'activation', 'xy_norm', 'leading', 'h2']:
            p = stage / (name + '.png')
            p.write_bytes(b'fixture')
            files.append(str(p))
        settings = {'filter_width_calibration': calibration, 'color_first': [1, 0, 0],
                    'color_last': [0, 0.5, 1], 'color_concert': [0.5, 0, 1]}
        observation = {'piece': 'carmen', 'recording': 'carmenD2-full-R1',
            'recording_label': 'D2 / R1', 'segment_index': 1, 'segment_label': 'Start',
            'ntracks': 2, 'npnts': 500, 'srate': 25, 'srate_confirmed': True,
            'timing_provenance': {'srate_confirmation_source': 'user'},
            'filter_width_calibration': calibration, 'peak_frequency': 2,
            'peak_value': 30, 'boundary_peak': False, 'peak_tie_count': 1,
            'figure_files': files[:3], 'figure_roles': ['matrix', 'activation', 'xy_norm']}
        overlay = {'piece': 'carmen', 'recording': observation['recording'],
            'title': 'Carmen', 'labels': 'Start', 'ncurves': 1, 'figure_files': files[3:]}
        catalog = {'settings': settings, 'observations': observation, 'overlays': overlay}
        if context == 'continuous_recording':
            catalog['filter_context'] = context
            observation.update(filter_context=context, covariance_n_samples=500,
                covariance_duration_s=20, filter_context_n_samples=5000, filter_context_duration_s=200)
        (stage / 'figure_catalog.json').write_text(json.dumps(catalog))
        return path

    def test_continuous_defaults_and_retains_distinct_crop_and_full_results(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            paths = []
            for calibration in ['physical', 'legacy']:
                cropped = self.make_catalog(root / 'cropped', calibration)
                continuous = self.make_catalog(root / 'continuous', calibration, 'continuous_recording')
                paths.extend([cropped, continuous])
                full = cropped / 'full_piece'
                full.mkdir()
                catalog = json.loads((cropped / 'segment_piece' / 'figure_catalog.json').read_text())
                catalog['filter_context'] = 'full_recording'
                catalog['observations'].update(segment_label='', segment_index=0, npnts=5000)
                (full / 'figure_catalog.json').write_text(json.dumps(catalog))
            result = report.build_report(paths, root / 'report')
            self.assertEqual(result['default_filter_context'], 'continuous_recording')
            self.assertEqual(result['filter_contexts'], ['continuous_recording', 'cropped_segment'])
            payload = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            for calibration in ['physical', 'legacy']:
                base = payload['datasets'][calibration+':hz']
                continuous = payload['datasets'][calibration+':hz:continuous_recording']
                self.assertEqual(set(base), {'full_piece', 'segment_piece'})
                self.assertEqual(set(continuous), {'segment_piece'})
                old = base['segment_piece']['observations'][0]
                new = continuous['segment_piece']['observations'][0]
                self.assertNotEqual(old['figures']['matrix'], new['figures']['matrix'])
                self.assertEqual(new['npnts'], 500)
                self.assertEqual(new['covariance_n_samples'], 500)
                self.assertEqual(new['filter_context_n_samples'], 5000)
                self.assertEqual(base['full_piece']['observations'][0]['npnts'], 5000)
            page = (root / 'report' / 'segments.html').read_text()
            self.assertLess(page.index('id="filter-context"'), page.index('<nav>'))
            self.assertIn('context:context.value', page)
            self.assertIn("context.disabled=stage==='full_piece'", page)
            self.assertIn("reference.disabled=stage==='full_piece'", page)
            self.assertIn("fullBase=DATA.datasets[calibration.value+':hz']", page)
            self.assertIn("reference.value=stage==='full_piece'?'hz'", page)

    def test_context_and_duration_mismatch_cannot_be_published(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            path = self.make_catalog(root, 'physical', 'continuous_recording')
            file = path / 'segment_piece' / 'figure_catalog.json'
            original = file.read_text()
            for field, value in [('filter_context', 'cropped_segment'),
                                 ('covariance_n_samples', 6000),
                                 ('filter_context_duration_s', 20),
                                 ('covariance_duration_s', float('nan'))]:
                catalog = json.loads(original)
                catalog['observations'][field] = value
                file.write_text(json.dumps(catalog))
                with self.subTest(field=field), self.assertRaises(ValueError):
                    report.build_report(path, root / 'report')
            catalog = json.loads(original)
            del catalog['observations']['filter_context']
            file.write_text(json.dumps(catalog))
            with self.assertRaisesRegex(ValueError, 'filter context disagrees'):
                report.build_report(path, root / 'report')
            catalog['filter_context'] = 'unknown'
            file.write_text(json.dumps(catalog))
            with self.assertRaisesRegex(ValueError, 'Invalid filter context'):
                report.build_report(path, root / 'report')

    def test_continuous_only_catalog_retains_frequency_reference(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            path = self.make_catalog(root, 'physical', 'continuous_recording')
            result = report.build_report(path, root / 'report')
            self.assertEqual(result['frequency_references'], ['hz'])
            self.assertEqual(result['default_filter_context'], 'continuous_recording')
            payload = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            self.assertNotIn('physical:hz', payload['datasets'])

    def test_independent_calibrations_and_magnitude_roles(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            legacy = self.make_catalog(root, 'legacy')
            physical = self.make_catalog(root, 'physical')
            output = root / 'report'
            result = report.build_report([legacy, physical], output)
            self.assertEqual(result['default_calibration'], 'physical')
            self.assertEqual(result['original_figures'], 10)
            catalog = json.loads((output / 'figure_catalog.json').read_text())
            for calibration in ['legacy', 'physical']:
                observed = catalog['datasets'][calibration+':hz']['segment_piece']['observations'][0]
                self.assertEqual(observed['filter_width_calibration'], calibration)
                self.assertEqual(set(observed['figures']), {'matrix', 'activation', 'xy_norm'})
                self.assertIn('/'+calibration+'/', observed['figures']['xy_norm'])
            page = (output / 'segments.html').read_text()
            self.assertLess(page.index('id="calibration"'), page.index('<nav>'))
            self.assertIn('data-kind="xy_norm"', page)
            self.assertIn('history.replaceState', page)
            self.assertIn('disabled>Frequency / beat', page)

    def test_reject_duplicate_calibration_catalog(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            physical = self.make_catalog(root, 'physical')
            with self.assertRaisesRegex(ValueError, 'Duplicate catalog'):
                report.build_report([physical, physical], root / 'report')

    def test_historical_activity_metadata_stays_distinct_from_measured(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            physical = self.make_catalog(root, 'physical')
            file = physical / 'segment_piece' / 'figure_catalog.json'
            catalog = json.loads(file.read_text())
            catalog['settings']['marker_noise_policy'] = 'independent_white_noise'
            marker_info = {'policy': 'independent_white_noise', 'activity_status': 'reviewed',
                'scope': 'complete_filtering_input', 'annotation_source': 'reviewed fixture',
                'bad_markers': [2], 'excluded_track_ids': [42], 'noise_sd_ratio': 1e-6, 'seed': 0,
                'observation': {'status': 'reviewed', 'track_ids': [7, 42], 'playing_status': ['partial', 'inactive']},
                'toolbox_info': {'policy': 'independent_white_noise', 'noise_sd_ratio': 1e-6,
                                 'seed': 0, 'applied_flag': True}}
            catalog['observations'].update(marker_noise=marker_info, replaced_marker_count=1)
            catalog['overlays']['marker_noise_flag'] = True
            file.write_text(json.dumps(catalog))
            report.build_report(physical, root / 'report')
            payload = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            observed = payload['datasets']['physical:hz:inactive_only']['segment_piece']['observations'][0]
            self.assertEqual(observed['marker_noise'], marker_info)
            self.assertEqual(observed['replaced_marker_count'], 1)
            self.assertIn('id="activity-context"', (root / 'report' / 'segments.html').read_text())
            legacy = self.make_catalog(root, 'legacy')
            report.build_report([physical, legacy], root / 'mixed_report')
            mixed = json.loads((root / 'mixed_report' / 'figure_catalog.json').read_text())
            self.assertEqual(set(mixed['orchestra_modes']), {'measured', 'inactive_only'})
            for field, value in [('bad_markers', [1]), ('excluded_track_ids', [7]),
                                 ('noise_sd_ratio', 0), ('seed', -1), ('activity_status', 'unreviewed')]:
                invalid = copy.deepcopy(catalog)
                invalid['observations']['marker_noise'][field] = value
                file.write_text(json.dumps(invalid))
                with self.subTest(field=field), self.assertRaisesRegex(ValueError, 'marker replacement provenance'):
                    report.build_report(physical, root / 'invalid_report')
            invalid = copy.deepcopy(catalog)
            invalid['observations']['marker_noise']['observation']['playing_status'][0] = 'unknown'
            file.write_text(json.dumps(invalid))
            with self.assertRaisesRegex(ValueError, 'marker replacement provenance'):
                report.build_report(physical, root / 'invalid_report')

    def test_playing_silent_switch_uses_complementary_masks_and_pinned_threshold(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            paths = []
            for mode in ['playing', 'silent']:
                path = self.make_catalog(root / mode, 'physical', 'continuous_recording')
                paths.append(path)
                file = path / 'segment_piece' / 'figure_catalog.json'
                catalog = json.loads(file.read_text())
                catalog['settings'].update(marker_noise_policy='independent_white_noise',
                    orchestra_mode=mode, playing_threshold=.2, proportion_basis='bars_played')
                excluded = 2 if mode == 'playing' else 1
                ids = [7, 42]
                marker = dict(policy='independent_white_noise', activity_status='reviewed',
                    scope='complete_filtering_input', annotation_source='synthetic reviewed section',
                    orchestra_mode=mode, playing_threshold=.2, proportion_basis='bars_played',
                    bad_markers=[excluded], excluded_track_ids=[ids[excluded-1]],
                    retained_track_ids=[ids[2-excluded]], noise_sd_ratio=1e-6, seed=0,
                    observation=dict(status='reviewed', track_ids=ids, score_section=9,
                                     playing_proportion=[.2, .199], proportion_basis='bars_played'),
                    toolbox_info=dict(policy='independent_white_noise', noise_sd_ratio=1e-6, seed=0, applied_flag=True))
                catalog['observations'].update(marker_noise=marker, replaced_marker_count=1)
                catalog['overlays']['marker_noise_flag'] = True
                file.write_text(json.dumps(catalog))
            report.build_report(paths, root / 'report')
            payload = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            self.assertEqual(payload['default_orchestra_mode'], 'playing')
            self.assertEqual(payload['orchestra_modes'], ['playing', 'silent'])
            self.assertEqual(payload['playing_threshold'], .2)
            for mode in ['playing', 'silent']:
                self.assertIn('physical:hz:continuous_recording:'+mode, payload['datasets'])
            page = (root / 'report' / 'segments.html').read_text()
            self.assertLess(page.index('id="orchestra"'), page.index('<nav>'))
            self.assertIn('Playing orchestra', page)
            self.assertIn('Silent orchestra', page)
            self.assertIn('orchestra:orchestra.value', page)
            self.assertIn("orchestra.disabled=stage==='full_piece'", page)
            for path in paths:
                file = path / 'segment_piece' / 'figure_catalog.json'
                catalog = json.loads(file.read_text())
                catalog['settings']['activity_policy'] = 'provisional_subgroup'
                marker = catalog['observations']['marker_noise']
                marker['activity_status'] = marker['observation']['status'] = 'provisional'
                marker['assignment_policy'] = 'provisional_subgroup'
                file.write_text(json.dumps(catalog))
            context = {'title': 'V2 — PROVISIONAL', 'segmentation': 'Numbered PK score sections',
                       'timing': '25 Hz assumption; alignment unverified <check>'}
            validation = report.build_report(paths, root / 'provisional', context)
            self.assertEqual(validation['run_context'], context)
            page = (root / 'provisional' / 'segments.html').read_text()
            self.assertIn('V2 — PROVISIONAL', page)
            self.assertIn('alignment unverified &lt;check&gt;', page)
            self.assertIn("activity_assignment_status==='provisional'", page)
            self.assertNotIn("Historical WAV segments differ", page)
            provisional_file = paths[0] / 'segment_piece' / 'figure_catalog.json'
            saved = provisional_file.read_text()
            invalid = json.loads(saved)
            del invalid['settings']['activity_policy']
            provisional_file.write_text(json.dumps(invalid))
            with self.assertRaisesRegex(ValueError, 'marker replacement provenance'):
                report.build_report(paths, root / 'unlabelled')
            provisional_file.write_text(saved)
            silent_file = paths[1] / 'segment_piece' / 'figure_catalog.json'
            original = json.loads(silent_file.read_text())
            invalid = copy.deepcopy(original)
            invalid['settings']['playing_threshold'] = .3
            silent_file.write_text(json.dumps(invalid))
            with self.assertRaisesRegex(ValueError, 'different playing thresholds'):
                report.build_report(paths, root / 'invalid')
            for field, value in [('bad_markers', [2]), ('playing_threshold', .3),
                                 ('retained_track_ids', [7]), ('proportion_basis', 'time_played')]:
                invalid = copy.deepcopy(original)
                invalid['observations']['marker_noise'][field] = value
                silent_file.write_text(json.dumps(invalid))
                with self.subTest(field=field), self.assertRaisesRegex(ValueError, 'marker replacement provenance'):
                    report.build_report(paths, root / 'invalid')

    def test_measured_archive_never_claims_playing_or_silent_results_exist(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            path = self.make_catalog(root, 'physical')
            report.build_report(path, root / 'report')
            payload = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            self.assertEqual(payload['orchestra_modes'], ['measured'])
            self.assertEqual(payload['default_orchestra_mode'], 'measured')
            self.assertIsNone(payload['playing_threshold'])
            page = (root / 'report' / 'segments.html').read_text()
            self.assertIn('disabled>Playing orchestra — pending results', page)
            self.assertIn('disabled>Silent orchestra — pending results', page)

    def test_provisional_matrix_labels_preserve_provenance_and_review_status(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            physical = self.make_catalog(root, 'physical')
            file = physical / 'segment_piece' / 'figure_catalog.json'
            catalog = json.loads(file.read_text())
            label_info = {'status': 'provisional', 'track_ids': [3, 13],
                'labels': ['Track_3 | ViolinA_1', 'Track_13 | ViolinA_11'],
                'source_file': '64track-deeplabcut-carmen.csv',
                'source_sha256': 'fixture-source', 'mapping_sha256': 'fixture-map',
                'review_required': 'Peter Keller visual inspection'}
            catalog['observations']['matrix_labels'] = label_info
            catalog['matrix_label_settings'] = {'source_origin': 'Carmen demo headers',
                'source_headers': ['03ViolinA_1.x', '13ViolinA_11.x']}
            file.write_text(json.dumps(catalog))
            report.build_report(physical, root / 'report')
            published = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            observed = published['datasets']['physical:hz']['segment_piece']['observations'][0]
            self.assertEqual(observed['matrix_labels'], label_info)
            self.assertEqual(observed['matrix_label_status'], 'provisional')
            self.assertEqual(published['datasets']['physical:hz']['segment_piece']['matrix_label_settings'],
                             catalog['matrix_label_settings'])
            page = (root / 'report' / 'segments.html').read_text()
            self.assertIn('Peter Keller visual inspection', page)
            self.assertIn('id="label-context"', page)
            self.assertNotIn('fixture-source', page)  # Full provenance stays in the catalog.
            catalog['observations']['matrix_labels']['labels'].pop()
            file.write_text(json.dumps(catalog))
            with self.assertRaisesRegex(ValueError, 'Invalid provisional matrix-label'):
                report.build_report(physical, root / 'report')

    def test_reject_mislabeled_results(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            physical = self.make_catalog(root, 'physical')
            file = physical / 'segment_piece' / 'figure_catalog.json'
            catalog = json.loads(file.read_text())
            catalog['observations']['filter_width_calibration'] = 'legacy'
            file.write_text(json.dumps(catalog))
            with self.assertRaisesRegex(ValueError, 'disagrees'):
                report.build_report(physical, root / 'report')

    def test_beat_reference_is_separate_and_requires_matching_metadata(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            hz = self.make_catalog(root / 'hz', 'physical')
            beat = self.make_catalog(root / 'beat', 'physical')
            file = beat / 'segment_piece' / 'figure_catalog.json'
            catalog = json.loads(file.read_text())
            catalog['settings']['frequency_reference'] = 'beat'
            catalog['observations'].update(frequency_reference='beat', beat_frex=2,
                peak_frequency_normalized=1, spatial_display={'signed_weights': [-4, 5]})
            file.write_text(json.dumps(catalog))
            result = report.build_report([hz, beat], root / 'report')
            self.assertEqual(result['frequency_references'], ['hz', 'beat'])
            self.assertEqual(result['default_segment_reference'], 'beat')
            page = (root / 'report' / 'segments.html').read_text()
            self.assertIn('value="beat" >Frequency / beat (reviewed)', page)
            self.assertNotIn('signed_weights', page)
            full_catalog = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            self.assertIn('spatial_display', full_catalog['datasets']['physical:beat']['segment_piece']['observations'][0])
            catalog['observations']['frequency_reference'] = 'hz'
            file.write_text(json.dumps(catalog))
            with self.assertRaisesRegex(ValueError, 'frequency reference disagrees'):
                report.build_report([hz, beat], root / 'report')

    def test_provisional_reference_retains_unverified_candidate(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            path = self.make_catalog(root, 'physical')
            file = path / 'segment_piece' / 'figure_catalog.json'
            catalog = json.loads(file.read_text())
            catalog['settings'].update(frequency_reference='beat', normalization_status='provisional',
                                      tempo_policy='provisional_whole_wav')
            catalog['observations'].update(frequency_reference='beat', beat_frex=2,
                normalization_status='provisional', peak_frequency_normalized=1,
                tempo_provenance={'normalization_status': 'provisional',
                    'tempo_policy': 'provisional_whole_wav', 'selected_bpm': 120,
                    'manual_review_required': True, 'audio_alignment_status': 'unresolved',
                    'observation': {'status': 'needs_review', 'eligible_flag': False,
                                    'whole_primary_bpm': 120}})
            file.write_text(json.dumps(catalog))
            result = report.build_report(path, root / 'report')
            self.assertEqual(result['frequency_references'], ['beat_provisional'])
            self.assertEqual(result['default_segment_reference'], 'beat_provisional')
            page = (root / 'report' / 'segments.html').read_text()
            self.assertIn('value="beat_provisional" >Frequency / beat — PROVISIONAL', page)
            self.assertIn('value="beat" disabled>Frequency / beat (reviewed)', page)
            self.assertIn('alignment are UNVERIFIED', page)
            payload = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            obs = payload['datasets']['physical:beat_provisional']['segment_piece']['observations'][0]
            self.assertFalse(obs['tempo_provenance']['observation']['eligible_flag'])
            for field, value in [('selected_bpm', 60), ('manual_review_required', False)]:
                invalid = copy.deepcopy(catalog)
                invalid['observations']['tempo_provenance'][field] = value
                file.write_text(json.dumps(invalid))
                with self.subTest(field=field), self.assertRaisesRegex(ValueError, 'provisional candidate'):
                    report.build_report(path, root / 'report')

    def test_mean_catalog_is_preferred_and_matches_equal_weight_curves(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            path = self.make_catalog(root, 'physical')
            original = path / 'segment_piece' / 'figure_catalog.json'
            old_bytes = original.read_bytes()
            catalog = json.loads(old_bytes)
            first = catalog['observations']
            first.update(frex=[1, 2], component1=[10, 30], H2=[1, 3])
            second = copy.deepcopy(first)
            second.update(segment_index=2, segment_label='A', npnts=1500,
                          component1=[30, 50], H2=[3, 5])
            catalog['observations'] = [first, second]
            catalog['overlays'].update(ncurves=2, labels=['Start', 'A'], segment_mean={
                'weighting': 'equal_available_segments', 'nsegments': 2,
                'frequency_reference': 'hz', 'frex': [1, 2],
                'component1': [20, 40], 'H2': [2, 4]})
            file = path / 'segment_piece' / 'figure_catalog_segment_mean.json'
            file.write_text(json.dumps(catalog))
            report.build_report(path, root / 'report')
            payload = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            overlay = payload['datasets']['physical:hz']['segment_piece']['overlays'][0]
            self.assertEqual(overlay['mean_nsegments'], 2)
            self.assertEqual(original.read_bytes(), old_bytes)
            selection = path / 'segment_piece' / 'figure_catalog_selection.json'
            selection.write_text(json.dumps({'catalog': 'figure_catalog.json'}))
            report.build_report(path, root / 'report')
            selected = json.loads((root / 'report' / 'figure_catalog.json').read_text())
            self.assertNotIn('mean_nsegments', selected['datasets']['physical:hz']['segment_piece']['overlays'][0])
            selection.write_text(json.dumps({'catalog': 'figure_catalog_segment_mean.json'}))
            catalog['overlays']['segment_mean']['component1'][0] = 25  # Duration weighting is wrong here.
            file.write_text(json.dumps(catalog))
            with self.assertRaisesRegex(ValueError, 'mean disagrees'):
                report.build_report(path, root / 'report')


    def test_session_comparisons_validate_means_and_default_navigation(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            path = self.make_catalog(root, 'physical')
            stage = path / 'segment_piece'
            catalog = json.loads((stage / 'figure_catalog.json').read_text())
            observations, overlays, means = [], [], []
            for i, recording in enumerate(['carmenD2-full-R1', 'carmenfullconcert-1']):
                observation = copy.deepcopy(catalog['observations'])
                observation.update(recording=recording, frex=[1, 2], component1=[10+i, 30+i], H2=[1+i, 3+i])
                observations.append(observation)
                mean = dict(weighting='equal_available_segments', nsegments=1, segment_indices=[1],
                    frequency_reference='hz', frex=[1, 2], component1=observation['component1'],
                    H2=observation['H2'], missing_policy='unavailable_segments_not_imputed')
                overlays.append({**copy.deepcopy(catalog['overlays']), 'recording': recording, 'segment_mean': mean})
                means.append({**copy.deepcopy(mean), 'recording': recording})
            comparison = {**copy.deepcopy(catalog['overlays']), 'recording': '', 'ncurves': 2,
                'labels': ['D2 / R1 | mean of 1 segments', 'Concert 1 | mean of 1 segments'], 'session_means': means}
            catalog.update(observations=observations, overlays=overlays, session_overlays=[comparison],
                           segment_palette=[[.05, .4, .28], [.86, .66, .12]])
            file = stage / 'figure_catalog_session_means.json'
            file.write_text(json.dumps(catalog))
            (stage / 'figure_catalog_selection.json').write_text(json.dumps({'catalog': file.name}))
            result = report.build_report(path, root / 'report')
            self.assertEqual(result['datasets']['physical:hz']['segment_piece']['session_overlay_pairs'], 1)
            page = (root / 'report' / 'segments.html').read_text()
            self.assertIn('id="landscape-view"', page)
            self.assertIn("params.get('landscapes')==='segments'?'segments':'sessions'", page)
            self.assertIn('id="segment-legend"', page)
            self.assertIn('--segment-first:rgb(13,102,71)', page)
            for change in ['value', 'coverage', 'order', 'piece']:
                invalid = copy.deepcopy(catalog)
                if change == 'value':
                    invalid['session_overlays'][0]['session_means'][0]['component1'][0] += 1
                elif change == 'coverage':
                    invalid['session_overlays'][0]['session_means'].pop()
                elif change == 'order':
                    invalid['session_overlays'][0]['session_means'].reverse()
                else:
                    invalid['session_overlays'] = []
                file.write_text(json.dumps(invalid))
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, '[Ss]ession'):
                    report.build_report(path, root / 'invalid')


if __name__ == '__main__':
    unittest.main()
