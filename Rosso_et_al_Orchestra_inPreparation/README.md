# Orchestra study

`FREQNESS_Orchestra_Main.m` starts from Kiersten's processed XY trajectories.
It is one chronological study script and calls the current MoCap toolbox
functions directly. It does not perform preprocessing or modify the toolbox.

## Execution order

1. **Block 0:** edit the central `CFG` settings and initialize the toolbox.
2. **Block 1:** estimate one whole-ensemble FREQNESS solution per complete
   recording under `data/full-piece-data-fixed-despiked`.
3. **Block 2:** estimate each supplied musical section using its manifest
   sample range. By default, filter the corresponding full recording and
   select that section's samples for both covariance matrices.
4. **Block 3:** load saved cores and visualize landscapes, labelled activation
   matrices, and static overhead activation patterns.

The core blocks are enabled by default. Visualization is disabled initially;
enable `CFG.block3.run_flag` after inspecting the core index files. The three
stages run independently after Block 0. Block 3 needs only saved outputs,
not the source CSVs. Rerun Block 0 after editing scientific settings so that
output routes reflect the new configuration.

The default input root is `concertproject_kiersten_v2/data` alongside the script,
with outputs under `FREQNESS_Output/V2`. The data and output directories are
gitignored. The superseded `concertproject_kiersten` delivery was deleted on
4 December with user authorization; its manifests and deletion inventory remain
in v2's `documentation/legacy_delivery_before_deletion`.

## Corrected v2 delivery (4 December 2026)

`concertproject_kiersten_v2` replaces the old letter clips with numbered score
sections. PK approved the corrected section audio on 3 December and the
completed delivery on 4 December. The eight supplied email screenshots are
archived under its ignored `documentation/emails_2026-12-02_to_04` directory.

| Input | Previous delivery | V2 audit |
| --- | --- | --- |
| Full motion | 27 CSVs | All 27 byte-identical to the previous delivery |
| Full audio | None | 27 WAVs |
| Section motion/audio | 351 letter CSV/WAV pairs | 331 score-section CSV/WAV pairs; 332 expected from the supplied recordings and PK tables |
| Motion correspondence | Letter manifests | Every supplied section is an exact slice of its full CSV; original frame indices preserved |
| Audio correspondence | Superseded clips | Every supplied section WAV is an exact PCM excerpt of its v2 full WAV; none is byte-identical to an old WAV |
| Annotations | Separate `Sections_annotations` folder | None delivered inside v2; existing tables/report and provisional labels copied with SHA-256 provenance |

**This is not yet a scientifically verified full-rerun package.** Giant D2/R2
S01 has neither a section CSV nor a WAV. At the configured 25 Hz, the median
absolute section motion/audio duration difference is 6.860 s. At a diagnostic
30 Hz it is 0.023 s, with 223/331 pairs within 50 ms, but discrepancies up to
4.210 s remain. For example, Barber concert S01 has 1,317 frames and 43.9 s
of audio (52.68 s at 25 Hz; 43.9 s at 30 Hz). Rossini D2/R1 S02 has 2,317
frames and 73.024 s of audio (77.233 s even at 30 Hz). These observations
require confirmation of the effective trajectory rate and recording-specific
alignment; **25 Hz is retained, and no new time warp is inferred**. Confirm
that the existing activity tables apply to these delivered sections and
review the track-to-score-part mapping before interpreting Playing/Silent runs.
The user explicitly authorized exploratory reruns at the unchanged 25 Hz and
with the provisional assignments described below; this does not verify timing.

`prepare_orchestra_v2.py` validates finite XY data, frame continuity, track
order, non-overlapping exact full-motion slices, section IDs and WAV headers.
It builds the existing MATLAB folder layout inside v2 using relative links
to the supplied files, without duplicating or changing waveforms/trajectories:

```bash
python3 prepare_orchestra_v2.py  # Requires numpy and pandas.
# Explicitly authorized exploratory assignment policy:
python3 prepare_orchestra_v2.py --provisional-activity
```

The generated `data` contains full-motion links, section CSV/WAV links and
27 manifests with explicit `score_section` values from the delivered Sxx
folders. Manifest row bounds are zero-based start / exclusive end, derived
solely from motion frame IDs. The missing S01 has an explicit missing row
and no invented samples or audio. `annotations` contains the existing PK
documents and provisional labels; `documentation/input_readiness.json`
records hashes, source provenance and remaining blockers. Identical reruns
preserve outputs; changed generated files require explicit `--overwrite`.
The pre-adapter comparison artifacts are archived in
`documentation/source_audit_2026-12-04`.

To inspect the prepared tempo catalog **without running MIR**, use:

```matlab
path_v2 = fullfile(pwd,'concertproject_kiersten_v2');
orchestra_tempo_overrides = struct;
orchestra_tempo_overrides.data_path = fullfile(path_v2,'data','segment-piece-data-fixed-despiked');
orchestra_tempo_overrides.annotations_file = fullfile(path_v2,'annotations','tidy_subgroups.csv');
orchestra_tempo_overrides.output_path = fullfile(pwd,'FREQNESS_Output','V2','04_Tempo_ScoreSections');
orchestra_tempo_overrides.run_flag = false;
FREQNESS_Orchestra_Tempo
```

Main and Tempo now default to the v2 inputs and a separate `FREQNESS_Output/V2`
output root. Audio candidate estimation can run independently by enabling its
`run_flag`; it does not approve the musical beat or motion alignment. The v2
explorer receives explicit provenance through `build_orchestra_report.py
--run-context`, including the unresolved clock and provisional assignment policy.

For the authorized compact rerun, set `CFG.common.save_timeseries_flag=false`.
The estimator runs unchanged, including its projected time series. Only after
estimation and validation does saving replace `GED.ts` with an empty array;
all other numerical fields remain unchanged, and storage provenance is retained.
This setting has a distinct cache signature. The compatibility default is `true`.
Future projected-time-series analyses require recomputation for compact cores.

With separate authorization, 3,240 superseded v1 cores (37.97 GiB of logical
file sizes) were deleted after all their non-GED metadata were saved, reloaded
and checked. Figures were preserved. The archive and deletion inventory are in
`FREQNESS_Output/_Archive_2026-12-04_v1_core_provenance`; the removal log and
reproducible v2 run snapshots are in
`FREQNESS_Output/_Run_2026-12-04_v2_provisional`. Logical file sizes do not
guarantee immediate free-space recovery on APFS.

