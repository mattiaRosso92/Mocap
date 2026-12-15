"""Animation reconstruction invariants, independent of stored pattern amplitudes."""
import copy
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import numpy as np
import pytest
from scipy.linalg import eigh
from numpy.testing import assert_allclose, assert_array_equal
from freqness_mocap import FREQNESS_Visualizer_Mocap, Struct


@pytest.fixture(autouse=True)
def close_figures():
    yield
    for number in plt.get_fignums():
        figure = plt.figure(number)
        if hasattr(figure, '_freqness_animation'):
            figure._freqness_animation._draw_was_started = True
    plt.close('all')


def example(nsubs=2, method='ged'):
    rng = np.random.default_rng(512)
    ncoords, ntime = 6, 61
    marker = rng.normal(size=(ncoords,ntime,nsubs))+10*np.arange(ncoords)[:,None,None]
    freq = Struct(evals=np.full((ncoords,1,nsubs),100/ncoords),frex=np.array([1.]),
        pats=np.empty((ncoords,ncoords,1,nsubs)),evecs=np.empty((ncoords,ncoords,1,nsubs)),
        ts=np.empty((ncoords,ntime,1,nsubs)),kinematics='position')
    for subi in range(nsubs):
        q = rng.normal(size=(ncoords,ncoords)); R = q@q.T+np.eye(ncoords)
        q = rng.normal(size=(ncoords,ncoords)); S = q@q.T+2*np.eye(ncoords)
        _, W = eigh(S,R if method=='ged' else np.eye(ncoords))
        P = S@W
        P *= np.sign(P[np.argmax(abs(P),axis=0),np.arange(ncoords)])[None,:]
        freq.evecs[:,:,0,subi] = W
        freq.pats[:,:,0,subi] = P
        freq.ts[:,:,0,subi] = W.T@marker[:,:,subi]
    options = Struct(frex=[1],labels=['A','B'],markerData=marker,comp=2,srate=250,
        start=0,animate=True,animation_duration=.24,plot_matrix=False,plot_bones=False)
    return freq, options


def frame(freq, options, index=1, **kwargs):
    figures = FREQNESS_Visualizer_Mocap(freq,None,options,**kwargs)
    fig = figures.animation[0]
    fig._freqness_animation._func(index)
    fig._freqness_animation._draw_was_started = True
    coords = np.stack([np.asarray(h._offsets3d).T.reshape(-1) for h in fig.axes[1].collections],axis=1)
    return coords,fig


def inverse_frame(freq, options, gain, index=1):
    nsubs = options.markerData.shape[2]
    sample = index*(10+5*nsubs)
    result = np.empty((6,nsubs))
    for subi in range(nsubs):
        # Full inverse basis is independent of the forward-pattern formula.
        A = np.linalg.inv(freq.evecs[:,:,0,subi].T)
        scores = freq.ts[options.comp-1,:,0,subi]
        result[:,subi] = options.markerData[:,:,subi].mean(axis=1)+gain*A[:,options.comp-1]*(scores[sample]-scores.mean())
    return result


@pytest.mark.parametrize('nsubs',[1,2])
def test_default_and_explicit_gain_preserve_sources(nsubs):
    freq,options = example(nsubs)
    before = copy.deepcopy(freq)
    marker_before = options.markerData.copy()
    for gain,kwargs in ((1.25,{}),(1,{'animation_scale':1}),(2,{'animation_scale':2})):
        actual,fig = frame(freq,options,**kwargs)
        assert_allclose(actual,inverse_frame(freq,options,gain),atol=1e-10)
        stride = 10+5*nsubs
        assert fig._freqness_animation.event_source.interval == 1000*stride/options.srate
        for subi,points in enumerate(fig.axes[2].collections):
            assert_array_equal(np.array(points._offsets3d).T.reshape(-1),options.markerData[:,stride,subi])
            score = freq.ts[options.comp-1,:,0,subi]
            assert_allclose(fig.axes[0].lines[2*subi].get_ydata(),(score-score.mean())[::stride],atol=1e-12)
        for field in ('evals','evecs','pats','ts'):
            assert_array_equal(freq[field],before[field])
        assert_array_equal(options.markerData,marker_before)
        for getter in ('get_xlim','get_ylim','get_zlim'):
            assert_array_equal(getattr(fig.axes[1],getter)(),getattr(fig.axes[2],getter)())
        plt.close('all')


@pytest.mark.parametrize('method',['ged','pca'])
def test_full_basis_reconstructs_centred_input(method):
    freq,options = example(method=method)
    mean_posture = options.markerData.mean(axis=1)
    total = np.zeros_like(mean_posture)
    for comp in range(1,7):
        options.comp = comp
        actual,_ = frame(freq,options,animation_scale=1)
        total += actual-mean_posture
        plt.close('all')
    assert_allclose(total,options.markerData[:,20,:]-mean_posture,atol=1e-10)


def test_joint_filter_score_scaling_and_pattern_sign_invariance():
    freq,options = example()
    reference = inverse_frame(freq,options,1.25)
    for subi,scale in enumerate((-3,7)):
        freq.evecs[:,1,0,subi] *= scale
        freq.ts[1,:,0,subi] *= scale
        freq.pats[:,1,0,subi] *= -abs(scale)
    actual,_ = frame(freq,options)
    assert_allclose(actual,reference,atol=1e-10)


@pytest.mark.parametrize('value',[0,-1,np.nan,np.inf,[1,2],1j,True])
def test_invalid_scale(value):
    freq,options = example()
    with pytest.raises(ValueError,match='animation_scale'):
        frame(freq,options,animation_scale=value)


@pytest.mark.parametrize('field,mutation',[
    ('evecs',lambda x: None),('evecs',lambda x:x[:3]),
    ('pats',lambda x:np.zeros_like(x)),('ts',lambda x:x[:1]),
    ('ts',lambda x:np.full_like(x,np.nan))])
def test_invalid_animation_pairing(field,mutation):
    freq,options = example()
    setattr(freq,field,mutation(freq[field]))
    with pytest.raises(ValueError):
        frame(freq,options)
