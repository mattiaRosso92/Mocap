% Estimate empirical tempo for WAV segments with an explicit score_section
% manifest key, using Peter Keller's annotated BPM to constrain MIR. The old
% letter segments are not mapped by their index/label. Global bounds remain
% available explicitly for historical comparisons. No audio is resegmented.
% Accepted beat frequencies can be consumed by the motion pipeline; review
% candidates remain available but are never exported as approved beat rates.
% Optional orchestra_tempo_overrides struct overrides named CFG settings for
% a reduced run or test without editing this script. Unknown fields error.
% Execution defaults OFF. This stage exports candidates for manual beat-level
% review; it never accepts a tempo automatically or changes motion data.


%% BLOCK 0 - SETTINGS, PINNED DEPENDENCY, AND OUTPUT CONTRACT

tempo_script_file = mfilename('fullpath');
tempo_study_path = fileparts(tempo_script_file);
CFG = struct;
CFG.data_path = fullfile(tempo_study_path,'concertproject_kiersten_v2','data', ...
    'segment-piece-data-fixed-despiked');
CFG.annotations_file = fullfile(tempo_study_path,'concertproject_kiersten_v2','annotations', ...
    'tidy_subgroups.csv');
CFG.mir_commit = '71d6265151ec4f6bd24773e1412193c4ab9ef972';
CFG.mir_path = fullfile(tempo_study_path,'FREQNESS_Output','_Dependencies', ...
    ['mirtoolbox-' CFG.mir_commit],'MIRToolbox');
CFG.output_path = fullfile(tempo_study_path,'FREQNESS_Output','V2', ...
    '04_Tempo_ScoreSections');
CFG.pieces = ["carmen" "giant" "juliet" "siviglia" "strings"];
CFG.recordings = strings(0,1);
CFG.segment_labels = strings(0,1);
CFG.run_flag = false;
CFG.overwrite_flag = false;
CFG.enable_automatic_acceptance_flag = false; % True requires a later reviewed acceptance workflow.

% These are audio-analysis settings, not changes to the supplied motion.
% Mean stereo channels, then antialias-resample to limit MIR memory use.
CFG.analysis_srate = 11025;
CFG.edge_exclusion_seconds = .05; % Per WAV edge; 0 restores the full interval.
CFG.frame_seconds = 8;
CFG.hop_seconds = 1;
CFG.bounds_policy = 'score_section'; % 'global' reproduces the broad search.
CFG.annotation_relative_tolerance = .15; % Fraction of the annotated BPM.
% PK (2026-12-03): Rossini Concert 2 was deliberately slower. His tables
% describe Concert 1. This initial wider range needs musical beat review;
% it is not a measured Concert-2 tempo. Set [] to disable the exception.
CFG.recording_tempo_overrides = struct('piece',"siviglia", ...
    'recording',"sivigliafullconcert-2_swapfixed_intervalfixed", ...
    'relative_tolerance',.25,'condition',"deliberately_slower", ...
    'source',"PK email 2026-12-03 19:20; initial tolerance chosen for analysis");
CFG.bounds_bpm = [40 300]; % Used only with bounds_policy='global'.
CFG.ncandidates = 3;
CFG.peak_contrast = .1;

% Conservative, explicit screening rules; these are not confidence levels.
% These screen descriptive candidates; passing is not beat-level acceptance.
% Windows are complete waveform excerpts; MIR Frame and Track are not used.
CFG.min_audio_seconds = 4;
CFG.min_valid_frames = 3;
CFG.min_valid_fraction = .8;
CFG.max_relative_mad = .1;
CFG.max_relative_range = .25;
CFG.octave_relative_tolerance = .08;
CFG.competing_peak_ratio = .8;
CFG.max_octave_ambiguity_fraction = .2;
CFG.boundary_fraction = .03;
CFG.min_rms = 1e-5;

if exist('orchestra_tempo_overrides','var')
    override_names = fieldnames(orchestra_tempo_overrides);
    assert(all(ismember(override_names,fieldnames(CFG))), ...
        'OrchestraTempo:UnknownSetting','Unknown orchestra tempo setting.');
    for settingi = 1:numel(override_names)
        CFG.(override_names{settingi}) = ...
            orchestra_tempo_overrides.(override_names{settingi});
    end
end
validateattributes(CFG.bounds_bpm,{'numeric'}, ...
    {'real','finite','row','numel',2,'positive','increasing'});
CFG.bounds_policy = validatestring(CFG.bounds_policy,{'score_section','global'});
validateattributes(CFG.annotation_relative_tolerance,{'numeric'}, ...
    {'scalar','real','finite','positive','<',1});
score_prior_flag = strcmp(CFG.bounds_policy,'score_section');
if ~isempty(CFG.recording_tempo_overrides)
    assert(isstruct(CFG.recording_tempo_overrides) && all(isfield( ...
        CFG.recording_tempo_overrides,{'piece','recording','relative_tolerance','condition','source'})), ...
        'OrchestraTempo:InvalidRecordingOverride','Recording tempo overrides lack required fields.');
    override_keys = strings(numel(CFG.recording_tempo_overrides),1);
    for overridei = 1:numel(CFG.recording_tempo_overrides)
        this_override = CFG.recording_tempo_overrides(overridei);
        for field = {'piece','recording','condition','source'}
            value = string(this_override.(field{1}));
            assert(isscalar(value) && ~ismissing(value) && strlength(value)>0, ...
                'OrchestraTempo:InvalidRecordingOverride','Override text fields must be nonempty scalars.');
        end
        validateattributes(this_override.relative_tolerance,{'numeric'}, ...
            {'scalar','real','finite','positive','<',1});
        override_keys(overridei) = lower(string(this_override.piece))+"|"+string(this_override.recording);
    end
    assert(numel(unique(override_keys))==numel(override_keys), ...
        'OrchestraTempo:InvalidRecordingOverride','Duplicate piece/recording tempo overrides.');
