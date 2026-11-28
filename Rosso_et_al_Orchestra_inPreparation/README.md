# Orchestra study

`FREQNESS_Orchestra_Main.m` starts from Kiersten's processed XY trajectories.
It is one chronological study script and calls the current MoCap toolbox
functions directly. It does not perform preprocessing or modify the toolbox.

## Execution order

1. **Block 0:** edit the central `CFG` settings and initialize the toolbox.
2. **Block 1:** estimate one whole-ensemble FREQNESS solution per complete
   recording under `data/full-piece-data-fixed-despiked`.
3. **Block 2:** estimate each supplied musical-section CSV listed in the
   manifests under `data/segment-piece-data-fixed-despiked`.
4. **Block 3:** load saved cores and visualize landscapes, labelled activation
   matrices, and static overhead activation patterns.

The core blocks are enabled by default. Visualization is disabled initially;
enable `CFG.block3.run_flag` after inspecting the core index files. The three
stages run independently after Block 0. Block 3 needs only saved outputs,
not the source CSVs. Rerun Block 0 after editing scientific settings so that
output routes reflect the new configuration.

The default input root is `concertproject_kiersten/data` alongside the script.
If the handover is renamed `_Kiersten`, update `CFG.common.data_path`. Both
handover names and the generated `FREQNESS_Output` directory are gitignored.

## Scientific settings and data contract

- **Sampling rate: 25 Hz**, confirmed by the user on 28 November 2026.
  New cores record the confirmation source/date separately from independent
  camera verification, which remains false. Audio-to-frame alignment is
  still unresolved and is not corrected or resampled by this pipeline.
- **Frequency grid: 0.5:0.1:10 Hz.** Physical logarithmic widths are the
  default. Set `CFG.common.filter_width_calibration='legacy'` to compute a
  matched historical-width comparison. Each calibration is a separate core
  analysis using the current toolbox; selecting a gallery option never
  relabels an estimate from the other calibration.
- **Regularisation: 0.01.** Four components retain spatial patterns,
  eigenvectors, and time series. The complete normalized eigenspectrum is
  retained independently of that component count. Component landscapes show
  only the leading component; H2 uses the complete eigenspectrum. The longest supplied recording needs approximately 103 MiB for
  its four-component time series alone. Observations run sequentially.
- CSVs contain `frame,1x,1y,2x,2y,...`, with numeric track IDs and consecutive
  frame indices. All values must be finite. Inputs are adapted to
  `[X1;Y1;Z1;X2;Y2;Z2;...] x time`, with Z set to zero as in the original
  script. All supplied frames and tracks are retained. The prototype's
  temporary half-recording selection and track-64 removal are superseded by
  the requested full-piece workflow.
- Each solution represents **one ensemble recording or section**. Musicians
  are coordinate channels, not independent observations along a participant
  dimension. Tracks are labelled `Track_1`, `Track_2`, etc., preserving CSV
  IDs in saved cores. Activation matrices can add provisional instrument/member
  labels as described below; these do not change core channel identities.
- There is no resampling, detrending, despiking, interpolation, or missing-data
  repair. Segment frame counts and original frame indices must agree with the
  manifest. Missing segment CSVs are recorded as `missing_source` and skipped;
  they are not reconstructed from full recordings. Original manifest fields,
  including audio/EAF timing and availability annotations, are saved intact.
  Score-section labels are imported explicitly as text, preserving mixed
  labels such as `Start`, `5`, and `10` without numeric coercion.

This first pipeline estimates the whole available ensemble. Instrument-group
estimation, aggregation across recordings, temporal windows, and statistical
tests are not part of these blocks.

## Selection, saving, and resuming

Use `CFG.common.pieces` and `CFG.common.recordings` to select inputs; recording
names are exact stems without `.csv`. `CFG.block2.segment_labels` optionally
selects manifest labels. Empty recording/section lists mean all.

Outputs are stored under:

