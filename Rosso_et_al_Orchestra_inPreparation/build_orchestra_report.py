"""Publish Block 3's MATLAB figures as an offline HTML gallery (stdlib only).

No analysis or replotting happens here: MATLAB's catalogs supply the spectra,
chronological order, empirical peaks, labels, and original figure paths.
"""
import argparse
from collections import Counter
import csv
import html
import json
import math
import os
from pathlib import Path
from urllib.parse import quote

CSS = """
:root{font-family:system-ui,-apple-system,sans-serif;color:#193049;background:#f4f6f8}
*{box-sizing:border-box}[hidden]{display:none!important}body{max-width:1500px;margin:auto;padding:32px}h1{font-size:32px;margin:10px 0 20px}h2{font-size:22px}p{line-height:1.6}a{color:#28568a}nav,.types,.links{display:flex;gap:10px;flex-wrap:wrap;margin:18px 0}nav a,.types button,.links a,.more{background:white;border:1px solid #d4dce5;border-radius:8px;padding:11px 15px;text-decoration:none;font:inherit;cursor:pointer}.active{background:#243e59!important;color:white!important}.note{background:#eaf0f6;border-left:4px solid #6789ab;padding:14px 18px;font-size:14px;line-height:1.6}.legend{display:flex;align-items:center;gap:12px;flex-wrap:wrap;margin:18px 0;font-size:14px}.gradient{display:inline-block;width:180px;height:12px;border-radius:8px;background:linear-gradient(90deg,var(--first),var(--last))}.purple{width:13px;height:13px;background:var(--concert);border-radius:50%}.panel{background:white;padding:22px;border:1px solid #dce3ea;border-radius:12px;margin:22px 0}.filters{display:flex;gap:18px;flex-wrap:wrap}label{display:flex;flex-direction:column;gap:7px;font-size:14px}select,input{min-width:210px;padding:10px;border:1px solid #cbd4dd;border-radius:7px;font:inherit}.cards{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:22px}.cards.landscapes{grid-template-columns:1fr}.card{background:white;border:1px solid #dce3ea;border-radius:12px;overflow:hidden}.card header{padding:18px 20px 2px}.card h3{font-size:18px;margin:0 0 8px}.card img{display:block;width:100%;height:auto}.caption{padding:12px 20px;font-size:14px;line-height:1.5}.muted,.meta{color:#5b6c7d;font-size:14px;line-height:1.6}.flag{color:#8c4614;font-weight:600}.more{display:block;margin:22px auto}footer{padding:30px 0;font-size:13px;color:#5b6c7d;line-height:1.7}table{width:100%;border-collapse:collapse}td,th{text-align:left;padding:13px;border-bottom:1px solid #e3e8ed}dialog{width:97vw;max-width:1800px;max-height:95vh;border:0;border-radius:12px;padding:0}dialog::backdrop{background:#102334bb}dialog img{display:block;max-width:100%;max-height:83vh;object-fit:contain;margin:auto}.bar{padding:14px;display:flex;align-items:center;gap:16px;background:#edf2f7}.bar .title{flex:1}.bar button{font:inherit;padding:8px;cursor:pointer}@media(max-width:850px){body{padding:18px}.cards{grid-template-columns:1fr}h1{font-size:26px}}
"""
JS = r"""
const stage=document.body.dataset.stage, initialPiece=document.body.dataset.piece;
const calibration=document.querySelector('#calibration'),reference=document.querySelector('#reference'),context=document.querySelector('#filter-context');
const orchestra=document.querySelector('#orchestra');
const piece=document.querySelector('#piece'),recording=document.querySelector('#recording'),search=document.querySelector('#search'),grid=document.querySelector('#cards'),more=document.querySelector('#more');
const params=new URLSearchParams(location.search);
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const landscapeView=document.querySelector('#landscape-view');
if(landscapeView)landscapeView.value=params.get('landscapes')==='segments'?'segments':'sessions';
let kind='leading',limit=12;
calibration.value=DATA.calibrations.includes(params.get('calibration'))?params.get('calibration'):DATA.default_calibration;
const defaultSegmentReference=DATA.default_segment_reference;
reference.value=stage==='full_piece'?'hz':(DATA.references.includes(params.get('reference'))?params.get('reference'):defaultSegmentReference);
reference.disabled=stage==='full_piece';
context.value=DATA.filter_contexts.includes(params.get('context'))?params.get('context'):DATA.default_filter_context;
context.disabled=stage==='full_piece';
orchestra.value=DATA.orchestra_modes.includes(params.get('orchestra'))?params.get('orchestra'):DATA.default_orchestra_mode;
orchestra.disabled=stage==='full_piece';
function selectedData(){
 const key=calibration.value+':'+reference.value,base=DATA.datasets[key]||{},selected={};
 const fullBase=DATA.datasets[calibration.value+':hz']||{};
 if(fullBase.full_piece)selected.full_piece=fullBase.full_piece;
 const modeSuffix=orchestra.value==='measured'?'':':'+orchestra.value;
 const segmentKey=key+(context.value==='continuous_recording'?':continuous_recording':'')+modeSuffix;
 const segments=DATA.datasets[segmentKey]?.segment_piece;
 if(segments)selected.segment_piece=segments;
 return selected;
}
function current(){return selectedData()[stage]||{observations:[],overlays:[]}}
function labelCaption(o){return kind==='matrix'&&o.matrix_label_status==='provisional'?' · Provisional musician labels; '+o.matrix_label_review+' pending':''}
function sampleCaption(o){return o.ntracks+' tracks · '+(o.filter_context==='continuous_recording'?o.covariance_n_samples.toLocaleString()+' covariance samples / '+o.filter_context_n_samples.toLocaleString()+' filtered samples':o.npnts.toLocaleString()+' frames')+(o.marker_noise_policy?' · '+o.replaced_marker_count+' excluded markers replaced with noise':'')}
function updateLinks(){const query=new URLSearchParams({calibration:calibration.value,reference:reference.value,context:context.value,orchestra:orchestra.value});if(landscapeView)query.set('landscapes',landscapeView.value);document.querySelectorAll('a[data-navigation]').forEach(a=>{const targetQuery=new URLSearchParams(query);if(stage==='full_piece'&&!a.pathname.split('/').pop().startsWith('full-'))targetQuery.set('reference',defaultSegmentReference);a.search=targetQuery.toString()});history.replaceState(null,'','?'+query.toString())}
function setRecordings(){const previous=recording.value;recording.replaceChildren(new Option('All recordings',''));for(const o of current().observations.filter(o=>!piece.value||o.piece===piece.value)){if(![...recording.options].some(x=>x.value===o.recording))recording.add(new Option(o.piece+' · '+o.recording_label,o.recording))}recording.value=[...recording.options].some(o=>o.value===previous)?previous:''}
function render(){
 const data=current(),q=search.value.trim().toLowerCase(),overlay=kind==='leading'||kind==='h2';
 const hasSessionMeans=!!data.session_overlays?.length,sessionMeans=stage==='segment_piece'&&landscapeView?.value==='sessions'&&hasSessionMeans;
 if(landscapeView){landscapeView.parentElement.hidden=!overlay;landscapeView.options[0].disabled=!hasSessionMeans;if(!hasSessionMeans)landscapeView.value='segments';}
 const comparisons=stage==='full_piece'||sessionMeans;
 document.querySelector('#session-legend').hidden=!overlay||!comparisons;
 document.querySelector('#segment-legend').hidden=!overlay||comparisons;
 grid.classList.toggle('landscapes',overlay||kind==='matrix');let selected;
 const recordingPiece=data.observations.find(o=>o.recording===recording.value)?.piece;
 const matchesRecording=o=>!recording.value||(o.recording?o.recording===recording.value:o.piece===recordingPiece);
 if(overlay){selected=(sessionMeans?data.session_overlays:data.overlays).filter(o=>(!piece.value||o.piece===piece.value)&&matchesRecording(o)&&(!q||[o.title,...o.labels].join(' ').toLowerCase().includes(q))).map(o=>({title:o.title,src:o.figures[kind],meta:o.ncurves+(sessionMeans?' session means · equal weight per available segment; segment counts in legend':' individual curves'+(o.mean_nsegments?' + black mean (equal segment weights)':'')+' · '+(stage==='full_piece'?'all sessions for this piece':'musical segments in score order')),caption:(kind==='leading'?'Component 1 · percent of complete eigenvalue sum':'H2 entropy · nats · complete eigenspectrum')+(sessionMeans?' · Means include available segments only; missing segments are not imputed':'')+(o.insufficient_cycles_flag?' · Crosses: limited cycle support'+(sessionMeans?' in at least one contributing segment':''):'')+(o.bandwidth_below_resolution_flag?' · Triangles: filter bandwidth below Fourier spacing'+(sessionMeans?' in at least one contributing segment':''):'')+(o.marker_noise_flag?' · Activity-based noise replacement':''),flag:!!o.insufficient_cycles_flag||!!o.bandwidth_below_resolution_flag}))}
 else{selected=data.observations.filter(o=>(!piece.value||o.piece===piece.value)&&(!recording.value||o.recording===recording.value)&&(!q||[o.piece,o.recording,o.recording_label,o.segment_label].join(' ').toLowerCase().includes(q))&&o.figures[kind]).map(o=>({title:o.piece+' · '+o.recording_label+(o.segment_label?' · '+o.segment_index+' | '+o.segment_label:''),src:o.figures[kind],meta:sampleCaption(o),caption:'Component 1 at '+o.peak_frequency.toFixed(3)+' Hz'+(o.peak_frequency_normalized!=null?' / '+o.peak_frequency_normalized.toFixed(3)+' × beat':'')+' · '+({matrix:'Absolute weights; raw pattern units',activation:'Absolute coordinate weights / observation maximum',xy_norm:'XY vector magnitude / observation maximum'}[kind])+labelCaption(o)+(o.boundary_peak?' · FREQUENCY BOUNDARY':'')+(o.peak_tie_count>1?' · FIRST TIED BIN':'')+(o.insufficient_cycles?.some(Boolean)?' · Limited cycle support; see landscape markers':'')+(o.bandwidth_below_resolution?.some(Boolean)?' · Some filter bandwidths are below Fourier spacing':''),flag:o.boundary_peak||o.peak_tie_count>1||o.insufficient_cycles?.some(Boolean)||o.bandwidth_below_resolution?.some(Boolean)}))}
 document.querySelector('#count').textContent=selected.length+' figures match · showing '+Math.min(limit,selected.length)+(overlay&&comparisons?' · each overlay retains all sessions for its piece':'');
 grid.innerHTML=selected.slice(0,limit).map(o=>`<article class="card"><header><h3>${esc(o.title)}</h3><p class="meta">${esc(o.meta)}</p></header><a class="image-link" href="${esc(o.src)}" data-title="${esc(o.title)}"><img loading="lazy" src="${esc(o.src)}" alt="${esc(o.title+' — '+o.caption)}"></a><div class="caption ${o.flag?'flag':''}">${esc(o.caption)} · <a href="${esc(o.src)}" target="_blank">Full size ↗</a></div></article>`).join('')||'<p>No figures available for this selection. Beat normalization is available only for segments with a usable tempo under the selected reviewed or provisional policy.</p>';more.hidden=selected.length<=limit;
}
function changeMode(){
 const datasets=selectedData(),all=(stage?[datasets[stage]].filter(Boolean):Object.values(datasets)).flatMap(d=>d.observations);
 const rates=[...new Set(all.map(o=>o.srate))].join(', ');
 const confirmed=all.length&&all.every(o=>o.srate_confirmed&&o.timing_provenance?.srate_confirmation_source==='user');
 document.querySelector('#provenance').textContent=(calibration.value==='physical'?'Physical':'Legacy')+' filters · '+(reference.value!=='hz'?(reference.value==='beat_provisional'?'PROVISIONAL beat-relative segment analysis':'Beat-relative segment analysis'):'Physical-frequency analysis')+' · '+(all.length?rates+' Hz sampling rate'+(confirmed?' (user-confirmed 28 November 2026)':' (see catalog provenance)'):'results not available');
 document.querySelector('#filter-context-note').textContent=stage==='full_piece'?'Full-piece results use complete recordings and are independent of the segment-filtering selector.':context.value==='continuous_recording'?'Continuous filtering: the complete movement recording supplies filter context; both covariance matrices use the selected musical segment. Neighboring movement can contribute through the filter.':'Cropped filtering: each supplied movement segment is filtered and analyzed separately.';
 document.querySelector('#tempo-context').textContent=stage==='full_piece'?'Beat normalization is available for musical segments; full pieces are shown in Hz.':reference.value==='beat_provisional'?'PROVISIONAL — verification required: first-ranked whole-WAV MIR candidate, without octave correction. Musical beat level, tempo stability and audio/motion alignment are UNVERIFIED. These scalar candidates may be wrong or may not describe a changing tempo.':reference.value==='beat'?'Only explicitly reviewed, accepted beat frequencies are included. Audio/frame alignment remains a separate limitation. Crosses flag limited cycles within the covariance window; triangles flag filter bandwidths below the filtering input’s Fourier spacing. These diagnostics do not certify narrowband validity.':(DATA.references.includes('beat_provisional')?'Provisional beat-normalized results are available in the frequency selector; tempo and audio/motion alignment still require verification.':DATA.references.includes('beat')?'':'Beat-normalized results are not available in this report.');
 const replaced=all.filter(o=>o.marker_noise_policy==='independent_white_noise');
 const threshold=DATA.playing_threshold==null?'':(100*DATA.playing_threshold).toFixed(1)+'%';
 document.querySelector('#activity-context').textContent=stage==='full_piece'?'Full pieces retain all measured musicians; the Playing/Silent switch applies only to sections.':(['playing','silent'].includes(orchestra.value)?(orchestra.value==='playing'?'Playing orchestra: retain musicians with bars played ≥ ':'Silent orchestra: retain musicians with bars played < ')+threshold+'. Excluded markers receive tiny independent noise throughout the filtering input. “Silent” can include occasional playing; this is a bar proportion, not elapsed time.':replaced.length?'Historical inactivity mask: only fully inactive musicians are replaced.':'Measured orchestra: all supplied trajectories retained; this is not the thresholded Playing analysis.')+(!datasets.segment_piece?' Results unavailable for this combination; see the run status and coverage notes.':'');
 if(all.some(o=>o.activity_assignment_status==='provisional'))document.querySelector('#activity-context').textContent+=' PROVISIONAL subgroup assignments: musician identities, violin groups and ambiguous score parts require PK review; conductor assumed active.';
 const provisional=all.filter(o=>o.matrix_label_status==='provisional').length;
 document.querySelector('#label-context').textContent=provisional?provisional+' activation matrices use provisional musician/instrument labels from the Carmen demo. Numeric track IDs are retained. Peter Keller must double-check the assignments by visual inspection.':'Activation matrices retain numeric track IDs; musician labels are not supplied for this selection.';
 document.querySelector('#coverage').textContent=all.length+' observations in this selection. '+(stage?[datasets[stage]].filter(Boolean):Object.values(datasets)).map(d=>d.missing_text||'').filter(Boolean).filter((v,i,a)=>a.indexOf(v)===i).join(' ');
 if(stage){setRecordings();limit=12;render()}else{
 document.querySelector('#overview-rows').innerHTML=DATA.pieces.map(p=>'<tr><td>'+esc(p[0].toUpperCase()+p.slice(1))+'</td>'+[['full_piece','full','recordings'],['segment_piece','segments','segments']].map(([s,prefix,label])=>'<td><a data-navigation href="'+prefix+'-'+p+'.html">'+(datasets[s]?.observations||[]).filter(o=>o.piece===p).length+' '+label+'</a></td>').join('')+'</tr>').join('');}
 updateLinks();
}
calibration.onchange=reference.onchange=context.onchange=orchestra.onchange=changeMode;
if(stage){for(const p of DATA.pieces)piece.add(new Option(p[0].toUpperCase()+p.slice(1),p));piece.value=initialPiece;
if(landscapeView)landscapeView.onchange=()=>{limit=12;render();updateLinks()};
piece.onchange=()=>{setRecordings();limit=12;render()};recording.onchange=search.oninput=()=>{limit=12;render()};document.querySelectorAll('[data-kind]').forEach(b=>b.onclick=()=>{kind=b.dataset.kind;document.querySelectorAll('[data-kind]').forEach(x=>x.classList.toggle('active',x===b));limit=12;render()});more.onclick=()=>{limit+=12;render()};
const dialog=document.querySelector('dialog');document.addEventListener('click',e=>{const link=e.target.closest('a.image-link');if(!link)return;e.preventDefault();dialog.querySelector('img').src=link.href;dialog.querySelector('.title').textContent=link.dataset.title;dialog.querySelector('.original').href=link.href;dialog.showModal()});dialog.querySelector('button').onclick=()=>dialog.close();dialog.onclick=e=>{if(e.target===dialog)dialog.close()};}
changeMode();
"""