end
validateattributes(CFG.analysis_srate,{'numeric'}, ...
    {'scalar','integer','positive'});
validateattributes(CFG.edge_exclusion_seconds,{'numeric'}, ...
    {'scalar','real','finite','nonnegative'},mfilename,'edge_exclusion_seconds');
edge_exclusion_samples = ceil(CFG.edge_exclusion_seconds*CFG.analysis_srate);
validateattributes(edge_exclusion_samples,{'numeric'}, ...
    {'scalar','finite','integer','nonnegative','<=',flintmax});
validateattributes(CFG.frame_seconds,{'numeric'}, ...
    {'scalar','real','finite','positive'});
validateattributes(CFG.hop_seconds,{'numeric'}, ...
    {'scalar','real','finite','positive','<=',CFG.frame_seconds});
validateattributes(CFG.ncandidates,{'numeric'},{'scalar','integer','>=',2});
validateattributes(CFG.min_valid_frames,{'numeric'},{'scalar','integer','positive'});
fraction_settings = {'min_valid_fraction','max_relative_mad','max_relative_range', ...
    'octave_relative_tolerance','competing_peak_ratio', ...
    'max_octave_ambiguity_fraction','boundary_fraction'};
for settingi = 1:numel(fraction_settings)
    validateattributes(CFG.(fraction_settings{settingi}),{'numeric'}, ...
        {'scalar','real','finite','>=',0,'<=',1});
end
positive_settings = {'min_audio_seconds','min_rms','peak_contrast'};
for settingi = 1:numel(positive_settings)
    validateattributes(CFG.(positive_settings{settingi}),{'numeric'}, ...
        {'scalar','real','finite','positive'});
end
validateattributes(CFG.run_flag,{'logical'},{'scalar'});
validateattributes(CFG.overwrite_flag,{'logical'},{'scalar'});
validateattributes(CFG.enable_automatic_acceptance_flag,{'logical'},{'scalar'});
assert(~CFG.enable_automatic_acceptance_flag, ...
    'OrchestraTempo:ManualReviewRequired', ...
    ['Automatic acceptance is disabled for this candidate workflow. ' ...
     'A subsequent acceptance step must record a manual musical beat-level review.']);
assert(CFG.ncandidates <= 3,'OrchestraTempo:CandidateCount', ...
    'This workflow retains at most three MIR candidates per analysis window.');
assert(strcmp(CFG.mir_commit,'71d6265151ec4f6bd24773e1412193c4ab9ef972'), ...
    'OrchestraTempo:UnverifiedMIRRevision','This stage requires the audited MIR revision.');
assert(isfile(fullfile(CFG.mir_path,'mirtempo.m')), ...
    'OrchestraTempo:MissingMIR','Pinned MIRtoolbox is missing: %s',CFG.mir_path);
provenance_file = fullfile(fileparts(CFG.mir_path),'source_provenance.json');
assert(isfile(provenance_file),'OrchestraTempo:MissingMIRProvenance', ...
    'The pinned MIR dependency needs its source_provenance.json.');
mir_provenance = jsondecode(fileread(provenance_file));
assert(strcmp(mir_provenance.commit,CFG.mir_commit), ...
    'OrchestraTempo:MIRProvenanceMismatch','MIR revision does not match provenance.');
assert(isfield(mir_provenance,'file_records'), ...
    'OrchestraTempo:MissingMIRProvenance','MIR provenance needs source-file hashes.');
for sourcei = 1:numel(mir_provenance.file_records)
    expected_source = mir_provenance.file_records(sourcei);
    source_path = fullfile(fileparts(CFG.mir_path),expected_source.path);
    assert(isfile(source_path) && ...
        strcmp(orchestra_tempo_sha256(source_path),expected_source.sha256), ...
        'OrchestraTempo:ModifiedMIRSource','Pinned MIR source differs: %s',source_path);
end
addpath(CFG.mir_path)
assert(strcmp(which('mirtempo'),fullfile(CFG.mir_path,'mirtempo.m')), ...
    'OrchestraTempo:UnexpectedMIR','mirtempo resolves outside the pinned dependency.');
mirtempo_sha256 = orchestra_tempo_sha256(fullfile(CFG.mir_path,'mirtempo.m'));
script_sha256 = orchestra_tempo_sha256([tempo_script_file '.m']);

%% BLOCK 1 - RECORDING/SEGMENT INVENTORY AND EXPLICIT SCORE TEMPO PRIORS

assert(isfolder(CFG.data_path),'OrchestraTempo:MissingData', ...
    'Existing WAV-segment directory is missing: %s',CFG.data_path);
manifest_files = dir(fullfile(CFG.data_path,'*','*','segments_manifest.csv'));
assert(~isempty(manifest_files),'OrchestraTempo:MissingManifest', ...
    'No segment manifests found below %s.',CFG.data_path);
manifest_paths = sort(string(fullfile({manifest_files.folder},{manifest_files.name})));

% A section tempo is a prior at the score's beat unit, not a measured rate
% for every rehearsal. Never infer the score section from a letter or index.
score_piece_names = ["Bizet" "Saeverud" "Tchaikovsky" "Rossini" "Barber"];
audio_piece_names = ["carmen" "giant" "juliet" "siviglia" "strings"];
score_ranges = nan(5,2);
annotations_sha256 = "";
assert(~score_prior_flag || isfile(CFG.annotations_file), ...
    'OrchestraTempo:MissingAnnotations','Score-constrained estimation needs %s.',CFG.annotations_file);