Validation for this integration passed **32 MATLAB tests and 29 Python tests**.
MATLAB matched all 332 manifest section IDs to PK priors, with only the ten
Rossini Concert-2 rows receiving the wider bounds. A reduced two-WAV S03
smoke run (8 s windows, 8 s hop) returned whole-interval candidates near
185.12 and 149.87 BPM for Concert 1 and 2, respectively. Both remain
unaccepted; this verifies execution, not musical beat accuracy. The authorized
4 December production rerun uses the unchanged 8 s windows and 1 s hop;
its current completion and review status are recorded in the progress table.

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
- **Regularisation: 0.01.** Four components retain spatial patterns and
  eigenvectors; projected time series are optional when saving compact cores.
  The complete normalized eigenspectrum is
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

This pipeline estimates the selected ensemble within each recording or
musical-section covariance window. It displays session comparisons but does
not pool recordings into one GED or perform inferential statistical tests.

## Selection, saving, and resuming

Use `CFG.common.pieces` and `CFG.common.recordings` to select inputs; recording
names are exact stems without `.csv`. `CFG.block2.segment_labels` optionally
selects manifest labels. Empty recording/section lists mean all.

Outputs are stored under:

```text
FREQNESS_Output/V2/<legacy|physical>_<filter>/<rate_grid_settings_signature>/
  01_Core_FullPiece/<piece>/GED_<recording>.mat
  02_Core_SegmentPiece/<piece>/<recording>/GED_<section>.mat
  03_Visualization/leading_H2_empirical_peak_magnitude/<full_piece|segment_piece>/...
```

The settings signature distinguishes exact frequency vectors, rates, retained
component counts, regularisation, calibration, coordinate policy, timing
provenance, and SHA-256 hashes of the estimator and selected width helper. Each
core contains `GED`, `analysis_info`, `CFG`, `frex`, `srate`, `marklabels`, and
`marker_position`. `GED` preserves eigenvalues, retained eigenvectors, signed
patterns, and toolbox metadata; compact cores explicitly omit time series.
`marker_position` retains only
the first coordinate frame for static visualization, avoiding a duplicate
copy of the complete input trajectories.

Continuous segment runs add a separate settings-derived suffix to their
results root. `CFG.block2.results_path` and `CFG.block2.output_path` identify
these results; `CFG.block3.segment_output_path` identifies their figures.
`CFG.common.results_path` continues to identify the unchanged full-piece and
historical cropped-segment root. Switching segment context does not reroute
or recompute full-piece cores.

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
  with concerts last and purple (Concert 2 dashed). Individual musical
  segments use a separate green-to-gold palette in manifest order. Missing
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
reviewed activity exclusions await annotation applicability and track-mapping
review; the authorized provisional exclusions retain these warnings.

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
  --visualization-path "FREQNESS_Output/V2/physical_logarithmic/<settings>/03_Visualization/leading_H2_empirical_peak_magnitude" \
  --visualization-path "FREQNESS_Output/V2/legacy_logarithmic/<settings>/03_Visualization/leading_H2_empirical_peak_magnitude" \
  --visualization-path "FREQNESS_Output/V2/physical_logarithmic/<continuous-settings>/03_Visualization/leading_H2_empirical_peak_magnitude" \
  --visualization-path "FREQNESS_Output/V2/legacy_logarithmic/<continuous-settings>/03_Visualization/leading_H2_empirical_peak_magnitude" \
  --output-path "FREQNESS_Output/report"
```

Repeat `--visualization-path` for independently computed runs. Catalogs must
explicitly identify their calibration and spatial figure roles; duplicate
runs for one calibration/reference/stage/filter-context and conflicting metadata are
rejected. The upstream selectors default to physical filters and
continuous-recording segment filtering when those results are available.
Navigation preserves both choices and the frequency reference. Full-piece
results are shared across segment contexts; their context selector is
disabled. Piece, recording, search and figure-type filters work within the
selected result set. Historical catalogs lacking context metadata are
interpreted as cropped segments, never relabelled as continuous results.
Use the actual `CFG.block3.output_path` for shared full-piece/cropped catalogs
and `CFG.block3.segment_output_path` for continuous segment catalogs.

Open `FREQNESS_Output/report/index.html`, or run
`python3 -m http.server 8766 --bind 127.0.0.1` from the study directory and
visit `http://127.0.0.1:8766/FREQNESS_Output/report/index.html` in the app.
Serving the study root also makes the listening packet's original WAV links
available. Restart the server after a laptop reboot; the saved reports and
figures remain on disk. The Python script uses the standard
library and arranges original MATLAB figures without recomputing analyses.
The frequency-reference selector enables beat-relative results only when
corresponding catalogs are supplied. Provisional and reviewed normalization
are separate choices; provisional results never become reviewed by displaying them.

## Empirical tempo and beat-relative segments

`FREQNESS_Orchestra_Tempo.m` is a separate, chronological audio-analysis
stage for WAV segments. **The default search now uses Peter Keller's
section-specific annotated tempo ±15%, with the explicit Rossini Concert 2
exception below.** It does not create segment boundaries
or alter motion data. The segment key remains piece, recording, manifest
index and label; an additional explicit `score_section` column in each
`segments_manifest.csv` identifies PK's `SectionNr` for that WAV.

PK's 30 November clarification confirms that the old **letter** intervals
can cross structural and tempo changes. They must not be treated as his
musically homogeneous **section** intervals. Numbered score sections and
matching WAVs have now arrived in v2; timing caveats are listed above. The original email is saved
in the ignored `Sections_annotations/Screenshot 2026-11-30 at 16.11.28.png`.
Historical galleries retain the old segmentation; the v2 gallery uses the
delivered S-numbered sections with unresolved timing explicitly flagged.

The prior is read from `concertproject_kiersten_v2/annotations/tidy_subgroups.csv`,
copied with provenance from `Sections_annotations/tidy_subgroups.csv`
(`Piece`, `SectionNr`, `TempoBPM`). The composer-to-dataset mapping is
Bizet → Carmen, Saeverud → Giant, Tchaikovsky → Juliet, Rossini → Siviglia,
and Barber → Strings. Repeated instrument-group rows must agree on BPM.
For example, Carmen section 1 is annotated at 100 BPM and searches
85–115 BPM; section 6 is annotated at 126 BPM and searches 107.1–144.9 BPM.
PK's annotations come from score markings or approximate concert-video
tapping; they are priors at the annotated beat unit, not measured tempos
for every rehearsal.

PK's 3 December, 19:20 email identifies **Rossini Concert 2 as a deliberately
slower performance**, while his table describes the conventional Concert 1.
`CFG.recording_tempo_overrides` therefore widens only the exact recording
`sivigliafullconcert-2_swapfixed_intervalfixed` to an initial **±25%** of each
section's annotated BPM. This tolerance is an analysis choice, not a value
supplied by PK or a measured Concert-2 tempo. It remains configurable, can
be disabled with `[]`, and does not affect Concert 1 or global-bound runs.
Each observation records its actual tolerance, condition, source and bounds;
these settings separate caches. The musical beat still requires review.

