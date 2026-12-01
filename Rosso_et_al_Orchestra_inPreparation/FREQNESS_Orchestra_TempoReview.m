% Apply explicit independent human beat references to existing WAV candidates.
% This script does not estimate tempo, alter candidates, or align audio/motion.
% Accepted means a reviewed stable musical beat, not a passed machine screen.
% Configure source_catalog_file and review_file, then enable run_flag.
% orchestra_tempo_review_overrides supports the same named CFG fields in tests.


%% BLOCK 0 - REVIEW SETTINGS AND IMMUTABLE SOURCE FILES

review_script_file = mfilename('fullpath');
review_study_path = fileparts(review_script_file);
CFG = struct;
CFG.study_path = review_study_path;
CFG.source_catalog_file = '';
CFG.review_file = '';
CFG.output_path = fullfile(review_study_path,'FREQNESS_Output','05_Tempo_Reviewed');
CFG.run_flag = false;
CFG.overwrite_flag = false;
% A consistency check on supplied human measurements, never octave selection.
CFG.reference_relative_tolerance = .05;
if exist('orchestra_tempo_review_overrides','var')
    override_names = fieldnames(orchestra_tempo_review_overrides);
    assert(all(ismember(override_names,fieldnames(CFG))), ...
        'OrchestraTempoReview:UnknownSetting','Unknown tempo review setting.');
    for settingi = 1:numel(override_names)
        CFG.(override_names{settingi}) = orchestra_tempo_review_overrides.(override_names{settingi});
    end
end
validateattributes(CFG.run_flag,{'logical'},{'scalar'});
validateattributes(CFG.overwrite_flag,{'logical'},{'scalar'});
validateattributes(CFG.reference_relative_tolerance,{'numeric'}, ...
    {'real','finite','scalar','>=',0,'<',1});
if ~CFG.run_flag
    fprintf('Tempo review is disabled. Set the candidate catalog and independent reference CSV first.\n');
    return
end
assert(isfolder(CFG.study_path),'OrchestraTempoReview:MissingStudy','Study directory is missing.');
assert(isfile(CFG.source_catalog_file) && isfile(CFG.review_file), ...
    'OrchestraTempoReview:MissingInput','A candidate catalog and independent reference CSV are required.');
source_catalog_sha256 = orchestra_review_sha256(CFG.source_catalog_file);
review_file_sha256 = orchestra_review_sha256(CFG.review_file);
source_catalog = jsondecode(fileread(CFG.source_catalog_file));
assert(isstruct(source_catalog) && isscalar(source_catalog) && ...
    isfield(source_catalog,'observations') && ~isempty(source_catalog.observations), ...
    'OrchestraTempoReview:InvalidCatalog','Expected a nonempty candidate observations array.');
SOURCE_TEMPO = source_catalog.observations;
required_source_fields = {'piece','recording','segment_index','segment_label', ...
    'audio_file','audio_sha256','audio_duration_s','manifest_file','manifest_sha256', ...
    'source_csv','status','eligible_flag','tempo_bpm','beat_hz', ...
    'settings_signature','mir_commit','mirtempo_sha256'};
assert(isstruct(SOURCE_TEMPO) && all(isfield(SOURCE_TEMPO,required_source_fields)), ...
    'OrchestraTempoReview:InvalidCatalog','Candidate observations lack identity/provenance fields.');
score_section_mapping_applied = false;
if isfield(source_catalog,'contract_version')
    assert(all(isfield(source_catalog,{'analysis_unit','score_section_mapping_applied'})) && ...
        isequal(source_catalog.contract_version,1) && ...
        strcmp(source_catalog.analysis_unit,'existing_wav_segment') && ...
        islogical(source_catalog.score_section_mapping_applied) && ...
        isscalar(source_catalog.score_section_mapping_applied), ...
        'OrchestraTempoReview:InvalidCatalog','Expected a WAV-segment candidate catalog.');
    score_section_mapping_applied = source_catalog.score_section_mapping_applied;
