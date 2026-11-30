function generate_matlab_reference(output_file)
% Deterministic MATLAB oracle for the Python port. Generated MAT files are
% ignored; commit this generator, not scientific data or generated figures.
toolbox = fileparts(fileparts(fileparts(mfilename('fullpath'))));
addpath(genpath(fullfile(toolbox,'FREQNESS_Functions')));
addpath(genpath(fullfile(toolbox,'FREQNESS_ExternalFunctions')));
t = (0:499)/50;
data = zeros(6,numel(t),2);
for subi = 1:2
    for coordi = 1:6
        data(coordi,:,subi) = sin(2*pi*(.25+coordi/8)*t+subi/3) ...
            +.3*cos(2*pi*(.8+subi/5)*t+coordi/4)+.01*t.^2/coordi;
    end
end
frex = [.25 .3; .5 .6; 1 1.2; 2 2.4; 4 4.8];
srate = 50;
physical = FREQNESS_ComputeFilterWidths_Mocap(frex);
legacy = FREQNESS_ComputeLegacyFilterWidths_Mocap(frex);
[filtered,empirical,kernel] = filterFGx(data(:,:,1),srate,1.2,.3,0);
ged = FREQNESS_NetworkEstimation_Mocap(data,frex,srate,'ncomps',3);
pca = FREQNESS_NetworkEstimation_Mocap(data,frex,srate,'ncomps',6,'method','pca');
velocity = FREQNESS_NetworkEstimation_Mocap(data,frex,srate,'ncomps',3,'kinematics','velocity');
gap_data = data;
gap_data(2,101:102,1) = NaN;
gap_data(4:6,151:155,2) = NaN;
gap = FREQNESS_NetworkEstimation_Mocap(gap_data,frex,srate,'ncomps',3, ...
    'maximum_reconstructed_gap',.12,'bad_segments',[211 212], ...
    'kinematics','velocity');
[H2,ED] = FREQNESS_EffectDim_Mocap(ged,'figure',false);
space = FREQNESS_SpaceCoord_Mocap(ged,[1 1.2],'metric_levels',[.5 1 2]);
fisher = FREQNESS_SpaceCoord_Mocap(ged,[1 1.2],'metric_levels',[.5 1 2],'Fisher',true);
aligned = ged; aligned.frex = frex(:,1);
[landscape_comp,landscape_entropy,selected_frex] = FREQNESS_LandscapeSimilarity(aligned);
% A denser spectrum is needed to leave nonmetric baseline frequencies.
dense = ged; dense.frex = (.125:.125:2)';
dense.evals = zeros(6,16,2);
for subi = 1:2
    for frexi = 1:16
        v = (1:6)'+.3*sin(frexi*(1:6)'/subi);
        dense.evals(:,frexi,subi) = 100*v/sum(v);
    end
end
meter = FREQNESS_MetricProminence_Mocap(dense,1,'metric_levels',[.25 .5 1 2]);
[processed,preprocessing] = FREQNESS_PreprocessTimeCoord_Mocap(data(1:2,:,1)',50, ...
    'target_srate',10,'lowpass_cutoff',4,'duration',[.1 .9],'standardize',true);
phase = FREQNESS_TimeCoord_Mocap(ged,[1 1.2],'downsample',5, ...
    'metric_levels',[.5 1],'store_matrices',true);
phase_gap = FREQNESS_TimeCoord_Mocap(ged,[1 1.2],'downsample',5, ...
    'bad_segments',[11 16 21],'standardize',true,'store_matrices',true, ...
    'threshold_method','fixed_rr','threshold',.2,'theiler_window',2);
parameters = struct('m',2,'tau',3,'ps',1,'RadiusFraction',.1);
joint = FREQNESS_TimeCoord_Mocap(ged,[1 1.2],'method','jrqa','parameters',parameters, ...
    'srate',50,'target_srate',10,'lowpass_cutoff',4,'standardize',true, ...
    'store_matrices',true,'threshold_method','adaptive_max_radius');