```text
FREQNESS_Output/<legacy|physical>_<filter>/<rate_grid_settings_signature>/
  01_Core_FullPiece/<piece>/GED_<recording>.mat
  02_Core_SegmentPiece/<piece>/<recording>/GED_<section>.mat
  03_Visualization/leading_H2_empirical_peak_magnitude/<full_piece|segment_piece>/...
```

The settings signature distinguishes exact frequency vectors, rates, retained
component counts, regularisation, calibration, coordinate policy, timing
provenance, and SHA-256 hashes of the estimator and selected width helper. Each
core contains `GED`, `analysis_info`, `CFG`, `frex`, `srate`, `marklabels`, and
`marker_position`. `GED` preserves eigenvalues, retained eigenvectors, signed
patterns, time series, and toolbox metadata. `marker_position` retains only
the first coordinate frame for static visualization, avoiding a duplicate
copy of the complete input trajectories.

`analysis_info` records source path/size/modification time, original frame
bounds, track IDs, scientific settings, the segment manifest row when
applicable, and estimator source text. MAT files use `-v7.3` and are moved
into place only after saving completes. Compatible outputs are reused.
Changed sources, estimator code, or settings cause an error instead of
silent reuse; inspect the discrepancy before enabling that block's
`overwrite_flag`. Size and modification time are provenance checks, not a
cryptographic data checksum.

Each core block refreshes its `core_index.csv`, including `saved`, `existing`,
`missing_source` (sections only), and `not_selected` statuses. The index
describes this invocation; previously saved cores remain on disk.

## Visualization

Block 3 has independent stage, recording, and musical-segment selectors,
plus the shared piece selector. It reads saved eigenvalues and patterns
without loading unused time series or requiring source CSVs.

- **Leading-component landscapes:** one curve per full recording, overlaid
  within each piece; one curve per available musical segment, overlaid within
  each recording. Only component 1 is shown, as a percentage of the complete
  eigenvalue sum. Native frequency bins are connected without smoothing.
- **H2 landscapes:** separate figures with exactly the same curves/colors.
  `FREQNESS_EffectDim_Mocap(FREQ,'figure',false)` computes quadratic Rényi
  entropy from **all** saved eigenvalues: `H2 = -log(sum(p.^2))`, where
  `p = lambda/sum(lambda)` across coordinate channels, in natural-log units
  (nats). ED is also retained. Lower H2 means a more concentrated spectrum;
  raw H2 depends on channel count, which varies across some recordings.
- **Temporal colors:** red to light blue across numeric day/rehearsal order,
  with concerts last and purple (Concert 2 dashed). Musical segments follow
  their manifest indices, with red first and light blue last. Missing
  segments are omitted, without substituting an estimate or renumbering.
- **Empirical-peak patterns:** both overhead views and labelled activation
  matrices show component 1 at its highest stored value on the analyzed
  frequency grid, independently for every observation. Exact ties select the
  first (lowest-frequency) bin. Frequency-boundary maxima and ties are flagged
  in the titles/catalog; these need not represent distinct interior peaks.
  No peak fitting, smoothing, or frequency substitution is performed.

Signed core patterns are preserved. A separate display copy is rectified:

- **Activation matrices:** absolute coordinate weights in raw pattern units.
- **Coordinate overhead views:** absolute weights divided by the maximum
  absolute coordinate weight across tracks at that observation's selected
  component and frequency; the same denominator serves X, Y and Z.
- **XY vector magnitude:** `hypot(raw_X,raw_Y)` is computed before scaling,
  then divided by its maximum across tracks. This is invariant to rotations
  of image axes, but does not correct perspective or recover depth.

Each denominator, raw magnitude, normalized display value and all-zero flag
is saved. Zero patterns remain finite and zero. These maps show relative
spatial distributions, not comparable absolute movement amplitudes across
recordings. Z remains an unmeasured placeholder. Track IDs remain unchanged;
activity exclusions are deferred.