if isfile(CFG.annotations_file)
    score_table = readtable(CFG.annotations_file,'TextType','string');
    assert(all(ismember({'Piece','TempoBPM'},score_table.Properties.VariableNames)), ...
        'OrchestraTempo:InvalidAnnotations','Score context needs Piece and TempoBPM.');
    for piecei = 1:numel(score_piece_names)
        score_bpms = score_table.TempoBPM(score_table.Piece == score_piece_names(piecei));
        score_bpms = score_bpms(isfinite(score_bpms) & score_bpms > 0);
        if ~isempty(score_bpms)
            score_ranges(piecei,:) = [min(score_bpms),max(score_bpms)];
        end
    end
    annotations_sha256 = string(orchestra_tempo_sha256(CFG.annotations_file));
    if score_prior_flag
        assert(ismember('SectionNr',score_table.Properties.VariableNames), ...
            'OrchestraTempo:InvalidAnnotations','Score priors need Piece, SectionNr and TempoBPM.');
        validateattributes(score_table.SectionNr,{'numeric'}, ...
            {'vector','real','finite','integer','positive'});
        validateattributes(score_table.TempoBPM,{'numeric'}, ...
            {'vector','real','finite','positive'});
        % Subgroup rows repeat each section; inconsistent repeats are errors.
        section_priors = unique(score_table(:,{'Piece','SectionNr','TempoBPM'}));
        assert(height(unique(section_priors(:,{'Piece','SectionNr'}))) == height(section_priors), ...
            'OrchestraTempo:ConflictingAnnotations', ...
            'Each Piece/SectionNr must have exactly one annotated TempoBPM.');
    end
end

% Priors affect estimation and therefore the cache; selection/path changes do not.
tempo_settings = rmfield(CFG,{'data_path','annotations_file','mir_path', ...
    'output_path','pieces','recordings','segment_labels','run_flag','overwrite_flag'});
tempo_settings.contract_version = 4;
tempo_settings.window_policy = "complete_waveform_windows_no_padding_or_tracking";
tempo_settings.edge_policy = "exclude_resampled_WAV_edges_keep_original_time_reference";
tempo_settings.mirtempo_sha256 = mirtempo_sha256;
tempo_settings.script_sha256 = script_sha256;
score_prior_policy = "piece_context_only_not_applied_to_old_segments";
if score_prior_flag
    tempo_settings.annotations_sha256 = annotations_sha256;
    score_prior_policy = "explicit_score_section_relative_bpm_bounds";
