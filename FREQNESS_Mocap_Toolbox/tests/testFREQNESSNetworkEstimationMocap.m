function tests = testFREQNESSNetworkEstimationMocap
%TESTFREQNESSNETWORKESTIMATIONMOCAP Regression tests for the MoCap estimator.

tests = functiontests(localfunctions);

end


function setupOnce(testCase)

testRoot = fileparts(mfilename('fullpath'));
toolboxRoot = fileparts(testRoot);
addpath(genpath(fullfile(toolboxRoot,'FREQNESS_Functions')));
addpath(fullfile(toolboxRoot,'FREQNESS_ExternalFunctions'));
testCase.TestData.toolboxRoot = toolboxRoot;

end


function testBadSegmentsMatchManualMaskedCovariances(testCase)

rng(17);
nCoordinates = 6;
nSamples = 600;
nParticipants = 2;
srate = 120;
frex = 2;
fwidth = 0.3;
regularisation = 0.01;
ncomps = 2;
data = randn(nCoordinates,nSamples,nParticipants);
badSegments = 191:230;
data(:,badSegments,:) = data(:,badSegments,:) + 25;
badSegmentsWithDuplicates = [badSegments badSegments(1:3)];

FREQ = FREQNESS_NetworkEstimation_Mocap(data,frex,srate, ...
    'fwidth',fwidth,'regularisation',regularisation, ...
    'ncomps',ncomps,'bad_segments',badSegmentsWithDuplicates);

goodSegments = setdiff(1:nSamples,badSegments);
for participantIndex = 1:nParticipants
    broadData = data(:,:,participantIndex);
    narrowData = filterFGx(broadData,srate,frex,fwidth,0);
    covS = cov(narrowData(:,goodSegments)');
    covR = cov(broadData(:,goodSegments)');
    covS = covS + 1e-6*eye(size(covS));
    evalsR = eig(covR);
    covR = (1-regularisation)*covR + ...
        regularisation*mean(evalsR)*eye(size(covR));
    [~,evals] = eig(covS,covR);
    expectedEvals = sort(diag(evals),'descend');
    expectedEvals = 100*expectedEvals/sum(expectedEvals);

    verifyEqual(testCase,FREQ.evals(:,1,participantIndex), ...
        expectedEvals,'AbsTol',1e-10);
end
verifyEqual(testCase,FREQ.bad_segments,badSegments);

end


function testEmptyBadSegmentsPreservePreviousBehavior(testCase)

rng(31);
data = randn(6,480,2);
arguments = {2,120,'fwidth',0.3,'ncomps',2};

withoutOption = FREQNESS_NetworkEstimation_Mocap(data,arguments{:});
withEmptyOption = FREQNESS_NetworkEstimation_Mocap( ...
    data,arguments{:},'bad_segments',[]);

verifyEqual(testCase,withEmptyOption.evals,withoutOption.evals);
verifyEqual(testCase,withEmptyOption.evecs,withoutOption.evecs);
verifyEqual(testCase,withEmptyOption.pats,withoutOption.pats);
verifyEqual(testCase,withEmptyOption.ts,withoutOption.ts);
verifyEmpty(testCase,withEmptyOption.bad_segments);

end


function testDetectedGapsMatchStandalonePreprocessing(testCase)

rng(37);
srate = 120;
data = randn(6,480,2);
gappyData = data;
gappyData(1:3,191:194,1) = NaN;
gappyData(4:6,251:255,2) = NaN;
arguments = {2,srate,'fwidth',0.3,'ncomps',2};

warningState = warning('off', ...
    'FREQNESS:GapInterpolation:MissingDataReconstructed');
cleanup = onCleanup(@() warning(warningState));
automatic = FREQNESS_NetworkEstimation_Mocap(gappyData,arguments{:});
[filledData,detectedBadSegments] = ...
    FREQNESS_InterpolateGaps_Mocap(gappyData,srate);
manual = FREQNESS_NetworkEstimation_Mocap( ...
    filledData,arguments{:},'interpolate_gaps',false, ...
    'bad_segments',detectedBadSegments);

verifyEqual(testCase,automatic.evals,manual.evals);
verifyEqual(testCase,automatic.evecs,manual.evecs);
verifyEqual(testCase,automatic.pats,manual.pats);
verifyEqual(testCase,automatic.ts,manual.ts);
verifyEqual(testCase,automatic.bad_segments,[191:194 251:255]);
verifyEqual(testCase,automatic.bad_segments_by_participant{1},191:194);
verifyEqual(testCase,automatic.bad_segments_by_participant{2},251:255);
verifyTrue(testCase,automatic.gap_info.has_gaps);

end


function testDetectedAndSuppliedBadSegmentsAreCombined(testCase)

rng(41);
data = randn(6,360,2);
data(1:3,101:103,1) = NaN;
suppliedBadSegments = [50 200 50];

warningState = warning('off', ...
    'FREQNESS:GapInterpolation:MissingDataReconstructed');
cleanup = onCleanup(@() warning(warningState));
FREQ = FREQNESS_NetworkEstimation_Mocap(data,2,120, ...
    'fwidth',0.3,'ncomps',2,'bad_segments',suppliedBadSegments);

verifyEqual(testCase,FREQ.bad_segments,[50 101:103 200]);
verifyEqual(testCase,FREQ.bad_segments_by_participant{1},[50 101:103 200]);
verifyEqual(testCase,FREQ.bad_segments_by_participant{2},[50 200]);
verifyEqual(testCase,FREQ.gap_info.detected_bad_segments,101:103);
verifyEqual(testCase,FREQ.gap_info.supplied_bad_segments,[50 200]);

end


function testAutomaticGapWarningAndDisableOption(testCase)

data = randn(6,360,2);
data(1:3,101:103,1) = NaN;
arguments = {2,120,'fwidth',0.3,'ncomps',2};

verifyWarning(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,arguments{:}), ...
    'FREQNESS:GapInterpolation:MissingDataReconstructed');
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,arguments{:},'interpolate_gaps',false), ...
    ['data contains NaN gaps while interpolate_gaps is false. Enable ' ...
    'automatic interpolation or preprocess the gaps before estimation.']);