`CFG.block3.matrix_labels_flag=true` adds provisional labels to activation
matrices, using `orchestra_provisional_labels.csv`. Its 64 instrument/member
labels and source headers were copied from
`CoE_2026_Hackaton/data/64track-deeplabcut-carmen.csv`; the sibling repository
is not required at runtime. Labels are joined by numeric track ID, never
by row position or by renumbering a smaller ensemble. The user authorised
applying this provisional mapping to every recording, including those with
38, 62 or 63 tracks. Unknown IDs stop the labelled display rather than
receive a guessed identity. Numeric IDs remain visible beside every label.

**Peter Keller must double-check these assignments by visual inspection.**
The Carmen demo is not verified as a processed study recording, and its
ViolinA/ViolinB assignments differ from the historical Orchestra Main.
Figure titles and explorer captions identify this uncertainty. This mapping
must not be interpreted as a verified recording-specific musician crosswalk.
Separate, hash-routed matrix PNGs and provenance MAT files preserve the
original matrix figures, core estimates, overhead maps and landscape caches.
The catalog selects the additional labelled PNG and records the mapping,
source headers, numeric IDs and pending review. Disable the flag to select
the original numeric-ID matrices.

Figures are saved as 200-dpi PNGs and closed by default. For interactive
inspection, set `figure_visibility='on'` and `close_figures_flag=false`.
The `leading_H2_empirical_peak_magnitude` output route preserves previous
signed empirical-peak and 20-component/2-Hz figures. Replacing figures within a route requires `overwrite_flag`.
Per-observation `visualization_info.mat` records source provenance, empirical
peak index/frequency/value, boundary/tie flags, and plotting settings.
Each overlay's `landscape_data.mat` retains the plotted spectra, H2/ED,
chronological labels, colors, and source metadata. Each stage exports a
`figure_catalog.json` containing the plotted values and original PNG paths.

Build the app/offline gallery directly from these MATLAB catalogs:

```sh
python3 build_orchestra_report.py \
  --visualization-path "FREQNESS_Output/physical_logarithmic/<settings>/03_Visualization/leading_H2_empirical_peak_magnitude" \
  --visualization-path "FREQNESS_Output/legacy_logarithmic/<settings>/03_Visualization/leading_H2_empirical_peak_magnitude" \
  --output-path "FREQNESS_Output/report"
```

Repeat `--visualization-path` for independently computed runs. Catalogs must
explicitly identify their calibration and spatial figure roles; duplicate
runs for one calibration/reference/stage and conflicting metadata are
rejected. The upstream selector defaults to physical when available and
preserves the selected calibration in navigation links. Piece, recording,
search and figure-type filters work within the selected result set.

Open `FREQNESS_Output/report/index.html`, or serve `FREQNESS_Output` on
localhost for the in-app browser. The Python script uses the standard
library and arranges original MATLAB figures without recomputing analyses.
The frequency-reference selector enables beat-relative results only when
corresponding validated catalogs are supplied.

## Empirical tempo and beat-relative segments

`FREQNESS_Orchestra_Tempo.m` is a separate, chronological audio-analysis
stage for the **existing WAV segments**. It does not infer full-piece audio,
apply Peter Keller's newer score-section boundaries, or alter motion data.
The original segment key is piece, recording, manifest index and label.
Peter's piece-level BPM ranges are retained as context only; they are not
assigned to unmatched segments.

