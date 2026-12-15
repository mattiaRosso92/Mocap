function tests = testFREQNESSVisualizerMocap
%TESTFREQNESSVISUALIZERMOCAP Tests for gap-aware marker visualization.

tests = functiontests(localfunctions);

end


function setupOnce(testCase)

testRoot = fileparts(mfilename('fullpath'));
toolboxRoot = fileparts(testRoot);
addpath(genpath(fullfile(toolboxRoot,'FREQNESS_Functions')));
testCase.TestData.toolboxRoot = toolboxRoot;

end


function testNaNMarkerDataUseSharedGapInterpolation(testCase)

originalVisibility = get(groot,'DefaultFigureVisible');
set(groot,'DefaultFigureVisible','off');
cleanup = onCleanup(@() restoreFigures(originalVisibility));

nSamples = 30;
time = 1:nSamples;
markerData = repmat(time,6,1)+(1:6)';
markerData(1:3,10:12) = NaN;

FREQ = struct();
FREQ.evals = (1:6)';
FREQ.frex = 1;
FREQ.pats = randn(6,1);
FREQ.ts = randn(1,nSamples);
FREQ.gap_info = struct( ...
    'maximum_interpolated_gap_seconds',0.05, ...
    'maximum_reconstructed_gap_seconds',[]);

Patterns = struct('frex',1,'labels',{{'Marker 1','Marker 2'}}, ...
    'markerData',markerData,'comp',1,'srate',100,'start',0, ...
    'plot_bones',false,'plot_matrix',false,'animate',false);

verifyWarning(testCase,@() FREQNESS_Visualizer_Mocap( ...
    FREQ,[],Patterns),'FREQNESS:GapInterpolation:MissingDataReconstructed');

end


function testMethodAwareLandscapeLabels(testCase)

original_visibility = get(groot,'DefaultFigureVisible');
set(groot,'DefaultFigureVisible','off');
cleanup = onCleanup(@() restoreFigures(original_visibility));
FREQ = struct('evals',[60 50 40; 40 50 60],'frex',[1 2 4]);
Landscape = struct('frex',[1 2 4],'ncomps',2);
methods = {'','ged','pca'};
labels = {'FREQ','GED','PCA'};
for methodi = 1:3
    if methodi>1, FREQ.method = methods{methodi}; end
    figures = FREQNESS_Visualizer_Mocap(FREQ,Landscape);
    ax = findobj(figures.landscape,'Type','axes');
    if methodi==3
        verifyEqual(testCase,ax.YLabel.String,'Narrowband variance (%)');
    else
        verifyEqual(testCase,ax.YLabel.String,'Relative eigenvalue contribution (%)');
    end
    curve = findobj(ax,'Type','line','DisplayName',[labels{methodi} ' #1']);
    assertNumElements(testCase,curve,1);
    verifyEqual(testCase,curve.YData([1 end]),[60 40],'AbsTol',1e-12);
end

end


function testVelocityStaticPatternsButNoPositionalAnimation(testCase)

original_visibility = get(groot,'DefaultFigureVisible');
set(groot,'DefaultFigureVisible','off');
cleanup = onCleanup(@() restoreFigures(original_visibility));
rng(151);
FREQ = struct('evals',(1:6)','frex',1,'pats',randn(6,1), ...
    'ts',randn(1,29),'method','pca','kinematics','velocity');
Patterns = struct('frex',1,'labels',{{'Marker 1','Marker 2'}}, ...
    'markerData',randn(6,30),'comp',1,'srate',100,'start',0, ...
    'plot_bones',false,'plot_matrix',true,'animate',false);
figures = FREQNESS_Visualizer_Mocap(FREQ,[],Patterns);
verifyNumElements(testCase,figures.patterns,1);
verifyNumElements(testCase,figures.pattern_matrix,1);
verifyEmpty(testCase,figures.animation);
Patterns.animate = true;
verifyError(testCase,@() FREQNESS_Visualizer_Mocap(FREQ,[],Patterns), ...
    'FREQNESS:Visualizer:VelocityAnimation');

end


function restoreFigures(originalVisibility)

close all force
set(groot,'DefaultFigureVisible',originalVisibility);

end


function testAnimationDefaultAndExplicitScale(testCase)