end


function testOptionalLongGapReconstructionIsForwarded(testCase)

rng(43);
data = randn(6,360,2);
data(1:3,101:110,1) = NaN;
arguments = {2,120,'fwidth',0.3,'ncomps',2};

verifyError(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,arguments{:}),'FREQNESS:GapInterpolation:UnresolvedGaps');

warningState = warning('off', ...
    'FREQNESS:GapInterpolation:MissingDataReconstructed');
cleanup = onCleanup(@() warning(warningState));
FREQ = FREQNESS_NetworkEstimation_Mocap(data,arguments{:}, ...
    'maximum_reconstructed_gap',0.1);

verifyEqual(testCase,FREQ.bad_segments,101:110);
verifyEqual(testCase,nnz( ...
    FREQ.gap_info.reconstructed_marker_sample_mask),10);

end


function testBadSegmentValidation(testCase)

data = randn(6,240,2);
baseArguments = {2,120,'fwidth',0.3,'ncomps',2};

verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'bad_segments',1.5), ...
    'bad_segments must contain finite integer sample indices.');
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'bad_segments',241), ...
    'One or more indices in bad_segments fall outside the analyzed time range.');
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'bad_segments',1:239), ...
    'Fewer than two samples remain for covariance estimation.');

end


function testShorterDurationUsesOnlyRequestedSamples(testCase)

rng(53);
srate = 120;
duration = 2;
nSamples = 480;
pnts2keep = duration*srate;
data = randn(6,nSamples,2);
arguments = {2,srate,'fwidth',0.3,'ncomps',2};

withDuration = FREQNESS_NetworkEstimation_Mocap( ...
    data,arguments{:},'duration',duration);
physicallyTruncated = FREQNESS_NetworkEstimation_Mocap( ...
    data(:,1:pnts2keep,:),arguments{:});

verifyEqual(testCase,withDuration.evals,physicallyTruncated.evals);
verifyEqual(testCase,withDuration.evecs,physicallyTruncated.evecs);
verifyEqual(testCase,withDuration.pats,physicallyTruncated.pats);
verifyEqual(testCase,withDuration.ts,physicallyTruncated.ts);
verifySize(testCase,withDuration.ts,[2 pnts2keep 1 2]);
verifyEqual(testCase,withDuration.duration,duration);

end


function testDurationValidation(testCase)

data = randn(6,240,2);
baseArguments = {2,120,'fwidth',0.3,'ncomps',2};

verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'duration',0), ...
    'duration must be one positive finite scalar expressed in seconds.');
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'duration',[1 2]), ...
    'duration must be one positive finite scalar expressed in seconds.');
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'duration',1/7), ...
    'duration multiplied by srate must define an integer number of samples.');
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'duration',3), ...
    'Requested duration exceeds the length of the data.');
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'duration',1/120), ...
    'The requested duration must contain at least two samples.');

