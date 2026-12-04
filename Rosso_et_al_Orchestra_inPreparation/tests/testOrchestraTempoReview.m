function tests = testOrchestraTempoReview
% Exercise the real review script without MIR or production audio estimates.
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
testCase.TestData.script = fullfile(fileparts(fileparts(mfilename('fullpath'))), ...
    'FREQNESS_Orchestra_TempoReview.m');
end

function testHumanDecisionResolvesAmbiguityAndPreservesCandidates(testCase)
fixture = make_review_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
references = fixture.references;
references.reference_status = ["accepted";"variable";"rejected";"unresolved"];
references.reference_bpm(1) = "120";
references.reference_bpm_early(1) = "120";
references.reference_bpm_middle(1) = "121";
references.reference_bpm_late(1) = "119";
references.early_beat_times_s(1) = "0;0.5;1;1.5";
references.reference_method(1) = "manual_tapping";
writetable(references,fixture.review);
state = execute_review(testCase,fixture);
verifyEqual(testCase,string({state.TEMPO.status}),["accepted" "variable" "rejected" "unresolved"]);
verifyEqual(testCase,[state.TEMPO.eligible_flag],[true false false false]);
verifyEqual(testCase,state.TEMPO(1).tempo_bpm,120);
verifyEqual(testCase,state.TEMPO(1).beat_hz,2);
verifyTrue(testCase,all(isnan([state.TEMPO(2:4).tempo_bpm])));
verifyTrue(testCase,all(isnan([state.TEMPO(2:4).beat_hz])));
verifyFalse(testCase,state.TEMPO(1).screening_pass_flag);
verifyEqual(testCase,state.TEMPO(1).candidate_status,"needs_review");
verifyTrue(testCase,state.TEMPO(1).candidate_manual_review_required_flag);
verifyFalse(testCase,state.TEMPO(1).manual_review_required_flag);
original = jsondecode(fileread(fixture.catalog));
for rowi = 1:4
    for field = {'candidate_bpm','candidate_strength','whole_candidate_bpm', ...
            'review_reasons','window_start_s','window_end_s','settings_signature', ...
            'edge_exclusion_seconds','usable_start_s','usable_end_s','usable_duration_s'}
        verifyEqual(testCase,state.TEMPO(rowi).(field{1}),original.observations(rowi).(field{1}));
    end
end
verifyEqual(testCase,state.reviewed_catalog.contract_version,1);
verifyFalse(testCase,state.reviewed_catalog.score_section_mapping_applied);
verifyEqual(testCase,state.reviewed_catalog.audio_motion_alignment_status,"unresolved_independent_of_audio_tempo");
verifyEqual(testCase,state.reviewed_catalog.source_catalog_sha256,string(hash_file(fixture.catalog)));
verifyEqual(testCase,state.reviewed_catalog.review_file_sha256,string(hash_file(fixture.review)));
verifyEqual(testCase,hash_file(fixture.catalog),fixture.original_catalog_hash);
end

function testBlankLegacyReferencesAndAbsentRowsStayUnresolved(testCase)
fixture = make_review_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
references = fixture.references(1:2,{'piece','recording','segment_index','segment_label', ...
    'audio_file','audio_sha256','reference_status','reference_bpm','beat_level','reviewer'});
references.reference_status(:) = "";
references.reference_bpm(:) = "";
references.beat_level(:) = "";
references.reviewer(:) = "";
writetable(references,fixture.review);
state = execute_review(testCase,fixture);
verifyEqual(testCase,string({state.TEMPO.status}),repmat("unresolved",1,4));
verifyFalse(testCase,any([state.TEMPO.eligible_flag]));
verifyTrue(testCase,all(isnan([state.TEMPO.beat_hz])));
verifyFalse(testCase,state.reviewed_catalog.review_complete_flag);
end

function testFinalDecisionRequiresEvidenceAndStableMeasurements(testCase)
fixture = make_review_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
references = fixture.references;
references.reference_status(1) = "accepted";
references.reference_bpm(1) = "120";
for field = {'reviewer','review_date','reference_method','review_evidence'}
    invalid = references;
    invalid.(field{1})(1) = "";
    writetable(invalid,fixture.review);
    verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:MissingHumanEvidence');
end
invalid = references; invalid.reference_bpm_late(1) = "180";
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:ConflictingStableReference');
invalid = references; invalid.early_beat_times_s(1) = "0;1;2";
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:ConflictingStableReference');
invalid = references; invalid.early_beat_times_s(1) = "1;0.5;2";
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:InvalidBeatTimes');
invalid = references; invalid.reference_method(1) = "machine_candidate";
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:InvalidReferenceMethod');
invalid = references; invalid.reference_method(1) = "manual_tapping";
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:MissingHumanEvidence');
invalid = references; invalid.review_date(1) = "tomorrow";
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:InvalidReviewDate');
invalid = references; invalid.reference_status(1) = "probably";
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:UnknownDecision');
end

