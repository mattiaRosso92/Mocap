function tests = testOrchestraContinuousCore
% Continuous filtering must select the same section for both GED covariances.
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
path_study = fileparts(fileparts(mfilename('fullpath')));
testCase.TestData.pipeline_file = fullfile(path_study,'FREQNESS_Orchestra_Main.m');
testCase.TestData.pipeline_text = fileread(testCase.TestData.pipeline_file);
end

function testDefaultContextAndManualCovariancesBothCalibrations(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
for calibration = ["physical" "legacy"]
    state = execute_pipeline(testCase,fixture,[false true false],calibration,"");
    verifyEqual(testCase,string(state.CFG.block2.filter_context),"continuous_recording");
    verifyEqual(testCase,nnz(state.SEG.Status == "saved"),3);
    verifyEqual(testCase,nnz(state.SEG.Status == "missing_source"),1);
    for segi = 1:3
        saved = load(state.SEG.CoreFile(segi));
        info = saved.analysis_info;
        idx_cov = fixture.bounds(segi,1):fixture.bounds(segi,2);
        idx_excluded = setdiff(1:fixture.npnts,idx_cov);
        verifyEqual(testCase,info.covariance_indices,idx_cov);
        verifyEqual(testCase,saved.GED.bad_segments,idx_excluded);
        verifyEqual(testCase,saved.GED.bad_segments_by_participant{1},idx_excluded);
        verifyFalse(testCase,any(ismember(idx_cov([1 end]),idx_excluded)));
        verifyEqual(testCase,size(saved.GED.ts),[2 fixture.npnts 3]);
        verifyEqual(testCase,saved.GED.input_n_samples,fixture.npnts);
        verifyEqual(testCase,saved.GED.sample_offset,0);
        verifyEqual(testCase,saved.GED.duration,fixture.npnts/25);
        verifyEqual(testCase,saved.marker_position,fixture.xyz(:,idx_cov(1)),'AbsTol',1e-12);
        verifyEqual(testCase,info.segment_n_samples,numel(idx_cov));
        verifyEqual(testCase,info.npnts,fixture.npnts);
        verifyEqual(testCase,info.filter_context_duration_s,fixture.npnts/25);
        verifyEqual(testCase,info.covariance_duration_s,numel(idx_cov)/25);
        verifyEqual(testCase,info.input_source_sha256,string(sha256_file(fixture.full_file)));
        verifyEqual(testCase,info.manifest_sha256,string(sha256_file(fixture.manifest_file)));
        cov_reference = cov(fixture.xyz(:,idx_cov)');
        centered = fixture.xyz(:,idx_cov)-mean(fixture.xyz(:,idx_cov),2);
        verifyEqual(testCase,cov_reference,centered*centered'/(numel(idx_cov)-1),'AbsTol',1e-12);
        cov_reference = .99*cov_reference+.01*mean(eig(cov_reference))*eye(9);
        for frexi = 1:3
            filtered = filterFGx(fixture.xyz,25,saved.frex(frexi),saved.GED.fwhm(frexi),0);
            cov_signal = cov(filtered(:,idx_cov)')+1e-6*eye(9);
            eigenvalues = sort(eig(cov_signal,cov_reference),'descend');
            verifyEqual(testCase,saved.GED.evals(:,frexi), ...
                100*eigenvalues/sum(eigenvalues),'AbsTol',1e-8);
            expected_patterns = cov_signal*saved.GED.evecs(:,:,frexi);
            verifyEqual(testCase,abs(saved.GED.pats(:,:,frexi)),abs(expected_patterns),'AbsTol',1e-8);
            verifyEqual(testCase,saved.GED.ts(:,:,frexi), ...
                saved.GED.evecs(:,:,frexi)'*fixture.xyz,'AbsTol',1e-9);
        end
        support = info.frequency_support;
        verifyEqual(testCase,support.fft_resolution_hz,25/fixture.npnts);
        verifyEqual(testCase,support.cycles_observed,saved.frex*numel(idx_cov)/25,'AbsTol',1e-12);
        verifyEqual(testCase,support.bins_per_fwhm,saved.GED.fwhm/(25/fixture.npnts));
        verifyEqual(testCase,support.insufficient_cycles_flag,support.cycles_observed < 3);
    end
end
end

function testFullPieceAndCroppedCachesRemainIndependent(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
cropped = execute_pipeline(testCase,fixture,[true true false],"physical","cropped_segment");
full_before = load(cropped.FULL.CoreFile(1),'analysis_info','GED');
crop_before = load(cropped.SEG.CoreFile(1),'analysis_info','GED');
continuous = execute_pipeline(testCase,fixture,[true true false],"physical","");
verifyEqual(testCase,cropped.CFG.common.results_path,continuous.CFG.common.results_path);
verifyEqual(testCase,cropped.CFG.block1.output_path,continuous.CFG.block1.output_path);
verifyEqual(testCase,continuous.FULL.Status,"existing");
verifyNotEqual(testCase,cropped.CFG.block2.output_path,continuous.CFG.block2.output_path);
verifyNotEqual(testCase,cropped.CFG.block3.segment_output_path,continuous.CFG.block3.segment_output_path);
verifyEqual(testCase,load(cropped.FULL.CoreFile(1),'analysis_info','GED'),full_before);
verifyEqual(testCase,load(cropped.SEG.CoreFile(1),'analysis_info','GED'),crop_before);
verifyFalse(testCase,isfield(crop_before.analysis_info,'filter_context'));
verifyEqual(testCase,crop_before.analysis_info.contract_version,2);
verifyEqual(testCase,size(crop_before.GED.ts,2),80);
resumed = execute_pipeline(testCase,fixture,[false true false],"physical","");
verifyEqual(testCase,nnz(resumed.SEG.Status == "existing"),3);
new_core = load(continuous.SEG.CoreFile(1),'GED');
verifyGreaterThan(testCase,max(abs(new_core.GED.evals-crop_before.GED.evals),[],'all'),1e-6);
end

function testMappingAndOutsideWindowSourceChangesAreRejected(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
execute_pipeline(testCase,fixture,[false true false],"physical","");
% The full-source hash also invalidates cores when context outside the
% selected section changes, even if every supplied section remains exact.
data = readtable(fixture.full_file,'VariableNamingRule','preserve');
data{400,2} = data{400,2}+1;
writetable(data,fixture.full_file);
verifyError(testCase,@() execute_pipeline(testCase,fixture,[false true false],"physical",""), ...
    'Orchestra:IncompatibleCore');
data = readtable(fixture.csv_files(1),'VariableNamingRule','preserve');
data{1,2} = data{1,2}+1;
writetable(data,fixture.csv_files(1));
verifyError(testCase,@() execute_pipeline(testCase,fixture,[false true false],"physical",""), ...
    'Orchestra:SegmentMappingMismatch');
end

function testFullInputRequiredAndNotRepaired(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
data = readtable(fixture.full_file,'VariableNamingRule','preserve');
data{400,2} = NaN; % Outside every section still participates in filtering.
writetable(data,fixture.full_file);
verifyError(testCase,@() execute_pipeline(testCase,fixture,[false true false],"physical",""), ...
    'Orchestra:InvalidMovementData');
delete(fixture.full_file);
verifyError(testCase,@() execute_pipeline(testCase,fixture,[false true false],"physical",""), ...
    'Orchestra:MissingContinuousSource');
cropped = execute_pipeline(testCase,fixture,[false true false],"physical","cropped_segment");
verifyEqual(testCase,nnz(cropped.SEG.Status == "saved"),3);
end

function testCatalogSeparatesCovarianceDurationFromFilterInput(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
execute_pipeline(testCase,fixture,[false true false],"physical","");
state = execute_pipeline(testCase,fixture,[false false true],"physical","");
catalog_path = fullfile(state.CFG.block3.segment_output_path,'segment_piece');
selection = jsondecode(fileread(fullfile(catalog_path,'figure_catalog_selection.json')));
catalog_file = fullfile(catalog_path,selection.catalog);
catalog = jsondecode(fileread(catalog_file));
verifyEqual(testCase,string(catalog.filter_context),"continuous_recording");
verifyEqual(testCase,numel(catalog.observations),3);
for segi = 1:3
    observation = catalog.observations(segi);
    section_samples = diff(fixture.bounds(segi,:))+1;
    verifyEqual(testCase,observation.npnts,section_samples);
    verifyEqual(testCase,observation.covariance_n_samples,section_samples);
    verifyEqual(testCase,observation.filter_context_n_samples,fixture.npnts);
    verifyEqual(testCase,observation.covariance_duration_s,section_samples/25);
    verifyEqual(testCase,observation.filter_context_duration_s,fixture.npnts/25);
    verifyEqual(testCase,observation.frequency_support.fft_resolution_hz,25/fixture.npnts);
    verifyTrue(testCase,all(isfile(string(observation.figure_files))));
end
% Resumption checks the complete saved display provenance, too.
execute_pipeline(testCase,fixture,[false false true],"physical","");
end

function testAcceptedTempoDoesNotVerifyAudioAlignment(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
pending = execute_pipeline(testCase,fixture,[false true false],"physical","","beat","unresolved");
verifyEqual(testCase,nnz(pending.SEG.Status == "tempo_review"),3);
verifyEqual(testCase,nnz(pending.SEG.Status == "saved"),0);
verifyTrue(testCase,all(contains(pending.SEG.TempoReviewReason(1:3),"alignment")));
verified = execute_pipeline(testCase,fixture,[false true false],"physical","","beat","verified");
verifyEqual(testCase,nnz(verified.SEG.Status == "saved"),3);
saved = load(verified.SEG.CoreFile(1));
verifyEqual(testCase,saved.GED.frex_norm,[.5;1;2],'AbsTol',1e-12);
verifyEqual(testCase,saved.analysis_info.tempo_provenance.motion_duration_s,80/25);
verifyEqual(testCase,saved.analysis_info.frequency_support.cycles_observed,[.5;1;2]*80/25,'AbsTol',1e-12);
verifyEqual(testCase,size(saved.GED.ts,2),fixture.npnts);
end

function testProvisionalContinuousModePreservesUnresolvedAlignment(testCase)
fixture = make_fixture();
cleanup = onCleanup(@() rmdir(fixture.root,'s'));
catalog = jsondecode(fileread(fixture.tempo_file));
for rowi = 1:numel(catalog.observations)
    catalog.observations(rowi).status = 'needs_review';
    catalog.observations(rowi).eligible_flag = false;
    catalog.observations(rowi).manual_review_required_flag = true;
    catalog.observations(rowi).tempo_bpm = NaN;
    catalog.observations(rowi).beat_hz = NaN;
    catalog.observations(rowi).whole_primary_bpm = 120;
    catalog.observations(rowi).whole_analysis_status = 'estimated';
    catalog.observations(rowi).method = 'mirtempo_spectralflux_autocor_explicit_windows_untracked';
    catalog.observations(rowi).review_reasons = 'competing_periodicities';
end
file_id = fopen(fixture.tempo_file,'w');
fprintf(file_id,'%s',jsonencode(catalog)); fclose(file_id);
state = execute_pipeline(testCase,fixture,[false true false],"physical","","beat", ...
    "unresolved","provisional_whole_wav");
verifyEqual(testCase,nnz(state.SEG.Status == "saved"),3);
saved = load(state.SEG.CoreFile(1));
verifyEqual(testCase,saved.GED.frex,2*[.5;1;2],'AbsTol',1e-12);
verifyEqual(testCase,size(saved.GED.ts,2),fixture.npnts);
verifyEqual(testCase,saved.analysis_info.normalization_status,"provisional");
verifyEqual(testCase,saved.analysis_info.tempo_provenance.audio_alignment_status,"unresolved");
verifyEqual(testCase,saved.analysis_info.frequency_support.motion_duration_s,80/25);
verifyFalse(testCase,saved.analysis_info.tempo_provenance.observation.eligible_flag);
end

function fixture = make_fixture()
fixture.root = tempname;
fixture.data_path = fullfile(fixture.root,'data');
fixture.output_path = fullfile(fixture.root,'outputs');
fixture.tempo_file = fullfile(fixture.root,'tempo_catalog.json');
fixture.npnts = 600;
fixture.bounds = [1 80;201 300;521 600];
recording = "carmenD2-full-R1_swapfixed_intervalfixed";
path_full = fullfile(fixture.data_path,'full-piece-data-fixed-despiked','carmen');
path_segment = fullfile(fixture.data_path,'segment-piece-data-fixed-despiked','Carmen',recording);
mkdir(path_full); mkdir(path_segment);
fixture.full_file = fullfile(path_full,recording+".csv");
fixture.manifest_file = fullfile(path_segment,'segments_manifest.csv');
state_rng = rng;
rng(1701)
time = (0:fixture.npnts-1)'/25;
values = zeros(fixture.npnts,7);
values(:,1) = (1:fixture.npnts)';
names = {'frame','1x','1y','2x','2y','3x','3y'};
for channeli = 1:6
    values(:,channeli+1) = channeli+sin(2*pi*(.4+.13*channeli)*time) + ...
        .4*cos(2*pi*time+.3*channeli)+.03*channeli*time+.12*randn(size(time));
end
rng(state_rng)
data = array2table(values,'VariableNames',names);
writetable(data,fixture.full_file);
% Use the serialized values to make the expected contract exactly the CSV's.
data = readtable(fixture.full_file,'VariableNamingRule','preserve');
fixture.xyz = zeros(9,fixture.npnts);
fixture.xyz(1:3:end,:) = data{:,2:2:end}';
fixture.xyz(2:3:end,:) = data{:,3:2:end}';
labels = ["Start";"A";"End";"Missing"];
starts = [0;200;520;300]; ends = [80;300;600;350];
files = ["01_Start.csv";"02_A.csv";"03_End.csv";"04_Missing.csv"];
audio_files = replace(files,".csv",".wav");
manifest = table((1:4)',labels,starts,ends,ends-starts,files,audio_files, ...
    'VariableNames',{'index','label','start_row_index','end_row_index_exclusive','frames','file','audio_file'});
writetable(manifest,fixture.manifest_file);
fixture.csv_files = fullfile(path_segment,files);
observations = cell(3,1);
for segi = 1:3
    idx_section = starts(segi)+1:ends(segi);
    writetable(data(idx_section,:),fixture.csv_files(segi));
    audio_file = fullfile(path_segment,audio_files(segi));
    audiowrite(audio_file,zeros(numel(idx_section)*320,1),8000);
    observations{segi} = struct('piece','carmen','recording',char(recording), ...
        'segment_index',segi,'segment_label',char(labels(segi)), ...
        'audio_file',char(audio_file),'audio_sha256',sha256_file(audio_file), ...
        'audio_duration_s',numel(idx_section)/25,'tempo_bpm',60,'beat_hz',1, ...
        'source_csv',char(fixture.csv_files(segi)), ...
        'manifest_sha256',sha256_file(fixture.manifest_file), ...
        'eligible_flag',true,'status','accepted');
end
catalog = struct('contract_version',1,'analysis_unit','existing_wav_segment', ...
    'score_section_mapping_applied',false,'settings_signature','synthetic_fixture', ...
    'mir_commit','synthetic_no_MIR','mirtempo_sha256',repmat('0',1,64), ...
    'observations',vertcat(observations{:}));
file_id = fopen(fixture.tempo_file,'w');
fprintf(file_id,'%s',jsonencode(catalog)); fclose(file_id);
end

function state = execute_pipeline(testCase,fixture,run_blocks,calibration,context,reference,alignment,tempo_policy)
if nargin < 6; reference = "hz"; end
if nargin < 7; alignment = "unresolved"; end
if nargin < 8; tempo_policy = "reviewed"; end
code = testCase.TestData.pipeline_text;
start = strfind(code,'%% BLOCK 0 -');
code = code(start(1):end);
code = strrep(code,'script_file = mfilename(''fullpath'');', ...
    sprintf('script_file = ''%s'';',testCase.TestData.pipeline_file));
code = strrep(code,'CFG.common.data_path = fullfile(path_study,''concertproject_kiersten_v2'',''data'');', ...
    sprintf('CFG.common.data_path = ''%s'';',fixture.data_path));
code = strrep(code,'CFG.common.output_path = fullfile(path_study,''FREQNESS_Output'',''V2'');', ...
    sprintf('CFG.common.output_path = ''%s'';',fixture.output_path));
code = strrep(code,'CFG.common.tempo_file = '''';',sprintf('CFG.common.tempo_file = ''%s'';',fixture.tempo_file));
code = strrep(code,'''reviewed'',{''reviewed'',''provisional_whole_wav''}', ...
    sprintf('''%s'',{''reviewed'',''provisional_whole_wav''}',tempo_policy));
code = strrep(code,'CFG.common.audio_alignment_status = "unresolved";', ...
    sprintf('CFG.common.audio_alignment_status = "%s";',alignment));
code = strrep(code,'validatestring(''hz'',{''hz'',''beat''})', ...
    sprintf('validatestring(''%s'',{''hz'',''beat''})',reference));
code = strrep(code,'''physical'',{''physical'',''legacy''}', ...
    sprintf('''%s'',{''physical'',''legacy''}',calibration));
if strlength(context) > 0
    code = strrep(code,'''continuous_recording'',{''continuous_recording'',''cropped_segment''}', ...
        sprintf('''%s'',{''continuous_recording'',''cropped_segment''}',context));
end
code = strrep(code,'CFG.common.frex = .5:.1:10;','CFG.common.frex = [.5 1 2];');
code = strrep(code,'CFG.common.beat_ratios = (1:16)/8;','CFG.common.beat_ratios = [.5 1 2];');
code = strrep(code,'CFG.common.ncomps = 4;','CFG.common.ncomps = 2;');
code = strrep(code,'CFG.block3.stages = ["full_piece" "segment_piece"];', ...
    'CFG.block3.stages = "segment_piece";');
code = strrep(code,'CFG.block3.matrix_labels_flag = true;','CFG.block3.matrix_labels_flag = false;');
for blocki = 1:3
    code = regexprep(code,sprintf('CFG.block%d.run_flag = (true|false);',blocki), ...
        sprintf('CFG.block%d.run_flag = logical(%d);',blocki,run_blocks(blocki)));
end
evalc(code);
state.CFG = CFG;
if exist('FULL','var'); state.FULL = FULL; end
if exist('SEG','var'); state.SEG = SEG; end
end

function digest = sha256_file(path)
file_id = fopen(path,'rb');
cleanup = onCleanup(@() fclose(file_id));
engine = java.security.MessageDigest.getInstance('SHA-256');
engine.update(fread(file_id,Inf,'*uint8'));
bytes = typecast(engine.digest(),'uint8');
digest = lower(reshape(dec2hex(bytes,2)',1,[]));
end