end


function testMandatoryInputValidation(testCase)

data = randn(6,240,2);
baseArguments = {'fwidth',0.3,'ncomps',2};
dataMessage = ['data must be a non-empty real numeric array without Inf values in ' ...
    '[marker coordinates x time] or ' ...
    '[marker coordinates x time x participants] format. NaN gaps can ' ...
    'be reconstructed automatically.'];

verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap(), ...
    'data, frex, and srate are required inputs.');

invalidData = {[], 'data', complex(data,data), ...
    replaceDataValue(data,Inf), zeros(2,3,2,2)};
for invalidIndex = 1:numel(invalidData)
    verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
        invalidData{invalidIndex},2,120,baseArguments{:}),dataMessage);
end

invalidSamplingRates = {0, [120 120], Inf, '120'};
for invalidIndex = 1:numel(invalidSamplingRates)
    verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
        data,2,invalidSamplingRates{invalidIndex},baseArguments{:}), ...
        'srate must be one positive finite scalar.');
end

invalidFrequencies = {[], -2, NaN, zeros(1,1,2)};
for invalidIndex = 1:numel(invalidFrequencies)
    verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
        data,invalidFrequencies{invalidIndex},120,baseArguments{:}), ...
        'frex must contain positive finite frequencies.');
end

end


function testOptionalInputValidation(testCase)

data = randn(6,240,2);
baseArguments = {2,120,'fwidth',0.3,'ncomps',2};

verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'filter','quadratic'), ...
    'filter must be either ''logarithmic'' or ''linear''.');

verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,baseArguments{:},'interpolate_gaps',1), ...
    'interpolate_gaps must be one logical value (true or false).');

invalidRegularisation = {-0.1, 1, [0.01 0.02], complex(0.01,0.01), NaN};
for invalidIndex = 1:numel(invalidRegularisation)
    verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
        data,baseArguments{:},'regularisation', ...
        invalidRegularisation{invalidIndex}), ...
        'regularisation must be one finite scalar in the interval [0, 1).');
end

invalidComponentCounts = {0, 1.5, [1 2], complex(1,1), NaN};
for invalidIndex = 1:numel(invalidComponentCounts)
    verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
        data,2,120,'fwidth',0.3,'ncomps', ...
        invalidComponentCounts{invalidIndex}), ...
        'ncomps must be one positive integer.');
end
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,2,120,'fwidth',0.3,'ncomps',7), ...
    'ncomps cannot exceed the number of marker coordinates.');

invalidFilterWidths = {-0.3, complex(0.3,0.1), [0.2 0.3 0.4], NaN};
for invalidIndex = 1:numel(invalidFilterWidths)
    verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
        data,2,120,'fwidth',invalidFilterWidths{invalidIndex},'ncomps',2), ...
        ['fwidth must be empty, a positive scalar, a shared nFrex ' ...
        'vector, or an [nFrex x nParticipants] matrix.']);
end

end


function testNyquistValidation(testCase)

data = randn(6,240,2);
expectedMessage = ...
    'All frequencies in frex must be lower than the Nyquist frequency.';

verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,[2 60],120,'fwidth',0.3,'ncomps',2),expectedMessage);
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,[2 3; 4 60],120,'fwidth',0.3,'ncomps',2),expectedMessage);

end


function testEigenvalueNormalizationSafety(testCase)

data = zeros(6,240,2);

verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,2,120,'fwidth',0.3,'regularisation',0,'ncomps',2), ...
    ['Generalized eigenvalues cannot be normalized because their sum ' ...
    'is zero or non-finite.']);

end


function testParticipantSpecificInputsRemainSupported(testCase)

rng(79);
data = randn(6,480,2);
frex = [1 1.5; 2 2.5];
fwidth = [0.2 0.25; 0.3 0.35];

FREQ = FREQNESS_NetworkEstimation_Mocap(data,frex,120, ...
    'fwidth',fwidth,'ncomps',2);

verifyEqual(testCase,FREQ.frex,frex);
verifyEqual(testCase,FREQ.fwhm,fwidth);
verifySize(testCase,FREQ.evals,[6 2 2]);
verifySize(testCase,FREQ.evecs,[6 2 2 2]);

end


function testGEDLoopParity(testCase)

