function [FREQ] = FREQNESS_NetworkEstimation_Mocap(data, frex, srate, varargin)
% ========================================================================
%  FREQUENCY-RESOLVED NETWORK ESTIMATION TOOLBOX - MOCAP version
%
%  As compared to the original version for brain voxel data, the following
%  changes have been implemented in this function:
%  - spatial activation patterns are signed and stay in the scale of the data
%  - narrow-band filter is optimized for low frequencies (< 10 Hz)    
%
% ========================================================================
%
%  This script takes a multivariate dataset (markers × time matrix) 
%  and produces a frequency-resolved bodily-network landscape using GED
%  (narrowband versus broadband covariance) or narrowband covariance PCA.
%
%  The analysis scales to dyads and larger groups. To do so, concatenate
%  the participants of the same dyads and groups along the 3rd dimension of
%  the data matrix (markers × time matrix x participants)
%
% ------------------------------------------------------------------------
%  INPUT ARGUMENTS:
% ------------------------------------------------------------------------
%  - data   : 2D matrix in markers-by-time format.
%             NOTE: the XYZ spatial dimensions are concatenated in the same
%             input datamatrix. The format has to be the following:
%             [X_mrk1;
%              Y_mrk1;
%              Z_mrk1;
%              X_mrk2;
%              Y_mrk2;
%              Z_mrk2;
%              ...]
%             Optionally, this can be a 3D matrix in
%             markers-by-time-by-participants format.
%
%  - frex   : Shared frequency vector or participant-specific
%             [nFrex x nParticipants] frequency matrix.
%
%  - srate  : Sampling rate (Hz).
%
%  The following parameters can be specified using name-value pairs:
%
%  - 'method'          : 'ged' (default) or 'pca'. PCA decomposes the
%                        narrowband covariance without a broadband reference.
%
%  - 'kinematics'      : 'position' (default) leaves input unchanged.
%                        'velocity' differentiates the supplied POSITIONS
%                        as diff(data,1,2)*srate before filtering, without
%                        extra smoothing. N positions yield N-1 velocities
%                        at interval midpoints. Gap reconstruction precedes
%                        differentiation; differences touching excluded
%                        positions are excluded from covariance estimation.
%
%  - 'duration'        : Duration of the recording to analyze (seconds).
%                        Refers to input positions, before differentiation.
%                        Default: full data duration.
%
%  - 'fwidth'          : Full-width at half-maximum (FWHM) of the frequency
%                        filter in Hz. A scalar applies the same width to
%                        every frequency and participant; a vector supplies
%                        one shared width per frequency; a matrix supplies
%                        participant-specific widths. Default: []
%                        (automatic physical widths).
%
%  - 'filter'          : Filter design method. Options:
%                        'logarithmic' (default) varies Q smoothly from 7
%                        to 3.5 over each participant's numerical frequency
%                        range; 'linear' uses constant Q = 5. This option is
%                        used only when 'fwidth' is empty.
%
%  - 'regularisation'  : GED broadband covariance shrinkage. Default: 0.01.
%                        Not used by PCA. Both methods retain the existing
%                        1e-6 diagonal addition to narrowband covariance.
%
%  - 'ncomps'          : Number of components to retain per frequency.
%                        Default: 30.
%
%  - 'bad_segments'    : Vector of sample indices (e.g., 1-based timepoints)
%                        in the INPUT positions to exclude from analysis.
%                        These will be removed from covariance computations.
%
%  - 'bad_markers'     : Physical marker indices (1-based XYZ triples) to
%                        replace with independent Gaussian white noise.
%                        A vector applies to every participant; a cell vector
%                        supplies one vector per participant. Default: [].
%                        Replacement spans the complete filtering input, in
%                        the selected position/velocity domain, before both
%                        covariances. All dimensions are retained. Coordinate
%                        axes identically zero across all input markers remain
%                        zero (e.g., an unmeasured Z axis in 2D trajectories).
%
%  - 'bad_marker_noise_ratio' : Noise SD / median positive active-coordinate
%                        SD across the complete filtering input. Default: 1e-6
%                        (nominal variance ratio 1e-12). Not a GED weight.
%
%  - 'bad_marker_seed' : Local mt19937ar seed, integer 0 to 2^32-1. Default: 0.
%                        Reproducible noise does not change the global RNG.
%
%  - 'interpolate_gaps': Detect and reconstruct NaN gaps before filtering.
%                        Reconstructed samples remain excluded through
%                        bad_segments. Default: true.
%
%  - 'maximum_interpolated_gap' : Maximum gap duration in seconds for
%                                  automatic linear interpolation.
%                                  Default: 0.05.
%
%  - 'maximum_reconstructed_gap': Maximum gap duration in seconds for
%                                  optional cubic-spline reconstruction.
%                                  Default: [] (disabled).
%
% ------------------------------------------------------------------------
%  OUTPUT ARGUMENTS:
% ------------------------------------------------------------------------
%  - FREQ      : Structure containing:
%      - FREQ.evals : Complete normalized eigenspectrum
%                    [nMarkerCoordinates x nFrex x nParticipants]. This
%                    always contains all eigenvalues, independently of
%                    ncomps. Each spectrum sums to 100: GED gives relative
%                    eigenvalue contrasts; PCA gives variance proportions
%                    of the regularized narrowband covariance.
%      - FREQ.evecs : Retained eigenvectors
%                    [nMarkerCoordinates x ncomps x nFrex x nParticipants].
%      - FREQ.pats  : Retained spatial activation patterns, with the same
%                    component dimensions as FREQ.evecs.
%      - FREQ.ts    : Retained component time series
%                    [ncomps x nTime x nFrex x nParticipants].
%      - FREQ.frex  : Analyzed frequencies, as a shared column vector or an
%                    [nFrex x nParticipants] matrix.
%      - FREQ.fwhm  : Filter widths in Hz
%                    [nFrex x nParticipants].
%      - FREQ.bad_segments : Shared excluded sample indices.
%      - FREQ.bad_segments_by_participant : Participant-specific indices.
%      - FREQ.bad_markers, FREQ.bad_markers_by_participant : Replaced physical
%                        marker indices, retaining their original positions.
%      - FREQ.bad_marker_info : Noise policy, domain, seed, target SDs,
%                        replaced coordinates and preserved zero axes.
%      - FREQ.gap_info : Gap-detection and reconstruction provenance.
%                        Masks/indices refer to INPUT positions; for velocity
%                        this is labelled by gap_info.sample_domain. The
%                        FREQ.bad_segments fields index OUTPUT samples.
%      - FREQ.method, FREQ.kinematics : Selected analysis options.
%      - FREQ.input_n_samples : Analyzed input sample count, before conversion.
%      - FREQ.sample_offset : Output timestamp offset from the first input
%                        sample, in seconds (0 or 0.5/srate for velocity).
%                        Output timestamps: sample_offset+(0:nTime-1)/srate.
%                        FREQ.duration remains nTime/srate.
%
% ------------------------------------------------------------------------
%  AUTHORS:
%  Mattia Rosso, Felix Bigand, Leonardo Bonetti
%  mattia.rosso@clin.au.dk
%  felix.bigand@iit.it
%  leonardo.bonetti@clin.au.dk; leonardo.bonetti@psych.ox.ac.uk
%  Center for Music in the Brain, Aarhus University
%  Neuroscience of Perception & Action Lab, Italian Institute of Technology (IIT)
%  Centre for Eudaimonia and Human Flourishing, Linacre College, University of Oxford
%
%  Rome (IT), 11/04/2025
% ========================================================================