The script uses the official [MIRtoolbox](https://github.com/olivierlar/mirtoolbox),
pinned to revision `71d6265151ec4f6bd24773e1412193c4ab9ef972`, in the ignored
`FREQNESS_Output/_Dependencies` directory. Its accompanying
`source_provenance.json` records source-file SHA-256 hashes, which are checked
before use. Third-party source is not modified. This dependency and its
provenance manifest must be present locally; they are not committed with
private study outputs.

The method calls untracked `mirtempo` with spectral flux and autocorrelation,
searching 40–300 BPM by default. Stereo audio is averaged and
antialias-resampled to 11025 Hz for this audio stage only. The study script
constructs complete eight-second waveform excerpts at one-second hops and
analyzes each independently, plus the whole WAV. It does not use MIR's
`Frame`, `Track`, or inherited `FramePos`. Sample bounds and timestamps come
directly from the resampled waveform; windows are half-open intervals from
the WAV start, with no padded or incomplete tail.

Up to three candidates and corresponding periodicity peak strengths are
retained per analysis: `[candidate x window]` for excerpts and a separate
whole-WAV vector. No candidate is moved to a preferred octave. Whole/window
disagreement, competing beat levels (including half/double), instability,
search-boundary estimates, insufficient coverage, silence and short input
remain explicit review reasons. Peak strengths are screening statistics,
not confidence probabilities. Clips shorter than eight seconds receive
whole-WAV candidates only. Three valid windows are required for a descriptive
representative candidate, so clips shorter than ten seconds fail this screen.
Even a stable, unambiguous candidate is not an accepted musical beat.

Execution defaults **off**; automatic acceptance is explicitly rejected.
All analyzed rows require manual beat-level review and retain `tempo_bpm`
and `beat_hz` as `NaN`, with `eligible_flag=false`. A later reviewed acceptance
step must record independent beat references before normalized core analysis.
Source hashes, exact windows, raw candidates, review reasons and settings
remain available in resumable caches. Estimation contract version 2 and its
settings/source signature preserve earlier caches; the outer catalog contract
remains version 1 for compatibility with the motion consumer.

This supersedes the failed tracked path: on a known 120-BPM pulse, the pinned
MIR implementation returned 129.737 BPM after tracking and exposed short
onset-frame timestamps alongside a scalar estimate. The approved alternative
avoids that framing/tracking path without modifying MIR. Six MATLAB tests
passed on 28 November 2026, including 80/120/180-BPM pulse candidates within
2 BPM using identical broad bounds, ambiguous/changing tempos, waveform
window bounds, short/silent/missing audio, and cache invalidation. These are
synthetic validations, not proof of beat-level accuracy on orchestral music.
The real-audio pilot completed 15 WAVs across five pieces, with 522 complete
windows. All 15 clips triggered competing-periodicity screening; 13 also
triggered variable-estimate screening. These flags do not establish genuine
musical tempo changes. No clip passed the scalar-candidate screen, and none
was accepted. The ignored `_Run_2026-11-28_tempo_explicit_windows` output
folder contains original-audio links, 15 candidate plots, a listening page
with machine estimates initially hidden, and a blank manual-reference CSV.
Independent beat-level references remain outstanding before any all-segment
run or motion-frequency normalization.

Only a catalog row with `status="accepted"`, `eligible_flag=true` and a
finite positive beat frequency can enter normalized core analysis.

For a validated tempo catalog, set these Main settings in Block 0:

```matlab
CFG.common.frequency_reference = 'beat';
CFG.common.tempo_file = '/path/to/tempo_catalog.json';
CFG.common.beat_ratios = (1:16)/8;
CFG.block1.run_flag = false;
CFG.block2.run_flag = true;
CFG.block3.stages = "segment_piece";
```

Each segment is estimated on `frex=beat_hz*beat_ratios`, in physical Hz.
`GED.frex` retains Hz; `GED.frex_norm=GED.frex/GED.beat_frex` records the
dimensionless frequency/beat ratio. This follows the Dance study's
trial-specific frequency construction. The shared ratio grid is 1/8 to 2
beats rather than extending to 4: fast score tempos would otherwise exceed
the 12.5-Hz Nyquist limit. Any segment whose complete configured grid reaches
Nyquist is held for review; bins are never silently clipped. These are new
core analyses, not relabelled existing 96-bin Hz spectra.

Each calibration/reference combination has its own output route, keyed by
the exact tempo-catalog hash and ratio grid. WAV hashes, CSV paths and
manifest hashes must match the accepted tempo mapping. Missing or review
tempos are recorded in the segment core index and skipped. Source clocks
remain unresolved: exact file identity does not establish audio/frame
alignment, and no time warping or correction is applied.

Beat landscapes align observations on the shared ratio grid, while spatial
patterns retain their selected physical-Hz peak. Crosses mark bins below the
saved minimum cycle count (default three). Triangles mark filter FWHM below
the segment's Fourier spacing, `1/duration`; the saved metadata include
cycles, FWHM, spacing and bins per FWHM. These are descriptive resolution
diagnostics, not a validity guarantee. All bins remain visible. Include
these segment catalogs as additional `--visualization-path` arguments to
enable the explorer's frequency/beat selector.

## Continuous filtering with section-specific covariances: audited proposal

Block 2 currently still analyzes the supplied segment CSVs. The unchanged
toolbox can instead filter a complete recording and estimate both covariance
matrices on one section by excluding the complement with `bad_segments`:

```matlab
% Manifest bounds: zero-based, half-open [start_row_index,end_row_index_exclusive).
idx_section = (start_row_index+1):end_row_index_exclusive;
idx_excluded = union(setdiff(1:npnts_full,idx_section),idx_known_bad);
% Pass the full position array, duration=[], and bad_segments=idx_excluded.
```

`duration` is a prefix crop before filtering, so it does not implement this
method. `bad_segments` accepts one-based sample indices, not a two-column
interval list. Both the broadband reference and narrowband covariance use
the retained section, with within-section centering and an N−1 denominator.
Filtering receives the full recording; samples are neither zeroed nor chopped.
The exclusion applies to all channels and does not implement musician-specific
playing-status weights.

The 28 November audit verified that all 351 existing segment CSVs equal
their corresponding full-recording row slices exactly, including 41,779,254
XY values, frame IDs and track order. These indices can therefore reproduce
the current motion segmentation without converting audio timestamps. One
manifest entry, Giant D2/R2 Start, lacks both supplied segment CSV and WAV;
its full-recording rows exist but have not been reconstructed. Exact row
correspondence does not verify alignment with musical/audio boundaries.
The user-confirmed 25-Hz setting remains unchanged; observed audio/frame
timing differences do not support a universal rate or offset correction.

A deterministic MATLAB check confirmed full-record filtering followed by
section-specific covariances against manual computation (maximum eigenvalue
error 1.51e−14), and distinguished this from cropping or a full-piece
reference covariance. Continuous context avoids introducing a filter boundary
at each section, but neighboring music still contributes through the filter,
whole-record endpoint effects remain, and short covariance windows contain
limited cycles/effective information. Future outputs must distinguish filter
context duration from covariance-window duration.

This is a validated proposal, not an implemented Block 2 change. The toolbox
returns full-record projected time series even when covariances exclude most
samples. Retaining them separately for all 351 sections would require about
14.69 GiB per calibration before compression, versus 1.03 GiB for the current
cropped sections. A future implementation needs an explicit storage policy,
separate output routing and section metadata; existing cores remain intact.
Audit scripts and results are in the ignored
`FREQNESS_Output/_Audit_2026-11-28_continuous_windows` folder.


## Validation

Run the study tests and shared filter-calibration checks from MATLAB:

```matlab
results = runtests({ ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraPipeline.m', ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraSpatialDisplays.m', ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraBeatCore.m', ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraLabels.m', ...
    'FREQNESS_Mocap_Toolbox/tests/testFREQNESSFilterWidthsMocap.m'});
assertSuccess(results)
```

The tests execute the actual script against temporary deterministic CSVs,
compare estimates with direct calls to the unchanged toolbox, check complete
frame/track retention and normalization, exercise missing/invalid inputs and
cache reuse, verify H2 against its defining equation, check numeric session
ordering and boundary/tied peak selection, and generate figures independently
of the input data. They do
not execute the full private dataset.

The spatial tests also inspect actual image/scatter values, verify XY
rotation invariance and all-zero behavior, and hash cores before/after
visualization. Run the gallery contract tests with:

```sh
python3 Rosso_et_al_Orchestra_inPreparation/tests/test_orchestra_report.py
```

Run `tests/testOrchestraTempo.m` separately with the pinned MIR dependency
available, before any real-audio tempo run. Known-tempo candidates must pass
the unchanged 2-BPM tolerance using the same broad search bounds. Then inspect
representative real audio against independent human beat references before
expanding to the remaining segments. Automatic acceptance is unavailable.
New score-section mapping, verification of provisional
musician labels and not-playing exclusions remain deferred.

## November 2026 implementation status

| Task | Status | Criticality or follow-up |
| --- | --- | --- |
| 1 — Sampling rate | Implemented: 25 Hz, user-confirmed | Independent camera metadata and audio/frame alignment remain unresolved. |
| 2 — Filter comparison | Complete: physical and matched legacy | Both calibrations have 27 full-piece and 351 segment cores; the new legacy spectra reproduce the archive exactly. |
| 3 — Segment tempo | Implemented; six synthetic tests passed; 15-WAV/522-window pilot completed | All 15 clips triggered competing-periodicity screening. Listening packet is ready; independent beat-level references remain outstanding. No tempos are accepted and no beat-normalized study result has been published. |
| 4 — Spatial displays | Complete: both calibrations exported | Absolute coordinates and XY norms retain signed cores and record their display denominators. |
| 5 — Musician labels | Complete: 756 provisional labelled matrices published | Uses the named Carmen demo's numeric-ID assignments, retaining Track_ID beside each label. **Peter Keller must double-check by visual inspection**: recording-specific correspondence is unverified and historical violin assignments differ. |
| 6 — Annotation-based weighting/masking of non-playing musicians | Not implemented; method to discuss | Continuous full-record filtering with section-specific covariance exclusion is verified as feasible, but this common time mask does not implement musician-specific activity weights. No playing-status weighting or exclusion is applied. |
| 3+6 — Section/tempo/weighting integration | Deferred | Map existing WAV and motion segments to Peter's score sections so tempo normalization and playing-status weights refer to the same intervals. |

Before the label addition, the integrated study/calibration suite passed
34 MATLAB tests and the gallery contract suite passed four Python tests. The separate tempo
suite passed three tests and failed the known-pulse output-contract test.
The read-only core audit checked all 756 estimates, sampling provenance,
complete spectra, filter widths, retained samples and source-file metadata.
Across 378 comparisons, new and archived legacy eigenvalues were identical.
All 378 archived cores and 46 toolbox files retained their original hashes.
The final display audit checked all 756 published observations against the
audited cores: maximum H2 and spatial-display differences were both zero.
The initial explorer contained 2,396 PNGs and passed browser checks
for calibration switching, navigation, filters, image loading and enlargement.

The provisional-label update published 756 additional matrix PNGs: 27 full
pieces and 351 segments per calibration. The explorer still displays 2,396
figures, selecting the labelled matrices while preserving the original files.
The label integration passed 27 MATLAB study tests and five Python gallery
tests. The audit verified all 756 ID-to-label joins and unchanged numerical
and original display metadata; all 4,018 protected files retained their hashes,
including 756 cores, 2,396 original PNGs, existing visualization/landscape
metadata and 46 toolbox functions. Browser checks passed for both calibrations,
provisional notices, matrix enlargement, smaller ensembles and existing navigation.
Runtime logs, source-header checks and
the publication audit are in the ignored
`FREQNESS_Output/_Run_2026-11-28_provisional_labels` directory.

Physical segment results require particular care at the low-frequency edge:
175 of 351 maxima are at 0.5 Hz and three at 10 Hz; 12 segments have the lowest
0.5-Hz filter's FWHM below `1/duration`. No segment has fewer than three
cycles at 0.5 Hz. This illustrates why cycle count alone does not establish
adequate narrowband resolution. The frequency grid and supplied data are
unchanged; these descriptive diagnostics are retained with the run outputs.

The subsequent task-3 diagnostic compared direct tracking with the previous
chained call: both returned 129.737 BPM on the 120-BPM pulse. Explicit
8-second waveform windows, analyzed independently without MIR's `Frame` or
`Track` options, returned approximately 80.00, 119.98 and 181.80 BPM for
known 80-, 120- and 180-BPM signals. These tests used known-level search
bounds that exclude half/double alternatives; they do not validate metrical
level selection or orchestral audio. They changed no toolbox functions and
did not enable the production tempo stage. Diagnostics are in the ignored
`FREQNESS_Output/_Audit_2026-11-28_tempo_discussion` directory.
