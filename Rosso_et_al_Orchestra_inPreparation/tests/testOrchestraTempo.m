function tests = testOrchestraTempo
% Run the actual script and pinned MIR on broad/annotated-bound fixtures.
% Truth validates retained candidates; it never selects the study beat level.
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
testCase.TestData.study_path = fileparts(fileparts(mfilename('fullpath')));
testCase.TestData.pipeline_file = fullfile(testCase.TestData.study_path, ...
    'FREQNESS_Orchestra_Tempo.m');
end

function testKnownLevelsUseIdenticalBroadBoundsAndExplicitWindows(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
overrides = fixture_overrides(fixture);
overrides.segment_labels = ["pulse80" "pulse120" "pulse180"];
state = execute_tempo(testCase,overrides);
for rowi = 1:3
    row = state.TEMPO(rowi);
    truth_bpm = [80 120 180];
    verifyEqual(testCase,row.bounds_bpm,[40 300]);
    guard = ceil(.05*11025);
    verifyEqual(testCase,row.edge_exclusion_seconds,.05);
    verifyEqual(testCase,row.edge_exclusion_samples,guard);
    verifyEqual(testCase,row.audio_duration_s,32);
    verifyEqual(testCase,row.analysis_npnts,32*11025);
    verifyEqual(testCase,row.analysis_duration_s,32);
    verifyEqual(testCase,row.usable_npnts,32*11025-2*guard);
    verifyEqual(testCase,row.usable_start_sample,1+guard);
    verifyEqual(testCase,row.usable_end_sample_exclusive,1+32*11025-guard);
    verifyEqual(testCase,row.usable_duration_s,32-2*guard/11025,'AbsTol',1e-12);
    verifyEqual(testCase,row.nframes,24); % Complete windows inside the guarded interval.
    verifyEqual(testCase,row.window_start_s,guard/11025+(0:23),'AbsTol',1e-12);
    verifyEqual(testCase,row.window_end_s,guard/11025+(8:31),'AbsTol',1e-12);
    verifyEqual(testCase,row.frame_times_s,guard/11025+(4:27),'AbsTol',1e-12);
    verifyEqual(testCase,row.window_start_sample,1+guard+(0:23)*11025);
    verifyEqual(testCase,row.window_end_sample_exclusive,1+guard+(8:31)*11025);
    verifyGreaterThanOrEqual(testCase,row.window_start_s,row.usable_start_s);
    verifyLessThanOrEqual(testCase,row.window_end_s,row.usable_end_s);
    verifySize(testCase,row.candidate_bpm,[3 24]);
    verifySize(testCase,row.candidate_strength,[3 24]);
    verifyEqual(testCase,row.frame_bpm,row.candidate_bpm(1,:));
    verifyEqual(testCase,row.whole_primary_bpm,row.whole_candidate_bpm(1));
    % Keep the original 2-BPM accuracy limit, including the 120-BPM case.
    % A broad search may rank another metrical level first; all candidates
    % survive and no truth-informed range, octave move or selection occurs.
    whole_error = min(abs(row.whole_candidate_bpm-truth_bpm(rowi)),[],'omitnan');
    window_errors = min(abs(row.candidate_bpm-truth_bpm(rowi)),[],1,'omitnan');
    verifyLessThanOrEqual(testCase,whole_error,2);
    verifyTrue(testCase,all(isfinite(window_errors)));
    verifyLessThanOrEqual(testCase,max(window_errors),2);
    verifyEqual(testCase,row.status,"needs_review");
    verifyFalse(testCase,row.eligible_flag);
    verifyTrue(testCase,isnan(row.tempo_bpm) && isnan(row.beat_hz));
    verifyTrue(testCase,ismember("manual_beat_level_review_required",row.review_reasons));
    if any(abs(row.frame_bpm-truth_bpm(rowi)) > 2)
        verifyTrue(testCase,any(row.window_competing_peak_flag) || ...
            row.whole_competing_peak_flag || ...
            ismember("variable_or_missing_tempo",row.review_reasons));
        verifyTrue(testCase,isnan(row.tempo_bpm_candidate));
    end
end
catalog = jsondecode(fileread(state.catalog_file));
verifyEqual(testCase,catalog.contract_version,1); % Motion consumer's unchanged outer contract.
verifyEqual(testCase,catalog.estimation_contract_version,4);
verifyEqual(testCase,catalog.settings.contract_version,4);
verifyFalse(testCase,catalog.score_section_mapping_applied);
verifyEqual(testCase,state.TEMPO(2).score_prior_bpm_range,[100 152]);
verifyEqual(testCase,string(catalog.acceptance_policy), ...
    "manual_beat_level_review_required_no_automatic_acceptance");
end

function testAmbiguityAndTempoChangeDoNotBecomeForcedScalars(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
overrides = fixture_overrides(fixture);
overrides.segment_labels = ["ambiguous" "tempo_change"];
state = execute_tempo(testCase,overrides);
ambiguous = state.TEMPO(7);
verifyTrue(testCase,ambiguous.whole_octave_ambiguity_flag || ...
    any(ambiguous.window_octave_ambiguity_flag));
verifyTrue(testCase,ismember("half_double_tempo_ambiguity",ambiguous.review_reasons));
verifyTrue(testCase,ismember("multiple_beat_level_ambiguity",ambiguous.review_reasons));
verifyTrue(testCase,isnan(ambiguous.tempo_bpm_candidate));
verifyFalse(testCase,ambiguous.screening_pass_flag);
changed = state.TEMPO(8);
early = changed.window_end_s <= 16;
late = changed.window_start_s >= 16;
early_errors = min(abs(changed.candidate_bpm(:,early)-80),[],1,'omitnan');
late_errors = min(abs(changed.candidate_bpm(:,late)-120),[],1,'omitnan');
verifyLessThanOrEqual(testCase,max(early_errors),2);
verifyLessThanOrEqual(testCase,max(late_errors),2);
verifyTrue(testCase,ismember("variable_or_missing_tempo",changed.review_reasons));
verifyTrue(testCase,isnan(changed.tempo_bpm_candidate));
verifyFalse(testCase,changed.screening_pass_flag);
verifyFalse(testCase,any([state.TEMPO.eligible_flag]));
end

function testShortSilentMissingAndIncompleteTailKeepTheirMeaning(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
overrides = fixture_overrides(fixture);
overrides.segment_labels = ["short" "silent" "missing" "tail"];
state = execute_tempo(testCase,overrides);
short = state.TEMPO(4);
verifyEqual(testCase,short.audio_duration_s,6);
verifyEqual(testCase,short.nframes,0);
verifySize(testCase,short.candidate_bpm,[3 0]);
verifyEmpty(testCase,short.frame_times_s);
verifyEmpty(testCase,short.window_start_sample);
verifyEqual(testCase,short.whole_analysis_status,"estimated");
verifyTrue(testCase,any(isfinite(short.whole_candidate_bpm)));
verifyTrue(testCase,ismember("short_clip_whole_estimate_only",short.review_reasons));
verifyTrue(testCase,isnan(short.tempo_bpm_candidate));
silent = state.TEMPO(5);
verifyTrue(testCase,ismember("near_silent_audio",silent.review_reasons));
verifyTrue(testCase,all(isnan(silent.candidate_bpm),'all'));
verifyTrue(testCase,all(isnan(silent.whole_candidate_bpm)));
verifyTrue(testCase,all(silent.window_status=="near_silent_audio"));
verifyEqual(testCase,state.TEMPO(6).status,"missing_audio");
tail = state.TEMPO(9);
verifyEqual(testCase,tail.source_audio_srate,48000);
verifyEqual(testCase,tail.analysis_srate,11025);
verifyEqual(testCase,tail.audio_duration_s,10.25);
verifyEqual(testCase,tail.nframes,3);
guard_s = ceil(.05*11025)/11025;
verifyEqual(testCase,tail.window_start_s,guard_s+[0 1 2],'AbsTol',1e-12);
verifyEqual(testCase,tail.window_end_s,guard_s+[8 9 10],'AbsTol',1e-12);
verifyEqual(testCase,tail.frame_times_s,guard_s+[4 5 6],'AbsTol',1e-12);
verifyFalse(testCase,any([state.TEMPO.eligible_flag]));
verifyTrue(testCase,all(isnan([state.TEMPO.beat_hz])));
end

function testZeroAllowedAmbiguityDoesNotRejectZeroObservedAmbiguity(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
overrides = fixture_overrides(fixture);
overrides.segment_labels = "pulse120";
overrides.competing_peak_ratio = 1;
overrides.max_octave_ambiguity_fraction = 0;
state = execute_tempo(testCase,overrides);
row = state.TEMPO(2);
verifyEqual(testCase,row.octave_ambiguity_fraction,0);
verifyEqual(testCase,row.multiple_level_ambiguity_fraction,0);
verifyEqual(testCase,row.competing_peak_fraction,0);
verifyFalse(testCase,row.whole_octave_ambiguity_flag);
verifyFalse(testCase,row.whole_multiple_level_ambiguity_flag);
verifyFalse(testCase,row.whole_competing_peak_flag);
verifyFalse(testCase,any(ismember(["half_double_tempo_ambiguity" ...
    "multiple_beat_level_ambiguity" "competing_periodicity_peaks"],row.review_reasons)));
verifyTrue(testCase,ismember("manual_beat_level_review_required",row.review_reasons));
verifyFalse(testCase,row.eligible_flag);
end

function testCacheReuseAndSourceOrSettingsChangesAreExplicit(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
overrides = fixture_overrides(fixture);
overrides.segment_labels = "short";
first = execute_tempo(testCase,overrides);
row = first.TEMPO(4);
before = dir(row.cache_file);
second = execute_tempo(testCase,overrides);
after = dir(second.TEMPO(4).cache_file);
verifyEqual(testCase,before.datenum,after.datenum);
verifyEqual(testCase,second.TEMPO(4).whole_candidate_bpm,row.whole_candidate_bpm);
verifyEqual(testCase,second.TEMPO(4).manifest_sha256,row.manifest_sha256);
verifyEqual(testCase,strlength(row.audio_sha256),64);
verifyTrue(testCase,endsWith(row.source_csv,"04_short.csv"));
[audio,srate] = audioread(row.audio_file);
audiowrite(row.audio_file,.9*audio,srate);
changed = execute_tempo(testCase,overrides);
verifyNotEqual(testCase,changed.TEMPO(4).audio_sha256,row.audio_sha256);
verifyNotEqual(testCase,changed.TEMPO(4).cache_file,row.cache_file);
verifyTrue(testCase,isfile(row.cache_file));
overrides.hop_seconds = 2;
settings_changed = execute_tempo(testCase,overrides);
verifyNotEqual(testCase,settings_changed.TEMPO(4).settings_signature, ...
    changed.TEMPO(4).settings_signature);
verifyNotEqual(testCase,settings_changed.TEMPO(4).cache_file,changed.TEMPO(4).cache_file);
end

function testAutomaticAcceptanceAndUnknownSettingsAreRejected(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s')); %#ok<NASGU>
overrides = fixture_overrides(fixture);
overrides.enable_automatic_acceptance_flag = true;
verifyError(testCase,@() execute_tempo(testCase,overrides),'OrchestraTempo:ManualReviewRequired');
overrides.enable_automatic_acceptance_flag = false;
overrides.unknown_setting = true;
verifyError(testCase,@() execute_tempo(testCase,overrides),'OrchestraTempo:UnknownSetting');
end

function testZeroMarginMatchesUncroppedMIRAndSeparatesCaches(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
overrides = fixture_overrides(fixture);
overrides.segment_labels = "tail"; % 48 kHz source exercises resampling.
guarded = execute_tempo(testCase,overrides);
overrides.edge_exclusion_seconds = 0;
unguarded = execute_tempo(testCase,overrides);
row = unguarded.TEMPO(9);
verifyEqual(testCase,row.usable_start_s,0);
verifyEqual(testCase,row.usable_end_s,row.analysis_duration_s);
verifyEqual(testCase,row.usable_npnts,row.analysis_npnts);
verifyEqual(testCase,row.window_start_s,[0 1 2]);
verifyEqual(testCase,row.window_end_s,[8 9 10]);
verifyNotEqual(testCase,row.settings_signature,guarded.TEMPO(9).settings_signature);
verifyNotEqual(testCase,row.cache_file,guarded.TEMPO(9).cache_file);
verifyEqual(testCase,row.audio_sha256,guarded.TEMPO(9).audio_sha256);
verifyTrue(testCase,isfile(row.cache_file) && isfile(guarded.TEMPO(9).cache_file));
cached = execute_tempo(testCase,overrides);
verifyEqual(testCase,cached.TEMPO(9).whole_candidate_bpm,row.whole_candidate_bpm);
original_path = path;
path_cleanup = onCleanup(@() path(original_path));
addpath(fullfile(testCase.TestData.study_path,'FREQNESS_Output','_Dependencies', ...
    'mirtoolbox-71d6265151ec4f6bd24773e1412193c4ab9ef972','MIRToolbox'));
[audio,srate] = audioread(row.audio_file);
audio = resample(mean(audio,2),11025,srate);
for analysisi = 1:row.nframes+1
    this_audio = audio;
    expected_bpm = row.whole_candidate_bpm;
    if analysisi > 1
        this_audio = audio(row.window_start_sample(analysisi-1): ...
            row.window_end_sample_exclusive(analysisi-1)-1);
        expected_bpm = row.candidate_bpm(:,analysisi-1);
    end
    audio_object = miraudio(this_audio,11025);
    evalc(['direct = mirtempo(audio_object,''SpectralFlux'',''Autocor'',' ...
        '''Min'',40,''Max'',300,''Total'',3,''Enhanced'',0,''Resonance'',0,''Contrast'',.1);']);
    direct_bpm = mirgetdata(direct);
    verifyEqual(testCase,expected_bpm(1:numel(direct_bpm)),direct_bpm(:),'AbsTol',1e-10);
end
end

function testExcludedEdgeEnergyDoesNotCreateSilentIntervalCandidates(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
audio = zeros(6*11025,1);
audio(1:100) = .8;
audio(end-99:end) = -.8;
audiowrite(fullfile(fixture.recording_folder,'04_short.wav'),audio,11025);
overrides = fixture_overrides(fixture);
overrides.segment_labels = "short";
state = execute_tempo(testCase,overrides);
row = state.TEMPO(4);
verifyGreaterThan(testCase,row.audio_rms,1e-5);
verifyEqual(testCase,row.usable_rms,0);
verifyEqual(testCase,row.whole_analysis_status,"near_silent_audio");
verifyTrue(testCase,ismember("near_silent_audio",row.review_reasons));
verifyTrue(testCase,all(isnan(row.whole_candidate_bpm)));
verifyFalse(testCase,row.eligible_flag);
end

function testDurationScreeningUsesUsableIntervalAndEmptyIsNotSilence(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
files = ["04_short.wav" "05_silent.wav" "09_tail.wav"];
durations = [4.05 8.05 .09];
for filei = 1:numel(files)
    audio = pulse_train(120,durations(filei),11025,1);
    audiowrite(fullfile(fixture.recording_folder,files(filei)),audio,11025);
end
overrides = fixture_overrides(fixture);
overrides.segment_labels = ["short" "silent" "tail"];
state = execute_tempo(testCase,overrides);
short = state.TEMPO(4);
verifyGreaterThan(testCase,short.audio_duration_s,4);
verifyLessThan(testCase,short.usable_duration_s,4);
verifyTrue(testCase,ismember("too_short_for_reliable_tempo",short.review_reasons));
lost_window = state.TEMPO(5);
verifyGreaterThan(testCase,lost_window.audio_duration_s,8);
verifyLessThan(testCase,lost_window.usable_duration_s,8);
verifyEqual(testCase,lost_window.nframes,0);
verifyEmpty(testCase,lost_window.window_start_s);
empty = state.TEMPO(9);
verifyEqual(testCase,empty.usable_npnts,0);
verifyEqual(testCase,empty.usable_duration_s,0);
verifyTrue(testCase,isnan(empty.usable_start_s) && isnan(empty.usable_end_s));
verifyTrue(testCase,isnan(empty.usable_rms));
verifyEqual(testCase,empty.whole_analysis_status,"empty_analysis_interval");
verifyTrue(testCase,ismember("no_audio_after_edge_exclusion",empty.review_reasons));
verifyFalse(testCase,ismember("near_silent_audio",empty.review_reasons));
verifyTrue(testCase,all(isnan(empty.whole_candidate_bpm)));
verifyFalse(testCase,any([state.TEMPO.eligible_flag]));
end

function testInvalidEdgeExclusionIsRejected(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
overrides = fixture_overrides(fixture);
for invalid = {-.01,NaN,Inf,[.05 .1],1i}
    overrides.edge_exclusion_seconds = invalid{1};
    try
        execute_tempo(testCase,overrides);
        verifyFail(testCase,'Invalid edge exclusion was accepted.');
    catch exception
        verifyTrue(testCase,contains(exception.message,'edge_exclusion_seconds'));
    end
end
end

function testSectionPriorsConstrainActualMIRWithoutCopyingAnnotation(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
manifest_file = fullfile(fixture.recording_folder,'segments_manifest.csv');
manifest = readtable(manifest_file,'TextType','string');
manifest.score_section = [9;1;6;nan(6,1)]; % Deliberately unrelated to index/label.
writetable(manifest,manifest_file);
score_table = table(repmat("Bizet",4,1),[1;6;9;9],[125;175;84;84], ...
    'VariableNames',{'Piece','SectionNr','TempoBPM'});
writetable(score_table,fixture.annotations_file);
overrides = fixture_overrides(fixture);
overrides = rmfield(overrides,'bounds_policy'); % Exercise the new default.
overrides.segment_labels = ["pulse80" "pulse120" "pulse180"];
state = execute_tempo(testCase,overrides);
truth_bpms = [80 120 180];
prior_bpms = [84 125 175];
for rowi = 1:3
    row = state.TEMPO(rowi);
    verifyEqual(testCase,row.score_section,manifest.score_section(rowi));
    verifyEqual(testCase,row.score_annotation_bpm,prior_bpms(rowi));
    verifyEqual(testCase,row.bounds_bpm,prior_bpms(rowi)*[.85 1.15],'AbsTol',1e-12);
    verifyEqual(testCase,row.score_prior_status,"matched");
    verifyLessThanOrEqual(testCase,abs(row.whole_primary_bpm-truth_bpms(rowi)),2);
    verifyTrue(testCase,all(isfinite(row.frame_bpm)));
    verifyLessThanOrEqual(testCase,max(abs(row.frame_bpm-truth_bpms(rowi))),2);
    candidates = [row.whole_candidate_bpm row.candidate_bpm];
    candidates = candidates(isfinite(candidates));
    verifyTrue(testCase,all(candidates >= row.bounds_bpm(1) & candidates <= row.bounds_bpm(2)));
    verifyFalse(testCase,row.eligible_flag);
    verifyTrue(testCase,isnan(row.tempo_bpm));
    verifyTrue(testCase,ismember("manual_beat_level_review_required",row.review_reasons));
end
catalog = jsondecode(fileread(state.catalog_file));
verifyTrue(testCase,catalog.score_section_mapping_applied);
verifyEqual(testCase,catalog.annotations_sha256,catalog.settings.annotations_sha256);
end

function testMissingSectionOrAnnotationNeverFallsBackToGlobalBounds(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
overrides = fixture_overrides(fixture);
overrides.bounds_policy = 'score_section';
manifest_file = fullfile(fixture.recording_folder,'segments_manifest.csv');
manifest = readtable(manifest_file,'TextType','string');
manifest.label(1) = "9"; % Numeric old labels are not a score-section crosswalk.
writetable(manifest,manifest_file);
state = execute_tempo(testCase,overrides);
verifyTrue(testCase,all([state.TEMPO.status] == "needs_section_mapping"));
verifyTrue(testCase,all([state.TEMPO.whole_analysis_status] == "not_run"));
verifyTrue(testCase,all(strlength([state.TEMPO.cache_file]) == 0));
verifyTrue(testCase,all(isnan([state.TEMPO.bounds_bpm])));
manifest.score_section = nan(9,1);
writetable(manifest,manifest_file);
state = execute_tempo(testCase,overrides);
verifyTrue(testCase,all([state.TEMPO.status] == "needs_section_mapping"));
manifest.score_section = [999;nan(8,1)];
writetable(manifest,manifest_file);
state = execute_tempo(testCase,overrides);
verifyEqual(testCase,state.TEMPO(1).status,"needs_score_annotation");
verifyTrue(testCase,all(isnan([state.TEMPO.beat_hz])));
verifyFalse(testCase,any([state.TEMPO.eligible_flag]));
end

function testAnnotatedBoundaryEstimateAndMissingPeakRemainUnaccepted(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
manifest_file = fullfile(fixture.recording_folder,'segments_manifest.csv');
manifest = readtable(manifest_file);
manifest.score_section = ones(9,1);
writetable(manifest,manifest_file);
score_table = table("Bizet",1,106,'VariableNames',{'Piece','SectionNr','TempoBPM'});
writetable(score_table,fixture.annotations_file);
overrides = fixture_overrides(fixture);
overrides.bounds_policy = 'score_section';
overrides.segment_labels = "tail";
state = execute_tempo(testCase,overrides);
row = state.TEMPO(9);
% A peak too close to a restricted lag endpoint can be absent. Do not force
% the annotation, widen bounds, or reinterpret that absence as zero BPM.
verifyEqual(testCase,row.whole_analysis_status,"no_periodicity_peak");
verifyTrue(testCase,isnan(row.whole_primary_bpm));
verifyFalse(testCase,row.screening_pass_flag);
verifyTrue(testCase,isnan(row.tempo_bpm_candidate));
score_table.TempoBPM = 110;
writetable(score_table,fixture.annotations_file);
overrides.boundary_fraction = .06; % Warn within 6% of these section bounds.
state = execute_tempo(testCase,overrides);
row = state.TEMPO(9);
verifyLessThanOrEqual(testCase,abs(row.whole_primary_bpm-120),2);
verifyTrue(testCase,ismember("tempo_near_search_boundary",row.review_reasons));
verifyFalse(testCase,row.screening_pass_flag);
verifyTrue(testCase,isnan(row.tempo_bpm_candidate));
end

function testSectionAnnotationAndToleranceChangesSeparateCaches(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
manifest_file = fullfile(fixture.recording_folder,'segments_manifest.csv');
manifest = readtable(manifest_file);
manifest.score_section = ones(9,1);
writetable(manifest,manifest_file);
score_table = table(["Bizet";"Bizet"],[1;9],[120;120], ...
    'VariableNames',{'Piece','SectionNr','TempoBPM'});
writetable(score_table,fixture.annotations_file);
overrides = fixture_overrides(fixture);
overrides.bounds_policy = 'score_section';
overrides.segment_labels = "short";
first = execute_tempo(testCase,overrides);
before = dir(first.TEMPO(4).cache_file);
reused = execute_tempo(testCase,overrides);
after = dir(reused.TEMPO(4).cache_file);
verifyEqual(testCase,before.datenum,after.datenum);
manifest.score_section(4) = 9;
writetable(manifest,manifest_file);
remapped = execute_tempo(testCase,overrides);
verifyNotEqual(testCase,first.TEMPO(4).cache_file,remapped.TEMPO(4).cache_file);
score_table.TempoBPM(2) = 122;
writetable(score_table,fixture.annotations_file);
reannotated = execute_tempo(testCase,overrides);
verifyNotEqual(testCase,remapped.TEMPO(4).settings_signature,reannotated.TEMPO(4).settings_signature);
overrides.annotation_relative_tolerance = .1;
narrower = execute_tempo(testCase,overrides);
verifyNotEqual(testCase,reannotated.TEMPO(4).cache_file,narrower.TEMPO(4).cache_file);
verifyEqual(testCase,narrower.TEMPO(4).bounds_bpm,122*[.9 1.1],'AbsTol',1e-12);
verifyTrue(testCase,all(isfile([first.TEMPO(4).cache_file remapped.TEMPO(4).cache_file ...
    reannotated.TEMPO(4).cache_file narrower.TEMPO(4).cache_file])));
end

function testInconsistentPriorsAndMalformedMappingsAreRejected(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
overrides = fixture_overrides(fixture);
overrides.bounds_policy = 'score_section';
score_table = table(["Bizet";"Bizet"],[1;1],[100;152], ...
    'VariableNames',{'Piece','SectionNr','TempoBPM'});
writetable(score_table,fixture.annotations_file);
verifyError(testCase,@() execute_tempo(testCase,overrides),'OrchestraTempo:ConflictingAnnotations');
score_table.TempoBPM(:) = 100;
writetable(score_table,fixture.annotations_file);
manifest_file = fullfile(fixture.recording_folder,'segments_manifest.csv');
manifest = readtable(manifest_file);
manifest.score_section = [1.5;nan(8,1)];
writetable(manifest,manifest_file);
verifyError(testCase,@() execute_tempo(testCase,overrides),'OrchestraTempo:InvalidSectionMapping');
overrides.annotations_file = fullfile(fixture.root,'missing_annotations.csv');
verifyError(testCase,@() execute_tempo(testCase,overrides),'OrchestraTempo:MissingAnnotations');
end

function testRossiniSlowConcertUsesOnlyItsExplicitWiderPrior(testCase)
fixture = make_tempo_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
recordings = ["sivigliafullconcert-1_swapfixed_intervalfixed" ...
    "sivigliafullconcert-2_swapfixed_intervalfixed"];
manifest = readtable(fullfile(fixture.recording_folder,'segments_manifest.csv'),'TextType','string');
manifest = manifest(4,:); % Known 120-BPM WAV; deliberately higher score prior.
manifest.score_section = 1;
writetable(manifest,fullfile(fixture.recording_folder,'segments_manifest.csv'));
for recordingi = 1:2
    target = fullfile(fixture.data_path,'Siviglia',recordings(recordingi));
    mkdir(fileparts(target));
    copyfile(fixture.recording_folder,target);
end
priors = table(["Bizet";"Rossini"],[1;1],[150;150], ...
    'VariableNames',{'Piece','SectionNr','TempoBPM'});
writetable(priors,fixture.annotations_file);
overrides = fixture_overrides(fixture);
overrides.bounds_policy = 'score_section';
overrides.pieces = ["carmen" "siviglia"];
overrides.recordings = strings(0,1);
state = execute_tempo(testCase,overrides);
slow = state.TEMPO([state.TEMPO.recording] == recordings(2));
standard = state.TEMPO([state.TEMPO.recording] ~= recordings(2));
verifyEqual(testCase,slow.bounds_bpm,150*[.75 1.25]);
verifyEqual(testCase,slow.recording_tempo_condition,"deliberately_slower");
verifyTrue(testCase,contains(slow.recording_tempo_override_source,'PK email 2026-12-03'));
verifyLessThanOrEqual(testCase,min(abs(slow.whole_candidate_bpm-120),[],'omitnan'),2);
for rowi = 1:numel(standard)
    verifyEqual(testCase,standard(rowi).bounds_bpm,150*[.85 1.15]);
    verifyEqual(testCase,standard(rowi).recording_tempo_condition,"standard_prior");
end
verifyFalse(testCase,any([state.TEMPO.eligible_flag]));
overrides.recording_tempo_overrides = [];
disabled = execute_tempo(testCase,overrides);
slow_disabled = disabled.TEMPO([disabled.TEMPO.recording] == recordings(2));
verifyEqual(testCase,slow_disabled.bounds_bpm,150*[.85 1.15]);
verifyNotEqual(testCase,slow.cache_file,slow_disabled.cache_file);
verifyTrue(testCase,isfile(slow.cache_file));
end

function state = execute_tempo(testCase,overrides)
pipeline_file = testCase.TestData.pipeline_file;
orchestra_tempo_overrides = overrides; %#ok<NASGU>
original_path = path;
cleanup = onCleanup(@() path(original_path)); %#ok<NASGU>
evalc('run(pipeline_file)');
state = struct('TEMPO',TEMPO,'catalog_file',catalog_file); %#ok<NODEF>
end

function overrides = fixture_overrides(fixture)
overrides = struct('data_path',fixture.data_path, ...
    'output_path',fullfile(fixture.root,'outputs'), ...
    'annotations_file',fixture.annotations_file,'run_flag',true, ...
    'enable_automatic_acceptance_flag',false,'bounds_policy','global', ...
    'bounds_bpm',[40 300],'pieces',"carmen", ...
    'recordings',"synthetic",'segment_labels',strings(0,1));
end

function fixture = make_tempo_fixture()
fixture.root = tempname;
fixture.data_path = fullfile(fixture.root,'segments');
fixture.recording_folder = fullfile(fixture.data_path,'Carmen','synthetic');
mkdir(fixture.recording_folder);
labels = ["pulse80";"pulse120";"pulse180";"short";"silent"; ...
    "missing";"ambiguous";"tempo_change";"tail"];
durations = [32;32;32;6;12;6;32;32;10.25];
audio_files = compose('%02d_',1:9)'+labels+".wav";
csv_files = replace(audio_files,'.wav','.csv');
for rowi = [1:5 7:9]
    srate = 11025;
    if rowi == 9, srate = 48000; end
    if rowi <= 3
        truths = [80 120 180];
        audio = pulse_train(truths(rowi),durations(rowi),srate,1);
    elseif rowi == 5
        audio = zeros(durations(rowi)*srate,1);
    elseif rowi == 7
        audio = pulse_train(120,durations(rowi),srate,[1 .9]);
    elseif rowi == 8
        audio = [pulse_train(80,16,srate,1);pulse_train(120,16,srate,1)];
    else
        audio = pulse_train(120,durations(rowi),srate,1);
    end
    audiowrite(fullfile(fixture.recording_folder,audio_files(rowi)),audio,srate);
end
manifest = table((1:9)',labels,audio_files,csv_files,zeros(9,1),durations, ...
    'VariableNames',{'index','label','audio_file','file','audio_start_s','audio_end_s'});
writetable(manifest,fullfile(fixture.recording_folder,'segments_manifest.csv'));
score_table = table(["Bizet";"Bizet"],[1;9],[100;152], ...
    'VariableNames',{'Piece','SectionNr','TempoBPM'});
fixture.annotations_file = fullfile(fixture.root,'score_context.csv');
writetable(score_table,fixture.annotations_file);
end

function audio = pulse_train(bpm,duration_s,srate,accents)
audio = zeros(round(duration_s*srate),1);
pulse_time = (0:round(.07*srate)-1)'/srate;
pulse = .8*sin(2*pi*1000*pulse_time).*exp(-60*pulse_time);
beat_times = 0:60/bpm:duration_s-.07;
for beati = 1:numel(beat_times)
    idx_samples = round(beat_times(beati)*srate)+(1:numel(pulse));
    audio(idx_samples) = accents(mod(beati-1,numel(accents))+1)*pulse;
end
end