function testDuplicateMalformedAndMismatchedIdentitiesAreRejected(testCase)
fixture = make_review_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
references = fixture.references;
writetable([references;references(1,:)],fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:DuplicateReferenceKey');
invalid = references; invalid.segment_label(1) = "unknown";
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:UnknownReferenceKey');
invalid = references; invalid.audio_sha256(1) = string(repmat('0',1,64));
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:ReferenceSourceMismatch');
writetable(references,fixture.review);
source = jsondecode(fileread(fixture.catalog));
invalid_source = source;
invalid_source.observations(2) = source.observations(1);
write_json(fixture.catalog,invalid_source);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:DuplicateSourceKey');
invalid_source = rmfield(source,'analysis_unit');
write_json(fixture.catalog,invalid_source);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:InvalidCatalog');
invalid_source = source;
invalid_source.observations(1).eligible_flag = true;
write_json(fixture.catalog,invalid_source);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:AlreadyAcceptedSource');
end

function testSourceAndReferenceHashesProtectAgainstStaleInputs(testCase)
fixture = make_review_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
references = fixture.references;
references.reference_status(1) = "accepted";
references.reference_bpm(1) = "120";
invalid = references; invalid.source_catalog_sha256(1) = string(repmat('0',1,64));
writetable(invalid,fixture.review);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:StaleReference');
writetable(references,fixture.review);
file_id = fopen(fullfile(fixture.root,'clip1.csv'),'a'); fprintf(file_id,'9,9\n'); fclose(file_id);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:StaleReference');
% WAV content changes must fail even when its duration is unchanged.
audiowrite(fullfile(fixture.root,'clip1.wav'),zeros(12*8000,1),8000);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:StaleSource');
end

function testExportsReuseInputsAndSeparateChangedReferences(testCase)
fixture = make_review_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
first = execute_review(testCase,fixture);
first_hash = hash_file(first.catalog_file);
second = execute_review(testCase,fixture);
verifyEqual(testCase,first.catalog_file,second.catalog_file);
verifyEqual(testCase,hash_file(second.catalog_file),first_hash);
references = fixture.references;
references.reference_status(1) = "accepted";
references.reference_bpm(1) = "80";
writetable(references,fixture.review);
third = execute_review(testCase,fixture);
verifyNotEqual(testCase,third.catalog_file,first.catalog_file);
verifyEqual(testCase,third.TEMPO(1).beat_hz,80/60,'AbsTol',1e-12);
verifyEqual(testCase,hash_file(first.catalog_file),first_hash);
verifyEqual(testCase,hash_file(fixture.catalog),fixture.original_catalog_hash);
end

function testSectionPriorsSurviveReviewAndRequireExactManifestMapping(testCase)
fixture = make_review_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
source = jsondecode(fileread(fixture.catalog));
manifest_file = source.observations(1).manifest_file;
manifest = readtable(manifest_file);
manifest.score_section = [9;1;3;4];
writetable(manifest,manifest_file);
source.score_section_mapping_applied = true;
source.score_prior_policy = 'explicit_score_section_relative_bpm_bounds';
source.annotations_file = 'fixture_annotations.csv';
source.annotations_sha256 = repmat('4',1,64);
for rowi = 1:4
    source.observations(rowi).manifest_sha256 = hash_file(manifest_file);
    source.observations(rowi).score_section = manifest.score_section(rowi);
    source.observations(rowi).score_annotation_bpm = 120;
    source.observations(rowi).score_prior_status = 'matched';
    source.observations(rowi).bounds_bpm = [102 138];
end
% An unestimated row with missing mapping remains unresolved without reading
% unavailable analysis fields or generating a false human acceptance.
source.observations(4).status = 'needs_section_mapping';
source.observations(4).score_prior_status = 'needs_section_mapping';
source.observations(4).score_section = NaN;
source.observations(4).audio_sha256 = '';
source.observations(4).audio_duration_s = NaN;
write_json(fixture.catalog,source);
references = fixture.references(1:3,:); % No human decisions; no reference for missing mapping.
references.source_catalog_sha256(:) = string(hash_file(fixture.catalog));
references.manifest_sha256(:) = string(hash_file(manifest_file));
writetable(references,fixture.review);
state = execute_review(testCase,fixture);
verifyTrue(testCase,state.reviewed_catalog.score_section_mapping_applied);
verifyEqual(testCase,state.reviewed_catalog.annotations_sha256,source.annotations_sha256);
verifyEqual(testCase,state.TEMPO(1).score_section,9);
verifyEqual(testCase,state.TEMPO(1).bounds_bpm,[102;138]); % JSON column vectors.
verifyFalse(testCase,any([state.TEMPO.eligible_flag]));
verifyEqual(testCase,state.TEMPO(4).status,"unresolved");
source.observations(1).score_section = 8;
write_json(fixture.catalog,source);
verifyError(testCase,@() execute_review(testCase,fixture),'OrchestraTempoReview:ManifestMappingMismatch');
end

function state = execute_review(testCase,fixture)
orchestra_tempo_review_overrides = struct('study_path',fixture.root, ...
    'source_catalog_file',fixture.catalog,'review_file',fixture.review, ...
    'output_path',fullfile(fixture.root,'reviewed'),'run_flag',true);
run(testCase.TestData.script);
state = struct('TEMPO',TEMPO,'reviewed_catalog',reviewed_catalog,'catalog_file',catalog_file);
end

function fixture = make_review_fixture()
fixture.root = tempname;
mkdir(fixture.root);
fixture.catalog = fullfile(fixture.root,'candidates.json');
fixture.review = fullfile(fixture.root,'references.csv');
manifest = table((1:4)',["A";"B";"C";"D"], ...
    compose("clip%d.csv",(1:4)'),compose("clip%d.wav",(1:4)'), ...
    'VariableNames',{'index','label','file','audio_file'});
manifest_file = fullfile(fixture.root,'manifest.csv');
writetable(manifest,manifest_file);
base = struct('piece','testpiece','recording','D1R1','segment_index',1, ...
    'segment_label','A','audio_file','','audio_sha256','','audio_duration_s',12, ...
    'manifest_file',manifest_file,'manifest_sha256',hash_file(manifest_file), ...
    'source_csv','','status','needs_review','eligible_flag',false,'tempo_bpm',NaN,'beat_hz',NaN, ...
    'settings_signature',repmat('1',1,64),'mir_commit',repmat('2',1,40), ...
    'mirtempo_sha256',repmat('3',1,64),'screening_pass_flag',false, ...
    'manual_review_required_flag',true,'candidate_bpm',[60 61;120 121;180 181], ...
    'candidate_strength',[1 .9;.8 .7;.6 .5],'whole_candidate_bpm',[60 120 180], ...
    'edge_exclusion_seconds',.05,'usable_start_s',.05, ...
    'usable_end_s',11.95,'usable_duration_s',11.9, ...
    'review_reasons',{{'competing_periodicity_peaks','variable_or_missing_tempo'}}, ...
    'window_start_s',[0 1],'window_end_s',[8 9]);
observations = repmat(base,4,1);
for rowi = 1:4
    audio_file = fullfile(fixture.root,sprintf('clip%d.wav',rowi));
    csv_file = fullfile(fixture.root,sprintf('clip%d.csv',rowi));
    audiowrite(audio_file,.1*sin((1:12*8000)'*2*pi*(200+rowi)/8000),8000);
    writematrix([1 2;3 4],csv_file);
    observations(rowi).segment_index = rowi;
    observations(rowi).segment_label = char(manifest.label(rowi));
    observations(rowi).audio_file = audio_file;
    observations(rowi).audio_sha256 = hash_file(audio_file);
    observations(rowi).source_csv = csv_file;
end
catalog = struct('contract_version',1,'analysis_unit','existing_wav_segment', ...
    'score_section_mapping_applied',false,'observations',observations);
write_json(fixture.catalog,catalog);
fixture.original_catalog_hash = hash_file(fixture.catalog);
fields = {'piece','recording','segment_index','segment_label','audio_file','audio_sha256', ...
    'source_catalog_sha256','manifest_file','manifest_sha256','source_csv','source_csv_sha256', ...
    'reference_status','reference_bpm','reference_bpm_early','reference_bpm_middle','reference_bpm_late', ...
    'early_beat_times_s','middle_beat_times_s','late_beat_times_s','beat_level','reviewer', ...
    'review_date','reference_method','review_evidence','notes'};
references = array2table(strings(4,numel(fields)),'VariableNames',fields);
for rowi = 1:4
    for field = {'piece','recording','segment_index','segment_label','audio_file','audio_sha256', ...
            'manifest_file','manifest_sha256','source_csv'}
        references.(field{1})(rowi) = string(observations(rowi).(field{1}));
    end
    references.source_catalog_sha256(rowi) = string(fixture.original_catalog_hash);
    references.source_csv_sha256(rowi) = string(hash_file(observations(rowi).source_csv));
end
references.reference_status(:) = "unresolved";
references.beat_level(:) = "quarter-note beat";
references.reviewer(:) = "Synthetic test reviewer";
references.review_date(:) = "2026-11-29";
references.reference_method(:) = "manual_listening";
references.review_evidence(:) = "Synthetic fixture, not a production musical reference";
fixture.references = references;
writetable(references,fixture.review);
end

function write_json(path,value)
file_id = fopen(path,'w');
cleanup = onCleanup(@() fclose(file_id)); %#ok<NASGU>
fprintf(file_id,'%s',jsonencode(value));
end

function digest = hash_file(path)
file_id = fopen(path,'rb');
cleanup = onCleanup(@() fclose(file_id)); %#ok<NASGU>
engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(fread(file_id,Inf,'*uint8'));
digest = lower(reshape(dec2hex(typecast(engine.digest(),'uint8'),2)',1,[]));
end