def as_list(value):
    """MATLAB encodes a scalar struct/string without array brackets."""
    if value is None:
        return []
    return value if isinstance(value, list) else [value]


def build_report(visualization_paths, report_path, run_context=None):
    """Combine independently computed calibrations; never relabel a result."""
    paths = [visualization_paths] if isinstance(visualization_paths, (str, Path)) else visualization_paths
    report_path = Path(report_path).resolve()
    run_context = {} if run_context is None else run_context
    if not isinstance(run_context, dict) or any(not isinstance(value, str) or not value.strip()
                                               for value in run_context.values()):
        raise ValueError('Run context must contain nonempty descriptive text fields.')
    datasets, figure_paths, palettes, orchestra_modes, playing_thresholds = {}, set(), [], set(), set()
    segment_palettes = []

    def figure_url(path):
        path = Path(path)
        if not path.is_file():
            raise FileNotFoundError(path)
        figure_paths.add(path)
        return quote(os.path.relpath(path, report_path), safe='/')

    for visualization_path in map(Path, paths):
        for stage in ['full_piece', 'segment_piece']:
            source = visualization_path / stage / 'figure_catalog.json'
            mean_source = visualization_path / stage / 'figure_catalog_segment_mean.json'
            if stage == 'segment_piece' and mean_source.is_file():
                source = mean_source
            selection_file = visualization_path / stage / 'figure_catalog_selection.json'
            if stage == 'segment_piece' and selection_file.is_file():
                selected_name = json.loads(selection_file.read_text()).get('catalog')
                if selected_name not in ['figure_catalog.json', 'figure_catalog_segment_mean.json',
                                         'figure_catalog_session_means.json']:
                    raise ValueError(f'Invalid figure catalog selection: {selection_file}')
                source = visualization_path / stage / selected_name
                if not source.is_file():
                    raise FileNotFoundError(source)
            if not source.is_file():
                continue
            raw = json.loads(source.read_text())
            settings = raw['settings']
            marker_policy = settings.get('marker_noise_policy', 'measured')
            if marker_policy not in ['measured', 'independent_white_noise'] or (stage == 'full_piece' and marker_policy != 'measured'):
                raise ValueError(f'Invalid marker replacement policy: {source}')
            orchestra_mode = settings.get('orchestra_mode',
                'inactive_only' if marker_policy == 'independent_white_noise' else 'measured')
            threshold = settings.get('playing_threshold')
            if (orchestra_mode not in ['measured', 'inactive_only', 'playing', 'silent']
                    or (orchestra_mode == 'measured') != (marker_policy == 'measured')):
                raise ValueError(f'Invalid orchestra mode: {source}')
            if orchestra_mode in ['playing', 'silent']:
                if (isinstance(threshold, bool) or not isinstance(threshold, (int, float))
                        or not math.isfinite(threshold) or not 0 <= threshold <= 1
                        or settings.get('proportion_basis') != 'bars_played'):
                    raise ValueError(f'Invalid playing threshold/proportion basis: {source}')
                playing_thresholds.add(threshold)
                if len(playing_thresholds) > 1:
                    raise ValueError('Build separate reports for different playing thresholds.')
            if stage == 'segment_piece':
                orchestra_modes.add(orchestra_mode)
            calibration = settings.get('filter_width_calibration')
            if calibration not in ['legacy', 'physical']:
                raise ValueError(f'Catalog lacks explicit legacy/physical calibration: {source}')
            reference = settings.get('frequency_reference', 'hz')
            if reference not in ['hz', 'beat']:
                raise ValueError(f'Unknown frequency reference: {reference}')
            if reference == 'beat' and stage == 'full_piece':
                raise ValueError('Beat-relative results must use existing musical segments.')
            provisional = settings.get('normalization_status') == 'provisional'
            if provisional and (reference != 'beat' or settings.get('tempo_policy') != 'provisional_whole_wav'):
                raise ValueError(f'Invalid provisional tempo policy: {source}')
            display_reference = 'beat_provisional' if provisional else reference
            context = raw.get('filter_context',
                              'full_recording' if stage == 'full_piece' else 'cropped_segment')
            allowed_contexts = (['full_recording'] if stage == 'full_piece'
                                else ['continuous_recording', 'cropped_segment'])
            if context not in allowed_contexts:
                raise ValueError(f'Invalid filter context for {stage}: {source}')
            key = f'{calibration}:{display_reference}'
            if context == 'continuous_recording':
                key += ':continuous_recording'
            if stage == 'segment_piece' and orchestra_mode != 'measured':
                key += ':'+orchestra_mode
            if stage in datasets.setdefault(key, {}):
                raise ValueError(f'Duplicate catalog for {key}/{stage}; select one run.')
            palettes.append(tuple(tuple(settings[k]) for k in ['color_first', 'color_last', 'color_concert']))
            if 'segment_palette' in raw:
                palette = raw['segment_palette']
                if (len(palette) != 2 or any(len(c) != 3 or any(not math.isfinite(v) or not 0 <= v <= 1
                                                              for v in c) for c in palette)):
                    raise ValueError(f'Invalid segment palette: {source}')
                segment_palettes.append(palette)
            observations, overlays = [], []
            for observation in as_list(raw['observations']):
                marker_info = observation.get('marker_noise')
                if bool(marker_info) != (marker_policy == 'independent_white_noise'):
                    raise ValueError(f'Marker replacement provenance disagrees with catalog: {source}')
                if marker_info:
                    indices = as_list(marker_info.get('bad_markers'))
                    excluded_ids = as_list(marker_info.get('excluded_track_ids'))
                    activity = marker_info.get('observation', {})
                    track_ids = as_list(activity.get('track_ids'))
                    statuses = as_list(activity.get('playing_status'))
                    if orchestra_mode in ['playing', 'silent']:
                        proportions = as_list(activity.get('playing_proportion'))
                        section = activity.get('score_section')
                        if (len(proportions) != len(track_ids)
                                or any(isinstance(p, bool) or not isinstance(p, (int, float))
                                       or not math.isfinite(p) or not 0 <= p <= 1 for p in proportions)
                                or isinstance(section, bool) or not isinstance(section, (int, float))
                                or not math.isfinite(section) or section < 1 or section != int(section)
                                or activity.get('proportion_basis') != 'bars_played'
                                or marker_info.get('proportion_basis') != 'bars_played'
                                or marker_info.get('orchestra_mode') != orchestra_mode
                                or marker_info.get('playing_threshold') != threshold):
                            raise ValueError(f'Invalid marker replacement provenance: {source}')
                        retained = [p >= threshold if orchestra_mode == 'playing' else p < threshold for p in proportions]
                        if (not any(retained) or as_list(marker_info.get('retained_track_ids')) !=
                                [track_id for track_id, keep in zip(track_ids, retained) if keep]):
                            raise ValueError(f'Invalid marker replacement provenance: {source}')
                        expected_indices = [i+1 for i, keep in enumerate(retained) if not keep]
                    else:
                        if len(statuses) != len(track_ids) or any(status not in ['active', 'inactive', 'partial'] for status in statuses):
                            raise ValueError(f'Invalid marker replacement provenance: {source}')
                        expected_indices = [i+1 for i, status in enumerate(statuses) if status == 'inactive']
                    ratio, seed = marker_info.get('noise_sd_ratio'), marker_info.get('seed')
                    toolbox_info = marker_info.get('toolbox_info', {})
                    activity_status = activity.get('status')
                    provisional_activity = (activity_status == 'provisional'
                        and settings.get('activity_policy') == 'provisional_subgroup'
                        and marker_info.get('assignment_policy') == 'provisional_subgroup')
                    if (marker_info.get('policy') != marker_policy
                            or marker_info.get('activity_status') != activity_status
                            or not (activity_status == 'reviewed' or provisional_activity)
                            or marker_info.get('scope') != 'complete_filtering_input'
                            or not marker_info.get('annotation_source')
                            or toolbox_info.get('policy') != marker_policy
                            or toolbox_info.get('noise_sd_ratio') != ratio or toolbox_info.get('seed') != seed
                            or toolbox_info.get('applied_flag') != bool(indices)
                            or len(track_ids) != observation['ntracks']
                            or any(isinstance(i, bool) or not isinstance(i, (int, float))
                                   or not math.isfinite(i) or int(i) != i or not 1 <= i <= len(track_ids) for i in indices)
                            or indices != expected_indices
                            or excluded_ids != [track_ids[int(i) - 1] for i in indices]
                            or observation.get('replaced_marker_count') != len(indices)
                            or isinstance(ratio, bool) or not isinstance(ratio, (int, float))
                            or not math.isfinite(ratio) or ratio <= 0
                            or isinstance(seed, bool) or not isinstance(seed, (int, float))
                            or not math.isfinite(seed) or int(seed) != seed or not 0 <= seed <= 2**32 - 1):
                        raise ValueError(f'Invalid marker replacement provenance: {source}')
                    observation['marker_noise_policy'] = marker_policy
                    observation['activity_assignment_status'] = activity_status
                if observation.get('filter_width_calibration') != calibration:
                    raise ValueError(f'Observation calibration disagrees with catalog: {source}')
                if observation.get('frequency_reference', 'hz') != reference:
                    raise ValueError(f'Observation frequency reference disagrees with catalog: {source}')
                if observation.get('filter_context', context if context != 'continuous_recording' else None) != context:
                    raise ValueError(f'Observation filter context disagrees with catalog: {source}')
                if context == 'continuous_recording':
                    fields = ['covariance_n_samples', 'covariance_duration_s',
                              'filter_context_n_samples', 'filter_context_duration_s', 'npnts', 'srate']
                    if any(isinstance(observation.get(f), bool)
                           or not isinstance(observation.get(f), (int, float))
                           or not math.isfinite(observation[f]) or observation[f] <= 0 for f in fields):
                        raise ValueError(f'Invalid continuous filtering sample metadata: {source}')
                    count, extent, full_count = (observation[f] for f in
                        ['covariance_n_samples', 'npnts', 'filter_context_n_samples'])
                    if (not all(float(n).is_integer() for n in [count, extent, full_count])
                            or not 2 <= count <= extent <= full_count
                            or not math.isclose(observation['covariance_duration_s'],
                                                count / observation['srate'], abs_tol=1e-9, rel_tol=1e-12)
                            or not math.isclose(observation['filter_context_duration_s'],
                                                full_count / observation['srate'], abs_tol=1e-9, rel_tol=1e-12)):
                        raise ValueError(f'Inconsistent continuous filtering durations or sample counts: {source}')
                if reference == 'beat' and not observation.get('beat_frex', 0) > 0:
                    raise ValueError(f'Beat-relative observation lacks its positive beat frequency: {source}')
                if (observation.get('normalization_status') == 'provisional') != provisional:
                    raise ValueError(f'Provisional tempo status disagrees with catalog: {source}')
                if provisional:
                    provenance = observation.get('tempo_provenance', {})
                    candidate = provenance.get('observation', {})
                    if (provenance.get('normalization_status') != 'provisional'
                            or provenance.get('tempo_policy') != 'provisional_whole_wav'
                            or not provenance.get('manual_review_required')
                            or candidate.get('status') != 'needs_review'
                            or candidate.get('eligible_flag') is not False
                            or not isinstance(provenance.get('selected_bpm'), (int, float))
                            or not math.isclose(provenance['selected_bpm'], 60 * observation['beat_frex'], rel_tol=1e-12)
                            or not math.isclose(provenance['selected_bpm'], candidate.get('whole_primary_bpm', math.nan), rel_tol=1e-12)):
                        raise ValueError(f'Invalid provisional candidate provenance: {source}')
                files = as_list(observation.pop('figure_files'))
                roles = as_list(observation.pop('figure_roles', None))
                if len(files) != len(roles) or len(set(roles)) != len(roles):
                    raise ValueError(f'Missing, duplicate or mismatched figure roles: {source}')
                if not set(roles).issubset({'matrix', 'activation', 'xy_norm'}):
                    raise ValueError(f'Unknown spatial figure role: {source}')
                observation['figures'] = {role: figure_url(p) for role, p in zip(roles, files)}
                label_info = observation.get('matrix_labels')
                if label_info:
                    labels = as_list(label_info.get('labels'))
                    track_ids = as_list(label_info.get('track_ids'))
                    if (label_info.get('status') != 'provisional'
                            or len(labels) != observation['ntracks']
                            or len(track_ids) != len(labels)
                            or len(set(track_ids)) != len(track_ids)
                            or not label_info.get('review_required')):
                        raise ValueError(f'Invalid provisional matrix-label metadata: {source}')
                    observation['matrix_label_status'] = label_info['status']
                    observation['matrix_label_review'] = label_info['review_required']
                observations.append(observation)
            for overlay in as_list(raw['overlays']):
                overlay['labels'] = as_list(overlay['labels'])
                if bool(overlay.get('marker_noise_flag', False)) != (marker_policy == 'independent_white_noise'):
                    raise ValueError(f'Overlay marker policy disagrees with catalog: {source}')
                segment_mean = overlay.get('segment_mean')
                if segment_mean:
                    contributors = [o for o in observations if o['piece'] == overlay['piece']
                                    and o['recording'] == overlay['recording']]
                    if (stage != 'segment_piece' or segment_mean.get('weighting') != 'equal_available_segments'
                            or segment_mean.get('nsegments') != len(contributors)
                            or len(contributors) != overlay['ncurves']
                            or segment_mean.get('frequency_reference') != reference):
                        raise ValueError(f'Invalid segment mean coverage: {source}')
                    grid = as_list(segment_mean['frex'])
                    for measure in ['component1', 'H2']:
                        values = as_list(segment_mean[measure])
                        if not grid or len(values) != len(grid):
                            raise ValueError(f'Invalid segment mean grid: {source}')
                        for i, value in enumerate(values):
                            if (not all(as_list(o.get('plot_frex') if reference == 'beat' else o.get('frex')) == grid
                                        and len(as_list(o.get(measure))) == len(grid) for o in contributors)
                                    or not math.isfinite(value)
                                    or not math.isclose(value, sum(o[measure][i] for o in contributors) / len(contributors),
                                                        rel_tol=1e-10, abs_tol=1e-12)):
                                raise ValueError(f'Segment mean disagrees with individual curves: {source}')
                    overlay['mean_nsegments'] = segment_mean['nsegments']
                files = as_list(overlay.pop('figure_files'))
                if len(files) != 2:
                    raise ValueError(f'Expected component-1/H2 overlay pair: {source}')
                overlay['figures'] = {kind: figure_url(p) for kind, p in zip(['leading', 'h2'], files)}
                overlays.append(overlay)
            session_overlays = []
            for overlay in as_list(raw.get('session_overlays', [])):
                means = as_list(overlay.get('session_means', []))
                expected = {o['recording']: o['segment_mean'] for o in overlays
                            if o['piece'] == overlay['piece'] and o.get('segment_mean')}
                if (stage != 'segment_piece' or not expected or overlay['ncurves'] != len(expected)
                        or len(means) != len(expected)
                        or [m['recording'] for m in means] != list(expected)
                        or bool(overlay.get('marker_noise_flag')) != (marker_policy == 'independent_white_noise')):
                    raise ValueError(f'Invalid session mean coverage or order: {source}')
                for mean in means:
                    original = expected[mean['recording']]
                    for field in ['weighting', 'nsegments', 'segment_indices', 'frequency_reference',
                                  'missing_policy', 'frex', 'component1', 'H2']:
                        if mean.get(field) != original.get(field):
                            raise ValueError(f'Session mean disagrees with recording mean: {source}')
                    if mean['frex'] != means[0]['frex']:
                        raise ValueError(f'Session means use different frequency grids: {source}')
                overlay['labels'] = as_list(overlay['labels'])
                files = as_list(overlay.pop('figure_files'))
                if len(files) != 2 or len(overlay['labels']) != len(means):
                    raise ValueError(f'Expected labelled component-1/H2 session pair: {source}')
                overlay['figures'] = {kind: figure_url(p) for kind, p in zip(['leading', 'h2'], files)}
                session_overlays.append(overlay)
            if 'session_overlays' in raw:
                expected_pieces = {o['piece'] for o in observations}
                if ({o['piece'] for o in session_overlays} != expected_pieces
                        or len(session_overlays) != len(expected_pieces)):
                    raise ValueError(f'Incomplete session comparison coverage: {source}')
            missing_text = ''
            index_path = visualization_path.parent.parent / '02_Core_SegmentPiece' / 'core_index.csv'
            if stage == 'segment_piece' and index_path.is_file():
                with index_path.open(newline='') as stream:
                    missing = [r for r in csv.DictReader(stream) if r['Status'] not in ['saved', 'existing', 'not_selected']]
                if missing:
                    if len(missing) <= 3:
                        missing_text = 'Unavailable segments: ' + '; '.join(' · '.join([r['Piece'], r['Recording'], r['SegmentLabel'], r['Status']]) for r in missing) + '.'
                    else:
                        counts = Counter(r['Status'] for r in missing)
                        missing_text = 'Unavailable segments: ' + ', '.join(f'{n} {status.replace("_", " ")}' for status, n in sorted(counts.items())) + '. See the core index for individual reasons.'
            datasets[key][stage] = {'observations': observations, 'overlays': overlays,
                                    'session_overlays': session_overlays,
                                    'missing_text': missing_text, 'filter_context': context}
            if 'matrix_label_settings' in raw:
                datasets[key][stage]['matrix_label_settings'] = raw['matrix_label_settings']
    if not datasets:
        raise ValueError('No Block 3 figure catalogs found.')
    if any(p != palettes[0] for p in palettes):
        raise ValueError('Catalogs use inconsistent chronological colors.')
    if any(p != segment_palettes[0] for p in segment_palettes):
        raise ValueError('Catalogs use inconsistent segment colors.')
    calibrations = [c for c in ['physical', 'legacy'] if any(k.startswith(c+':') for k in datasets)]
    references = [r for r in ['hz', 'beat_provisional', 'beat'] if any(k.split(':')[1] == r for k in datasets)]
    contexts = [c for c in ['continuous_recording', 'cropped_segment']
                if any(d.get('segment_piece', {}).get('filter_context') == c for d in datasets.values())]
    if not contexts:
        contexts = ['continuous_recording']  # No segment result is implied by this selection.
    pieces = sorted({o['piece'] for d in datasets.values() for s in d.values() for o in s['observations']})
    default_segment_reference = next((r for r in ['beat', 'beat_provisional', 'hz'] if r in references), 'hz')
    available_modes = [m for m in ['playing', 'silent', 'measured', 'inactive_only'] if m in orchestra_modes]
    if not available_modes:
        available_modes = ['measured']
    payload = {'datasets': datasets, 'calibrations': calibrations, 'references': references,
               'run_context': run_context,
               'orchestra_modes': available_modes, 'default_orchestra_mode': available_modes[0],
               'playing_threshold': next(iter(playing_thresholds), None),
               'default_segment_reference': default_segment_reference,
               'default_calibration': calibrations[0], 'pieces': pieces,
               'filter_contexts': contexts, 'default_filter_context': contexts[0]}
    # Keep the complete numerical catalog once; pages need navigation metadata
    # only, not repeated signed/absolute pattern arrays and eigenspectra.
    ui_payload = {**payload, 'datasets': {}}
    observation_fields = {'piece', 'recording', 'recording_label', 'segment_index',
        'segment_label', 'ntracks', 'npnts', 'srate', 'srate_confirmed',
        'timing_provenance', 'peak_frequency', 'peak_frequency_normalized',
        'boundary_peak', 'peak_tie_count', 'figures', 'insufficient_cycles',
        'bandwidth_below_resolution', 'matrix_label_status', 'matrix_label_review',
        'filter_context', 'covariance_n_samples', 'covariance_duration_s',
        'filter_context_n_samples', 'filter_context_duration_s', 'normalization_status',
        'marker_noise_policy', 'replaced_marker_count', 'activity_assignment_status'}
    overlay_fields = {'piece', 'recording', 'title', 'labels', 'ncurves',
        'figures', 'insufficient_cycles_flag', 'bandwidth_below_resolution_flag', 'mean_nsegments', 'marker_noise_flag'}
    for key, stages in datasets.items():
        ui_payload['datasets'][key] = {stage: {
            'observations': [{k: v for k, v in o.items() if k in observation_fields}
                             for o in data['observations']],
            'overlays': [{k: v for k, v in o.items() if k in overlay_fields}
                         for o in data['overlays']],
            'session_overlays': [{k: v for k, v in o.items() if k in overlay_fields}
                                 for o in data['session_overlays']],
            'missing_text': data['missing_text']}
            for stage, data in stages.items()}
    palette_css = ':root{' + ';'.join('--'+name+':rgb('+','.join(str(round(255*v)) for v in color)+')'
        for name, color in zip(['first', 'last', 'concert'], palettes[0])) + '}'
    segment_palette = segment_palettes[0] if segment_palettes else palettes[0][:2]
    palette_css += ':root{' + ';'.join('--segment-'+name+':rgb('+','.join(str(round(255*v)) for v in color)+')'
        for name, color in zip(['first', 'last'], segment_palette)) + '}'
    report_path.mkdir(parents=True, exist_ok=True)

    def page(title, body, stage='', piece=''):
        run_banner = ('<div class="note"><strong>'+html.escape(run_context.get('title', 'Analysis context'))+
                      '</strong><br>'+'<br>'.join(html.escape(value) for key, value in run_context.items()
                                                 if key != 'title')+'</div>') if run_context else ''
        section_note = html.escape(run_context.get('segmentation',
            "Historical WAV segments differ from Peter's score sections."))
        nav = '<nav>' + ''.join(f'<a data-navigation class="{"active" if key == stage else ""}" href="{url}">{label}</a>'
            for key, url, label in [('', 'index.html', 'Overview'), ('full_piece', 'full-pieces.html', 'Full pieces'), ('segment_piece', 'segments.html', 'Musical segments')]) + '</nav>'
        calibration_options = ''.join(f'<option value="{c}">{c.title()}</option>' for c in calibrations)
        reference_options = ''.join(f'<option value="{r}" {"disabled" if r not in references else ""}>{label}</option>' for r, label in [('hz', 'Hz'), ('beat_provisional', 'Frequency / beat — PROVISIONAL'), ('beat', 'Frequency / beat (reviewed)')])
        context_options = ''.join(f'<option value="{c}" {"disabled" if c not in contexts else ""}>{label}</option>'
            for c, label in [('continuous_recording', 'Continuous recording'), ('cropped_segment', 'Cropped segment')])
        orchestra_options = ''.join(f'<option value="{mode}" {"disabled" if mode not in available_modes else ""}>{label}{" — pending results" if mode not in available_modes else ""}</option>'
            for mode, label in [('playing', 'Playing orchestra'), ('silent', 'Silent orchestra'),
                                ('measured', 'Measured orchestra (all musicians)'), ('inactive_only', 'Historical inactivity mask')]
            if mode != 'inactive_only' or mode in available_modes)
        script_data = json.dumps(ui_payload, separators=(',', ':')).replace('</', '<\\/')
        return f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{html.escape(title)} · Orchestra FREQ-NESS</title><style>{CSS}{palette_css}</style></head><body data-stage="{stage}" data-piece="{piece}">