rng(97);
nCoordinates = 6;
nSamples = 480;
nParticipants = 2;
srate = 120;
frex = [1 1.5; 2 2.5];
fwidth = [0.2 0.25; 0.3 0.35];
regularisation = 0.01;
ncomps = 2;
data = randn(nCoordinates,nSamples,nParticipants);

commandWindowOutput = evalc(['FREQ = FREQNESS_NetworkEstimation_Mocap(' ...
    'data,frex,srate,''fwidth'',fwidth,''regularisation'',' ...
    'regularisation,''ncomps'',ncomps);']);

verifySubstring(testCase,commandWindowOutput, ...
    ['FREQNESS Network Estimation: estimating frequency-resolved ' ...
    'networks for 2 participants.']);
for participantIndex = 1:nParticipants
    verifySubstring(testCase,commandWindowOutput, ...
        ['FREQNESS Network Estimation: participant #' ...
        num2str(participantIndex)]);

    broadData = data(:,:,participantIndex);
    covR = cov(broadData');
    evalsR = eig(covR);
    covR = (1-regularisation)*covR + ...
        regularisation*mean(evalsR)*eye(size(covR));

    for frequencyIndex = 1:size(frex,1)
        verifySubstring(testCase,commandWindowOutput, ...
            ['Estimating network at ' ...
            num2str(frex(frequencyIndex,participantIndex)) ' Hz']);

        narrowData = filterFGx(broadData,srate, ...
            frex(frequencyIndex,participantIndex), ...
            fwidth(frequencyIndex,participantIndex),0);
        covS = cov(narrowData') + 1e-6*eye(nCoordinates);

        for componentIndex = 1:ncomps
            expectedPattern = covS * FREQ.evecs( ...
                :,componentIndex,frequencyIndex,participantIndex);
            [~,maximumIndex] = max(abs(expectedPattern));
            expectedPattern = expectedPattern * ...
                sign(expectedPattern(maximumIndex));
            verifyEqual(testCase,FREQ.pats( ...
                :,componentIndex,frequencyIndex,participantIndex), ...
                expectedPattern,'AbsTol',1e-10);
        end
    end
end

end


function testSingleParticipantOutputContract(testCase)

rng(101);
nCoordinates = 6;
srate = 120;
duration = 2;
nSamplesToKeep = duration*srate;
frex = [1 2];
fwidth = [0.2 0.3];
regularisation = 0.05;
ncomps = 1;
data = randn(nCoordinates,480);

FREQ = FREQNESS_NetworkEstimation_Mocap(data,frex,srate, ...
    'duration',duration,'fwidth',fwidth, ...
    'regularisation',regularisation,'ncomps',ncomps);

verifyEqual(testCase,size(FREQ.evals,1),nCoordinates);
verifyEqual(testCase,size(FREQ.evals,2),numel(frex));
verifyEqual(testCase,size(FREQ.evals,3),1);

verifyEqual(testCase,size(FREQ.evecs,1),nCoordinates);
verifyEqual(testCase,size(FREQ.evecs,2),ncomps);
verifyEqual(testCase,size(FREQ.evecs,3),numel(frex));
verifyEqual(testCase,size(FREQ.evecs,4),1);
verifyEqual(testCase,size(FREQ.pats),size(FREQ.evecs));

verifyEqual(testCase,size(FREQ.ts,1),ncomps);
verifyEqual(testCase,size(FREQ.ts,2),nSamplesToKeep);
verifyEqual(testCase,size(FREQ.ts,3),numel(frex));
verifyEqual(testCase,size(FREQ.ts,4),1);

verifyEqual(testCase,FREQ.srate,srate);
verifyEqual(testCase,FREQ.duration,duration);
verifyEqual(testCase,FREQ.regularisation,regularisation);

end


function testExplicitDefaultsAndMetadata(testCase)

rng(107);
data = randn(6,480,3);
args = {[1 2],120,'fwidth',[0.2 0.3],'ncomps',2};
implicit = FREQNESS_NetworkEstimation_Mocap(data,args{:});
explicit = FREQNESS_NetworkEstimation_Mocap(data,args{:}, ...
    'method',"GED",'kinematics',"POSITION");
verifyEqual(testCase,implicit,explicit);
verifyEqual(testCase,implicit.method,'ged');
verifyEqual(testCase,implicit.kinematics,'position');
verifyEqual(testCase,implicit.input_n_samples,480);
verifyEqual(testCase,implicit.sample_offset,0);

end


function testPCAMatchesNarrowbandCovariance(testCase)

rng(109);
srate = 120;
data = randn(9,480,3);
frex = [1 1.5 1.8; 2 2.5 3];
fwidth = [0.2 0.25 0.3; 0.4 0.45 0.5];
bad_segments = 50:70;
idx_good = setdiff(1:480,bad_segments);
FREQ = FREQNESS_NetworkEstimation_Mocap(data,frex,srate, ...
    'method','pca','fwidth',fwidth,'ncomps',2,'bad_segments',bad_segments);
verifyEqual(testCase,FREQ.method,'pca');
verifySize(testCase,FREQ.evals,[9 2 3]);
verifySize(testCase,FREQ.ts,[2 480 2 3]);
verifyEqual(testCase,sum(FREQ.evals,1),100*ones(1,2,3),'AbsTol',1e-12);

for subi = 1:3
    for frexi = 1:2
        narrow_data = filterFGx(data(:,:,subi),srate, ...
            frex(frexi,subi),fwidth(frexi,subi),0);
        covS = cov(narrow_data(:,idx_good)') + 1e-6*eye(9);
        expected_evals = sort(eig(covS),'descend');
        expected_evals = expected_evals*100/sum(expected_evals);
        verifyEqual(testCase,FREQ.evals(:,frexi,subi), ...
            expected_evals,'AbsTol',1e-10);
        evecs = FREQ.evecs(:,:,frexi,subi);
        verifyEqual(testCase,evecs'*evecs,eye(2),'AbsTol',1e-12);
        verifyEqual(testCase,FREQ.ts(:,:,frexi,subi), ...
            evecs'*data(:,:,subi),'AbsTol',1e-12);
        for compi = 1:2
            expected_pattern = covS*evecs(:,compi);
            [~,idx_max] = max(abs(expected_pattern));
            expected_pattern = expected_pattern*sign(expected_pattern(idx_max));
            verifyEqual(testCase,FREQ.pats(:,compi,frexi,subi), ...
                expected_pattern,'AbsTol',1e-12);
        end
    end
end

end


function testPCASpectrumIndependentOfRetainedComponentsAndShrinkage(testCase)

rng(113);
data = randn(6,480);
args = {[1 2],120,'method','pca','fwidth',[0.2 0.3]};
FREQ = FREQNESS_NetworkEstimation_Mocap(data,args{:},'ncomps',1);
full = FREQNESS_NetworkEstimation_Mocap(data,args{:}, ...
    'ncomps',6,'regularisation',0.5);
verifyEqual(testCase,FREQ.evals,full.evals);
verifyEqual(testCase,FREQ.evecs,full.evecs(:,1,:));
verifyEqual(testCase,FREQ.pats,full.pats(:,1,:));
verifyEqual(testCase,FREQ.ts,full.ts(1,:,:));
[~,ED] = FREQNESS_EffectDim_Mocap(FREQ,'figure',false);
[~,ED_full] = FREQNESS_EffectDim_Mocap(full,'figure',false);
verifyEqual(testCase,ED,ED_full);
verifyEqual(testCase,size(FREQ.evecs),[6 1 2]);
verifyEqual(testCase,size(FREQ.ts),[1 480 2]);

end


function testVelocityMatchesExplicitDifferentiationAndGapMasks(testCase)

rng(127);
srate = 120;
data = randn(6,480,2);
data(1:3,101:103,1) = NaN;
data(4:6,251:254,2) = NaN;
supplied_bad = [1 50 360];
warning_state = warning('off','FREQNESS:GapInterpolation:MissingDataReconstructed');
cleanup = onCleanup(@() warning(warning_state));
[positions,detected_bad] = FREQNESS_InterpolateGaps_Mocap(data(:,1:360,:),srate);
bad = unique([detected_bad supplied_bad]);
bad = unique([bad bad-1]);
bad = bad(bad>=1 & bad<360);
methods = {'ged','pca'};
for methodi = 1:2
    args = {[1 2],srate,'method',methods{methodi}, ...
        'ncomps',2,'fwidth',[0.2 0.3]};
    FREQ = FREQNESS_NetworkEstimation_Mocap(data,args{:}, ...
        'kinematics','velocity','duration',3,'bad_segments',supplied_bad);
    manual = FREQNESS_NetworkEstimation_Mocap(diff(positions,1,2)*srate, ...
        args{:},'interpolate_gaps',false,'bad_segments',bad);
    fields = {'evals','evecs','pats','ts','frex','fwhm'};
    for fieldi = 1:numel(fields)
        verifyEqual(testCase,FREQ.(fields{fieldi}),manual.(fields{fieldi}));
    end
    verifyEqual(testCase,FREQ.bad_segments,bad);
    verifyEqual(testCase,FREQ.bad_segments_by_participant{1},[1 49 50 100:103 359]);
    verifyEqual(testCase,FREQ.bad_segments_by_participant{2},[1 49 50 250:254 359]);
    verifyEqual(testCase,FREQ.gap_info.detected_bad_segments,[101:103 251:254]);
    verifyEqual(testCase,FREQ.gap_info.sample_domain,'input_position');
    verifyEqual(testCase,FREQ.input_n_samples,360);
    verifyEqual(testCase,FREQ.sample_offset,0.5/srate);
    verifyEqual(testCase,FREQ.kinematics,'velocity');
    verifyEqual(testCase,FREQ.duration,359/srate);
    verifySize(testCase,FREQ.ts,[2 359 2 2]);
end

end


function testMethodAndKinematicsValidation(testCase)

data = randn(6,240);
args = {2,120,'fwidth',0.3,'ncomps',2};
invalid_methods = {'svd',[],1,{'ged'},["ged" "pca"]};
for valuei = 1:numel(invalid_methods)
    verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
        data,args{:},'method',invalid_methods{valuei}), ...
        'method must be either ''ged'' or ''pca''.');
end
invalid_kinematics = {'acceleration',[],1,{'position'},["position" "velocity"]};
for valuei = 1:numel(invalid_kinematics)
    verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
        data,args{:},'kinematics',invalid_kinematics{valuei}), ...
        'kinematics must be either ''position'' or ''velocity''.');
end
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,args{:},'kinematics','velocity','duration',2/120), ...
    'Velocity estimation requires at least three input position samples.');
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,args{:},'kinematics','velocity','bad_segments',2:239), ...
    'Fewer than two samples remain for covariance estimation.');