joint_fixed = FREQNESS_TimeCoord_Mocap(ged,[1 1.2],'method','jrqa','parameters',parameters, ...
    'srate',50,'target_srate',10,'lowpass_cutoff',4,'store_matrices',true, ...
    'threshold_method','fixed_rr','threshold',.2,'theiler_window',2);
tuned = FREQNESS_JRQAParameters_Mocap(ged,[1 1.2],50, ...
    'target_srate',10,'lowpass_cutoff',4,'maximum_lag',12,'maximum_dimension',4);
[observed,surrogates] = FREQNESS_JRQASurrogates_Mocap(ged,parameters,[1 1.2], ...
    'srate',50,'target_srate',10,'lowpass_cutoff',4,'threshold_method','adaptive_max_radius', ...
    'n_surrogates',7,'random_seed',1);
plots = {eye(8),ones(8),zeros(8),mod((1:12)'*(1:12),5)<2, ...
    [1 0 1;0 0 1;1 1 1]};
rqa = cell(size(plots));
for i=1:numel(plots)
    rqa{i} = FREQNESS_RQA_Mocap(plots{i});
end
% Real MATLAB bad-marker outputs, plus the exact unit-noise draws for a
% conditional numerical comparison. MATLAB/NumPy native normal transforms
% differ: the Python test replays only these draws, not mocked estimates.
marker_data = zeros(9,numel(t),2);
for subi = 1:2
    for coordi = 1:9
        marker_data(coordi,:,subi) = sin(2*pi*(.25+coordi/8)*t+subi/3) ...
            +.3*cos(2*pi*(.8+subi/5)*t+coordi/4)+.01*t.^2/coordi;
    end
end
marker_data(3:3:end,:,1) = 0;
marker_data(7:8,:,1) = NaN; % Entire excluded traces, including their boundaries.
marker_data(1,101:102,1) = NaN; % Active gaps must retain their covariance exclusions.
marker_data(4:9,51:55,2) = NaN;
marker_frex = [.5 .6;1 1.2;2 2.4];
marker_bad_segments = [1:75 351:400];
marker_cases = cell(8,1);
casei = 0;
for noise_ratio = [1e-6 .01]
    for method = ["ged" "pca"]
        for kinematics = ["position" "velocity"]
            casei = casei+1;
            estimate = FREQNESS_NetworkEstimation_Mocap(marker_data,marker_frex,50, ...
                'ncomps',9,'duration',8,'method',method,'kinematics',kinematics, ...
                'bad_markers',{3,[2 3]},'bad_marker_seed',17, ...
                'bad_marker_noise_ratio',noise_ratio,'bad_segments',marker_bad_segments);
            noise_stream = RandStream('mt19937ar','Seed',17);
            unit_noise = cell(2,1);
            for subi = 1:2
                nreplace = numel(estimate.bad_marker_info.replacement_coordinates{subi});
                unit_noise{subi} = randn(noise_stream,nreplace,size(estimate.ts,2));
            end
            [marker_H2,marker_ED] = FREQNESS_EffectDim_Mocap(estimate,'figure',false);
            marker_cases{casei} = struct('method',char(method),'kinematics',char(kinematics), ...
                'noise_ratio',noise_ratio,'estimate',estimate,'unit_noise',{unit_noise}, ...
                'H2',marker_H2,'ED',marker_ED);
        end
    end
end
save(output_file,'data','frex','srate','physical','legacy','filtered','empirical','kernel', ...
    'ged','pca','velocity','gap_data','gap','H2','ED','space','fisher', ...
    'landscape_comp','landscape_entropy','selected_frex','dense','meter', ...
    'processed','preprocessing','phase','phase_gap','parameters','joint','joint_fixed', ...
    'tuned','observed','surrogates','plots','rqa', ...
    'marker_data','marker_frex','marker_bad_segments','marker_cases','-v7');
fprintf('MATLAB parity reference saved to %s\n',output_file);
end