<header><div class="muted">ORCHESTRA STUDY · MATLAB FIGURES</div><h1>{html.escape(title)}</h1>{run_banner}
<div class="panel filters"><label>Section orchestra<select id="orchestra">{orchestra_options}</select></label><label>Filter calibration<select id="calibration">{calibration_options}</select></label><label>Frequency reference<select id="reference">{reference_options}</select></label><label>Segment filtering<select id="filter-context">{context_options}</select></label></div>{nav}
<div class="note"><strong id="provenance"></strong><br><span id="filter-context-note"></span><br><strong id="tempo-context"></strong><br>Component 1 and complete-spectrum H2 are shown separately. Session comparisons show one equally weighted segment mean per recording, with rehearsals and concerts kept separate. Individual-segment views retain every curve and a black mean. H2 is averaged after its per-segment calculation. Segment counts can differ between sessions; missing segments are not imputed. Each spatial display uses its observation’s highest analyzed component-1 bin; boundary maxima are flagged. Magnitudes affect displays only; signed cores are preserved.<br><span id="label-context"></span><br><strong id="activity-context"></strong></div>
<div class="legend" id="session-legend"><span>First rehearsal</span><span class="gradient"></span><span>Last rehearsal</span><span class="purple"></span><span>Concerts; Concert 2 dashed</span></div><div class="legend" id="segment-legend" hidden><span>First segment</span><span class="gradient" style="background:linear-gradient(90deg,var(--segment-first),var(--segment-last))"></span><span>Last segment in score order</span><span>Black: equal-weight segment mean</span></div></header><main>{body}</main>
<footer><span id="coverage"></span> <a href="figure_catalog.json">Figure catalog and numerical values</a>.<br>H2 = −ln Σp², normalized across the complete eigenspectrum. Raw H2 depends on channel count. Leading components are ranked independently at each frequency.<br>Absolute coordinate and XY-magnitude overhead views use separate, recorded observation-level maxima; matrices retain raw absolute weights. These show relative spatial distributions, not cross-recording absolute movement amplitudes. Z is unmeasured. Provisional labels do not establish recording-specific identities. Playing/Silent section analyses use complementary thresholds on the proportion of bars played. Excluded markers receive independent tiny noise; original dimensions are retained. Silent does not mean zero playing. The assignment status is shown for the selected results.<br>Audio/frame alignment remains unresolved; the 25 Hz analysis rate is user-confirmed, not independently verified camera metadata. {section_note} Boundary maxima need not be interior spectral peaks, and short segments may not resolve the narrowest filters. These descriptive plots do not test the plasticity hypothesis.</footer>
<script>const DATA={script_data};{JS}</script></body></html>'''

    body = '''<section class="panel"><h2>Full pieces and musical segments</h2><p>Choose the filter calibration above. Each selection displays independently estimated results. Full-piece overlays remain in Hz and compare sessions within each piece; segment landscapes open on the comparison of recording means. Switch to Individual segments to inspect score-label order within each recording. Both views use the selected frequency reference.</p><table><thead><tr><th>Piece</th><th>Full pieces (Hz)</th><th>Musical segments</th></tr></thead><tbody id="overview-rows"></tbody></table></section><section class="panel"><h2>Spatial displays</h2><p>Absolute activation matrices and overhead coordinate views retain the existing plots. XY vector magnitude adds an orientation-invariant view in the measured image plane, computed as sqrt(X² + Y²) from the signed pattern weights before display scaling. All spatial views use the same empirical leading-component peak.</p></section>'''
    (report_path/'index.html').write_text(page('Orchestra results explorer', body))
    for stage, prefix, name in [('full_piece', 'full', 'Full pieces'), ('segment_piece', 'segments', 'Musical segments')]:
        for piece in ['', *pieces]:
            links = ''.join(f'<a data-navigation href="{prefix}-{p}.html">{p.title()}</a>' for p in pieces)
            landscape_control = '<label>Landscape view<select id="landscape-view"><option value="sessions">Session averages</option><option value="segments">Individual segments</option></select></label>' if stage == 'segment_piece' else ''
            body = f'''<div class="links">{links}</div><section class="panel"><div class="filters">{landscape_control}<label>Piece<select id="piece"><option value="">All pieces</option></select></label><label>Recording<select id="recording"><option value="">All recordings</option></select></label><label>Find a segment or recording<input id="search" type="search" placeholder="e.g. Start, D2, Concert"></label></div><div class="types"><button class="active" data-kind="leading">Component 1</button><button data-kind="h2">H2 entropy</button><button data-kind="matrix">Absolute activation matrices</button><button data-kind="activation">Absolute overhead activations</button><button data-kind="xy_norm">XY vector magnitude</button></div><p class="muted" id="count"></p></section><div class="cards" id="cards"></div><button class="more" id="more">Show 12 more figures</button><dialog><div class="bar"><span class="title"></span><a class="original" target="_blank">Open original ↗</a><button aria-label="Close figure">Close</button></div><img alt="Full-resolution MATLAB figure"></dialog>'''
            filename = f'{prefix}-{piece}.html' if piece else ('full-pieces.html' if stage == 'full_piece' else 'segments.html')
            (report_path/filename).write_text(page(name+(' · '+piece.title() if piece else ''), body, stage, piece))
    (report_path/'figure_catalog.json').write_text(json.dumps(payload, indent=2))
    validation = {'calibrations': calibrations, 'frequency_references': references,
        'run_context': run_context,
        'filter_contexts': contexts, 'default_filter_context': contexts[0],
        'default_segment_reference': default_segment_reference,
        'default_calibration': calibrations[0], 'original_figures': len(figure_paths),
        'all_figure_paths_exist': True, 'datasets': {k: {s: {'observations': len(v['observations']),
            'overlay_pairs': len(v['overlays']), 'session_overlay_pairs': len(v['session_overlays'])}
            for s, v in d.items()} for k, d in datasets.items()}}
    (report_path/'report_validation.json').write_text(json.dumps(validation, indent=2))
    return validation


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--visualization-path', type=Path, action='append', required=True,
                        help='Repeat for independently computed calibration/reference runs.')
    parser.add_argument('--output-path', type=Path, required=True)
    parser.add_argument('--run-context', type=Path, help='JSON object describing dataset and provisional assumptions.')
    args = parser.parse_args()
    print(json.dumps(build_report([p.resolve() for p in args.visualization_path], args.output_path,
        json.loads(args.run_context.read_text()) if args.run_context else None), indent=2))