Use these settings with explicit score-section manifests and WAVs:

```matlab
orchestra_tempo_overrides = struct;
orchestra_tempo_overrides.data_path = '/path/to/new/section-segment-data';
orchestra_tempo_overrides.bounds_policy = 'score_section'; % Default.
orchestra_tempo_overrides.annotation_relative_tolerance = .15;
orchestra_tempo_overrides.run_flag = true;
FREQNESS_Orchestra_Tempo
```

The manifest still requires `index`, `label`, and `audio_file` (and `file`
for subsequent motion/review integration). `score_section` must be a positive
integer matching PK's section number for that piece. Its value is **never
inferred from the segment index or label**, even when the label is numeric.
An absent/blank mapping produces `needs_section_mapping`; an unmatched
annotation produces `needs_score_annotation`. Neither runs MIR or falls
back to a broad search. Conflicting BPM annotations and malformed mappings
raise explicit errors. To reproduce the previous estimation method explicitly,
set `bounds_policy='global'`; only that mode uses `CFG.bounds_bpm=[40 300]`.

The script uses the official [MIRtoolbox](https://github.com/olivierlar/mirtoolbox),
pinned to revision `71d6265151ec4f6bd24773e1412193c4ab9ef972`, in the ignored
`FREQNESS_Output/_Dependencies` directory. Its accompanying
`source_provenance.json` records source-file SHA-256 hashes, which are checked
before use. Third-party source is not modified. This dependency and its
provenance manifest must be present locally; they are not committed with
private study outputs.

The method calls untracked `mirtempo` with spectral flux and autocorrelation.
Its documented `Min`/`Max` options constrain the search **before peak
selection**, using `TempoBPM * [1-tolerance, 1+tolerance]` for both the
usable WAV interval and every window. No post-hoc half/double correction is applied.
At ±15%, the half and double of the annotated rate lie outside the search.
This does not validate the annotation, establish the intended beat unit,
or rule out a real tempo outside the interval. Boundary estimates remain
flagged for review; the range is never silently widened. Stereo audio is averaged and
antialias-resampled to 11025 Hz for this audio stage only.

`CFG.edge_exclusion_seconds = .05` excludes 50 ms at **each WAV edge**
before selecting MIR inputs, following PK's suggestion about abrupt source
cuts. The margin rounds upward to the analysis sample grid (552 samples,
50.068 ms at 11025 Hz). Set it to `0` to reproduce the unguarded analysis.
The original WAV, musical boundaries and motion data are unchanged; no fade
is applied. The study script constructs complete eight-second waveform
excerpts at one-second hops **inside the usable interval**, and analyzes
each independently, plus that entire usable interval. There is no additional
edge exclusion within each eight-second window. It does not use MIR's
`Frame`, `Track`, or inherited `FramePos`. Sample bounds and timestamps come
directly from the resampled waveform; windows are half-open intervals from
the original WAV start, with no padded or incomplete tail. The first window
therefore begins at approximately 0.05 s rather than being relabelled 0 s.
`audio_duration_s`/`audio_rms` still describe the source, and
`analysis_npnts`/`analysis_duration_s` still describe the complete resampled
waveform. Separate `usable_*` fields record the retained sample bounds,
timestamps, sample count, duration and RMS. Empty intervals have zero usable
samples, missing interval/RMS values and `empty_analysis_interval` status;
they do not produce a zero BPM or a silence classification. The listening
packet displays the analysed interval and still plays the complete source.

Up to three candidates and corresponding periodicity peak strengths are
retained per analysis: `[candidate x window]` for excerpts and a separate
whole-interval vector. No candidate is moved to a preferred octave. Whole/window
disagreement, competing beat levels (including half/double), instability,
search-boundary estimates, insufficient coverage, silence and short input
remain explicit review reasons. Peak strengths are screening statistics,
not confidence probabilities. Usable intervals shorter than eight seconds
receive whole-interval candidates only, subject to the existing onset/silence
guards. Duration and silence screening use the usable audio. Three valid
windows require at least ten usable seconds; a nominal ten-second WAV loses
one window with the default margin and fails this coverage screen.
Even a stable, unambiguous candidate is not an accepted musical beat.

Execution defaults **off**; automatic acceptance is explicitly rejected.
All analyzed rows require manual beat-level review and retain `tempo_bpm`
and `beat_hz` as `NaN`, with `eligible_flag=false`. The separate
`FREQNESS_Orchestra_TempoReview.m` stage records independent beat references
before normalized core analysis; it never overwrites estimator candidates.
Source hashes, exact windows, raw candidates, review reasons and settings
remain available in resumable caches. Estimation contract version 4 adds
the edge policy and usable-interval metadata to the version-3 annotation-file
hash, tolerance, explicit section, annotated BPM and actual search bounds.
Margin/annotation/tolerance changes create a new settings route;
section reassignment creates a separate section cache. Earlier outputs are
preserved. The outer catalog contract remains version 1; review and motion
stages retain prior provenance and require the same explicit manifest section.
Section priors do not verify audio/motion alignment or activate playing-status masks.

Edge exclusion omits the original cut points but creates new analysis
boundaries; it is not guaranteed to improve real-music estimates. The
2 December temporary comparison covered nine synthetic cases and fifteen
existing WAVs (shortest/median/longest per piece). All synthetic primary
estimates remained within 2 BPM of truth. Four of 57 real-audio comparisons
changed by more than 2 BPM, so candidate competition and manual beat review
remain essential. Those old-letter WAV comparisons used identical broad
bounds because their corrected PK section mapping is still unavailable.
The v2 production run applies this edge policy to the corrected WAVs; it
does not relabel the historical production candidates.

The 4 December implementation passed 38 MATLAB tests covering estimation,
human-review provenance and beat-normalized motion integration, plus 23 Python
tests covering the review packet and results explorer. Tests cover the default
margin, zero-margin MIR equivalence, cache separation, original WAV timestamps,
edge-only energy, invalid settings and short/empty usable intervals.

The v2 input audit and adapter described above supersede the delivery's
initial inventory-only status. Main and Tempo now default to v2 inputs;
motion timing and activity assignments remain explicitly provisional.

The 30 November annotated-bound implementation passed 27 MATLAB tests
(estimation, review and normalized-core integration) and seven Python packet
tests. With deliberately offset annotation priors, actual MIR recovered
80/120/180-BPM pulse trains within 2 BPM in whole clips and all explicit
windows. Tests also cover absent/conflicting mappings, boundary and missing
peaks, cache separation and preserved provenance. Both PK annotation tables
agree on all 67 section BPMs. This validates implementation, not orchestral
tempo accuracy; at that time, replacement section WAVs were still outstanding.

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
Independent beat-level references remain outstanding for reviewed normalization.
The separately labelled provisional policy below allows exploratory normalization
without treating these references or audio/motion alignment as verified.

Build a listening packet from a candidate catalog (or the existing pilot
bundle) with `build_orchestra_tempo_review.py --results CATALOG
--output-dir OUTPUT --study-root STUDY`. For the existing pilot, optionally
pass `--plots-dir` pointing to its original MATLAB plots. Original audio is
available before the candidate panels are opened. The accompanying
`manual_reference_template.csv` pins the source catalog, WAV, manifest and
motion CSV by path and SHA-256; all human judgments start blank. The page
does not save judgments: save a completed CSV separately. Existing templates
are preserved when rebuilding the page.

Set `CFG.source_catalog_file`, `CFG.review_file` and `CFG.run_flag=true` in
`FREQNESS_Orchestra_TempoReview.m` to export a reviewed catalog. Equivalently,
pass those named fields in `orchestra_tempo_review_overrides` before running
the script. Review decisions are `accepted`, `rejected`, `variable` or
`unresolved`; absent or blank decisions remain unresolved. A final decision
requires the pinned source fields, reviewer, ISO date, independent reference
method and written evidence. Allowed methods are `manual_listening`,
`manual_tapping`, `manual_counting` and `score_and_listening`. Accepted rows
also require a positive BPM and a named beat level. Tapping requires at least
three increasing beat timestamps inside the WAV. If early/middle/late BPM
or tap timestamps are supplied, their estimates must agree with an accepted
scalar within the configurable 5% relative tolerance. This is a consistency
check, not an automatic beat-selection rule.

Human review may resolve competing machine candidates, including metrical
ambiguity, without modifying those candidates. Only accepted stable rows
receive `beat_hz=tempo_bpm/60`; variable, rejected and unresolved rows remain
ineligible. Reviewed exports have separate hash-keyed output directories and
retain the original candidate status, diagnostics and provenance. Source
hash or identity mismatches are errors. Acceptance establishes an audio beat
reference only: it does not establish audio/motion alignment.

Under the default `CFG.common.tempo_policy='reviewed'`, only a catalog row
with `status="accepted"`, `eligible_flag=true` and a finite positive beat
frequency can enter normalized core analysis.

For a validated tempo catalog, set these Main settings in Block 0:

```matlab
CFG.common.frequency_reference = 'beat';
CFG.common.tempo_file = '/path/to/tempo_catalog.json';
CFG.common.beat_ratios = (1:16)/8;
CFG.common.audio_alignment_status = 'verified'; % Only after an actual timing audit.
CFG.block1.run_flag = false;
CFG.block2.run_flag = true;
CFG.block3.stages = "segment_piece";
```

Each segment is estimated on `frex=beat_hz*beat_ratios`, in physical Hz.
`GED.frex` retains Hz; `GED.frex_norm=GED.frex/GED.beat_frex` records the
dimensionless frequency/beat ratio. This follows the Dance study's
trial-specific frequency construction. The shared ratio grid spans 1/8 to 2
times the beat frequency rather than extending to 4: fast score tempos would otherwise exceed
the 12.5-Hz Nyquist limit. Any segment whose complete configured grid reaches
Nyquist is held for review; bins are never silently clipped. These are new
core analyses, not relabelled existing 96-bin Hz spectra.

Each calibration/reference combination has its own output route, keyed by
the exact tempo-catalog hash and ratio grid. WAV hashes, CSV paths and
manifest hashes must match the accepted tempo mapping. Missing or review
tempos are recorded in the segment core index and skipped. Source clocks
remain unresolved: exact file identity does not establish audio/frame
alignment, and no time warping or correction is applied.
The default continuous-recording route holds otherwise accepted tempos for
review until `CFG.common.audio_alignment_status` is explicitly `verified`.
Do not set that field merely because a WAV has an accepted BPM.

Beat landscapes align observations on the shared ratio grid, while spatial
patterns retain their selected physical-Hz peak. Crosses mark bins below the
saved minimum cycle count (default three). Triangles mark filter FWHM below
the filtering input's Fourier spacing, `1/duration`; the saved metadata include
cycles, FWHM, spacing and bins per FWHM. These are descriptive resolution
diagnostics, not a validity guarantee. For continuous filtering, cycle counts
use the section covariance duration and Fourier spacing uses the full
recording duration. All bins remain visible. Include
these segment catalogs as additional `--visualization-path` arguments to
enable the explorer's frequency/beat selector.

### Provisional normalization and segment means

For exploratory inspection before review, explicitly set
`CFG.common.tempo_policy='provisional_whole_wav'` and point `tempo_file` to
an unchanged raw candidate catalog. Use the same segment-only settings as
above, but **keep `audio_alignment_status="unresolved"`**. This policy uses
`whole_primary_bpm/60`, the first-ranked whole-WAV MIR estimate, with no octave
correction. This is MIR’s first-ranked candidate, not a re-ranking by the
reported interpolated peak strengths. It does not use the median of potentially mixed window beat
levels. A row must have an estimated, finite positive whole-WAV candidate,
`status="needs_review"`, `eligible_flag=false`, and manual review required.
Missing or unusable candidates remain excluded. Both calibration choices
and both segment filtering contexts are supported.

For catalogs mapped to score sections, the provisional whole-WAV candidate
must also fall within its annotated search bounds (including the endpoints).
MIR's peak interpolation can return a value just outside those bounds. Such
a candidate stays unchanged in the review catalog and is withheld from
normalization; it is never clamped. This policy has its own cache signature.

These are genuinely new beat-relative core estimates. Separate settings
signatures and output routes include the provisional policy. Cores retain
the unchanged candidate row, selection rule, selected BPM, catalog/WAV
hashes, and **unresolved** alignment. The explorer labels this reference
**Frequency / beat — PROVISIONAL** and displays a verification warning.
The reviewed route retains its acceptance and alignment checks. Musical
segments default to normalized results (reviewed when available, otherwise
provisional); Hz remains selectable. Full pieces always use Hz, including
overview counts, and returning to segments restores the normalized default.
**Musical beat level (including half/double ambiguity), within-segment tempo
stability, and WAV-to-motion alignment still need verification.** A scalar
whole-WAV candidate can be misleading in a segment with changing tempo.

`CFG.block3.segment_mean_flag=true` adds a thick black line to each recording's
component-1 and H2 segment landscapes, alongside all individual curves.
Each available segment has equal weight at each native frequency bin; longer
segments do not receive more weight. Hz means use the common Hz grid; normalized
means use the common dimensionless ratio grid, with no interpolation or
smoothing. H2 is averaged after computing each segment's entropy. Missing
segments are not imputed, and the legend records the contributor count.
Bins flagged for limited cycles or bandwidth remain included in the mean.
A sharper normalized mean is an exploratory observation, not validation of
the chosen beat estimates or evidence by itself for the plasticity hypothesis.

`CFG.block3.session_mean_flag=true` (default; requires `segment_mean_flag=true`)
also compares these exact means across sessions, with one component-1 plot and
one H2 plot per piece. Each curve represents a single recording: D1/R1 and
D1/R2 remain separate, as do Concert 1 and Concert 2. Sessions follow the same
temporal order and red-to-light-blue rehearsal / purple concert palette as
full pieces; Concert 2 is dashed. Counts in the legend describe the available
segments, not an identical matched set across recordings. In particular,
Giant D2/R2 lacks S01 in v2 (Start in the old delivery). H2 is the mean of
individual entropies, not the entropy of pooled eigenvalues. Support markers on means indicate that
at least one contributing segment is flagged; those bins are still included.

The Segments explorer opens on **Session averages**. **Individual segments**
retains every curve and its black mean, using a separate green-to-gold palette
in score order. The recording filter narrows session comparisons to the
matching piece while retaining all sessions in that piece, like Full pieces.
Both views support physical/legacy, continuous/cropped, and Hz/beat choices.

New exports use `overlays_session_means`, `overlays_segment_mean_green_gold`
and `figure_catalog_session_means.json`. Disabling session comparisons retains
the historical `overlays_segment_mean` / `figure_catalog_segment_mean.json`
route. Existing spatial exports, numerical cores, and earlier overlay files
are preserved. The report builder follows `figure_catalog_selection.json`
from the latest segment export; this small pointer selects the current catalog
without deleting earlier variants. To disable all means, turn off both flags.
The builder checks each recording mean against its individual curves and each
session comparison against those same recording means. Full-piece overlays
are unchanged. Regenerating Block 3 and the report is sufficient; no core
re-estimation is needed for this display change.

## Continuous filtering with section-specific covariances

Block 2 defaults to `CFG.block2.filter_context='continuous_recording'`.
It filters the complete recording and estimates both covariance matrices
on one section by excluding the complement with the unchanged toolbox's
`bad_segments` argument. Set `filter_context='cropped_segment'` to reproduce
the prior cropped-input analysis and its existing cache route.

```matlab
% Manifest bounds: zero-based, half-open [start_row_index,end_row_index_exclusive).
idx_section = (start_row_index+1):end_row_index_exclusive;
idx_excluded = setdiff(1:npnts_full,idx_section);
% Pass the full position array, duration=[], and bad_segments=idx_excluded.
```

`duration` is a prefix crop before filtering, so it does not implement this
method. `bad_segments` accepts one-based sample indices, not a two-column
interval list. Both the broadband reference and narrowband covariance use
the retained section, with within-section centering and an N−1 denominator.
Filtering receives the full recording; the temporal exclusion neither zeroes
nor chops samples. It applies to all channels and is independent of the
optional marker replacement described below. No additional bad-sample list is inferred.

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
limited cycles/effective information. Saved metadata and figure captions
distinguish filter context from covariance-window duration. Low-cycle and
bandwidth-resolution flags are available for both Hz and beat-relative
continuous results; they are not interchangeable.

The supplied segment CSV must exactly match its manifest-selected full-record
rows, track order and frame IDs before estimation. Full input, manifest and
segment provenance are checked again when reusing a core; changed context
cannot silently reuse an old estimate. A missing supplied segment stays
missing even if the corresponding full-record rows exist.

The full recording and XYZ adapter are loaded once per recording. By default,
cores retain the toolbox's full-record projected time series; these require
about 14.69 GiB per calibration before compression for the historical letter
dataset, versus 1.03 GiB for cropped sections. The authorized compact v2 run
omits these projections only when saving, after unchanged estimation and
validation. Core metadata record full
input counts, section bounds, covariance sample indices/counts, exclusion
indices and source hashes. Published `npnts` still describes the section,
with separate covariance and filter-context counts. Overhead coordinates
come from the section's first frame.

Continuous cores and figures use a distinct signature and output directory.
Full-piece and cropped routes remain unchanged. An audio-only beat correction
does not change existing Hz cores. If the movement section boundaries change,
the affected section covariances, cores and figures need recomputing; current
per-section calls also repeat full-record filtering. The current implementation
does not cache narrowband recordings across alternative segmentations.
Keep original motion manifests unchanged when documenting an audio-only
timing correction: the current cache checks the complete manifest hash, so
editing any manifest field rejects reuse of its cached section cores even
if the row bounds happen to be unchanged. A verified audio/score crosswalk
should be a separate artifact; that integration remains deferred.
Independent audit artifacts are in the ignored
`FREQNESS_Output/_Audit_2026-11-28_continuous_windows` and
`FREQNESS_Output/_Run_2026-11-29_continuous_review` folders.

## Inactive musicians: fixed-dimension noise replacement

The existing `FREQNESS_NetworkEstimation_Mocap` function now accepts
`bad_markers`: one-based physical-marker positions in its XYZ input, not raw
trajectory IDs or individual coordinate rows. The implementation retains
every marker, eigenvalue and requested component. Fully inactive markers are
replaced with independent Gaussian noise throughout the complete filtering
input, before both covariance matrices and component projections. There is
no switching between measured values and noise at section boundaries.
The existing covariance, regularization and decomposition loop is unchanged.

The default `bad_marker_noise_ratio=1e-6` is a **standard-deviation ratio**
(nominal variance ratio `1e-12`) relative to the median positive SD of active
coordinates across the full filtering input. `bad_marker_seed=0` uses a local
random stream, leaving the caller's global RNG unchanged. Entirely zero
coordinate axes are preserved, including this study's unmeasured Z axis.
Noise is white in the selected position/velocity analysis domain; this study
uses positions. Excluded-marker NaNs do not enter active-marker gap detection.
Tiny noise is a replacement policy, not a fractional GED weight; its numerical
effect depends on the current regularization and coordinate scale.

Block 2 exposes these settings:

```matlab
CFG.block2.exclude_inactive_flag = true;
CFG.block2.activity_file = fullfile(path_study,'reviewed_activity_catalog.json');
CFG.block2.activity_policy = 'reviewed'; % Or explicit 'provisional_subgroup'.
CFG.block2.playing_threshold = .20; % Initial choice; vary for sensitivity analyses.
CFG.block2.orchestra_modes = ["playing" "silent"];
CFG.block2.bad_marker_noise_ratio = 1e-6;
CFG.block2.bad_marker_seed = 0;
```

The default exclusion flag remains false. Enable it explicitly for thresholded
Playing/Silent estimates; measured-orchestra results remain a separate condition.
When enabled, Blocks 2 and 3 run both modes in separate directories; full-piece
estimation and visualization are shared and run once. Either mode can also be
selected alone. The threshold is a fraction in `[0,1]`, not a 0–100 percentage.

PK's report defines `Prop` as **bars played divided by bars in that section**:
0 means no playing and 1 means playing in every bar. Subgroup proportions are
means across score instruments, not measurements of each musician's elapsed
playing time. By default, the pipeline requires a reviewed per-track mapping.
The user authorized an additional explicit `activity_policy='provisional_subgroup'`
for exploratory v2 runs. `prepare_orchestra_v2.py --provisional-activity` writes
`annotations/provisional_activity_catalog.json` with these assumptions:
Violin A/B map to Violin 1/2; ambiguous individual parts use the instrument
subgroup mean; the conductor is active; a group absent from the entire piece's
score table is assigned zero. A missing section entry for an otherwise present
group is an error. Ordered track IDs, label/table hashes and every assignment
reason are retained. The catalog and outputs stay `provisional`, not `reviewed`;
PK must check both identities and subgroup assignments. At the 20% threshold,
331 supplied sections have a nonempty Playing population and 269 have a nonempty
Silent population; 62 have no below-threshold musicians. The missing Giant S01
remains unavailable in both modes.

- **Playing orchestra:** retain measured trajectories where `Prop >= threshold`;
  assign tracks with `Prop < threshold` to `bad_markers`.
- **Silent orchestra:** retain measured trajectories where `Prop < threshold`;
  assign tracks with `Prop >= threshold` to `bad_markers`.
- Equality belongs to Playing. These are exact complements for known fractions.
  “Silent” is the requested label for the below-threshold population: it can
  include occasional playing and is not an instantaneous-rest analysis.
- Unknown fractions hold **both** analyses for review. An empty retained
  population produces `no_retained_markers` in the core index and no GED;
  an entirely empty mode still exports an empty figure catalog.

The new catalog has `contract_version=2`,
`analysis_unit='existing_movement_segment'`, and `observations`. Each row has:

- `piece`, `recording`, `segment_index`, `segment_label`: exact manifest key.
- `manifest_sha256`: hash of the unchanged movement manifest.
- `score_section`: positive PK section ID matching the manifest's explicit
  `score_section` column; no inference from letter labels or row numbers.
- `status`: `reviewed` permits estimation by default. `provisional` requires
  the explicit provisional policy in both catalog and pipeline; other statuses
  await review. Status is preserved in saved cores and figure metadata.
- `track_ids`: complete ordered numeric trajectory IDs.
- `playing_proportion`: one fraction in `[0,1]` per ID; `null`/NaN is unknown.
- `proportion_basis`: `bars_played`, as defined in PK's present documentation.
- `annotation_source`: documentation supporting the reviewed assignments.

Missing/unreviewed mappings yield `activity_review`; malformed fractions, stale
manifests, wrong score sections and mismatched track lists are errors. Never
classify the conductor as silent simply because the instrumental table omits
that role. The explicit exploratory policy treats it as active and records this
assumption; reviewed production still needs its confirmed treatment.

Historical contract-1 `playing_status` catalogs remain supported by explicitly
setting `orchestra_modes="inactive_only"`: only `inactive` is replaced and
`partial` remains measured. Status labels cannot stand in for numerical
proportions in the new Playing/Silent analyses.

The pipeline passes marker **positions** to the unchanged estimator. Excluded
coordinates receive tiny independent noise over the entire filtering input;
continuous filtering and the original channel/component dimensions are retained.
No instantaneous time masks, temporal zeroing, or proportional amplitude weights
are introduced. Catalog hash, threshold, mode, noise ratio and seed enter the
segment cache identity. Saved results record proportions, retained/excluded IDs,
section ID and the realized toolbox noise metadata. Changing these settings
preserves previous outputs and does not change full-piece output paths.

All figure types identify the selected orchestra mode and replaced-marker
counts. Build the explorer with repeated `--visualization-path` arguments for
both mode-specific directories in `CFG.block2.orchestra_runs` (and each desired
calibration/frequency/filter-context run). Its upstream **Section orchestra**
selector switches between **Playing orchestra** and **Silent orchestra**,
preserving the selection through navigation. Full pieces ignore this selector.
The report validates complementary masks and refuses to combine different
thresholds; use separate reports for threshold sensitivity analyses.

Existing unmasked production figures remain **Measured orchestra (all
musicians)**. They are never relabelled as thresholded Playing results. The
Playing/Silent options remain disabled when their catalogs are absent. Empty
populations are reported as unavailable observations, without fabricated plots.

On 1 December, all **66 MATLAB study tests and 21 Python tests passed**.
Checks cover exact threshold equality and complementary masks, direct toolbox
agreement under both calibrations and filtering contexts, changed-threshold
cache separation, unknown annotations, empty retained populations, figure
metadata, legacy catalogs, and provisional beat normalization. No toolbox source
changed. The updated measured-data explorer retains all 9,118 previous figures
across eight configurations. This is the historical v1 validation; the v2
rerun and provisional activity outputs are tracked below.

**Reviewed activity assignment remains pending.** The historical audit found
that the old letter clips could not be joined to PK's score-section tables:

| Piece | Historical letter segments per recording | Peter's score sections |
| --- | ---: | ---: |
| Carmen / Bizet | 16 | 9 |
| Giant / Saeverud | 15 | 14 |
| Juliet / Tchaikovsky | 20 | 24 |
| Siviglia / Rossini | 12 | 10 |
| Strings / Barber | 7 | 10 |

`Prop=0` supports inactivity throughout the annotated score section; a partial
bar proportion does not locate its rests. Old letter indices cannot serve as
score-section IDs. V2 now supplies explicit S-numbered sections and exact
motion sample windows; its new manifests record those IDs directly. Confirm
that PK's existing tables apply to this delivery and resolve the timing
discrepancies before producing the reviewed activity catalog. The separately
authorized provisional v2 policy permits exploratory Playing/Silent runs while
preserving these unresolved checks.
Violin A/B, some doubled winds/brass and generic percussion labels also need
explicit score-part correspondence; recording identities remain provisional.

On 30 November, validation passed all **29 estimator tests, 54 study tests
and 18 Python tests**. Eight additional comparisons against the pre-feature
estimator matched every existing output field exactly across GED/PCA,
position/velocity and automatic/explicit widths. The synthetic integration
checked both calibrations and filtering contexts, non-sequential track IDs,
all-active windows, cache separation and provisional beat normalization.
Browser checks passed for all five synthetic figure types in Hz and beat
views, and for the separate measured-data report retaining all 9,038 figures.
Only the existing estimator changed among 36 tracked toolbox source files;
30,805 earlier output files retained their sizes and modification times.

The historical 30 November missing-mapping audit produced **351 `activity_review`
rows, one missing-source row and zero saved activity-replaced cores**. No
scientific activity assignments were invented in that audit. Artifacts are in the ignored
`FREQNESS_Output/_Run_2026-11-30_bad_markers` directory; its synthetic examples
are explicitly labelled and are not orchestra findings. The separately
authorized provisional v2 production run is documented below.


## Validation

Run the study tests and shared filter-calibration checks from MATLAB:

```matlab
results = runtests({ ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraPipeline.m', ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraSpatialDisplays.m', ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraBeatCore.m', ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraContinuousCore.m', ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraBadMarkers.m', ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraTempoReview.m', ...
    'Rosso_et_al_Orchestra_inPreparation/tests/testOrchestraLabels.m', ...
    'FREQNESS_Mocap_Toolbox/tests/testFREQNESSFilterWidthsMocap.m'});
assertSuccess(results)
```

The tests execute the actual script against temporary deterministic CSVs,
compare estimates with direct calls to the toolbox, check complete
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
python3 Rosso_et_al_Orchestra_inPreparation/tests/test_orchestra_tempo_review.py
```

Run `tests/testOrchestraTempo.m` separately with the pinned MIR dependency
available, before any real-audio tempo run. Known-tempo candidates must pass
the unchanged 2-BPM tolerance using the same broad search bounds. Then inspect
representative real audio against independent human beat references before
reviewed acceptance. The explicitly provisional policy may cover the remaining
segments while retaining all unverified flags. Automatic acceptance is unavailable.
V2 now has explicit delivered score-section IDs and exact continuous-motion
sample bounds. Their audio alignment and provisional musician labels remain
unverified. Reviewed exclusions await the confirmed activity mapping;
exploratory exclusions require the explicit provisional policy described above.

## Implementation status (updated 5 December 2026)

| Task | Status | Criticality or follow-up |
| --- | --- | --- |
| 1 — Sampling rate | 25 Hz retained by explicit user authorization; timing remains provisional | V2 frame/WAV durations cluster near 30 Hz, with additional discrepancies. PK/Kiersten must confirm the effective trajectory rate and recording-specific alignment. No resampling or time warp applied. |
| 2 — Filter comparison | Complete: all requested v2 cores audited and 24 section configurations exported | Separate Measured, Playing and Silent results in Hz and provisional frequency/beat units, under physical/legacy filters and continuous/cropped contexts. Full pieces remain shared Hz estimates. Continuous filtering remains the default. |
| 3 — Segment tempo | MIR completed on all 331 supplied v2 WAVs; 291 candidates eligible for provisional normalization | 39 have no whole-WAV peak, one raw estimate lies outside its requested bounds, and Giant D2/R2 S01 is missing. PK priors ±15%, initial Rossini Concert-2 ±25% exception and 50 ms audio-edge exclusion. All candidates remain unaccepted; review beat unit, stability, bounds adequacy and alignment. |
| 4 — Spatial displays | Complete: v2 exports and representative visual checks passed | Absolute coordinates and XY magnitudes retain signed cores, record display scaling and use each observation's empirical leading-component maximum. Boundary maxima remain flagged. |
| 5 — Musician labels | Provisional labels retained in v2 displays | **PK must double-check identities by visual inspection**, especially recording-specific correspondence and historical violin conflicts. Labels are not verified score-part assignments. |
| 6 — Annotation-based masking of non-playing musicians | All complementary Playing/Silent cores computed and audited; assignments remain provisional | Playing retains ≥20% of annotated bars, Silent <20%. User-approved assumptions: subgroup means for ambiguous parts, Violin A/B = 1/2, conductor active, score-absent groups inactive. PK must review. Of 331 supplied sections, 269 have nonempty Silent groups; 62 correctly yield no Silent GED. |
| 6+3 — Section/tempo/mask integration | Corrected S-numbered manifests join tempo priors, continuous-motion windows and provisional activity; numerical rerun complete | Every supplied motion section exactly matches its full-recording slice. Exact audio slicing does not prove audio/motion alignment. Confirm existing PK tables apply to v2 and supply Giant D2/R2 S01. |

The 4 December implementation passed **50 MATLAB pipeline tests** and all
**30 Python tests**. A final provisional-provenance assertion passed separately;
all 14 report tests were rerun successfully after the final wording changes.
The seven v2-preparation tests passed after adding duplicate-track validation;
all nine beat-core tests passed after checking inclusive annotation bounds and
holding out-of-range candidates without changing the source catalog.
MATLAB static analysis of all six changed MATLAB files found only
style/performance messages, with no parser errors. A reduced real-v2 run
estimated one full recording and complementary Playing/Silent S01 cores,
exported 19 report figures and passed the report's provenance and mask checks.
Compact-storage regression tests verified exact equality of every GED field
other than the deliberately omitted projections and the added storage marker.
No toolbox functions were changed.

The numerical rerun completed **7,030 compact cores** (5.98 GiB): 54 full-piece
and 6,976 section estimates. Sections comprise 2,488 Measured, 2,488 Playing
and 2,000 Silent estimates across both calibrations, both filtering contexts
and both frequency references. The full audit passed dimensions, finite
values, eigenvalue ordering/normalization, complementary masks, storage and
provisional tempo provenance. Full-piece component-1/H2 outputs agree with
the preserved v1 reference within `9.12e-11` (tolerance `1e-8`).

**Coverage is unequal:** Hz uses 331 Measured/Playing and 269 nonempty Silent
sections per configuration; provisional beat analyses use 291 and 231,
respectively. Changes in their equal-weight means can reflect different
section coverage as well as frequency normalization. No missing estimate is
imputed. Carmen has particularly limited normalized coverage: only 17 of its
36 supplied sections have usable provisional candidates; 19 lack a whole-WAV
peak within the requested search. Playing/Silent contrasts also involve
different retained populations; their H2 curves should not be read as a pure
change in coordination.

The explorer contains **22,646 selected MATLAB figures** across all 24 section
configurations and both full-piece calibrations. Its validation checks every
figure path and verifies 648 recording-overlay pairs and 120 session-comparison
pairs against their individual segment values and equal-weight means; full
pieces add ten overlay pairs. Browser checks passed all 24 configurations,
both full-piece calibrations, all five figure types, piece/recording filters,
image enlargement and normalized navigation defaults, with no console errors.
Representative entropy, labelled-matrix and XY-magnitude PNGs were inspected.

The run snapshots, `core_audit.json`, `browser_audit.json`, report validation
and explorer are under `FREQNESS_Output/_Run_2026-12-04_v2_provisional`.
Open its `report/index.html`, or serve `FREQNESS_Output` on localhost port 8766
and visit `http://127.0.0.1:8766/_Run_2026-12-04_v2_provisional/report/index.html`.
Segments open on physical filters, continuous context, provisional frequency/beat,
Playing orchestra and session averages. No timing, beat or identity verification
is inferred from successful execution or browser checks.

The November 29 provisional production run completed **1,404 new segment cores**: 351
segments under both calibrations and both filtering contexts. The historical explorer
includes **9,118 original MATLAB figures** and **216 component-1/H2
segment-overlay pairs with equal-weight means**, covering the Hz and
provisional beat references, plus **40 session-comparison pairs** (five pieces
under eight configurations). Individual segments use green-to-gold; comparisons
use the full-piece session colors. Full pieces retain their Hz session overlays.
The historical v1 report is
`FREQNESS_Output/_Run_2026-11-30_session_means/report/index.html`; its figures
remain available even though its superseded numerical cores were removed;
their non-GED provenance was archived as described above.
Opening segments defaults to physical filters, continuous context and
provisional normalization, with **Session averages** selected. Returning from Full pieces restores the normalized
segment default; an explicit Hz selection remains available within segments.

Validation of the November 29 core run passed: 48 MATLAB study tests, 17 Python tests (10 gallery and
seven listening-packet tests), four real-data smoke configurations, and a
targeted MATLAB check that switching segment means off selects the standard
catalog without deleting either export. The production audit checked all
1,404 normalized cores, all 216 mean pairs and all eight explorer configurations.
Complete eigenspectra, H2, empirical peaks, signed patterns, XY magnitudes,
filter widths, time-series dimensions and selected boundary samples passed;
the maximum display difference was below `1.2e-13`. It did not read every
sample of every projection tensor. All 13,798 protected earlier outputs kept
their sizes and modification times; all 278 toolbox source hashes were
unchanged. Browser navigation, default references, provisional banners,
labelled matrices, XY views and image enlargement passed. Audit JSONs and
logs remain in `FREQNESS_Output/_Run_2026-11-29_provisional_beat_mean`.

The November 30 session-display update passed **55 MATLAB study tests** and
**19 Python tests** (12 gallery and seven listening-packet tests). The new
synthetic check covers Hz and beat grids, unequal segment coverage, numeric
session ordering and separate concert line styles. The production audit
verified all 216 recording means, 40 comparison pairs, and unchanged numerical
metadata for all 2,808 segment observations. Session colors and order agree
exactly with Full pieces. Browser checks passed across all eight configurations,
both landscape views, three spatial displays, enlargement, piece/recording
filters and normalized navigation defaults. All 30,887 earlier output files retained their sizes
and modification times; eight catalog-selection pointers were newly added.
No numerical cores or toolbox functions changed in this display update.
Validation artifacts are in `FREQNESS_Output/_Run_2026-11-30_session_means`.

Normalized support diagnostics remain descriptive, with no bins omitted:

| Calibration / filtering context | Boundary maxima / 351 segments | Bins below three section cycles / 5,616 | Bins with filter FWHM below input Fourier spacing / 5,616 |
| --- | ---: | ---: | ---: |
| Physical / continuous | 258 | 45 | 0 |
| Legacy / continuous | 91 | 45 | 0 |
| Physical / cropped | 282 | 45 | 211 |
| Legacy / cropped | 22 | 45 | 2,079 |

Continuous filtering increases input duration, not the cycles available in
the covariance window. Frequent boundary maxima, unverified beat candidates
and unresolved audio/motion alignment limit interpretation. The means are
descriptive summaries; they do not establish stronger beat coupling or test
the plasticity hypothesis.

The task-6 experiment is separate from the study analyses and is ignored by Git:
`FREQNESS_Output/_Run_2026-11-29_noise_padding_experiment/REPORT.txt`.
It used synthetic networks and one real-coordinate stress test with an
**artificial** excluded subset; no actual playing status was inferred. Tiny
independent noise was effectively equivalent to zero padding under the current
regularization, while padding differed from channel removal. All-zero channels
have zero raw covariance, not maximal covariance. The experiment replaced entire
traces; it does not validate switching measured positions to zeros/noise inside
intervals before filtering. That experiment changed no toolbox function. The
subsequent authorized feature uses tiny independent noise throughout the
filtering input for selected markers; reduced-channel GED and covariance-only
zero masking were not adopted.

The earlier A/B integration passed 45 MATLAB study tests and 15 Python tests (eight
gallery and seven listening-packet tests). An explicit comma delimiter fixed
the review importer for blank human-reference columns. Representative
continuous analyses and figures passed for Carmen D2/R1 and Juliet Concert 1
under both calibrations. Applying the real blank reference template leaves
all 15 pilot clips unresolved and none eligible. Browser checks cover
continuous/cropped and physical/legacy switching, shared full-piece results,
labelled matrices, XY norms, image enlargement, original audio links and
initially hidden candidate panels.

Earlier on 29 November, the Hz run completed all **702 continuous segment cores**
(351 per calibration) and **2,916 new PNGs**. The combined explorer references
4,610 original MATLAB figures across full pieces and both segment contexts;
it selects labelled matrices while retaining their unlabelled exports on
disk. Each continuous calibration contributes 351 observations and 27 pairs
of component-1/H2 overlays. It opens with physical filters and continuous
recording context. The report is in
`FREQNESS_Output/_Run_2026-11-29_continuous_review/report/index.html`; the
15-clip review packet is in
`FREQNESS_Output/_Run_2026-11-29_tempo_review_packet/index.html`.

The independent audit of that Hz run passed for all 702 cores: identical inputs
and section bounds across calibrations, verified full-source/manifest hashes,
full projection dimensions and sampled endpoints/section boundaries,
complete finite spectra, filter widths, section cycle counts and full-input
Fourier spacing. The audit reads small time-series slices rather than testing
every value of the full projection tensor. Published H2 and signed spatial
patterns matched their cores exactly, and absolute/XY displays passed the
numerical comparisons. All 278 toolbox source files and 8,680 protected
historical output files retained their original hashes and metadata. The
completed explorer passed browser checks with all result sets present.

Those continuous Hz cores occupy approximately **26.4 GiB** in total; about 18.8 GiB
remained free immediately after that run. Physical and legacy continuous Hz results contain
163 and 36 frequency-boundary maxima respectively, still flagged in the
explorer. No configured bins fall below three section cycles or below one
full-input Fourier bin per filter FWHM. Passing these descriptive screens
does not establish effective sample independence, remove neighboring-section
filter influence, or demonstrate the plasticity hypothesis. Tempo acceptance,
verified audio/motion alignment and Peter's score-section crosswalk remain
separate outstanding scientific steps.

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
