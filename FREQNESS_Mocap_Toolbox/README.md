# FREQ-NESS MoCap Toolbox

This directory contains reusable FREQ-NESS MoCap code. Project-specific data
loading, experimental contrasts, statistics, and manuscript figure generation
belong in the study directories at the repository root.

## Quick start

**[Download the latest MATLAB/Python toolbox](https://github.com/mattiaRosso92/Mocap/releases/latest/download/FREQNESS_Mocap.zip)**

Version **1.1.0** shares one version number and release tag across MATLAB and
Python. The archive extracts to `FREQNESS_Mocap`; the equivalent directory in a
Git clone is `FREQNESS_Mocap_Toolbox`. Study pipelines and data are not bundled.

- **MATLAB:** make this toolbox directory the current folder, run
  `FREQNESS_Startup_Mocap`, then edit the settings in `FREQNESS_MainPipeline_Mocap.m`.
  Put your own numeric MAT datasets in `FREQNESS_Data` as described in its README.
- **Python:** from this toolbox directory, run
  `python -m pip install './python[plot,mat73]'`, then edit the entry script or
  notebook in `python/`. See the [Python guide](python/README.md) for details.

The download link becomes available after the stable release and its automated
asset upload complete. Python wheels are also attached on the
[release page](https://github.com/mattiaRosso92/Mocap/releases); the combined ZIP
is recommended when you want both languages, examples and pipeline templates.

## Contents

- `FREQNESS_Startup_Mocap.m`: initializes the toolbox and loads datasets from
  `FREQNESS_Data`.
- `FREQNESS_MainPipeline_Mocap.m`: general block-based MATLAB workflow for the
  available participant-, visualization-, and coordination-level functions.
- `FREQNESS_InterpolateGaps_Mocap`: standalone NaN-gap reconstruction and QC
  with output directly compatible with the `bad_segments` analysis option.
- `FREQNESS_MetricProminence_Mocap`: component prominence at every available
  or requested harmonic and subharmonic of a supplied or inferred anchor
  frequency, normalized by the nonmetric network landscape.
- `FREQNESS_Functions/Analysis`: core, second-order, and third-order analyses,
  including recurrence metrics and the unified temporal-coordination interface.
  TimeCoord implementations remain internal in `Analysis/private`.
- `FREQNESS_Functions/Visualization`: `FREQNESS_Visualizer_Mocap` only.
- `FREQNESS_Functions/Supporting`: signal processing, filter widths, gap
  interpolation, JRQA parameter estimation, and surrogate helpers.
- `FREQNESS_ExampleScripts`: dataset-independent examples demonstrating the
  public toolbox workflow.
- `FREQNESS_Data`: small distributable example or reference data. Raw and
  derived study data should remain outside the repository.
- `FREQNESS_ExternalFunctions`: third-party MATLAB dependencies, accompanied
  by their source, version, and licence information when redistribution is
  permitted.
- `python`: the MATLAB-compatible Python package, editable pipeline, notebook,
  numerical parity tests and packaging instructions; see its [guide](python/README.md).
- `VERSION`: shared release version, checked against the Python package version.

Startup adds all public function subfolders automatically; MainPipeline uses
Startup, so function calls do not change. For manual path setup, use
`addpath(genpath(fullfile(path_toolbox,'FREQNESS_Functions')))` alongside
`FREQNESS_ExternalFunctions`. Adding only the parent `FREQNESS_Functions`
folder is no longer sufficient. MATLAB's `genpath` excludes `private` folders;
do not add those folders explicitly.

The third-order analysis layer is specific to the MoCap framework. It operates
across corresponding participant-level FREQ-NESS outputs using separate
functions for network-landscape similarity (`FREQNESS_LandscapeSimilarity`),
temporal coordination (`FREQNESS_TimeCoord_Mocap`), and spatial coordination
(`FREQNESS_SpaceCoord_Mocap`). Landscape similarity correlates both a selected
component's eigenvalue trajectory and the H2 entropy landscape between
participants across all frequencies or a requested nearest-neighbor frequency
range. Phase-space RQA treats every participant's
selected network time series as one dimension of the joint group state and
therefore supports dyads and larger groups without scalar delay embedding.
Its frequency and component inputs can be scalars shared by the whole group
or participant-specific vectors; component 1 is used for all participants
when no component is supplied.

In both MATLAB and Python, two- and three-participant phase-space plots and
animations use time-coloured trajectory lines, not point clouds. Excluded
samples break the lines; they are never joined across gaps. This rendering
choice does not change the phase-space coordinates, recurrence plot or metrics.

`FREQNESS_SpaceCoord_Mocap` returns raw spatial correlations by default.
Use `'Fisher',true` to return `atanh(r)` in the same single output array;
`'Fisher',false` preserves raw values. Perfect correlations map to +/-Inf.

### Network estimation: GED/PCA and position/velocity

```matlab
FREQ = FREQNESS_NetworkEstimation_Mocap(data,frex,srate); % GED on positions
FREQ = FREQNESS_NetworkEstimation_Mocap(data,frex,srate,'method','pca');
FREQ = FREQNESS_NetworkEstimation_Mocap(data,frex,srate, ...
    'method','pca','kinematics','velocity');
```

The defaults are `'method','ged'` and `'kinematics','position'`; existing GED
calculations and filter defaults are unchanged. Both methods use the same
narrowband covariance, including its existing `1e-6` diagonal addition.
GED compares it with the regularised broadband covariance; PCA decomposes
it directly. `regularisation` controls only GED's broadband shrinkage.
`FREQ.evals` always retains the complete spectrum, normalized to sum to 100,
independently of `ncomps`. GED percentages describe relative eigenvalue
contrasts, whereas PCA percentages describe narrowband covariance variance.
Patterns and component time series retain their existing dimensions and
conventions; the latter project the selected broadband kinematic input.

`'kinematics','velocity'` differentiates supplied **positions** using
`diff(data,1,2)*srate`, before frequency filtering and without extra smoothing.
Do not use it on input that is already velocity. `duration` and supplied
`bad_segments` refer to input positions. Gap reconstruction precedes
differentiation; both velocity samples adjacent to an excluded position are
excluded where they exist. N analyzed positions yield N-1 output samples.
`FREQ.bad_segments` and its participant-specific counterpart index those
output samples, while `FREQ.gap_info` retains input-position QC provenance.

The single output records `FREQ.method`, `FREQ.kinematics`,
`FREQ.input_n_samples` and `FREQ.sample_offset`. Output timestamps relative to
the first input sample are `FREQ.sample_offset+(0:nTime-1)/srate`; the offset
is zero for positions and `0.5/srate` for midpoint velocities.
`FREQ.duration` remains output sample count divided by sampling rate.

The general MainPipeline exposes both choices in its settings. The Visualizer
uses method-aware landscape labels and supports static velocity-derived
patterns. Positional animation rejects velocity-derived outputs: it does not
silently integrate velocity or add it to positional marker coordinates.

### Inactive markers: dimensionality-preserving noise replacement (MATLAB and Python)

```matlab
FREQ = FREQNESS_NetworkEstimation_Mocap(data,frex,srate, ...
    'bad_markers',[2 5],'bad_marker_noise_ratio',1e-6,'bad_marker_seed',0, ...
    'bad_segments',idx_excluded_samples);
```

`bad_markers` contains **physical marker indices**, each referring to its XYZ
triple in the input, not coordinate-row indices or external marker labels.
A numeric vector applies to all participants; a cell vector supplies one list
per participant. The default `[]` preserves existing numerical calculations.
All marker and component dimensions remain unchanged.

For each selected marker, the estimator replaces the **entire filtering input**
with independent Gaussian white noise before narrowband filtering and both
covariance computations. It does not splice noise into selected time intervals.
`bad_segments` continues to select covariance samples independently. Noise is
white in the selected position/velocity domain; velocity replacement occurs
after differentiation. The target noise SD is `bad_marker_noise_ratio` times
the median positive full-input SD of active analyzed coordinates. The default
SD ratio `1e-6` corresponds to a nominal variance ratio `1e-12`; the realized
finite-sample SD will vary. A local `mt19937ar` stream uses `bad_marker_seed`
without changing the global random state.

An axis identically zero across all markers of a participant remains zero,
preserving 2D XYZ adapters' unmeasured Z placeholders. Excluded-marker NaNs do
not trigger interpolation or remove active-marker covariance samples; active
gaps retain the existing reconstruction/exclusion rules. Replacement uses a
double working copy and never edits the supplied array. At least one active
marker and positive finite active-coordinate variance are required.

`FREQ.bad_markers`, `FREQ.bad_markers_by_participant` and
`FREQ.bad_marker_info` record marker/coordinate selections, preserved axes,
ignored NaN counts, seed, kinematic domain and target/reference SDs. Both GED
and PCA use the replacement input for component projections as well as
estimation. This is not channel removal or zero weighting: padded dimensions
still participate in regularization, complete-spectrum percentages and H2.
It does not infer inactivity or accept fractional playing-status weights.
Python exposes the same options and one-based physical-marker indices:

```python
FREQ = FREQNESS_NetworkEstimation_Mocap(
    data, frex, srate, bad_markers=[2, 5],
    bad_marker_noise_ratio=1e-6, bad_marker_seed=0)
# Per participant: bad_markers=[[2], [], [5]]
```

Flat Python vectors apply to all participants; nested lists replace MATLAB
cell vectors. Both implementations preserve dimensions, exclusions, zero axes
and default estimates. Python records its local RandomState MT19937/Box-Muller
generator in the same provenance structure. **The same seed gives different
Gaussian draws in MATLAB and Python** because their normal transforms differ.
Seeds reproduce results within each implementation; cross-language numerical
parity tests use identical replacement samples and also check each runtime's
native replacement behavior. Tiny noise is not guaranteed to make padded
components negligible in a generalized variance ratio.

### Temporal coordination

`FREQNESS_TimeCoord_Mocap` is the single public entry point for both
temporal methods. Phase-space RQA is the default; JRQA is selected explicitly:

```matlab
FREQcoord = FREQNESS_TimeCoord_Mocap(FREQ,target_frex);
FREQcoord = FREQNESS_TimeCoord_Mocap(FREQ,target_frex,'standardize',true);
FREQcoord = FREQNESS_TimeCoord_Mocap(FREQ,[f1 f2], ...
    'method','jrqa','parameters',JRQA);
```

`'parameters',JRQA` is required only for JRQA. Phase-space RQA needs no
parameter structure; omit this argument and set options such as `'threshold'`
directly when needed.

The methods live in `FREQNESS_Functions/Analysis/private/compute_phase_space_rqa.m`
and `compute_joint_rqa.m`. Their existing preprocessing order, threshold
definitions, gap handling, metrics, and visualizations are preserved.
Outputs retain their existing fields and add `Method`. Phase-space outputs
also record `Standardized`; JRQA records it in `Preprocessing.Standardized`.

**Normalization is off by default**, including in `FREQNESS_JRQAParameters_Mocap`,
`FREQNESS_PreprocessTimeCoord_Mocap`, and the surrogate workflow. Use
`'standardize',true` to subtract each retained participant series' mean and
divide by its sample standard deviation. Phase-space RQA uses only valid
samples for normalization. JRQA does this after filtering, downsampling and
cropping, before embedding; its saved `Preprocessing` records the mean and SD.
The general MainPipeline shows both methods with normalization disabled.

JRQA requires a final parameter structure with scalar `m` and `tau`; tuning
is not performed automatically. Use `FREQNESS_JRQAParameters_Mocap` separately,
then select or pool estimates according to the study design. Tuning and
analysis must use matching preprocessing and normalization. JRQA uses only
the corrected implementation. The obsolete `implementation` argument has been
removed, including from the surrogate interface. The historical calculation
and `RPparam.m` tuning routine have been removed from runnable code; saved
historical study outputs can still be read for comparison, never recomputed.

The methods have distinct options: phase-space RQA supports two or more
participants, participant-specific components, marked bad samples, and
phase-space plots/animation. JRQA currently requires two participants, a
shared component, and no marked gaps. `fixed_rr` targets the group-state RP
for phase-space RQA but each participant's marginal RP for JRQA. The same
threshold value therefore does not imply the same joint RR. Phase-space
`downsample` is a sample stride only; anti-alias filtering remains upstream.
JRQA accepts `target_srate` and `lowpass_cutoff` through its preprocessing helper.

**Interface migration:** `FREQNESS_PhaseSpaceRQA_Mocap` and the old
`FREQNESS_TimeCoord_Mocap(FREQ,JRQA,target_frex,...)` signature have been removed.
Use `FREQNESS_TimeCoord_Mocap(FREQ,target_frex,...)` for phase-space RQA, or
add `'method','jrqa','parameters',JRQA` for corrected JRQA. Do not silently
substitute this for an old call that implicitly used legacy JRQA: that changes
the calculation. Historical Dance comparisons now read existing outputs only.
Remove `'implementation','validated'` from corrected calls; their numerical
behavior is unchanged. Reproducing previously normalized runs requires explicit
`'standardize',true`. Phase-space and corrected JRQA calculations are unchanged.

For repeated-condition JRQA, a study may pool radius estimates and pass the
same scalar `'threshold'` with `'threshold_method','radius'` to each call.
Pooling across trials or conditions belongs in the study pipeline. The
toolbox does not assume a particular experimental design. Keep normalization,
embedding, distance, and preprocessing settings consistent when pooling.

The recurrence metrics are consolidated in one function:

```matlab
RQA = FREQNESS_RQA_Mocap(recurrence_plot,2,2);
```

The optional second and third arguments are the minimum diagonal and vertical
line lengths; each defaults to 2. The single output structure contains `rr`,
`det`, `l`, `entr`, `lam`, `tt`, `vmax`, and `div`. The existing metric
definitions are preserved, with diagonal and vertical lengths extracted only
once each. This replaces the eight individual `FREQNESS_RQA_*_Mocap` metric
functions; direct callers should use the corresponding field instead.

JRQA and phase-space coordination functions keep their existing output fields
(`RR`, `DET`, etc.) and eligible-pair RR denominators. The standalone `RQA.rr`
uses all matrix entries as its denominator; callers with excluded pairs must
retain their eligible-pair denominator instead.

`FREQNESS_EffectDim_Mocap` is the MoCap counterpart of the MEEG
`FREQNESS_EntropyLandscape` function. It computes quadratic Rényi entropy and
effective dimensionality from the complete eigenspectrum and visualizes the
effective number of frequency-specific body networks. Its visualization uses
the same log2 frequency axis, shaded group SEM, and component palette as the
network landscape.

`FREQNESS_MetricProminence_Mocap` operates on the complete normalized
eigenspectrum returned by network estimation. It reports level-specific and
global metric prominence for every participant. These analysis-ready ratios
are the first fields in its deliberately minimal `METER` output, followed only
by the component, realized anchor, metric levels, and nearest frequencies
needed to interpret them. When no metric levels are requested, all integer
harmonics and reciprocal-integer subharmonics available within the analyzed
frequency range are used. The global measure always covers that complete set,
while explicitly requested levels are also excluded from the nonmetric
baseline. Component 1 is used by default. An omitted anchor is inferred
separately for each participant from the selected component's largest
eigenvalue and produces a warning because this data-driven choice is
exploratory rather than independent of the measured landscape.

## Filter widths

When `fwidth` is empty, `FREQNESS_NetworkEstimation_Mocap` calls
`FREQNESS_ComputeFilterWidths_Mocap` to calculate widths from physical
frequency values rather than the number or density of requested bins. The
default logarithmic mode varies Q smoothly from 7 at the lowest frequency to
3.5 at the highest frequency in each participant's numerical range. Linear
mode uses constant Q = 5. Explicit scalar, shared vector, and participant-
specific matrix widths bypass the automatic schedule.

Historical results can be reproduced without restoring the former automatic
default. Generate the old bin-count-dependent schedule explicitly and pass it
through `fwidth`:

```matlab
legacy_fwidth = FREQNESS_ComputeLegacyFilterWidths_Mocap( ...
    frex(:),'logarithmic');
FREQ = FREQNESS_NetworkEstimation_Mocap(data,frex,srate, ...
    'fwidth',legacy_fwidth);
```

The legacy helper exists only for reproducibility. New analyses should leave
`fwidth=[]` and use the physical schedules.

## Gap handling

`FREQNESS_NetworkEstimation_Mocap` automatically detects NaN gaps within the
analyzed interval and calls `FREQNESS_InterpolateGaps_Mocap`. Internal gaps up
to 50 ms are linearly interpolated by default. Longer cubic-spline
reconstruction is available through `maximum_reconstructed_gap` but must be
enabled explicitly after dataset-specific validation. Boundary and unsupported
gaps stop the analysis. A consolidated warning reports successful
reconstruction.

Reconstructed values are used only to provide continuous input for filtering.
Every affected timepoint remains in the shared `FREQ.bad_segments` vector and
is excluded from broadband and narrowband covariance matrices. Participant-
specific indices and reconstruction masks are retained in
`FREQ.bad_segments_by_participant` and `FREQ.gap_info`. Phase-space RQA honors
the shared mask. The JRQA method of `FREQNESS_TimeCoord_Mocap` explicitly rejects
gappy inputs because that implementation cannot safely exclude samples. When
raw `Patterns.markerData` containing NaNs is supplied for visualization, the
visualizer calls the same interpolation function using the reconstruction
limits retained in `FREQ.gap_info`.

`FREQNESS_Visualizer_Mocap` follows the MEEG visualizer convention of showing
the grand-average network landscape by default and accepting `plot_all=true`
for participant-level landscapes. Its MoCap-specific outputs comprise labelled
XYZ pattern matrices, globally normalized skeletal activation maps, and an
optional synchronized animation of the network backprojection and original
motion. Animation is controlled through `Patterns.animate`; marker colors
remain participant-specific, while the static outputs use the visual language
of the Dance reference study's Figure 2.

The optional name-value argument `'animation_scale'` controls component
displacements (default **1.25**). For example:

```matlab
figures = FREQNESS_Visualizer_Mocap(FREQ,[],Patterns,'animation_scale',1);
```

Animation requires the matched, unmodified `FREQ.evecs`, `FREQ.pats` and
`FREQ.ts`. It divides each complete XYZ pattern `p` by `w'*p` before multiplying
the centred component score, correcting the pattern's covariance gain and
pattern-only sign flip. Scale 1 gives an unamplified component reconstruction;
higher positive values illustrate the same mode with larger displacements.
Linear components do not enforce rigid segment lengths. Shared equal-unit
axes include both movements, and playback follows the decimated sampling rate.
The original movement, score trace, static pattern maps, estimates and all
downstream analyses are unaffected. Static plots still work without `evecs`.
Do not overwrite stored patterns or scores with the animation-normalized values.

## External dependencies

- `filterFGx.m` and the included FREQ-NESS helper
  `FREQNESS_AnalyticSignal.m` are required by
  `FREQNESS_NetworkEstimation_Mocap`. The helper is the toolbox's internal
  FFT-based equivalent of `hilbert.m`, avoiding that external dependency.
- Corrected parameter tuning uses `mutual.m`, `false_nearest.m`, and `pss.m`.
  The obsolete `RPparam.m` has been removed. Toolbox temporal coordination
  does not call the retained third-party `jrqa.m`.
- `dl.m`, `tt.m`, and `entropy.m` from that same subset are required by
  `FREQNESS_RQA_Mocap`, used by phase-space RQA and validated JRQA. They are
  byte-identical to the versions distributed with BROADNESS.

Place third-party functions, together with their upstream licence and
documentation, in `FREQNESS_ExternalFunctions`. FREQ-NESS-owned helpers such
as `FREQNESS_AnalyticSignal.m` belong in `FREQNESS_Functions/Supporting`.
