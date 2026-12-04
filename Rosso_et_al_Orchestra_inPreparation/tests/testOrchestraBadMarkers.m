function tests = testOrchestraBadMarkers
% Reviewed movement-window inactivity calls the shared toolbox noise feature.
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
path_study = fileparts(fileparts(mfilename('fullpath')));
testCase.TestData.pipeline_file = fullfile(path_study,'FREQNESS_Orchestra_Main.m');
testCase.TestData.pipeline_text = fileread(testCase.TestData.pipeline_file);
end

function testTrackIdsMapToMarkerPositionsAcrossContexts(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
source_hash = sha256_file(fixture.full_file);
for calibration = ["physical" "legacy"]
    for context = ["continuous_recording" "cropped_segment"]
        state = execute_pipeline(testCase,fixture,true,context,calibration);
        verifyEqual(testCase,nnz(state.SEG.Status == "saved"),2);
        for segi = 1:2
            saved = load(state.SEG.CoreFile(segi));
            idx_cov = fixture.bounds(segi,1):fixture.bounds(segi,2);
            input = fixture.xyz;
            bad_segments = setdiff(1:size(input,2),idx_cov);
            if context == "cropped_segment"
                input = input(:,idx_cov);
                bad_segments = [];
            end
            bad_markers = zeros(1,0);
            if segi == 1; bad_markers = 2; end % CSV ID 7 occupies marker position 2.
            expected = FREQNESS_NetworkEstimation_Mocap(input,saved.frex,25, ...
                'ncomps',2,'fwidth',saved.GED.fwhm,'interpolate_gaps',false, ...
                'bad_segments',bad_segments,'bad_markers',bad_markers, ...
                'bad_marker_noise_ratio',1e-6,'bad_marker_seed',0);
            verifyEqual(testCase,saved.GED.evals,expected.evals,'AbsTol',1e-12);
            verifyEqual(testCase,saved.GED.pats,expected.pats,'AbsTol',1e-12);
            verifyEqual(testCase,saved.GED.ts,expected.ts,'AbsTol',1e-12);
            verifyEqual(testCase,size(saved.GED.evals),[9 3]);
            verifyEqual(testCase,size(saved.GED.ts),[2 size(input,2) 3]);
            verifyEqual(testCase,saved.GED.bad_markers,bad_markers);
            verifyEqual(testCase,saved.marker_noise_info,saved.GED.bad_marker_info);
            verifyEqual(testCase,saved.marker_position,fixture.xyz(:,idx_cov(1)));
            verifyEqual(testCase,saved.analysis_info.marker_noise.bad_markers,bad_markers);
            verifyEqual(testCase,saved.analysis_info.marker_noise.catalog_sha256, ...
                string(sha256_file(fixture.activity_file)));
            if segi == 1
                verifyEqual(testCase,saved.analysis_info.marker_noise.excluded_track_ids,7);
                verifyEqual(testCase,saved.analysis_info.marker_noise.partial_track_ids,42);
            end
        end
    end
end
verifyEqual(testCase,sha256_file(fixture.full_file),source_hash);
end

function testOptInCachesAndAllActiveWindowPreserveResults(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
baseline = execute_pipeline(testCase,fixture,false,"continuous_recording","physical",true);
baseline_full_hash = sha256_file(baseline.FULL.CoreFile(1));
baseline_segment_hash = sha256_file(baseline.SEG.CoreFile(1));
enabled = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",true);
verifyEqual(testCase,enabled.FULL.Status,"existing");
verifyEqual(testCase,baseline.CFG.block1.output_path,enabled.CFG.block1.output_path);
verifyNotEqual(testCase,baseline.CFG.block2.output_path,enabled.CFG.block2.output_path);
verifyTrue(testCase,contains(enabled.CFG.block2.output_path,'_inactive_noise_'));
all_active = load(enabled.SEG.CoreFile(2),'GED');
original = load(baseline.SEG.CoreFile(2),'GED');
verifyEqual(testCase,all_active.GED.evals,original.GED.evals);
verifyEqual(testCase,all_active.GED.pats,original.GED.pats);
verifyEqual(testCase,all_active.GED.ts,original.GED.ts);
resumed = execute_pipeline(testCase,fixture,true,"continuous_recording","physical");
verifyEqual(testCase,nnz(resumed.SEG.Status == "existing"),2);
changed_seed = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",false,false,"hz",1e-6,9);
changed_ratio = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",false,false,"hz",1e-5,0);
verifyNotEqual(testCase,changed_seed.CFG.block2.output_path,enabled.CFG.block2.output_path);
verifyNotEqual(testCase,changed_ratio.CFG.block2.output_path,enabled.CFG.block2.output_path);
catalog = jsondecode(fileread(fixture.activity_file));
catalog.observations(1).annotation_source = 'Revised reviewed source';
write_json(fixture.activity_file,catalog);
changed_catalog = execute_pipeline(testCase,fixture,true,"continuous_recording","physical");
verifyNotEqual(testCase,changed_catalog.CFG.block2.output_path,enabled.CFG.block2.output_path);
verifyEqual(testCase,sha256_file(baseline.FULL.CoreFile(1)),baseline_full_hash);
verifyEqual(testCase,sha256_file(baseline.SEG.CoreFile(1)),baseline_segment_hash);
end

function testUnknownAndMissingActivityCannotBecomeAllActive(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
catalog = jsondecode(fileread(fixture.activity_file));
catalog.observations(1).playing_status{2} = 'unknown';
catalog.observations(2).status = 'pending';
write_json(fixture.activity_file,catalog);
state = execute_pipeline(testCase,fixture,true,"continuous_recording","physical");
verifyEqual(testCase,nnz(state.SEG.Status == "activity_review"),2);
verifyEqual(testCase,nnz(state.SEG.Status == "saved"),0);
verifyTrue(testCase,all(strlength(state.SEG.ActivityReviewReason)>0));
catalog.observations = [];
write_json(fixture.activity_file,catalog);
missing = execute_pipeline(testCase,fixture,true,"cropped_segment","physical");
verifyEqual(testCase,missing.SEG.ActivityStatus,repmat("missing_catalog_row",2,1));
delete(fixture.activity_file);
verifyError(testCase,@() execute_pipeline(testCase,fixture,true,"continuous_recording","physical"), ...
    'Orchestra:ActivityCatalogRequired');
% Unused activity configuration must not gate the established analysis.
unmasked = execute_pipeline(testCase,fixture,false,"continuous_recording","physical");
verifyEqual(testCase,nnz(unmasked.SEG.Status == "saved"),2);
end

function testRejectStaleManifestTrackOrderAndDuplicateKeys(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
original = jsondecode(fileread(fixture.activity_file));
catalog = original; catalog.observations(1).manifest_sha256 = repmat('0',1,64);
write_json(fixture.activity_file,catalog);
verifyError(testCase,@() execute_pipeline(testCase,fixture,true,"continuous_recording","physical"), ...
    'Orchestra:ActivityManifestMismatch');
catalog = original; catalog.observations(1).track_ids = [7;11;42];
write_json(fixture.activity_file,catalog);
verifyError(testCase,@() execute_pipeline(testCase,fixture,true,"cropped_segment","physical"), ...
    'Orchestra:ActivityTrackMismatch');
catalog = original; catalog.observations(1).playing_status{1} = 'assumed_active';
write_json(fixture.activity_file,catalog);
verifyError(testCase,@() execute_pipeline(testCase,fixture,true,"continuous_recording","physical"), ...
    'Orchestra:InvalidActivityCatalog');
catalog = original; catalog.observations(2) = catalog.observations(1);
write_json(fixture.activity_file,catalog);
verifyError(testCase,@() execute_pipeline(testCase,fixture,true,"continuous_recording","physical"), ...
    'Orchestra:InvalidActivityCatalog');
catalog = original; catalog.observations(1).playing_status(:) = {'inactive'};
write_json(fixture.activity_file,catalog);
verifyError(testCase,@() execute_pipeline(testCase,fixture,true,"continuous_recording","physical"), ...
    'Orchestra:NoActiveMarkers');
end

function testCatalogRecordsNoiseWithoutChangingMusicianLayout(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
state = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",false,true);
catalog_path = fullfile(state.CFG.block3.segment_output_path,'segment_piece');
selection = jsondecode(fileread(fullfile(catalog_path,'figure_catalog_selection.json')));
catalog = jsondecode(fileread(fullfile(catalog_path,selection.catalog)));
verifyEqual(testCase,string(catalog.settings.marker_noise_policy),"independent_white_noise");
verifyEqual(testCase,[catalog.observations.replaced_marker_count],[1 0]);
verifyTrue(testCase,catalog.overlays.marker_noise_flag);
verifyEqual(testCase,catalog.overlays.replaced_marker_counts,[1;0]);
verifyTrue(testCase,contains(string(catalog.overlays.title),"Inactive markers replaced with noise"));
for segi = 1:2
    observation = catalog.observations(segi);
    verifyEqual(testCase,observation.ntracks,3);
    verifyEqual(testCase,string(observation.marker_noise.scope),"complete_filtering_input");
    verifyEqual(testCase,observation.marker_noise.toolbox_info.seed,0);
    verifyTrue(testCase,all(isfile(string(observation.figure_files))));
end
end

function testProvisionalBeatAndActivityReviewsRemainSeparate(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
state = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",false,false,"beat");
verifyEqual(testCase,nnz(state.SEG.Status == "saved"),2);
saved = load(state.SEG.CoreFile(1),'GED','analysis_info');
verifyEqual(testCase,saved.analysis_info.normalization_status,"provisional");
verifyEqual(testCase,saved.analysis_info.marker_noise.activity_status,"reviewed");
verifyEqual(testCase,saved.analysis_info.tempo_provenance.audio_alignment_status,"unresolved");
verifyFalse(testCase,saved.analysis_info.tempo_provenance.observation.eligible_flag);
verifyEqual(testCase,saved.GED.bad_markers,2);
verifyEqual(testCase,saved.GED.frex_norm,[.5;1;2],'AbsTol',1e-12);
end

function testThresholdComplementsMatchToolboxAndKeepEqualityInPlaying(testCase)
fixture = make_threshold_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
for calibration = ["physical" "legacy"]
    for context = ["continuous_recording" "cropped_segment"]
        state = execute_pipeline(testCase,fixture,true,context,calibration,false,false,"hz",1e-6,0,["playing" "silent"]);
        verifyEqual(testCase,numel(state.SEG_RUNS),2);
        verifyNotEqual(testCase,state.CFG.block2.orchestra_runs(1).output_path, ...
            state.CFG.block2.orchestra_runs(2).output_path);
        for modei = 1:2
            row = state.SEG_RUNS{modei}(1,:);
            saved = load(row.CoreFile);
            excluded = 2;
            if modei == 2; excluded = [1 3]; end
            verifyEqual(testCase,saved.GED.bad_markers,excluded);
            verifyEqual(testCase,saved.analysis_info.marker_noise.playing_threshold,.20);
            track_ids = [11 7 42];
            verifyEqual(testCase,saved.analysis_info.marker_noise.retained_track_ids, ...
                track_ids(setdiff(1:3,excluded)));
            input = fixture.xyz;
            bounds = fixture.bounds(1,1):fixture.bounds(1,2);
            bad_segments = setdiff(1:size(input,2),bounds);
            if context == "cropped_segment"; input = input(:,bounds); bad_segments = []; end
            expected = FREQNESS_NetworkEstimation_Mocap(input,saved.frex,25, ...
                'ncomps',2,'fwidth',saved.GED.fwhm,'interpolate_gaps',false, ...
                'bad_segments',bad_segments,'bad_markers',excluded, ...
                'bad_marker_noise_ratio',1e-6,'bad_marker_seed',0);
            verifyEqual(testCase,saved.GED.evals,expected.evals,'AbsTol',1e-12);
            verifyEqual(testCase,saved.GED.pats,expected.pats,'AbsTol',1e-12);
            verifyEqual(testCase,size(saved.GED.evals),[9 3]);
        end
        verifyEqual(testCase,state.SEG_RUNS{2}.Status(2),"no_retained_markers");
        verifyEqual(testCase,state.SEG_RUNS{2}.RetainedMarkers(2),0);
        verifyEqual(testCase,state.SEG_RUNS{2}.CoreFile(2),"");
    end
end
end

function testThresholdChangesCachesAndUnknownProportionsHoldBothModes(testCase)
fixture = make_threshold_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
first = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",true,false,"hz",1e-6,0,["playing" "silent"]);
second = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",true,false,"hz",1e-6,0,["playing" "silent"]);
verifyEqual(testCase,second.FULL.Status,"existing");
verifyEqual(testCase,second.SEG_RUNS{1}.Status,repmat("existing",2,1));
changed = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",true,false,"hz",1e-6,0,["playing" "silent"],.21);
verifyEqual(testCase,changed.FULL.Status,"existing");
verifyNotEqual(testCase,changed.CFG.block2.output_path,first.CFG.block2.output_path);
saved = load(changed.SEG_RUNS{1}.CoreFile(1));
verifyEqual(testCase,saved.GED.bad_markers,[1 2]); % Exactly .20 no longer retained.
catalog = jsondecode(fileread(fixture.activity_file));
original = catalog;
catalog.observations(1).playing_proportion(2) = NaN;
write_json(fixture.activity_file,catalog);
held = execute_pipeline(testCase,fixture,true,"cropped_segment","physical",false,false,"hz",1e-6,0,["playing" "silent"]);
verifyEqual(testCase,held.SEG_RUNS{1}.Status(1),"activity_review");
verifyEqual(testCase,held.SEG_RUNS{2}.Status(1),"activity_review");
catalog = original; catalog.observations(1).playing_proportion(2) = 20;
write_json(fixture.activity_file,catalog);
verifyError(testCase,@() execute_pipeline(testCase,fixture,true,"cropped_segment","physical",false,false,"hz",1e-6,0,"playing"), ...
    'Orchestra:InvalidActivityProportion');
catalog = original; catalog.observations(1).score_section = 88;
write_json(fixture.activity_file,catalog);
verifyError(testCase,@() execute_pipeline(testCase,fixture,true,"cropped_segment","physical",false,false,"hz",1e-6,0,"playing"), ...
    'Orchestra:ActivitySectionMismatch');
end

function testThresholdCatalogsAndBeatNormalizationKeepModesSeparate(testCase)
fixture = make_threshold_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
state = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",false,true,"beat",1e-6,0,["playing" "silent"]);
for modei = 1:2
    path = fullfile(state.CFG.block2.orchestra_runs(modei).visual_path,'segment_piece');
    selection = jsondecode(fileread(fullfile(path,'figure_catalog_selection.json')));
    catalog = jsondecode(fileread(fullfile(path,selection.catalog)));
    verifyEqual(testCase,string(catalog.settings.orchestra_mode),state.CFG.block2.orchestra_runs(modei).mode);
    verifyEqual(testCase,catalog.settings.playing_threshold,.20);
    verifyEqual(testCase,numel(catalog.observations),3-modei);
    verifyTrue(testCase,contains(lower(string(catalog.overlays.title)),state.CFG.block2.orchestra_runs(modei).mode));
    saved = load(state.SEG_RUNS{modei}.CoreFile(1));
    verifyEqual(testCase,saved.GED.frex_norm,[.5;1;2],'AbsTol',1e-12);
    verifyEqual(testCase,saved.analysis_info.normalization_status,"provisional");
end
end

function testEmptySilentPopulationExportsAnEmptyCatalog(testCase)
fixture = make_threshold_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
catalog = jsondecode(fileread(fixture.activity_file));
catalog.observations(1).playing_proportion = [1 1 1];
write_json(fixture.activity_file,catalog);
state = execute_pipeline(testCase,fixture,true,"continuous_recording","physical",false,true,"hz",1e-6,0,["playing" "silent"]);
verifyEqual(testCase,state.SEG_RUNS{2}.Status,repmat("no_retained_markers",2,1));
path = fullfile(state.CFG.block2.orchestra_runs(2).visual_path,'segment_piece');
selection = jsondecode(fileread(fullfile(path,'figure_catalog_selection.json')));
empty_catalog = jsondecode(fileread(fullfile(path,selection.catalog)));
verifyEmpty(testCase,empty_catalog.observations);
verifyEmpty(testCase,empty_catalog.overlays);
verifyEqual(testCase,string(empty_catalog.settings.orchestra_mode),"silent");
end

function testProvisionalActivityRequiresOptInAndPreservesStatus(testCase)
fixture = make_threshold_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
catalog = jsondecode(fileread(fixture.activity_file));
catalog.assignment_policy = 'provisional_subgroup';
for rowi = 1:numel(catalog.observations)
    catalog.observations(rowi).status = 'provisional';
end
write_json(fixture.activity_file,catalog);
blocked = execute_pipeline(testCase,fixture,true,"continuous_recording","physical", ...
    false,false,"hz",1e-6,0,["playing" "silent"]);
verifyTrue(testCase,all(blocked.SEG_RUNS{1}.Status=="activity_review"));
allowed = execute_pipeline(testCase,fixture,true,"continuous_recording","physical", ...
    false,true,"hz",1e-6,0,["playing" "silent"],.20,"provisional_subgroup");
for modei = 1:2
    saved = load(allowed.SEG_RUNS{modei}.CoreFile(1));
    verifyEqual(testCase,saved.analysis_info.marker_noise.activity_status,"provisional");
    verifyEqual(testCase,saved.analysis_info.coordinate_policy,"csv_xy_zero_z_with_provisional_inactive_marker_noise");
    verifyEqual(testCase,saved.analysis_info.marker_noise.assignment_policy,"provisional_subgroup");
end
playing = load(allowed.SEG_RUNS{1}.CoreFile(1));
silent = load(allowed.SEG_RUNS{2}.CoreFile(1));
verifyEqual(testCase,playing.GED.bad_markers,2);
verifyEqual(testCase,silent.GED.bad_markers,[1 3]);
end

function testCompactCoreOnlyOmitsProjectedTimeSeries(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
full = execute_pipeline(testCase,fixture,false,"continuous_recording","physical",true);
compact = execute_pipeline(testCase,fixture,false,"continuous_recording","physical", ...
    true,false,"hz",1e-6,0,"inactive_only",.20,"reviewed",false);
verifyNotEqual(testCase,full.CFG.common.results_path,compact.CFG.common.results_path);
original_files = [full.FULL.CoreFile; full.SEG.CoreFile];
compact_files = [compact.FULL.CoreFile; compact.SEG.CoreFile];
for filei = 1:numel(original_files)
    original = load(original_files(filei),'GED');
    saved = load(compact_files(filei),'GED','analysis_info');
    verifyNotEmpty(testCase,original.GED.ts);
    verifyEmpty(testCase,saved.GED.ts);
    verifyEqual(testCase,saved.analysis_info.timeseries_storage,"omitted_after_estimation");
    verifyEqual(testCase,rmfield(original.GED,'ts'), ...
        rmfield(saved.GED,{'ts','timeseries_storage'}));
end
end

function fixture = make_threshold_fixture()
fixture = make_fixture();
manifest = readtable(fixture.manifest_file,'TextType','string');
manifest.score_section = [9;1]; % Explicit PK IDs, not inferred segment indices.
writetable(manifest,fixture.manifest_file);
catalog = jsondecode(fileread(fixture.activity_file));
catalog.contract_version = 2;
catalog.observations = rmfield(catalog.observations,'playing_status');
tempo = jsondecode(fileread(fixture.tempo_file));
for rowi = 1:2
    catalog.observations(rowi).manifest_sha256 = sha256_file(fixture.manifest_file);
    catalog.observations(rowi).score_section = manifest.score_section(rowi);
    catalog.observations(rowi).proportion_basis = 'bars_played';
    catalog.observations(rowi).playing_proportion = [.20 .199 1];
    if rowi == 2; catalog.observations(rowi).playing_proportion = [1 .8 1]; end
    tempo.observations(rowi).manifest_sha256 = sha256_file(fixture.manifest_file);
end
write_json(fixture.activity_file,catalog);
write_json(fixture.tempo_file,tempo);
end

function fixture = make_fixture()
fixture.root = tempname;
fixture.data_path = fullfile(fixture.root,'data');
fixture.output_path = fullfile(fixture.root,'outputs');
fixture.activity_file = fullfile(fixture.root,'activity_catalog.json');
fixture.tempo_file = fullfile(fixture.root,'tempo_catalog.json');
fixture.bounds = [1 80;101 200];
recording = "carmenD2-full-R1_swapfixed_intervalfixed";
path_full = fullfile(fixture.data_path,'full-piece-data-fixed-despiked','carmen');
path_segment = fullfile(fixture.data_path,'segment-piece-data-fixed-despiked','Carmen',recording);
mkdir(path_full); mkdir(path_segment);
fixture.full_file = fullfile(path_full,recording+".csv");
fixture.manifest_file = fullfile(path_segment,'segments_manifest.csv');
time = (0:199)'/25;
values = [(1:200)' 3+sin(2*pi*.8*time) 5+cos(2*pi*1.1*time) ...
    7+sin(2*pi*1.7*time) 9+cos(2*pi*.6*time) ...
    11+sin(2*pi*2.1*time) 13+cos(2*pi*.4*time)];
data = array2table(values,'VariableNames',{'frame','11x','11y','7x','7y','42x','42y'});
writetable(data,fixture.full_file);
data = readtable(fixture.full_file,'VariableNamingRule','preserve');
fixture.xyz = zeros(9,200);
fixture.xyz(1:3:end,:) = data{:,2:2:end}';
fixture.xyz(2:3:end,:) = data{:,3:2:end}';
labels = ["Start";"A"];
files = ["01_Start.csv";"02_A.csv"];
audio_files = replace(files,".csv",".wav");
manifest = table((1:2)',labels,fixture.bounds(:,1)-1,fixture.bounds(:,2), ...
    diff(fixture.bounds,1,2)+1,files,audio_files, ...
    'VariableNames',{'index','label','start_row_index','end_row_index_exclusive','frames','file','audio_file'});
writetable(manifest,fixture.manifest_file);
activity_rows = cell(2,1); tempo_rows = cell(2,1);
for segi = 1:2
    idx_section = fixture.bounds(segi,1):fixture.bounds(segi,2);
    source_csv = fullfile(path_segment,files(segi));
    writetable(data(idx_section,:),source_csv);
    statuses = ["active" "inactive" "partial"];
    if segi == 2; statuses(:) = "active"; end
    activity_rows{segi} = struct('piece','carmen','recording',char(recording), ...
        'segment_index',segi,'segment_label',char(labels(segi)), ...
        'manifest_sha256',sha256_file(fixture.manifest_file),'status','reviewed', ...
        'track_ids',[11 7 42],'playing_status',statuses,'annotation_source','Synthetic reviewed fixture');
    audio_file = fullfile(path_segment,audio_files(segi));
    audiowrite(audio_file,zeros(numel(idx_section)*320,1),8000);
    tempo_rows{segi} = struct('piece','carmen','recording',char(recording), ...
        'segment_index',segi,'segment_label',char(labels(segi)), ...
        'audio_file',char(audio_file),'audio_sha256',sha256_file(audio_file), ...
        'audio_duration_s',numel(idx_section)/25,'tempo_bpm',NaN,'beat_hz',NaN, ...
        'source_csv',char(source_csv),'manifest_sha256',sha256_file(fixture.manifest_file), ...
        'eligible_flag',false,'status','needs_review','manual_review_required_flag',true, ...
        'whole_primary_bpm',120,'whole_analysis_status','estimated', ...
        'method','mirtempo_spectralflux_autocor_explicit_windows_untracked', ...
        'review_reasons','synthetic_unverified');
end
write_json(fixture.activity_file,struct('contract_version',1, ...
    'analysis_unit','existing_movement_segment','observations',vertcat(activity_rows{:})));
write_json(fixture.tempo_file,struct('contract_version',1,'analysis_unit','existing_wav_segment', ...
    'score_section_mapping_applied',false,'settings_signature','synthetic_fixture', ...
    'mir_commit','synthetic_no_MIR','mirtempo_sha256',repmat('0',1,64), ...
    'observations',vertcat(tempo_rows{:})));
end

function state = execute_pipeline(testCase,fixture,enabled,context,calibration,run_full,run_visual,reference,ratio,seed,modes,threshold,activity_policy,save_timeseries)
if nargin < 6; run_full = false; end
if nargin < 7; run_visual = false; end
if nargin < 8; reference = "hz"; end
if nargin < 9; ratio = 1e-6; end
if nargin < 10; seed = 0; end
if nargin < 11; modes = "inactive_only"; end
if nargin < 12; threshold = .20; end
if nargin < 13; activity_policy = "reviewed"; end
if nargin < 14; save_timeseries = true; end
code = testCase.TestData.pipeline_text;
start = strfind(code,'%% BLOCK 0 -'); code = code(start(1):end);
code = strrep(code,'script_file = mfilename(''fullpath'');', ...
    sprintf('script_file = ''%s'';',testCase.TestData.pipeline_file));
code = strrep(code,'CFG.common.data_path = fullfile(path_study,''concertproject_kiersten_v2'',''data'');', ...
    sprintf('CFG.common.data_path = ''%s'';',fixture.data_path));
code = strrep(code,'CFG.common.output_path = fullfile(path_study,''FREQNESS_Output'',''V2'');', ...
    sprintf('CFG.common.output_path = ''%s'';',fixture.output_path));
code = strrep(code,'CFG.block2.exclude_inactive_flag = false;', ...
    sprintf('CFG.block2.exclude_inactive_flag = logical(%d);',enabled));
code = strrep(code,'CFG.block2.activity_file = '''';', ...
    sprintf('CFG.block2.activity_file = ''%s'';',fixture.activity_file));
code = strrep(code,'CFG.block2.activity_policy = ''reviewed'';', ...
    sprintf('CFG.block2.activity_policy = ''%s'';',activity_policy));
code = strrep(code,'CFG.common.save_timeseries_flag = true;', ...
    sprintf('CFG.common.save_timeseries_flag = logical(%d);',save_timeseries));
code = strrep(code,'CFG.block2.orchestra_modes = ["playing" "silent"];', ...
    sprintf('CFG.block2.orchestra_modes = [%s];',join('"'+modes+'"',' ')));
code = strrep(code,'CFG.block2.playing_threshold = .20;', ...
    sprintf('CFG.block2.playing_threshold = %.17g;',threshold));
code = strrep(code,'CFG.block2.bad_marker_noise_ratio = 1e-6;', ...
    sprintf('CFG.block2.bad_marker_noise_ratio = %.17g;',ratio));
code = strrep(code,'CFG.block2.bad_marker_seed = 0;',sprintf('CFG.block2.bad_marker_seed = %d;',seed));
code = strrep(code,'CFG.common.tempo_file = '''';',sprintf('CFG.common.tempo_file = ''%s'';',fixture.tempo_file));
code = strrep(code,'''reviewed'',{''reviewed'',''provisional_whole_wav''}', ...
    '''provisional_whole_wav'',{''reviewed'',''provisional_whole_wav''}');
code = strrep(code,'validatestring(''hz'',{''hz'',''beat''})', ...
    sprintf('validatestring(''%s'',{''hz'',''beat''})',reference));
code = strrep(code,'''physical'',{''physical'',''legacy''}', ...
    sprintf('''%s'',{''physical'',''legacy''}',calibration));
code = strrep(code,'''continuous_recording'',{''continuous_recording'',''cropped_segment''}', ...
    sprintf('''%s'',{''continuous_recording'',''cropped_segment''}',context));
code = strrep(code,'CFG.common.frex = .5:.1:10;','CFG.common.frex = [.5 1 2];');
code = strrep(code,'CFG.common.beat_ratios = (1:16)/8;','CFG.common.beat_ratios = [.5 1 2];');
code = strrep(code,'CFG.common.ncomps = 4;','CFG.common.ncomps = 2;');
code = strrep(code,'CFG.block3.stages = ["full_piece" "segment_piece"];', ...
    'CFG.block3.stages = "segment_piece";');
code = strrep(code,'CFG.block3.matrix_labels_flag = true;','CFG.block3.matrix_labels_flag = false;');
code = strrep(code,'CFG.block1.run_flag = true;',sprintf('CFG.block1.run_flag = logical(%d);',run_full));
code = strrep(code,'CFG.block3.run_flag = false;',sprintf('CFG.block3.run_flag = logical(%d);',run_visual));
evalc(code);
state.CFG = CFG; state.SEG = SEG;
state.SEG_RUNS = SEG_RUNS;
if exist('FULL','var'); state.FULL = FULL; end
end

function write_json(path,value)
file_id = fopen(path,'w');
cleanup = onCleanup(@() fclose(file_id));
fprintf(file_id,'%s',jsonencode(value));
end

function digest = sha256_file(path)
file_id = fopen(path,'rb');
cleanup = onCleanup(@() fclose(file_id));
engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(fread(file_id,Inf,'*uint8'));
bytes = typecast(engine.digest(),'uint8');
digest = lower(reshape(dec2hex(bytes,2)',1,[]));
end