end
if score_section_mapping_applied
    assert(all(isfield(source_catalog,{'score_prior_policy','annotations_file','annotations_sha256'})) && ...
        strcmp(source_catalog.score_prior_policy,'explicit_score_section_relative_bpm_bounds') && ...
        all(isfield(SOURCE_TEMPO,{'score_section','score_annotation_bpm','score_prior_status','bounds_bpm'})), ...
        'OrchestraTempoReview:InvalidCatalog','Section-constrained candidates need score-prior provenance.');
end
% The pilot bundle has observations/settings without the production wrapper.
% Per-row provenance must agree in either input format.
source_signatures = string({SOURCE_TEMPO.settings_signature});
mir_commits = string({SOURCE_TEMPO.mir_commit});
mir_hashes = string({SOURCE_TEMPO.mirtempo_sha256});
assert(numel(unique(source_signatures)) == 1 && numel(unique(mir_commits)) == 1 && ...
    numel(unique(mir_hashes)) == 1,'OrchestraTempoReview:MixedProvenance', ...
    'Review one consistent candidate-estimation run at a time.');
source_keys = table(lower(string({SOURCE_TEMPO.piece})'),string({SOURCE_TEMPO.recording})', ...
    [SOURCE_TEMPO.segment_index]',string({SOURCE_TEMPO.segment_label})', ...
    'VariableNames',{'piece','recording','segment_index','segment_label'});
validateattributes(source_keys.segment_index,{'numeric'},{'integer','positive','finite','vector'});
assert(height(unique(source_keys)) == height(source_keys),'OrchestraTempoReview:DuplicateSourceKey', ...
    'Candidate segment keys must be unique.');


%% BLOCK 1 - REFERENCE CSV AND EXPLICIT DECISION CONTRACT

% The reference contract is comma-separated CSV. Guessing the delimiter from
% mostly blank human columns can collapse an entire header into one name.
import_options = detectImportOptions(CFG.review_file, ...
    'Delimiter',',','VariableNamingRule','preserve');
import_options = setvartype(import_options,import_options.VariableNames,'string');
REFERENCES = readtable(CFG.review_file,import_options);
required_reference_fields = {'piece','recording','segment_index','segment_label', ...
    'audio_file','audio_sha256','reference_status','reference_bpm','beat_level','reviewer'};
assert(all(ismember(required_reference_fields,REFERENCES.Properties.VariableNames)), ...
    'OrchestraTempoReview:InvalidReferenceFile','Reference CSV lacks identity or decision columns.');
% Older blank pilot templates remain readable; final decisions require the
% additional provenance/evidence columns supplied by the reusable packet.
optional_fields = {'source_catalog_sha256','manifest_file','manifest_sha256', ...
    'source_csv','source_csv_sha256','review_date','reference_method','review_evidence','notes', ...
    'reference_bpm_early','reference_bpm_middle','reference_bpm_late', ...
    'early_beat_times_s','middle_beat_times_s','late_beat_times_s'};
for fieldi = 1:numel(optional_fields)
    if ~ismember(optional_fields{fieldi},REFERENCES.Properties.VariableNames)
        REFERENCES.(optional_fields{fieldi}) = strings(height(REFERENCES),1);
    end
end
for fieldi = 1:width(REFERENCES)
    values = REFERENCES.(fieldi);
    values(ismissing(values)) = "";
    REFERENCES.(fieldi) = strip(values);
end
reference_indices = str2double(REFERENCES.segment_index);
validateattributes(reference_indices,{'numeric'},{'integer','positive','finite','vector'});
reference_keys = table(lower(REFERENCES.piece),REFERENCES.recording,reference_indices, ...
    REFERENCES.segment_label,'VariableNames',source_keys.Properties.VariableNames);
assert(height(unique(reference_keys)) == height(reference_keys), ...
    'OrchestraTempoReview:DuplicateReferenceKey','Reference segment keys must be unique.');
assert(all(ismember(reference_keys,source_keys,'rows')), ...
    'OrchestraTempoReview:UnknownReferenceKey','Every reference must match an exact candidate segment key.');
review_settings = struct('contract_version',1, ...
    'reference_relative_tolerance',CFG.reference_relative_tolerance, ...
    'source_catalog_sha256',string(source_catalog_sha256), ...
    'review_file_sha256',string(review_file_sha256), ...
    'script_sha256',string(orchestra_review_sha256([review_script_file '.m'])), ...
    'acceptance_policy',"independent_human_stable_beat_required");
signature_engine = java.security.MessageDigest.getInstance('SHA-256');
signature_engine.update(unicode2native(jsonencode(review_settings),'UTF-8'));
signature_bytes = typecast(signature_engine.digest(),'uint8');
review_signature = lower(reshape(dec2hex(signature_bytes,2)',1,[]));
review_results_path = fullfile(CFG.output_path,['reviewed_' review_signature(1:16)]);
catalog_file = fullfile(review_results_path,'tempo_catalog.json');


%% BLOCK 2 - SOURCE VERIFICATION AND HUMAN REVIEW, WITHOUT CANDIDATE CHANGES

reviewed_rows = cell(numel(SOURCE_TEMPO),1);
path_study = string(java.io.File(CFG.study_path).getCanonicalPath());
for observationi = 1:numel(SOURCE_TEMPO)
    this_tempo = SOURCE_TEMPO(observationi);
    assert(islogical(this_tempo.eligible_flag) && isscalar(this_tempo.eligible_flag) && ...
        (isempty(this_tempo.tempo_bpm) || (isnumeric(this_tempo.tempo_bpm) && isscalar(this_tempo.tempo_bpm))) && ...
        (isempty(this_tempo.beat_hz) || (isnumeric(this_tempo.beat_hz) && isscalar(this_tempo.beat_hz))), ...
        'OrchestraTempoReview:InvalidCatalog','Candidate eligibility and accepted BPM/Hz fields must be scalar.');
    assert(~logical(this_tempo.eligible_flag) && ~strcmp(this_tempo.status,'accepted') && ...
        (isempty(this_tempo.tempo_bpm) || all(isnan(this_tempo.tempo_bpm))) && ...
        (isempty(this_tempo.beat_hz) || all(isnan(this_tempo.beat_hz))), ...
        'OrchestraTempoReview:AlreadyAcceptedSource','The input must contain candidates, not previously accepted rates.');
    this_tempo.candidate_status = string(this_tempo.status);
    if isfield(this_tempo,'manual_review_required_flag')
        this_tempo.candidate_manual_review_required_flag = this_tempo.manual_review_required_flag;
    end
    this_tempo.status = "unresolved";
    this_tempo.eligible_flag = false;
    this_tempo.tempo_bpm = NaN;
    this_tempo.beat_hz = NaN;
    this_tempo.manual_review_required_flag = true;
    this_tempo.source_catalog_sha256 = string(source_catalog_sha256);
    this_tempo.review_file_sha256 = string(review_file_sha256);
    this_tempo.source_csv_sha256 = "";
    human_review = struct('status',"unresolved",'reference_status',"", ...
        'reference_bpm',NaN,'reference_bpm_by_epoch',nan(1,3), ...
        'beat_times_s',{cell(1,3)},'timestamp_bpm_by_epoch',nan(1,3), ...
        'beat_level',"",'reviewer',"",'review_date',"",'reference_method',"", ...
        'review_evidence',"",'notes',"",'reviewed_flag',false, ...
        'reference_relative_tolerance',CFG.reference_relative_tolerance);
    idx_reference = find(ismember(reference_keys,source_keys(observationi,:),'rows'));
    source_available = ~ismember(this_tempo.candidate_status, ...
        ["not_selected" "missing_audio" "needs_section_mapping" "needs_score_annotation"]);
    if source_available
        % Resolve local paths against the explicit study root, never a URL.
        path_fields = {'audio_file','manifest_file','source_csv'};
        for fieldi = 1:numel(path_fields)
            this_path = char(string(this_tempo.(path_fields{fieldi})));
            if ~java.io.File(this_path).isAbsolute(), this_path = fullfile(CFG.study_path,this_path); end
            this_path = string(java.io.File(this_path).getCanonicalPath());
            assert(startsWith(this_path,path_study+filesep) && isfile(this_path), ...
                'OrchestraTempoReview:MissingSource','Expected an existing local study source: %s.',this_path);
            this_tempo.(path_fields{fieldi}) = this_path;
        end
        assert(strcmpi(orchestra_review_sha256(this_tempo.audio_file),this_tempo.audio_sha256) && ...
            strcmpi(orchestra_review_sha256(this_tempo.manifest_file),this_tempo.manifest_sha256), ...
            'OrchestraTempoReview:StaleSource','WAV or manifest differs from the candidate source hash.');
        this_tempo.source_csv_sha256 = string(orchestra_review_sha256(this_tempo.source_csv));
        wav_info = audioinfo(this_tempo.audio_file);
        assert(isnumeric(this_tempo.audio_duration_s) && isscalar(this_tempo.audio_duration_s) && ...
            isfinite(this_tempo.audio_duration_s) && ...
            abs(wav_info.TotalSamples/wav_info.SampleRate-this_tempo.audio_duration_s) <= 1/wav_info.SampleRate+1e-9, ...
            'OrchestraTempoReview:StaleSource','WAV sample count differs from candidate duration.');
        manifest_options = detectImportOptions(this_tempo.manifest_file,'VariableNamingRule','preserve');
        manifest_options = setvartype(manifest_options,{'label','file','audio_file'},'string');
        manifest = readtable(this_tempo.manifest_file,manifest_options);
        idx_manifest = find(manifest.index == this_tempo.segment_index & ...
            manifest.label == string(this_tempo.segment_label));
        assert(isscalar(idx_manifest),'OrchestraTempoReview:ManifestMappingMismatch', ...
            'The exact candidate index/label must occur once in its manifest.');
        if score_section_mapping_applied
            assert(ismember('score_section',manifest.Properties.VariableNames) && ...
                strcmp(this_tempo.score_prior_status,'matched') && ...
                isequal(this_tempo.score_section,manifest.score_section(idx_manifest)), ...
                'OrchestraTempoReview:ManifestMappingMismatch', ...
                'The candidate score section must match the explicit manifest score_section.');
        end
        manifest_folder = fileparts(this_tempo.manifest_file);
        assert(string(java.io.File(fullfile(manifest_folder,manifest.file(idx_manifest))).getCanonicalPath()) == ...
            this_tempo.source_csv && ...
            string(java.io.File(fullfile(manifest_folder,manifest.audio_file(idx_manifest))).getCanonicalPath()) == ...
            this_tempo.audio_file,'OrchestraTempoReview:ManifestMappingMismatch', ...
            'Manifest audio/CSV mapping differs from the candidate source.');
    end
    if ~isempty(idx_reference)
        reference = REFERENCES(idx_reference,:);
        reference_audio = char(reference.audio_file);
        if ~java.io.File(reference_audio).isAbsolute()
            reference_audio = fullfile(CFG.study_path,reference_audio);
        end
        reference_audio = string(java.io.File(reference_audio).getCanonicalPath());
        assert(reference_audio == string(this_tempo.audio_file) && ...
            strcmpi(reference.audio_sha256,this_tempo.audio_sha256), ...
            'OrchestraTempoReview:ReferenceSourceMismatch','Reference WAV identity/hash does not match its candidate.');
        decision = lower(reference.reference_status);
        if decision == "clear_beat", decision = "accepted"; end
        if decision == "variable_tempo", decision = "variable"; end
        if ismember(decision,["" "no_clear_beat"]), decision = "unresolved"; end
        assert(ismember(decision,["accepted" "rejected" "variable" "unresolved"]), ...
            'OrchestraTempoReview:UnknownDecision','Use accepted, rejected, variable or unresolved.');
        human_review.status = decision;
        human_review.reference_status = reference.reference_status;
        text_fields = {'beat_level','reviewer','review_date','reference_method','review_evidence','notes'};
        for fieldi = 1:numel(text_fields)
            human_review.(text_fields{fieldi}) = reference.(text_fields{fieldi});
        end
        bpm_fields = {'reference_bpm','reference_bpm_early','reference_bpm_middle','reference_bpm_late'};
        manual_bpms = nan(1,4);
        for fieldi = 1:4
            if strlength(reference.(bpm_fields{fieldi})) > 0
                manual_bpms(fieldi) = str2double(reference.(bpm_fields{fieldi}));
                assert(isfinite(manual_bpms(fieldi)) && manual_bpms(fieldi) > 0, ...
                    'OrchestraTempoReview:InvalidReferenceBPM','Human BPM values must be positive finite numbers.');
            end
        end
        human_review.reference_bpm = manual_bpms(1);
        human_review.reference_bpm_by_epoch = manual_bpms(2:4);
        beat_fields = {'early_beat_times_s','middle_beat_times_s','late_beat_times_s'};
        for epochi = 1:3
            if strlength(reference.(beat_fields{epochi})) > 0
                tokens = regexp(char(reference.(beat_fields{epochi})),'[;\s]+','split');
                beat_times = str2double(tokens);
                assert(numel(beat_times) >= 3 && all(isfinite(beat_times)) && ...
                    all(diff(beat_times) > 0) && all(beat_times >= 0) && ...
                    all(beat_times <= this_tempo.audio_duration_s), ...
                    'OrchestraTempoReview:InvalidBeatTimes', ...
                    'Provide at least three increasing beat times within the WAV, separated by semicolons.');
                human_review.beat_times_s{epochi} = beat_times;
                human_review.timestamp_bpm_by_epoch(epochi) = 60/median(diff(beat_times),2);
            end
        end
        final_decision = ismember(decision,["accepted" "rejected" "variable"]);
        if final_decision
            assert(source_available,'OrchestraTempoReview:UnavailableCandidate', ...
                'A final review decision requires an analyzed, available candidate source.');
            evidence_fields = {'reviewer','review_date','reference_method','review_evidence'};
            assert(all(cellfun(@(field) strlength(reference.(field)) > 0,evidence_fields)), ...
                'OrchestraTempoReview:MissingHumanEvidence', ...
                'A final decision requires reviewer, ISO review_date, independent reference_method and review_evidence.');
            assert(ismember(reference.reference_method, ...
                ["manual_listening" "manual_tapping" "manual_counting" "score_and_listening"]), ...
                'OrchestraTempoReview:InvalidReferenceMethod','Reference method must describe an independent human judgment.');
            assert(~isempty(regexp(char(reference.review_date),'^\d{4}-\d{2}-\d{2}$','once')), ...
                'OrchestraTempoReview:InvalidReviewDate','review_date must be YYYY-MM-DD.');
            try
                review_date = datetime(reference.review_date,'InputFormat','yyyy-MM-dd');
                assert(~isnat(review_date));
            catch
                error('OrchestraTempoReview:InvalidReviewDate','review_date must be a valid calendar date.');
            end
            assert(strcmpi(reference.source_catalog_sha256,source_catalog_sha256) && ...
                strcmpi(reference.manifest_sha256,this_tempo.manifest_sha256) && ...
                strcmpi(reference.source_csv_sha256,this_tempo.source_csv_sha256), ...
                'OrchestraTempoReview:StaleReference', ...
                'Final decisions must pin this candidate catalog, manifest and CSV hashes. Regenerate source fields before reviewing.');
            reference_paths = {'manifest_file','source_csv'};
            for fieldi = 1:numel(reference_paths)
                this_path = char(reference.(reference_paths{fieldi}));
                if ~java.io.File(this_path).isAbsolute(), this_path = fullfile(CFG.study_path,this_path); end
                assert(string(java.io.File(this_path).getCanonicalPath()) == this_tempo.(reference_paths{fieldi}), ...
                    'OrchestraTempoReview:ReferenceSourceMismatch','Reference manifest/CSV paths do not match the candidate.');
            end
            human_review.reviewed_flag = true;
        end
        if decision == "accepted"
            assert(isfinite(manual_bpms(1)) && strlength(reference.beat_level) > 0, ...
                'OrchestraTempoReview:MissingBeatDefinition', ...
                'Accepted stable segments require one positive reference_bpm and an explicit musical beat_level.');
            if reference.reference_method == "manual_tapping"
                assert(any(isfinite(human_review.timestamp_bpm_by_epoch)), ...
                    'OrchestraTempoReview:MissingHumanEvidence','manual_tapping requires recorded beat timestamps.');
            end
            consistency_bpms = [manual_bpms(2:4) human_review.timestamp_bpm_by_epoch];
            consistency_bpms = consistency_bpms(isfinite(consistency_bpms));
            assert(all(abs(consistency_bpms/manual_bpms(1)-1) <= CFG.reference_relative_tolerance), ...
                'OrchestraTempoReview:ConflictingStableReference', ...
                'Supplied local human BPM measurements contradict the accepted stable BPM; review as variable or unresolved.');
            this_tempo.tempo_bpm = manual_bpms(1);
            this_tempo.beat_hz = manual_bpms(1)/60;
            this_tempo.eligible_flag = true;
        end
        this_tempo.status = decision;
        this_tempo.manual_review_required_flag = ~human_review.reviewed_flag;
    end
    this_tempo.human_review = human_review;
    reviewed_rows{observationi} = this_tempo;
end
TEMPO = vertcat(reviewed_rows{:});


%% BLOCK 3 - SEPARATE REVIEWED CATALOG AND RESUMABLE EXPORT

reviewed_catalog = struct('contract_version',1,'analysis_unit',"existing_wav_segment", ...
    'score_section_mapping_applied',score_section_mapping_applied, ...
    'acceptance_policy',"independent_human_stable_beat_required", ...
    'audio_motion_alignment_status',"unresolved_independent_of_audio_tempo", ...
    'settings_signature',string(review_signature),'source_settings_signature',source_signatures(1), ...
    'mir_commit',mir_commits(1),'mirtempo_sha256',mir_hashes(1), ...
    'source_catalog_file',string(CFG.source_catalog_file),'source_catalog_sha256',string(source_catalog_sha256), ...
    'review_file',string(CFG.review_file),'review_file_sha256',string(review_file_sha256), ...
    'review_settings',review_settings, ...
    'complete_flag',~any(string({SOURCE_TEMPO.status}) == "not_selected"), ...
    'review_complete_flag',~any(string({TEMPO.status}) == "unresolved"), ...
    'observations',TEMPO);
for field = {'score_prior_policy','annotations_file','annotations_sha256','estimation_contract_version'}
    if isfield(source_catalog,field{1})
        reviewed_catalog.(field{1}) = source_catalog.(field{1});
    end
end
if isfile(catalog_file) && ~CFG.overwrite_flag
    existing_catalog = jsondecode(fileread(catalog_file));
    assert(isequaln(existing_catalog,jsondecode(jsonencode(reviewed_catalog))), ...
        'OrchestraTempoReview:IncompatibleOutput','Existing reviewed output differs; inspect before enabling overwrite_flag.');
    fprintf('Reused reviewed catalog: %s\n',catalog_file);
else
    if ~isfolder(review_results_path), mkdir(review_results_path); end
    temporary_catalog = [catalog_file '.partial'];
    file_id = fopen(temporary_catalog,'w');
    assert(file_id >= 0,'OrchestraTempoReview:ExportFailure','Cannot write reviewed catalog.');
    file_cleanup = onCleanup(@() fclose(file_id));
    fprintf(file_id,'%s\n',jsonencode(reviewed_catalog,'PrettyPrint',true));
    clear file_cleanup
    movefile(temporary_catalog,catalog_file,'f');
    save(fullfile(review_results_path,'tempo_catalog.mat'),'TEMPO','reviewed_catalog','CFG','-v7');
end
fprintf('Reviewed: %d accepted, %d rejected, %d variable, %d unresolved.\n', ...
    nnz(string({TEMPO.status}) == "accepted"),nnz(string({TEMPO.status}) == "rejected"), ...
    nnz(string({TEMPO.status}) == "variable"),nnz(string({TEMPO.status}) == "unresolved"));


function digest = orchestra_review_sha256(file_path)
file_id = fopen(file_path,'rb');
assert(file_id >= 0,'OrchestraTempoReview:HashRead','Cannot read source: %s.',file_path);
file_cleanup = onCleanup(@() fclose(file_id));
engine = java.security.MessageDigest.getInstance('SHA-256');
while ~feof(file_id)
    engine.update(fread(file_id,2^20,'*uint8'));
end
bytes = typecast(engine.digest(),'uint8');
digest = lower(reshape(dec2hex(bytes,2)',1,[]));
end