original_visibility = get(groot,'DefaultFigureVisible');
set(groot,'DefaultFigureVisible','off');
cleanup = onCleanup(@() restoreFigures(original_visibility));
for nsubs = [1 2]
    [FREQ,Patterns] = animation_fixture(nsubs,'ged');
    saved_FREQ = FREQ;
    saved_marker = Patterns.markerData;
    for animation_scale = [1.25 1]
        if animation_scale==1.25
            figures = FREQNESS_Visualizer_Mocap(FREQ,[],Patterns);
        else
            figures = FREQNESS_Visualizer_Mocap(FREQ,[],Patterns, ...
                'animation_scale',animation_scale);
        end
        [actual,ax_component,ax_original] = animation_coordinates(figures.animation,nsubs);
        expected = inverse_basis_frame(FREQ,Patterns,animation_scale);
        verifyEqual(testCase,actual,expected,'AbsTol',1e-10);
        verifyEqual(testCase,ax_component.XLim,ax_original.XLim);
        verifyEqual(testCase,ax_component.YLim,ax_original.YLim);
        verifyEqual(testCase,ax_component.ZLim,ax_original.ZLim);
        verifyEqual(testCase,ax_component.DataAspectRatio,[1 1 1]);
        for subi = 1:nsubs
            raw_scatter = find_participant_scatter(ax_original,subi);
            raw_xyz = [raw_scatter.XData(:) raw_scatter.YData(:) raw_scatter.ZData(:)];
            verifyEqual(testCase,reshape(raw_xyz',[],1),Patterns.markerData(:,1,subi));
            curve = findobj(figures.animation,'Type','line','DisplayName', ...
                sprintf('Participant #%d',subi));
            scores = reshape(FREQ.ts(Patterns.comp,:,1,subi),1,[]);
            idx_samples = 1:(10+5*nsubs):size(scores,2);
            verifyEqual(testCase,curve.YData, ...
                scores(idx_samples)-mean(scores),'AbsTol',1e-12);
        end
        verifyEqual(testCase,FREQ,saved_FREQ);
        verifyEqual(testCase,Patterns.markerData,saved_marker);
        close all force
    end
end

end


function testAnimationFullBasisIdentity(testCase)

original_visibility = get(groot,'DefaultFigureVisible');
set(groot,'DefaultFigureVisible','off');
cleanup = onCleanup(@() restoreFigures(original_visibility));
for method = {'ged','pca'}
    [FREQ,Patterns] = animation_fixture(2,method{1});
    mean_posture = reshape(mean(Patterns.markerData,2),6,2);
    summed = zeros(6,2);
    for compi = 1:6
        Patterns.comp = compi;
        figures = FREQNESS_Visualizer_Mocap(FREQ,[],Patterns,'animation_scale',1);
        actual = animation_coordinates(figures.animation,2);
        summed = summed+actual-mean_posture;
        close all force
    end
    expected = reshape(Patterns.markerData(:,1,:),6,2)-mean_posture;
    verifyEqual(testCase,summed,expected,'AbsTol',1e-10);
end

end


function testAnimationSignAndScaleInvariance(testCase)

original_visibility = get(groot,'DefaultFigureVisible');
set(groot,'DefaultFigureVisible','off');
cleanup = onCleanup(@() restoreFigures(original_visibility));
[FREQ,Patterns] = animation_fixture(2,'ged');
reference = inverse_basis_frame(FREQ,Patterns,1.25);
for subi = 1:2
    factors = [-3 7];
    FREQ.evecs(:,Patterns.comp,1,subi) = ...
        factors(subi)*FREQ.evecs(:,Patterns.comp,1,subi);
    FREQ.ts(Patterns.comp,:,1,subi) = factors(subi)*FREQ.ts(Patterns.comp,:,1,subi);
    FREQ.pats(:,Patterns.comp,1,subi) = ...
        -abs(factors(subi))*FREQ.pats(:,Patterns.comp,1,subi);
end
figures = FREQNESS_Visualizer_Mocap(FREQ,[],Patterns);
actual = animation_coordinates(figures.animation,2);
verifyEqual(testCase,actual,reference,'AbsTol',1e-10);

end


function testAnimationRejectsInvalidScaleAndPairing(testCase)

original_visibility = get(groot,'DefaultFigureVisible');
set(groot,'DefaultFigureVisible','off');
cleanup = onCleanup(@() restoreFigures(original_visibility));
[FREQ,Patterns] = animation_fixture(2,'ged');
for value = {0,-1,NaN,Inf,[1 2],1i,true}
    verifyError(testCase,@() FREQNESS_Visualizer_Mocap( ...
        FREQ,[],Patterns,'animation_scale',value{1}), ...
        'FREQNESS:Visualizer:AnimationScale');
end
bad = rmfield(FREQ,'evecs');
verifyError(testCase,@() FREQNESS_Visualizer_Mocap(bad,[],Patterns), ...
    'FREQNESS:Visualizer:AnimationFilters');
bad = FREQ; bad.evecs = bad.evecs(1:3,:,:,:);
verifyError(testCase,@() FREQNESS_Visualizer_Mocap(bad,[],Patterns), ...
    'FREQNESS:Visualizer:AnimationFilters');
bad = FREQ; bad.ts = bad.ts(1,:,:,:);
verifyError(testCase,@() FREQNESS_Visualizer_Mocap(bad,[],Patterns), ...
    'FREQNESS:Visualizer:AnimationScores');
bad = FREQ; bad.pats(:,Patterns.comp,:,:) = 0;
verifyError(testCase,@() FREQNESS_Visualizer_Mocap(bad,[],Patterns), ...
    'FREQNESS:Visualizer:AnimationProjection');
bad = FREQ; bad.ts(Patterns.comp,1,1,1) = NaN;
verifyError(testCase,@() FREQNESS_Visualizer_Mocap(bad,[],Patterns), ...
    'FREQNESS:Visualizer:AnimationFinite');

end


function [FREQ,Patterns] = animation_fixture(nsubs,method)

rng(512);
nchannels = 6;
npnts = 61;
marker = randn(nchannels,npnts,nsubs)+reshape(10*(1:nchannels),[],1);
FREQ = struct('evals',repmat((100/nchannels)*ones(nchannels,1),1,1,nsubs), ...
    'frex',1,'pats',zeros(nchannels,nchannels,1,nsubs), ...
    'evecs',zeros(nchannels,nchannels,1,nsubs), ...
    'ts',zeros(nchannels,npnts,1,nsubs),'kinematics','position');
for subi = 1:nsubs
    q = randn(nchannels); R = q*q'+eye(nchannels);
    q = randn(nchannels); S = q*q'+2*eye(nchannels);
    if strcmp(method,'ged'), W = eig_vectors(S,R); else, W = eig_vectors(S,eye(nchannels)); end
    P = S*W;
    [~,idx_max] = max(abs(P),[],1);
    P = P.*sign(P(sub2ind(size(P),idx_max,1:nchannels)));
    FREQ.evecs(:,:,1,subi) = W;
    FREQ.pats(:,:,1,subi) = P;
    FREQ.ts(:,:,1,subi) = W'*marker(:,:,subi);
end
Patterns = struct('frex',1,'labels',{{'A','B'}},'markerData',marker, ...
    'comp',2,'srate',1000,'start',0,'animate',true, ...
    'animation_duration',.02,'plot_matrix',false,'plot_bones',false);

end


function W = eig_vectors(S,R)
[W,~] = eig(S,R);
end


function expected = inverse_basis_frame(FREQ,Patterns,animation_scale)

nsubs = size(Patterns.markerData,3);
nchannels = size(Patterns.markerData,1);
expected = zeros(nchannels,nsubs);
for subi = 1:nsubs
    % Independent ground truth: invert the complete filter basis, without pats.
    A = FREQ.evecs(:,:,1,subi)'\eye(nchannels);
    scores = reshape(FREQ.ts(Patterns.comp,:,1,subi),1,[]);
    expected(:,subi) = mean(Patterns.markerData(:,:,subi),2)+ ...
        animation_scale*A(:,Patterns.comp)*(scores(1)-mean(scores));
end

end


function [coordinates,ax_component,ax_original] = animation_coordinates(fig,nsubs)

all_axes = findobj(fig,'Type','axes');
ax_component = all_axes(arrayfun(@(ax) startsWith(ax.Title.String,'Component backprojection'),all_axes));
ax_original = all_axes(arrayfun(@(ax) strcmp(ax.Title.String,'Original movement'),all_axes));
coordinates = zeros(6,nsubs);
for subi = 1:nsubs
    markers = find_participant_scatter(ax_component,subi);
    xyz = [markers.XData(:) markers.YData(:) markers.ZData(:)];
    coordinates(:,subi) = reshape(xyz',[],1);
end

end


function markers = find_participant_scatter(ax,subi)

colors = [0 0 1;1 0 0];
markers = findobj(ax,'Type','scatter');
markers = markers(arrayfun(@(h) isequal(h.CData,colors(subi,:)),markers));

end