% NOTE: credit for the GED implementation goes to Mike X Cohen
% (Cohen, 2022 - 'A tutorial on generalized eigendecomposition for denoising,
% contrast enhancement, and dimension reduction in multichannel electrophysiology')


%% Check mandatory inputs

if nargin < 3
    error('data, frex, and srate are required inputs.');
end

if ~isnumeric(data) || ~isreal(data) || isempty(data) || ...
        ndims(data) > 3 || any(isinf(data(:)))
    error(['data must be a non-empty real numeric array without Inf values in ' ...
        '[marker coordinates x time] or ' ...
        '[marker coordinates x time x participants] format. NaN gaps can ' ...
        'be reconstructed automatically.']);
end

if ~isnumeric(srate) || ~isreal(srate) || ~isscalar(srate) || ...
        ~isfinite(srate) || srate <= 0
    error('srate must be one positive finite scalar.');
end

if ~isnumeric(frex) || ~isreal(frex) || isempty(frex) || ...
        ~ismatrix(frex) || any(~isfinite(frex(:))) || any(frex(:) <= 0)
    error('frex must contain positive finite frequencies.');
end

if any(frex(:) >= srate/2)
    error('All frequencies in frex must be lower than the Nyquist frequency.');
end

%% Handle Optional Arguments

% Define default values
opts = struct('method','ged','kinematics','position', ...
    'duration', [], 'fwidth', [], 'filter', 'logarithmic', ...
    'regularisation', 0.01, 'ncomps', 30, 'bad_segments',[], ...
    'bad_markers',[],'bad_marker_noise_ratio',1e-6,'bad_marker_seed',0, ...
    'interpolate_gaps',true,'maximum_interpolated_gap',0.05, ...
    'maximum_reconstructed_gap',[]);

% Parse name-value pair arguments
opts = parse_name_value_pairs(opts, varargin{:});

% If duration is empty, use full data duration
if isempty(opts.duration)
    opts.duration = size(data, 2) / srate;
end

% Assign values
method         = opts.method;
kinematics     = opts.kinematics;
duration       = opts.duration;
fwidth         = opts.fwidth;
filter         = opts.filter;
regularisation = opts.regularisation;
ncomps         = opts.ncomps;
idx2remove     = opts.bad_segments; % in the current version, these apply to all subjects in the input
interpolate_gaps = opts.interpolate_gaps;

% Validate optional inputs
if ~(ischar(method) && isrow(method) || isstring(method) && isscalar(method)) || ...
        ~any(strcmpi(method,{'ged','pca'}))
    error('method must be either ''ged'' or ''pca''.');
end
if ~(ischar(kinematics) && isrow(kinematics) || ...
        isstring(kinematics) && isscalar(kinematics)) || ...
        ~any(strcmpi(kinematics,{'position','velocity'}))
    error('kinematics must be either ''position'' or ''velocity''.');
end
method = lower(char(method));
kinematics = lower(char(kinematics));

if ~isempty(duration) && (~isnumeric(duration) || ~isreal(duration) || ...
        ~isscalar(duration) || ~isfinite(duration) || duration <= 0)
    error('duration must be one positive finite scalar expressed in seconds.');
end

if ~(ischar(filter) || (isstring(filter) && isscalar(filter))) || ...
        ~(strcmpi(filter,'logarithmic') || strcmpi(filter,'linear'))
    error('filter must be either ''logarithmic'' or ''linear''.');
end

if ~isnumeric(regularisation) || ~isreal(regularisation) || ...
        ~isscalar(regularisation) || ~isfinite(regularisation) || ...
        regularisation < 0 || regularisation >= 1
    error('regularisation must be one finite scalar in the interval [0, 1).');
end

if ~isnumeric(ncomps) || ~isreal(ncomps) || ~isscalar(ncomps) || ...
        ~isfinite(ncomps) || ncomps ~= round(ncomps) || ncomps < 1
    error('ncomps must be one positive integer.');
end


if ncomps > size(data,1)
    error('ncomps cannot exceed the number of marker coordinates.');
end

if ~islogical(interpolate_gaps) || ~isscalar(interpolate_gaps)
    error('interpolate_gaps must be one logical value (true or false).');
end

% Compute necessary parameters
pnts2keep = duration * srate;

if abs(pnts2keep - round(pnts2keep)) > eps(max(1,pnts2keep))
    error('duration multiplied by srate must define an integer number of samples.');
end
pnts2keep = round(pnts2keep);

% Check duration
if pnts2keep > size(data,2)
    error('Requested duration exceeds the length of the data.');
end

if pnts2keep < 2
    error('The requested duration must contain at least two samples.');
end
if strcmp(kinematics,'velocity') && pnts2keep < 3
    error('Velocity estimation requires at least three input position samples.');
end

if ~isempty(idx2remove) && (~isnumeric(idx2remove) || ...
        ~isreal(idx2remove) || ~isvector(idx2remove) || ...
        any(~isfinite(idx2remove)) || ...
        any(idx2remove ~= round(idx2remove)))
    error('bad_segments must contain finite integer sample indices.');
end

supplied_bad_segments = unique(idx2remove(:)');

% Check that the range of the bad segments falls within the requested duration
if any(supplied_bad_segments < 1) || any(supplied_bad_segments > pnts2keep)
    error('One or more indices in bad_segments fall outside the analyzed time range.');
end

% Marker indices address XYZ triples, independently of covariance time indices.
nsubs = size(data,3);
if iscell(opts.bad_markers)
    if ~isvector(opts.bad_markers) || numel(opts.bad_markers) ~= nsubs
        error('FREQNESS:BadMarkers:InvalidIndices', ...
            'bad_markers must supply one index vector per participant.');
    end
    bad_markers_by_participant = opts.bad_markers(:);
else
    bad_markers_by_participant = repmat({opts.bad_markers},nsubs,1);
end
for subi = 1:nsubs
    this_bad = bad_markers_by_participant{subi};
    if ~isnumeric(this_bad) || ~isreal(this_bad) || ...
            (~isempty(this_bad) && ~isvector(this_bad)) || ...
            any(~isfinite(this_bad(:))) || any(this_bad(:) ~= round(this_bad(:)))
        error('FREQNESS:BadMarkers:InvalidIndices', ...
            'bad_markers must contain finite integer physical marker indices.');
    end
    if ~isempty(this_bad) && mod(size(data,1),3) ~= 0
        error('FREQNESS:BadMarkers:InvalidCoordinates', ...
            'bad_markers requires XYZ triples: the coordinate count must be divisible by three.');
    end
    this_bad = unique(double(this_bad(:)'));
    if any(this_bad < 1) || any(this_bad > size(data,1)/3)
        error('FREQNESS:BadMarkers:InvalidIndices', ...
            'bad_markers indices must lie between 1 and the number of physical markers.');
    end
    if ~isempty(this_bad) && numel(this_bad) == size(data,1)/3
        error('FREQNESS:BadMarkers:AllMarkersExcluded', ...
            'At least one active marker is required for the noise reference scale.');
    end
    bad_markers_by_participant{subi} = this_bad;
end
if ~isnumeric(opts.bad_marker_noise_ratio) || ~isreal(opts.bad_marker_noise_ratio) || ...
        ~isscalar(opts.bad_marker_noise_ratio) || ~isfinite(opts.bad_marker_noise_ratio) || ...
        opts.bad_marker_noise_ratio <= 0
    error('FREQNESS:BadMarkers:InvalidNoiseRatio', ...
        'bad_marker_noise_ratio must be one positive finite SD ratio.');
end
if ~isnumeric(opts.bad_marker_seed) || ~isreal(opts.bad_marker_seed) || ...
        ~isscalar(opts.bad_marker_seed) || ~isfinite(opts.bad_marker_seed) || ...
        opts.bad_marker_seed < 0 || opts.bad_marker_seed > 2^32-1 || ...
        opts.bad_marker_seed ~= round(opts.bad_marker_seed)
    error('FREQNESS:BadMarkers:InvalidSeed', ...
        'bad_marker_seed must be one integer from 0 to 2^32-1.');
end
bad_marker_flag = any(~cellfun(@isempty,bad_markers_by_participant));
bad_marker_info = struct('version',1,'policy','independent_white_noise', ...
    'applied_flag',bad_marker_flag,'noise_sd_ratio',double(opts.bad_marker_noise_ratio), ...
    'seed',double(opts.bad_marker_seed),'generator','mt19937ar','domain',kinematics, ...
    'scope','complete_filtering_input', ...
    'reference_rule','median_positive_active_coordinate_full_input_sd', ...
    'reference_sd',nan(nsubs,1),'noise_sd',zeros(nsubs,1), ...
    'replacement_coordinates',{cell(nsubs,1)}, ...
    'preserved_zero_coordinates',{cell(nsubs,1)}, ...
    'preserved_zero_axes',false(3,nsubs),'ignored_input_nan_count',zeros(nsubs,1));

% Reconstruct NaN gaps once within the analyzed interval. The reconstructed
% values keep filtering continuous, while all detected samples remain in the
% shared exclusion mask used by both covariance matrices.
analysis_data = data(:,1:pnts2keep,:);
if bad_marker_flag
    % Neutralize excluded traces before gap detection; their NaNs must not
    % remove valid active-marker samples. Noise is inserted after kinematics.
    analysis_data = double(analysis_data);
    for subi = 1:nsubs
        this_bad = bad_markers_by_participant{subi};
        if isempty(this_bad); continue; end
        idx_bad = reshape(3*this_bad + (-2:0)',1,[]); % [XYZ x bad markers].
        for axi = 1:3
            bad_marker_info.preserved_zero_axes(axi,subi) = ...
                all(analysis_data(axi:3:end,:,subi) == 0,'all');
        end
        mask_zero = bad_marker_info.preserved_zero_axes(mod(idx_bad-1,3)+1,subi);
        bad_marker_info.replacement_coordinates{subi} = idx_bad(~mask_zero);
        bad_marker_info.preserved_zero_coordinates{subi} = idx_bad(mask_zero);
        bad_marker_info.ignored_input_nan_count(subi) = ...
            nnz(isnan(analysis_data(idx_bad,:,subi)));
        analysis_data(idx_bad,:,subi) = 0;
    end
end
if ~interpolate_gaps && any(isnan(analysis_data),'all')
    error(['data contains NaN gaps while interpolate_gaps is false. Enable ' ...
        'automatic interpolation or preprocess the gaps before estimation.']);
end
[analysis_data,detected_bad_segments,gap_info] = ...
    FREQNESS_InterpolateGaps_Mocap(analysis_data,srate, ...
    'maximum_interpolated_gap',opts.maximum_interpolated_gap, ...
    'maximum_reconstructed_gap',opts.maximum_reconstructed_gap);
idx2remove = unique([supplied_bad_segments detected_bad_segments]);
nsubs = size(analysis_data,3);
gap_info.detected_bad_segments = detected_bad_segments;
gap_info.supplied_bad_segments = supplied_bad_segments;
gap_info.has_detected_gaps = gap_info.has_gaps;
gap_info.detected_affected_timepoint_count = gap_info.affected_timepoint_count;
gap_info.bad_segments = idx2remove;
gap_info.has_gaps = ~isempty(idx2remove);
gap_info.affected_timepoint_count = numel(idx2remove);
for subi = 1:nsubs
    gap_info.bad_segments_by_participant{subi} = unique( ...
        [gap_info.bad_segments_by_participant{subi} supplied_bad_segments]);
end

% Keep input-position QC intact; remap exclusions to the output time axis.
input_n_samples = pnts2keep;
sample_offset = 0;
bad_segments_by_participant = gap_info.bad_segments_by_participant;
if strcmp(kinematics,'velocity')
    analysis_data = diff(analysis_data,1,2)*srate;
    pnts2keep = pnts2keep-1;
    sample_offset = 0.5/srate;
    idx2remove = unique([idx2remove idx2remove-1]);
    idx2remove = idx2remove(idx2remove>=1 & idx2remove<=pnts2keep);
    for subi = 1:nsubs
        this_bad = bad_segments_by_participant{subi};
        this_bad = unique([this_bad this_bad-1]);
        bad_segments_by_participant{subi} = ...
            this_bad(this_bad>=1 & this_bad<=pnts2keep);
    end
    gap_info.sample_domain = 'input_position';
end

% Define good indexes to keep for computing the covariance matrices
idx2cov = setdiff(1:pnts2keep,idx2remove);
if numel(idx2cov) < 2
    error('Fewer than two samples remain for covariance estimation.');
end

% Use one full-length independent draw per excluded coordinate. The same
% replacement enters R, every narrowband S, and the broadband projections.
% A local stream leaves the caller's global random state unchanged.
if bad_marker_flag
    noise_stream = RandStream('mt19937ar','Seed',double(opts.bad_marker_seed));
    for subi = 1:nsubs
        this_bad = bad_markers_by_participant{subi};
        if isempty(this_bad); continue; end
        idx_bad = reshape(3*this_bad + (-2:0)',1,[]);
        idx_active = setdiff(1:size(analysis_data,1),idx_bad);
        active_sd = std(analysis_data(idx_active,:,subi),0,2);
        if any(~isfinite(active_sd)) || ~any(active_sd > 0)
            error('FREQNESS:BadMarkers:NoReferenceVariance', ...
                'Participant %d needs positive finite active-coordinate SD for noise scaling.',subi);
        end
        reference_sd = median(active_sd(active_sd > 0));
        noise_sd = double(opts.bad_marker_noise_ratio)*reference_sd;
        if ~isfinite(noise_sd) || noise_sd <= 0
            error('FREQNESS:BadMarkers:InvalidNoiseScale', ...
                'Participant %d has an underflowed or non-finite replacement noise SD.',subi);
        end
        idx_replace = bad_marker_info.replacement_coordinates{subi};
        analysis_data(idx_replace,:,subi) = ...
            noise_sd*randn(noise_stream,numel(idx_replace),pnts2keep);
        bad_marker_info.reference_sd(subi) = reference_sd;
        bad_marker_info.noise_sd(subi) = noise_sd;
    end
end

% Normalize shared or participant-specific frequency input
if isvector(frex)
    frex = sort(frex(:),'ascend');
    nfrex = numel(frex);
    frex_by_participant = repmat(frex,1,nsubs);
    shared_frequencies = true;
elseif ismatrix(frex) && size(frex,2) == nsubs
    frex = sort(frex,1,'ascend');
    nfrex = size(frex,1);
    frex_by_participant = frex;
    shared_frequencies = false;
else
    error(['frex must be a shared vector or an ' ...
        '[nFrex x nParticipants] matrix.']);
end

% Compute automatic physical-frequency widths when none are supplied.
if isempty(fwidth)
    fwidth_all = FREQNESS_ComputeFilterWidths_Mocap( ...
        frex_by_participant,filter);
elseif isnumeric(fwidth) && isreal(fwidth) && isscalar(fwidth) && ...
        isfinite(fwidth) && fwidth > 0
    fwidth_all = repmat(fwidth,nfrex,nsubs);
elseif isnumeric(fwidth) && isreal(fwidth) && isvector(fwidth) && ...
        numel(fwidth) == nfrex && all(isfinite(fwidth(:))) && ...
        all(fwidth(:) > 0)
    fwidth_all = repmat(fwidth(:),1,nsubs);
elseif isnumeric(fwidth) && isreal(fwidth) && ...
        isequal(size(fwidth),[nfrex nsubs]) && ...
        all(isfinite(fwidth(:))) && all(fwidth(:) > 0)
    fwidth_all = fwidth;
else
    error(['fwidth must be empty, a positive scalar, a shared nFrex ' ...
        'vector, or an [nFrex x nParticipants] matrix.']);
end

if ~isnumeric(fwidth_all) || ~isreal(fwidth_all) || ...
        any(~isfinite(fwidth_all(:))) || any(fwidth_all(:) <= 0)
    error('fwidth must contain positive finite values.');
end

%% Frequency-resolved decomposition (GED or PCA)

fprintf('\nFREQNESS Network Estimation: estimating frequency-resolved networks for %d participants.\n', nsubs);

% Initialize output structure
FREQ = [];

% Initialize network outputs (complete spectrum, retained components)
GEDevals = zeros(size(data,1), nfrex, nsubs);
[GEDevecs, GEDpats] = deal(zeros(size(data,1), ncomps, nfrex, nsubs));
GEDts = zeros(ncomps, pnts2keep, nfrex, nsubs);

% Loop over participants (also works with one single participant)
for subi = 1:nsubs
    disp(['FREQNESS Network Estimation: participant #' num2str(subi)]);

    % Assign broadband marker data
    broadData = analysis_data(:,:,subi);

    % Remove bad segments, if any bad segments is provided as input
    if ~isempty(idx2remove)
        pct_removed = 100 * length(idx2remove) / pnts2keep;
        disp(['Removing ' num2str(length(idx2remove)) ' bad timepoints ' ...
            '(' num2str(pct_removed) '% of the input data).']);
    end

    % Only GED needs a regularised broadband reference covariance.
    if strcmp(method,'ged')
        covR = cov(broadData(:,idx2cov)');
        evalsR = eig(covR);
        covR = (1-regularisation)*covR + ...
            regularisation * mean(evalsR) * eye(size(covR));
    end

    % Perform frequency-resolved network separation
    for frexi = 1:nfrex % loop over input frequencies
        disp(['Estimating network at ' ...
            num2str(frex_by_participant(frexi,subi)) ' Hz'])

        % Filter data
        narrowData = filterFGx(broadData,srate, ...
            frex_by_participant(frexi,subi),fwidth_all(frexi,subi),0); % turn the last argument to 1 to visualize the filter

        % Compute narrowband covariance matrix
        covS = cov(narrowData(:,idx2cov)');

        % Regularisation (to bring the covariance matrix to full rank)
        covS = covS  + 1e-6*eye(size(covS)); % regularise the S covariance matrix by adding a small perturbation/noise

        % Eigendecomposition
        if strcmp(method,'ged')
            [evecs,evals] = eig(covS ,covR);
        else
            [evecs,evals] = eig(covS);
        end
        [evals,sidx]  = sort( diag(evals),'descend' ); % the first output returns sorted evals extracted from diagonal
        evecs = evecs(:,sidx);          % sort eigenvectors
        if ~isfinite(sum(evals)) || abs(sum(evals)) < realmin
            if strcmp(method,'ged')
                error('Generalized eigenvalues cannot be normalized because their sum is zero or non-finite.');
            end
            error('PCA eigenvalues cannot be normalized because their sum is zero or non-finite.');
        end
        evals = evals.*100./sum(evals); % relative eigenvalue contribution (%)
        % Assign temporary variables to output
        GEDevecs(:,:,frexi,subi) = evecs(:,1:ncomps);
        GEDevals(:,frexi,subi) = evals;

        % Networks' spatial activation patterns and time series
        for compi = 1:ncomps

            % Compute spatial activation patterns and flip sign
            GEDpats(:,compi,frexi,subi) = covS * GEDevecs(:,compi,frexi,subi); % get component
            [~,idxmax] = max(abs(GEDpats(:,compi,frexi,subi)));     % find max magnitude
            GEDpats(:,compi,frexi,subi)  = GEDpats(:,compi,frexi,subi) * sign(GEDpats(idxmax,compi,frexi,subi)); % possible sign flip

            % NOTE: the following has been commented out from previous version
            % for MEG. Consider it makes sense NOT to normalize 0-1 for
            % back-projecting and visualizing motion, in order to stay in the
            % scale of the data. However, it might make sense to use this when
            % starting to work at the group level
            % Take the absolute value and normalize 0-to-1 (this is necessary due to sign ambiguity from source reconstruction)
            % GEDpats(:,compi,frexi) = abs( GEDpats(:,compi,frexi) / max(GEDpats(:,compi,frexi)) );

            % Compute the network's activation time series
            GEDts(compi,:,frexi,subi) = GEDevecs(:,compi,frexi,subi)' * broadData;

        end

    end

end

% Assign outputs to structure
FREQ.evals = GEDevals;    % complete normalized eigenspectrum
FREQ.evecs = GEDevecs;    % eigenvectors
FREQ.pats  = GEDpats;     % spatial activation patterns
FREQ.ts    = GEDts;       % time series
if shared_frequencies
    FREQ.frex = frex;     % analyzed frequencies shared by all participants
else
    FREQ.frex = frex_by_participant; % participant-specific analyzed frequencies
end
FREQ.fwhm = fwidth_all;                  % corresponding filter widths
FREQ.srate = srate;                      % sampling rate for secondary functions
FREQ.duration = pnts2keep/srate;        % analyzed duration in seconds
FREQ.bad_segments = idx2remove;         % excluded sample indices
FREQ.bad_segments_by_participant = ...
    bad_segments_by_participant;       % output-sample exclusions per participant
FREQ.bad_markers = bad_markers_by_participant{1};
if iscell(opts.bad_markers); FREQ.bad_markers = bad_markers_by_participant; end
FREQ.bad_markers_by_participant = bad_markers_by_participant;
FREQ.bad_marker_info = bad_marker_info;
FREQ.gap_info = gap_info;               % gap reconstruction and QC provenance
FREQ.regularisation = regularisation;   % requested broadband shrinkage (GED only)
FREQ.method = method;
FREQ.kinematics = kinematics;
FREQ.input_n_samples = input_n_samples;
FREQ.sample_offset = sample_offset;


end



%% Helper Function: Parse Name-Value Pairs
function opts = parse_name_value_pairs(opts, varargin)
    if mod(length(varargin), 2) ~= 0
        error('Arguments must be given as name-value pairs.');
    end
    for i = 1:2:length(varargin)
        name = lower(varargin{i});
        if isfield(opts, name)
            opts.(name) = varargin{i+1};
        else
            error(['Unrecognized argument: ', name]);
        end
    end
end

%%