end


function testEmptyBadMarkersPreserveNumericalResultsAndRNG(testCase)

rng(211);
data = randn(9,300,2);
args = {[1 2],25,'fwidth',[.3 .4],'ncomps',3};
before = rng;
implicit = FREQNESS_NetworkEstimation_Mocap(data,args{:});
explicit = FREQNESS_NetworkEstimation_Mocap(data,args{:},'bad_markers',[]);
verifyEqual(testCase,implicit,explicit);
verifyEqual(testCase,rng,before);
verifyFalse(testCase,implicit.bad_marker_info.applied_flag);
verifyEmpty(testCase,implicit.bad_markers);
verifyTrue(testCase,all(cellfun(@isempty,implicit.bad_markers_by_participant)));
verifyEqual(testCase,implicit.bad_marker_info.noise_sd,[0;0]);

end


function testBadMarkersMatchExplicitFullLengthNoiseAndPreserveZ(testCase)

rng(223);
data = randn(9,600);
data(3:3:end,:) = 0;
data([1 2 7 8],1:120) = 5*data([1 2 7 8],1:120);
data(4:5,:) = 100*data(4:5,:)+1000;
original = data;
args = {[.5 1.5],25,'fwidth',[.2 .35],'ncomps',4, ...
    'bad_segments',[1:120 401:600],'interpolate_gaps',false};