end
signature_engine = java.security.MessageDigest.getInstance('SHA-256');
signature_engine.update(unicode2native(jsonencode(tempo_settings),'UTF-8'));
signature_bytes = typecast(signature_engine.digest(),'uint8');
tempo_signature = lower(reshape(dec2hex(signature_bytes,2)',1,[]));
tempo_results_path = fullfile(CFG.output_path, ...
    ['mirtempo_' CFG.mir_commit(1:12) '_' tempo_signature(1:12)]);

empty_tempo = struct('piece',"",'recording',"",'segment_index',NaN, ...
    'segment_label',"",'audio_file',"",'audio_sha256',"", ...
    'manifest_file',"",'manifest_sha256',"",'source_csv',"", ...
    'manifest_start_s',NaN,'manifest_end_s',NaN, ...
    'source_audio_srate',NaN,'audio_duration_s',NaN,'audio_channels',NaN, ...
    'analysis_srate',CFG.analysis_srate,'analysis_npnts',0, ...
    'analysis_duration_s',NaN, ...
    'edge_exclusion_seconds',CFG.edge_exclusion_seconds, ...
    'edge_exclusion_samples',edge_exclusion_samples, ...
    'usable_start_sample',NaN,'usable_end_sample_exclusive',NaN, ...
    'usable_start_s',NaN,'usable_end_s',NaN, ...
    'usable_npnts',0,'usable_duration_s',NaN,'usable_rms',NaN, ...
    'window_samples',round(CFG.frame_seconds*CFG.analysis_srate), ...
    'hop_samples',round(CFG.hop_seconds*CFG.analysis_srate), ...
    'score_prior_bpm_range',[NaN NaN], ...
    'score_prior_policy',score_prior_policy,'score_section',NaN, ...
    'score_annotation_bpm',NaN,'score_prior_status',"not_applied", ...
    'annotation_relative_tolerance',CFG.annotation_relative_tolerance, ...
    'recording_tempo_condition',"standard_prior",'recording_tempo_override_source',"", ...
    'bounds_bpm',CFG.bounds_bpm,'tempo_bpm_candidate',NaN, ...
    'beat_hz_candidate',NaN,'tempo_bpm',NaN,'beat_hz',NaN, ...
    'eligible_flag',false,'status',"not_selected",'review_reasons',strings(0,1), ...
    'manual_review_required_flag',true,'screening_pass_flag',false, ...
    'whole_candidate_bpm',nan(CFG.ncandidates,1), ...
    'whole_candidate_strength',nan(CFG.ncandidates,1),'whole_primary_bpm',NaN, ...
    'whole_analysis_status',"not_run",'whole_octave_ambiguity_flag',false, ...
    'whole_multiple_level_ambiguity_flag',false,'whole_competing_peak_flag',false, ...
    'whole_window_relative_difference',NaN, ...
    'window_start_sample',zeros(1,0),'window_end_sample_exclusive',zeros(1,0), ...
    'window_start_s',zeros(1,0),'window_end_s',zeros(1,0), ...
    'frame_times_s',zeros(1,0),'frame_bpm',zeros(1,0),'window_rms',zeros(1,0), ...
    'window_status',strings(1,0),'candidate_bpm',zeros(CFG.ncandidates,0), ...
    'candidate_strength',zeros(CFG.ncandidates,0),'primary_median_bpm',NaN, ...
    'valid_fraction',NaN,'relative_mad',NaN,'relative_range',NaN, ...
    'candidate_diagnostics_fraction',NaN,'octave_ambiguity_fraction',NaN, ...
    'multiple_level_ambiguity_fraction',NaN,'competing_peak_fraction',NaN, ...
    'window_octave_ambiguity_flag',false(1,0), ...
    'window_multiple_level_ambiguity_flag',false(1,0), ...
    'window_competing_peak_flag',false(1,0), ...
    'nvalid_frames',0,'nframes',0,'audio_rms',NaN, ...
    'method',"mirtempo_spectralflux_autocor_explicit_windows_untracked", ...
    'representative_rule',"window_primary_median_only_if_stable_and_unambiguous_manual_review_still_required", ...
    'window_time_reference',"resampled_waveform_half_open_intervals_relative_to_WAV_start", ...
    'mir_commit',string(CFG.mir_commit),'mirtempo_sha256',string(mirtempo_sha256), ...
    'settings_signature',string(tempo_signature),'cache_file',"", ...
    'elapsed_seconds',NaN,'mir_messages',"");
TEMPO = repmat(empty_tempo,0,1);
for manifesti = 1:numel(manifest_paths)
    manifest_file = char(manifest_paths(manifesti));
    manifest_sha256 = string(orchestra_tempo_sha256(manifest_file));
    this_folder = fileparts(manifest_file);
    [piece_folder,this_recording] = fileparts(this_folder);
    [~,this_piece] = fileparts(piece_folder);
    this_piece = lower(string(this_piece));
    import_options = detectImportOptions(manifest_file,'VariableNamingRule','preserve');
    import_options = setvartype(import_options,{'label','audio_file'},'string');
    manifest = readtable(manifest_file,import_options);
    manifest = sortrows(manifest,'index');
    if score_prior_flag && ismember('score_section',manifest.Properties.VariableNames)
        validateattributes(manifest.score_section,{'numeric'}, ...
            {'vector','real','numel',height(manifest)});
        mask_mapped = ~isnan(manifest.score_section);
        assert(all(isfinite(manifest.score_section(mask_mapped)) & ...
            manifest.score_section(mask_mapped) > 0 & ...
            manifest.score_section(mask_mapped) == fix(manifest.score_section(mask_mapped))), ...
            'OrchestraTempo:InvalidSectionMapping', ...
            'score_section must contain positive integer PK section IDs or missing values: %s.',manifest_file);
    end
    validateattributes(manifest.index,{'numeric'}, ...
        {'vector','real','finite','integer','positive'});
    assert(numel(unique(manifest.index)) == height(manifest), ...
        'OrchestraTempo:DuplicateSegmentIndex','Duplicate segment indices in %s.',manifest_file);
    for segmenti = 1:height(manifest)
        this_tempo = empty_tempo;
        this_tempo.piece = this_piece;
        this_tempo.recording = string(this_recording);
        this_tempo.segment_index = manifest.index(segmenti);
        this_tempo.segment_label = manifest.label(segmenti);
        [audio_parent,~,audio_ext] = fileparts(manifest.audio_file(segmenti));
        assert(strlength(audio_parent) == 0 && strcmpi(audio_ext,'.wav') && ...
            ~ismissing(this_tempo.segment_label), ...
            'OrchestraTempo:InvalidManifest','Expected local WAV names and nonmissing labels: %s',manifest_file);
        this_tempo.audio_file = string(fullfile(this_folder,manifest.audio_file(segmenti)));
        this_tempo.manifest_file = string(manifest_file);
        this_tempo.manifest_sha256 = manifest_sha256;
        if ismember('file',manifest.Properties.VariableNames)
            this_tempo.source_csv = string(fullfile(this_folder,string(manifest.file(segmenti))));
        end
        if ismember('audio_start_s',manifest.Properties.VariableNames)
            this_tempo.manifest_start_s = manifest.audio_start_s(segmenti);
            this_tempo.manifest_end_s = manifest.audio_end_s(segmenti);
        elseif ismember('eaf_start_ms',manifest.Properties.VariableNames)
            this_tempo.manifest_start_s = manifest.eaf_start_ms(segmenti)/1000;
            this_tempo.manifest_end_s = manifest.eaf_end_ms(segmenti)/1000;
        end
        idx_piece = find(audio_piece_names == this_piece,1);
        if ~isempty(idx_piece)
            this_tempo.score_prior_bpm_range = score_ranges(idx_piece,:);
        end
        if score_prior_flag
            for overridei = 1:numel(CFG.recording_tempo_overrides)
                this_override = CFG.recording_tempo_overrides(overridei);
                if this_piece == lower(string(this_override.piece)) && ...
                        this_tempo.recording == string(this_override.recording)
                    this_tempo.annotation_relative_tolerance = this_override.relative_tolerance;
                    this_tempo.recording_tempo_condition = string(this_override.condition);
                    this_tempo.recording_tempo_override_source = string(this_override.source);
                end
            end
            this_tempo.bounds_bpm = [NaN NaN];
            this_tempo.score_prior_status = "needs_section_mapping";
            if ismember('score_section',manifest.Properties.VariableNames) && ...
                    isfinite(manifest.score_section(segmenti))
                this_tempo.score_section = manifest.score_section(segmenti);
                this_tempo.score_prior_status = "needs_score_annotation";
                if ~isempty(idx_piece)
                    idx_prior = find(section_priors.Piece == score_piece_names(idx_piece) & ...
                        section_priors.SectionNr == this_tempo.score_section);
                    if ~isempty(idx_prior)
                        this_tempo.score_annotation_bpm = section_priors.TempoBPM(idx_prior);
                        this_tempo.bounds_bpm = this_tempo.score_annotation_bpm * ...
                            [1-this_tempo.annotation_relative_tolerance 1+this_tempo.annotation_relative_tolerance];
                        this_tempo.score_prior_status = "matched";
                    end
                end
            end
        end
        TEMPO(end+1,1) = this_tempo; %#ok<SAGROW> Small manifest records only.
    end
end


%% BLOCK 2 - USABLE-WAV AND EXPLICIT-WINDOW CANDIDATES, REVIEW, AND CACHE

if CFG.run_flag
    if ~isfolder(tempo_results_path), mkdir(tempo_results_path); end
    for observationi = 1:numel(TEMPO)
        this_tempo = TEMPO(observationi);
        selected_flag = ismember(this_tempo.piece,lower(string(CFG.pieces))) && ...
            (isempty(CFG.recordings) || ismember(this_tempo.recording,string(CFG.recordings))) && ...
            (isempty(CFG.segment_labels) || ismember(this_tempo.segment_label,string(CFG.segment_labels)));
        if ~selected_flag, continue; end
        if score_prior_flag && this_tempo.score_prior_status ~= "matched"
            this_tempo.status = this_tempo.score_prior_status;
            this_tempo.review_reasons = this_tempo.score_prior_status;
            TEMPO(observationi) = this_tempo;
            continue
        end
        audio_file = char(this_tempo.audio_file);
        if ~isfile(audio_file)
            this_tempo.status = "missing_audio";
            this_tempo.review_reasons = "source_audio_unavailable";
            TEMPO(observationi) = this_tempo;
            continue
        end
        this_tempo.audio_sha256 = string(orchestra_tempo_sha256(audio_file));
        [~,audio_stem] = fileparts(audio_file);
        cache_folder = fullfile(tempo_results_path,this_tempo.piece,this_tempo.recording);
        if score_prior_flag
            cache_folder = fullfile(cache_folder,sprintf('score_section_%d',this_tempo.score_section));
        end
        this_tempo.cache_file = string(fullfile(cache_folder, ...
            ['tempo_' audio_stem '_' char(extractBefore(this_tempo.audio_sha256,13)) '.mat']));
        if isfile(this_tempo.cache_file) && ~CFG.overwrite_flag
            cached_tempo = load(this_tempo.cache_file,'tempo_observation','tempo_settings');
            assert(isequaln(cached_tempo.tempo_settings,tempo_settings) && ...
                cached_tempo.tempo_observation.audio_sha256 == this_tempo.audio_sha256 && ...
                cached_tempo.tempo_observation.recording == this_tempo.recording && ...
                cached_tempo.tempo_observation.segment_index == this_tempo.segment_index && ...
                cached_tempo.tempo_observation.segment_label == this_tempo.segment_label && ...
                isequaln(cached_tempo.tempo_observation.score_section,this_tempo.score_section) && ...
                isequal(cached_tempo.tempo_observation.bounds_bpm,this_tempo.bounds_bpm), ...
                'OrchestraTempo:IncompatibleCache','Incompatible tempo cache: %s',this_tempo.cache_file);
            % Refresh context and source paths; waveform/estimation identity
            % is immutable, while a moved source does not require rerunning.
            current_context = this_tempo;
            this_tempo = cached_tempo.tempo_observation;
            this_tempo.score_prior_bpm_range = current_context.score_prior_bpm_range;
            this_tempo.audio_file = current_context.audio_file;
            this_tempo.manifest_file = current_context.manifest_file;
            this_tempo.manifest_sha256 = current_context.manifest_sha256;
            this_tempo.source_csv = current_context.source_csv;
            this_tempo.cache_file = current_context.cache_file;
            this_tempo.manifest_start_s = current_context.manifest_start_s;
            this_tempo.manifest_end_s = current_context.manifest_end_s;
            TEMPO(observationi) = this_tempo;
            fprintf('Tempo cache: %s | %s\n',this_tempo.recording,this_tempo.segment_label);
            continue
        end

        fprintf('Tempo %d/%d: %s | %s\n',observationi,numel(TEMPO), ...
            this_tempo.recording,this_tempo.segment_label);
        observation_timer = tic;
        [audio_data,audio_srate] = audioread(audio_file);
        assert(ismatrix(audio_data) && ~isempty(audio_data) && all(isfinite(audio_data),'all'), ...
            'OrchestraTempo:InvalidAudio','Audio must be a finite samples-by-channels array: %s',audio_file);
        this_tempo.source_audio_srate = audio_srate;
        this_tempo.audio_duration_s = size(audio_data,1)/audio_srate;
        this_tempo.audio_channels = size(audio_data,2);
        audio_mono = mean(audio_data,2); % samples x 1; explicit stereo mean.
        clear audio_data
        this_tempo.audio_rms = sqrt(mean(audio_mono.^2,1));
        if audio_srate ~= CFG.analysis_srate
            audio_mono = resample(audio_mono,CFG.analysis_srate,audio_srate);
        end
        % Preserve full-waveform metadata and the original WAV time origin.
        % Exclude edges only when selecting MIR inputs; no fade or file edit.
        this_tempo.analysis_npnts = numel(audio_mono);
        this_tempo.analysis_duration_s = numel(audio_mono)/CFG.analysis_srate;
        this_tempo.usable_npnts = max(0,numel(audio_mono)-2*edge_exclusion_samples);
        this_tempo.usable_duration_s = this_tempo.usable_npnts/CFG.analysis_srate;
        idx_usable = zeros(1,0);
        if this_tempo.usable_npnts > 0
            this_tempo.usable_start_sample = 1+edge_exclusion_samples;
            this_tempo.usable_end_sample_exclusive = numel(audio_mono)+1-edge_exclusion_samples;
            this_tempo.usable_start_s = (this_tempo.usable_start_sample-1)/CFG.analysis_srate;
            this_tempo.usable_end_s = (this_tempo.usable_end_sample_exclusive-1)/CFG.analysis_srate;
            idx_usable = this_tempo.usable_start_sample:this_tempo.usable_end_sample_exclusive-1;
            this_tempo.usable_rms = sqrt(mean(audio_mono(idx_usable).^2,1));
        end
        reasons = strings(0,1);
        % Account for resampling's final fractional sample. With zero margin,
        % retain the original duration/RMS screening used by earlier runs.
        screening_duration_s = min(this_tempo.audio_duration_s,this_tempo.usable_duration_s);
        screening_rms = this_tempo.usable_rms;
        if edge_exclusion_samples == 0, screening_rms = this_tempo.audio_rms; end
        if screening_duration_s < CFG.frame_seconds
            reasons(end+1,1) = "short_clip_whole_estimate_only";
        end
        if screening_duration_s < CFG.min_audio_seconds
            reasons(end+1,1) = "too_short_for_reliable_tempo";
        end
        if this_tempo.usable_npnts == 0
            reasons(end+1,1) = "no_audio_after_edge_exclusion";
        elseif screening_rms < CFG.min_rms
            reasons(end+1,1) = "near_silent_audio";
        end
        nwindow = this_tempo.window_samples;
        nhop = this_tempo.hop_samples;
        assert(nwindow >= 1 && nhop >= 1,'OrchestraTempo:InvalidWindowSamples', ...
            'Window and hop must each span at least one analysis sample.');
        % One-based sample indices; ends are exclusive. Only complete windows
        % lie inside the usable WAV interval. No padding or per-window trim.
        if screening_duration_s >= CFG.frame_seconds && this_tempo.usable_npnts >= nwindow
            this_tempo.window_start_sample = this_tempo.usable_start_sample:nhop: ...
                (this_tempo.usable_end_sample_exclusive-nwindow);
        end
        this_tempo.window_end_sample_exclusive = this_tempo.window_start_sample+nwindow;
        this_tempo.window_start_s = (this_tempo.window_start_sample-1)/CFG.analysis_srate;
        this_tempo.window_end_s = (this_tempo.window_end_sample_exclusive-1)/CFG.analysis_srate;
        this_tempo.frame_times_s = (this_tempo.window_start_s+this_tempo.window_end_s)/2;
        this_tempo.nframes = numel(this_tempo.frame_times_s);
        this_tempo.candidate_bpm = nan(CFG.ncandidates,this_tempo.nframes); % [candidate x window].
        this_tempo.candidate_strength = nan(CFG.ncandidates,this_tempo.nframes);
        this_tempo.window_rms = nan(1,this_tempo.nframes);
        this_tempo.window_status = repmat("not_run",1,this_tempo.nframes);
        analysis_messages = strings(this_tempo.nframes+1,1);

        % Analysis 1 spans the usable WAV interval; subsequent analyses are
        % exact waveform excerpts. MIR's inherited FramePos is not consumed.
        for analysisi = 1:this_tempo.nframes+1
            if analysisi == 1
                this_audio = audio_mono(idx_usable);
            else
                framei = analysisi-1;
                idx_samples = this_tempo.window_start_sample(framei): ...
                    this_tempo.window_end_sample_exclusive(framei)-1;
                this_audio = audio_mono(idx_samples);
                this_tempo.window_rms(framei) = sqrt(mean(this_audio.^2,1));
            end
            this_status = "estimated";
            this_bpm = zeros(0,1);
            this_strength = zeros(0,1);
            if isempty(this_audio)
                this_status = "empty_analysis_interval";
            elseif sqrt(mean(this_audio.^2,1)) < CFG.min_rms
                this_status = "near_silent_audio";
            elseif numel(this_audio) < ceil(.1*CFG.analysis_srate)
                % Spectral flux needs successive 50-ms windows. This guard
                % concerns unavailable onset samples, not a tempo of zero.
                this_status = "insufficient_onset_samples";
            else
                audio_object = miraudio(this_audio,CFG.analysis_srate);
                analysis_messages(analysisi) = string(evalc( ...
                    ['[tempo_candidates,periodicity] = mirtempo(audio_object,' ...
                    '''SpectralFlux'',''Autocor'',''Min'',this_tempo.bounds_bpm(1),' ...
                    '''Max'',this_tempo.bounds_bpm(2),''Total'',CFG.ncandidates,' ...
                    '''Enhanced'',0,''Resonance'',0,''Contrast'',CFG.peak_contrast);']));
                this_bpm = mirgetdata(tempo_candidates);
                this_strength = get(periodicity,'PeakPreciseVal');
                while iscell(this_strength) && numel(this_strength) == 1
                    this_strength = this_strength{1};
                end
                % MIR represents no detected tempo by NaN but no peak values.
                if isempty(this_strength) && isnumeric(this_bpm) && all(isnan(this_bpm),'all')
                    this_bpm = zeros(0,1);
                    this_strength = zeros(0,1);
                end
                assert(isnumeric(this_bpm) && isnumeric(this_strength) && ...
                    (isempty(this_bpm) || isvector(this_bpm)) && ...
                    (isempty(this_strength) || isvector(this_strength)) && ...
                    numel(this_bpm) == numel(this_strength) && ...
                    numel(this_bpm) <= CFG.ncandidates && ...
                    all(isfinite(this_bpm) | isnan(this_bpm),'all') && ...
                    all(isfinite(this_strength) | isnan(this_strength),'all'), ...
                    'OrchestraTempo:UnexpectedMIRShape', ...
                    'Expected up to %d matched untracked BPM/strength values for waveform excerpt %d: %s.', ...
                    CFG.ncandidates,analysisi,audio_file);
                this_bpm = this_bpm(:);
                this_strength = this_strength(:);
                if isempty(this_bpm) || ~any(isfinite(this_bpm))
                    this_status = "no_periodicity_peak";
                end
                clear audio_object tempo_candidates periodicity
            end
            if analysisi == 1
                this_tempo.whole_candidate_bpm(1:numel(this_bpm)) = this_bpm;
                this_tempo.whole_candidate_strength(1:numel(this_strength)) = this_strength;
                this_tempo.whole_analysis_status = this_status;
            else
                this_tempo.candidate_bpm(1:numel(this_bpm),framei) = this_bpm;
                this_tempo.candidate_strength(1:numel(this_strength),framei) = this_strength;
                this_tempo.window_status(framei) = this_status;
            end
        end
        this_tempo.mir_messages = join(analysis_messages,newline);
        this_tempo.whole_primary_bpm = this_tempo.whole_candidate_bpm(1);
        this_tempo.frame_bpm = this_tempo.candidate_bpm(1,:); % Strongest untracked candidate, not a beat decision.
        mask_valid = isfinite(this_tempo.frame_bpm) & ...
            this_tempo.frame_bpm >= this_tempo.bounds_bpm(1) & ...
            this_tempo.frame_bpm <= this_tempo.bounds_bpm(2);
        this_tempo.nvalid_frames = nnz(mask_valid);
        if this_tempo.nframes > 0
            this_tempo.valid_fraction = mean(mask_valid,2);
        end
        if this_tempo.nvalid_frames > 0
            this_tempo.primary_median_bpm = median(this_tempo.frame_bpm(mask_valid),2);
            this_tempo.relative_mad = median(abs(this_tempo.frame_bpm(mask_valid) - ...
                this_tempo.primary_median_bpm),2)/this_tempo.primary_median_bpm;
            this_tempo.relative_range = (max(this_tempo.frame_bpm(mask_valid)) - ...
                min(this_tempo.frame_bpm(mask_valid)))/this_tempo.primary_median_bpm;
            mask_diagnostics = any(isfinite(this_tempo.candidate_bpm) & ...
                isfinite(this_tempo.candidate_strength) & this_tempo.candidate_strength > 0,1);
            this_tempo.candidate_diagnostics_fraction = ...
                nnz(mask_diagnostics & mask_valid)/this_tempo.nvalid_frames;
        end

        % Inspect all alternatives without moving them to a preferred octave.
        % The whole-clip and window flags are distinct, with relative peak
        % strengths as screening statistics, never confidence probabilities.
        all_candidates = [this_tempo.whole_candidate_bpm this_tempo.candidate_bpm];
        all_strengths = [this_tempo.whole_candidate_strength this_tempo.candidate_strength];
        mask_octave = false(1,this_tempo.nframes+1);
        mask_multiple_level = false(1,this_tempo.nframes+1);
        mask_competing = false(1,this_tempo.nframes+1);
        for analysisi = 1:this_tempo.nframes+1
            primary_bpm = all_candidates(1,analysisi);
            if ~isfinite(primary_bpm) || primary_bpm <= 0, continue; end
            candidate_ratio = all_candidates(:,analysisi)/primary_bpm;
            strongest_peak = max(all_strengths(:,analysisi),[],'omitnan');
            mask_strong = isfinite(all_strengths(:,analysisi)) & strongest_peak > 0 & ...
                all_strengths(:,analysisi) >= CFG.competing_peak_ratio*strongest_peak;
            mask_other = abs(candidate_ratio-1) > CFG.octave_relative_tolerance;
            mask_half_double = abs(candidate_ratio/.5-1) <= CFG.octave_relative_tolerance | ...
                abs(candidate_ratio/2-1) <= CFG.octave_relative_tolerance;
            mask_other_multiple = any(abs(candidate_ratio./[1/3 2/3 1.5 3]-1) <= ...
                CFG.octave_relative_tolerance,2);
            mask_octave(analysisi) = any(mask_half_double & mask_strong);
            mask_multiple_level(analysisi) = any((mask_half_double | mask_other_multiple) & mask_strong);
            mask_competing(analysisi) = any(mask_other & mask_strong);
        end
        this_tempo.whole_octave_ambiguity_flag = mask_octave(1);
        this_tempo.whole_multiple_level_ambiguity_flag = mask_multiple_level(1);
        this_tempo.whole_competing_peak_flag = mask_competing(1);
        this_tempo.window_octave_ambiguity_flag = mask_octave(2:end);
        this_tempo.window_multiple_level_ambiguity_flag = mask_multiple_level(2:end);
        this_tempo.window_competing_peak_flag = mask_competing(2:end);
        if this_tempo.nvalid_frames > 0
            this_tempo.octave_ambiguity_fraction = nnz(mask_octave(2:end) & mask_valid)/this_tempo.nvalid_frames;
            this_tempo.multiple_level_ambiguity_fraction = nnz(mask_multiple_level(2:end) & mask_valid)/this_tempo.nvalid_frames;
            this_tempo.competing_peak_fraction = nnz(mask_competing(2:end) & mask_valid)/this_tempo.nvalid_frames;
            this_tempo.whole_window_relative_difference = ...
                abs(this_tempo.whole_primary_bpm-this_tempo.primary_median_bpm)/this_tempo.primary_median_bpm;
        end
        if this_tempo.nvalid_frames < CFG.min_valid_frames
            reasons(end+1,1) = "insufficient_valid_windows";
        end
        if ~isfinite(this_tempo.valid_fraction) || this_tempo.valid_fraction < CFG.min_valid_fraction
            reasons(end+1,1) = "low_tempo_coverage";
        end
        if ~isfinite(this_tempo.relative_mad) || this_tempo.relative_mad > CFG.max_relative_mad || ...
                this_tempo.relative_range > CFG.max_relative_range
            reasons(end+1,1) = "variable_or_missing_tempo";
        end
        if ~isfinite(this_tempo.candidate_diagnostics_fraction) || ...
                this_tempo.candidate_diagnostics_fraction < CFG.min_valid_fraction
            reasons(end+1,1) = "insufficient_periodicity_diagnostics";
        end
        if this_tempo.whole_octave_ambiguity_flag || ...
                this_tempo.octave_ambiguity_fraction > CFG.max_octave_ambiguity_fraction
            reasons(end+1,1) = "half_double_tempo_ambiguity";
        end
        if this_tempo.whole_multiple_level_ambiguity_flag || ...
                this_tempo.multiple_level_ambiguity_fraction > CFG.max_octave_ambiguity_fraction
            reasons(end+1,1) = "multiple_beat_level_ambiguity";
        end
        if this_tempo.whole_competing_peak_flag || ...
                this_tempo.competing_peak_fraction > CFG.max_octave_ambiguity_fraction
            reasons(end+1,1) = "competing_periodicity_peaks";
        end
        if ~isfinite(this_tempo.whole_window_relative_difference) || ...
                this_tempo.whole_window_relative_difference > CFG.max_relative_mad
            reasons(end+1,1) = "whole_window_disagreement_or_missing";
        end
        primary_candidates = [this_tempo.whole_primary_bpm this_tempo.frame_bpm];
        if any(primary_candidates <= this_tempo.bounds_bpm(1)*(1+CFG.boundary_fraction) | ...
                primary_candidates >= this_tempo.bounds_bpm(2)*(1-CFG.boundary_fraction))
            reasons(end+1,1) = "tempo_near_search_boundary";
        end
        this_tempo.screening_pass_flag = isempty(reasons);
        if this_tempo.screening_pass_flag
            this_tempo.tempo_bpm_candidate = this_tempo.primary_median_bpm;
            this_tempo.beat_hz_candidate = this_tempo.tempo_bpm_candidate/60;
        end
        % A stable periodicity is not proof of the musically intended beat.
        % Acceptance fields remain NaN/false; subsequent manual review must
        % name the chosen beat level and retain these original diagnostics.
        reasons(end+1,1) = "manual_beat_level_review_required";
        this_tempo.review_reasons = reasons;
        this_tempo.status = "needs_review";
        this_tempo.elapsed_seconds = toc(observation_timer);
        TEMPO(observationi) = this_tempo;
        if ~isfolder(cache_folder), mkdir(cache_folder); end
        tempo_observation = this_tempo;
        temporary_cache = this_tempo.cache_file + ".partial.mat";
        save(temporary_cache,'tempo_observation','tempo_settings','CFG','-v7');
        movefile(temporary_cache,this_tempo.cache_file,'f');
        fprintf('  %s; candidate %.3f BPM; %.2f s\n', ...
            this_tempo.status,this_tempo.tempo_bpm_candidate,this_tempo.elapsed_seconds);
    end
end


%% BLOCK 3 - REVIEWABLE CATALOG, EXPORTED WITHOUT MIR OBJECTS

if CFG.run_flag
    tempo_catalog = struct('contract_version',1, ...
        'analysis_unit',"existing_wav_segment", ...
        'score_section_mapping_applied',score_prior_flag && any([TEMPO.score_prior_status] == "matched"), ...
        'score_prior_policy',score_prior_policy, ...
        'annotations_file',string(CFG.annotations_file),'annotations_sha256',annotations_sha256, ...
        'audio_motion_alignment_status',"unresolved_independent_of_audio_tempo", ...
        'acceptance_policy',"manual_beat_level_review_required_no_automatic_acceptance", ...
        'estimation_contract_version',tempo_settings.contract_version, ...
        'complete_flag',~any([TEMPO.status] == "not_selected"), ...
        'settings_signature',string(tempo_signature),'settings',tempo_settings, ...
        'mir_repository',"https://github.com/olivierlar/mirtoolbox", ...
        'mir_commit',string(CFG.mir_commit),'mirtempo_sha256',string(mirtempo_sha256), ...
        'observations',TEMPO);
    catalog_file = fullfile(tempo_results_path,'tempo_catalog.json');
    file_id = fopen(catalog_file,'w');
    assert(file_id ~= -1,'OrchestraTempo:CatalogWrite','Cannot write %s.',catalog_file);
    catalog_cleanup = onCleanup(@() fclose(file_id));
    fprintf(file_id,'%s\n',jsonencode(tempo_catalog,'PrettyPrint',true));
    clear catalog_cleanup
    save(fullfile(tempo_results_path,'tempo_catalog.mat'),'TEMPO','tempo_catalog','CFG','-v7');
    fprintf('Tempo catalog: %s\nAccepted %d; review %d; missing %d; awaiting section/tempo %d; unselected %d.\n', ...
        catalog_file,nnz([TEMPO.status] == "accepted"), ...
        nnz([TEMPO.status] == "needs_review"),nnz([TEMPO.status] == "missing_audio"), ...
        nnz(ismember([TEMPO.status],["needs_section_mapping" "needs_score_annotation"])), ...
        nnz([TEMPO.status] == "not_selected"));
end


function digest = orchestra_tempo_sha256(file_path)
% Stream original file bytes; do not hash decoded audio or rewritten text.
file_id = fopen(file_path,'rb');
assert(file_id ~= -1,'OrchestraTempo:HashRead','Cannot read %s.',file_path);
file_cleanup = onCleanup(@() fclose(file_id));
engine = java.security.MessageDigest.getInstance('SHA-256');
while ~feof(file_id)
    engine.update(fread(file_id,2^20,'*uint8'));
end
bytes = typecast(engine.digest(),'uint8');
digest = lower(reshape(dec2hex(bytes,2)',1,[]));
end