before = rng;
FREQ = FREQNESS_NetworkEstimation_Mocap(data,args{:}, ...
    'bad_markers',[2 2],'bad_marker_seed',19);
verifyEqual(testCase,rng,before);
verifyEqual(testCase,data,original);

% Independently construct the exact full-input white-noise replacement.
reference_sd = median(std(data([1 2 7 8],:),0,2));
stream = RandStream('mt19937ar','Seed',19);
manual_data = data;
manual_data(4:5,:) = reference_sd*1e-6*randn(stream,2,600);
manual = FREQNESS_NetworkEstimation_Mocap(manual_data,args{:});
verifyNumericalOutputs(testCase,FREQ,manual);
verifyEqual(testCase,FREQ.bad_markers,2);
verifyEqual(testCase,FREQ.bad_marker_info.reference_sd,reference_sd);
verifyEqual(testCase,FREQ.bad_marker_info.noise_sd,reference_sd*1e-6);
verifyEqual(testCase,FREQ.bad_marker_info.replacement_coordinates,{[4 5]});
verifyEqual(testCase,FREQ.bad_marker_info.preserved_zero_coordinates,{6});
verifyEqual(testCase,FREQ.bad_marker_info.preserved_zero_axes,[false;false;true]);
verifyEqual(testCase,FREQ.bad_segments,[1:120 401:600]);
verifySize(testCase,FREQ.evals,[9 2]);
verifySize(testCase,FREQ.evecs,[9 4 2]);
verifySize(testCase,FREQ.ts,[4 600 2]);
verifyEqual(testCase,sum(FREQ.evals,1),[100 100],'AbsTol',1e-12);

% Original inactive trajectories cannot influence the replaced analysis.
data(4:5,:) = 7*data(4:5,:)-300;
changed = FREQNESS_NetworkEstimation_Mocap(data,args{:}, ...
    'bad_markers',2,'bad_marker_seed',19);
verifyNumericalOutputs(testCase,FREQ,changed);

end


function testParticipantMarkerMasksUseIndependentNoise(testCase)

rng(227);
data = randn(9,400,2);
args = {[1 2],25,'fwidth',[.25 .4],'ncomps',3};
FREQ = FREQNESS_NetworkEstimation_Mocap(data,args{:}, ...
    'bad_markers',{2,3},'bad_marker_seed',17,'bad_marker_noise_ratio',.01);
stream = RandStream('mt19937ar','Seed',17);
manual_data = data;
manual_data(4:6,:,1) = .01*median(std(data([1:3 7:9],:,1),0,2))*randn(stream,3,400);
manual_data(7:9,:,2) = .01*median(std(data(1:6,:,2),0,2))*randn(stream,3,400);
manual = FREQNESS_NetworkEstimation_Mocap(manual_data,args{:});
verifyNumericalOutputs(testCase,FREQ,manual);
verifyEqual(testCase,FREQ.bad_markers,{2;3});
verifyEqual(testCase,FREQ.bad_markers_by_participant,{2;3});
verifyEqual(testCase,FREQ.bad_marker_info.replacement_coordinates,{4:6;7:9});
verifySize(testCase,FREQ.evals,[9 2 2]);

shared = FREQNESS_NetworkEstimation_Mocap(data,args{:},'bad_markers',2);
expanded = FREQNESS_NetworkEstimation_Mocap(data,args{:},'bad_markers',{2;2});
verifyNumericalOutputs(testCase,shared,expanded);
verifyEqual(testCase,shared.bad_markers_by_participant,{2;2});

end


function testNoiseSeedsAreReproducibleWithoutGlobalRNGChanges(testCase)

rng(229);
data = randn(9,300);
args = {[1 2],25,'fwidth',[.25 .4],'ncomps',3,'bad_markers',2};
before = rng;
first = FREQNESS_NetworkEstimation_Mocap(data,args{:},'bad_marker_seed',7);
same = FREQNESS_NetworkEstimation_Mocap(data,args{:},'bad_marker_seed',7);
other = FREQNESS_NetworkEstimation_Mocap(data,args{:},'bad_marker_seed',8);
verifyEqual(testCase,first,same);
verifyGreaterThan(testCase,max(abs(first.ts(:)-other.ts(:))),0);
verifyEqual(testCase,rng,before);
verifyEqual(testCase,first.bad_marker_info.seed,7);
verifyEqual(testCase,first.bad_marker_info.generator,'mt19937ar');

end


function testBadMarkersAreWhiteInSelectedKinematicDomain(testCase)

rng(233);
data = randn(9,301);
args = {[1 2],25,'fwidth',[.25 .4],'ncomps',3};
velocity = diff(data,1,2)*25;
stream = RandStream('mt19937ar','Seed',5);
reference_sd = median(std(velocity([1:3 7:9],:),0,2));
velocity(4:6,:) = 1e-6*reference_sd*randn(stream,3,300);
methods = {'ged','pca'};
for methodi = 1:2
    FREQ = FREQNESS_NetworkEstimation_Mocap(data,args{:}, ...
        'method',methods{methodi},'kinematics','velocity','bad_markers',2, ...
        'bad_marker_seed',5,'bad_segments',[1 120]);
    manual = FREQNESS_NetworkEstimation_Mocap(velocity,args{:}, ...
        'method',methods{methodi},'bad_segments',[1 119 120]);
    verifyNumericalOutputs(testCase,FREQ,manual);
    verifyEqual(testCase,FREQ.bad_marker_info.domain,'velocity');
    verifyEqual(testCase,FREQ.bad_marker_info.reference_sd,reference_sd);
    verifyEqual(testCase,FREQ.bad_segments,[1 119 120]);
    verifyEqual(testCase,FREQ.input_n_samples,301);
    verifyEqual(testCase,FREQ.sample_offset,.5/25);
end

end


function testInactiveNaNsDoNotExcludeActiveTimeSamples(testCase)

rng(239);
data = randn(9,360);
data(4:6,51:300) = NaN;
args = {2,120,'fwidth',.3,'ncomps',3,'bad_markers',2};
FREQ = FREQNESS_NetworkEstimation_Mocap(data,args{:},'interpolate_gaps',false);
verifyEmpty(testCase,FREQ.bad_segments);
verifyFalse(testCase,FREQ.gap_info.has_detected_gaps);
verifyEqual(testCase,FREQ.bad_marker_info.ignored_input_nan_count,750);

data(1:3,101:103) = NaN;
verifyFailureMessage(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,args{:},'interpolate_gaps',false), ...
    ['data contains NaN gaps while interpolate_gaps is false. Enable ' ...
    'automatic interpolation or preprocess the gaps before estimation.']);
warning_state = warning('off','FREQNESS:GapInterpolation:MissingDataReconstructed');
cleanup = onCleanup(@() warning(warning_state));
FREQ = FREQNESS_NetworkEstimation_Mocap(data,args{:});
verifyEqual(testCase,FREQ.bad_segments,101:103);
verifyEqual(testCase,FREQ.gap_info.detected_bad_segments,101:103);

end


function testBadMarkerDurationAndIntegerInput(testCase)

rng(241);
data = int16(round(50*randn(9,400)));
args = {1,25,'fwidth',.3,'ncomps',3,'bad_markers',2};
full = FREQNESS_NetworkEstimation_Mocap(data,args{:},'duration',8);
truncated = FREQNESS_NetworkEstimation_Mocap(double(data(:,1:200)),args{:});
verifyNumericalOutputs(testCase,full,truncated);
verifyGreaterThan(testCase,full.bad_marker_info.noise_sd,0);
verifySize(testCase,full.ts,[3 200]);

end


function testBadMarkerValidation(testCase)

data = randn(9,240);
args = {2,120,'fwidth',.3,'ncomps',2};
invalid_markers = {0,4,1.5,NaN,Inf,1+1i,true,'2',[1 2;2 3],{1;2}};
for valuei = 1:numel(invalid_markers)
    verifyError(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
        data,args{:},'bad_markers',invalid_markers{valuei}), ...
        'FREQNESS:BadMarkers:InvalidIndices');
end
verifyError(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data,args{:},'bad_markers',1:3),'FREQNESS:BadMarkers:AllMarkersExcluded');
verifyError(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    data(1:8,:),args{:},'bad_markers',1),'FREQNESS:BadMarkers:InvalidCoordinates');
verifyError(testCase,@() FREQNESS_NetworkEstimation_Mocap( ...
    zeros(9,240),args{:},'bad_markers',2),'FREQNESS:BadMarkers:NoReferenceVariance');
invalid_ratios = {0,-1,NaN,Inf,[1e-6 1e-5],1i};
for valuei = 1:numel(invalid_ratios)
    verifyError(testCase,@() FREQNESS_NetworkEstimation_Mocap(data,args{:}, ...
        'bad_markers',2,'bad_marker_noise_ratio',invalid_ratios{valuei}), ...
        'FREQNESS:BadMarkers:InvalidNoiseRatio');
end
invalid_seeds = {-1,.5,2^32,Inf,NaN,[1 2],1i};
for valuei = 1:numel(invalid_seeds)
    verifyError(testCase,@() FREQNESS_NetworkEstimation_Mocap(data,args{:}, ...
        'bad_markers',2,'bad_marker_seed',invalid_seeds{valuei}), ...
        'FREQNESS:BadMarkers:InvalidSeed');
end

end


function verifyNumericalOutputs(testCase,actual,expected)

fields = {'evals','evecs','pats','ts','frex','fwhm'};
for fieldi = 1:numel(fields)
    verifyEqual(testCase,actual.(fields{fieldi}),expected.(fields{fieldi}));
end

end


function outputData = replaceDataValue(inputData,replacementValue)

outputData = inputData;
outputData(1) = replacementValue;

end


function verifyFailureMessage(testCase,functionHandle,expectedMessage)

didThrow = false;
try
    functionHandle();
catch exception
    didThrow = true;
    verifyEqual(testCase,exception.message,expectedMessage);
end
verifyTrue(testCase,didThrow,'Expected the function to throw an error.');

end
