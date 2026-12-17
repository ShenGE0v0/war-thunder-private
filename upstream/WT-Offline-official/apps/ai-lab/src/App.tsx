/**
 * AI lab replay viewer: pick a game log or a simulator run, a battle in it, and play it back on the
 * map; or start a simulated battle (SimPanel).
 */
import type { TraceBattle } from '@wto/ground-sim';
import { useEffect, useMemo, useState } from 'react';
import {
  fetchLogs, fetchMaps, fetchSimOptions, fetchVantages, loadLog, loadMap, loadVantage,
  type LogEntry, type MapData, type MapEntry, type SimOptions,
} from './data.ts';
import { sceneAt } from './frames.ts';
import { Inspector } from './Inspector.tsx';
import { Map3D, type MapLook } from './Map3D.tsx';
import { SimPanel } from './SimPanel.tsx';
import { buildMapLayer } from './mapLayer.ts';
import type { ViewMode } from './three/cameraRig.ts';
import type { Layers } from './three/overlays.ts';
import type { ModelInfo } from './three/tanks.ts';
import { Timeline } from './Timeline.tsx';
import { drawVantage, nearestPlace, parseVantage, type Vantage, type VantageView } from './vantage.ts';
import { VantagePanel } from './VantagePanel.tsx';

const LAYER_LABELS: Readonly<Record<keyof Layers, string>> = {
  goals: '目标点', links: '目标连线', aim: '瞄准线', cones: '炮塔视野', labels: '标签', events: '开火与受击',
};

const VIEW_LABELS: Readonly<Record<ViewMode, string>> = { top: '俯视', free: '自由', follow: '跟随选中车', gun: '炮口视角' };

/** Each unit's model from the battle's WTO_AI|UNIT lines and the simulator's vehicle list. */
function modelsOf(battle: TraceBattle | undefined, options: SimOptions | undefined): Map<string, ModelInfo> {
  const out = new Map<string, ModelInfo>();
  if (battle === undefined) return out;
  const byName = new Map((options?.vehicles ?? []).map((v) => [v.name, v]));
  for (const e of battle.events) {
    if (e.kind !== 'UNIT' || e.eid === undefined) continue;
    const name = e.fields['name'] ?? '';
    const v = byName.get(name);
    out.set(e.eid, {
      name,
      length: 2 * Number(e.fields['hl'] ?? 3.4),
      width: 2 * Number(e.fields['hw'] ?? 1.7),
      wheeled: v?.wheeled ?? false,
      turret: v?.turret ?? true,
      autocannon: v?.autocannon ?? false,
    });
  }
  return out;
}

function logLabel(l: LogEntry): string {
  const when = new Date(l.mtime).toLocaleString();
  return `${l.name}（${(l.size / 1e6).toFixed(1)} MB，${when}）`;
}

export function App(): React.JSX.Element {
  const [maps, setMaps] = useState<MapEntry[]>([]);
  const [logs, setLogs] = useState<LogEntry[]>([]);
  const [logName, setLogName] = useState('');
  const [battles, setBattles] = useState<TraceBattle[]>([]);
  const [battleIdx, setBattleIdx] = useState(0);
  const [mapData, setMapData] = useState<MapData | undefined>(undefined);
  const [exposure, setExposure] = useState(false);
  const [covers, setCovers] = useState(false);
  const [look, setLook] = useState<MapLook>({ view: 'top', navImage: true, objects: true, crushable: true });
  const [layers, setLayers] = useState<Layers>({ goals: true, links: true, aim: false, cones: false, labels: false, events: true });
  const [t, setT] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [speed, setSpeed] = useState(4);
  const [selected, setSelected] = useState<string | undefined>(undefined);
  const [status, setStatus] = useState('');
  const [simOptions, setSimOptions] = useState<SimOptions | undefined>(undefined);
  const [simOpen, setSimOpen] = useState(false);
  const [vantageOpen, setVantageOpen] = useState(false);
  const [vantageFiles, setVantageFiles] = useState<LogEntry[]>([]);
  const [vantageFile, setVantageFile] = useState('');
  const [vantage, setVantage] = useState<Vantage | undefined>(undefined);
  const [vantageView, setVantageView] = useState<VantageView>({ army: 1, zone: 0, metric: 'routes' });
  const [picked, setPicked] = useState<number | undefined>(undefined);

  const refreshLogs = (): void => { fetchLogs().then(setLogs).catch((e: unknown) => setStatus(String(e))); };
  useEffect(() => {
    fetchMaps().then(setMaps).catch((e: unknown) => setStatus(String(e)));
    fetchSimOptions().then(setSimOptions).catch((e: unknown) => setStatus(String(e)));
    refreshLogs();
  }, []);

  const openLog = (name: string): void => {
    setLogName(name);
    setPlaying(false);
    setStatus('正在解密和读取日志…');
    loadLog(name).then((list) => {
      setBattles(list);
      // The longest battle that has bots in its trace; a battle left right after loading has none.
      let pick = list.length - 1;
      let best = 0;
      list.forEach((b, i) => {
        const withBots = b.frames.filter((f) => f.bots.size > 0).length;
        if (withBots > best) { best = withBots; pick = i; }
      });
      setBattleIdx(Math.max(0, pick));
      setStatus(list.length === 0 ? '这份日志里没有对局。' : '');
    }).catch((e: unknown) => setStatus(String(e)));
  };

  const openVantage = (name: string): void => {
    setVantageFile(name);
    setPicked(undefined);
    setVantage(undefined);
    if (name === '') return;
    setStatus('正在读取站位表…');
    loadVantage(name).then((raw) => { setVantage(parseVantage(raw)); setStatus(''); }).catch((e: unknown) => setStatus(String(e)));
  };
  const refreshVantage = (): void => {
    fetchVantages().then(setVantageFiles).catch((e: unknown) => setStatus(String(e)));
    if (vantageFile !== '') openVantage(vantageFile);
  };
  const toggleVantage = (): void => {
    if (!vantageOpen) fetchVantages().then(setVantageFiles).catch((e: unknown) => setStatus(String(e)));
    setVantageOpen(!vantageOpen);
  };

  const battle = battles[battleIdx];
  const showVantage = vantageOpen && vantage !== undefined;
  const level = battle?.level ?? (showVantage ? vantage.level : undefined);
  useEffect(() => {
    setT(battle?.startT ?? 0);
    setSelected(undefined);
  }, [battle]);
  useEffect(() => {
    const entry = maps.find((m) => m.level === level);
    setMapData(undefined);
    if (entry === undefined) return;
    loadMap(entry).then(setMapData).catch((e: unknown) => setStatus(String(e)));
  }, [level, maps]);

  const baseLayer = useMemo(
    () => (mapData === undefined ? undefined : buildMapLayer(mapData.pack, { tier: 1, exposure, covers })),
    [mapData, exposure, covers],
  );
  const mapLayer = useMemo(
    () => (baseLayer === undefined || !showVantage || vantage.level !== level ? baseLayer : drawVantage(baseLayer, vantage, vantageView, picked)),
    [baseLayer, showVantage, vantage, vantageView, picked, level],
  );
  const onGround = (x: number, z: number): void => {
    if (showVantage) setPicked(nearestPlace(vantage, x, z, 15));
  };

  useEffect(() => {
    if (!playing || battle === undefined) return;
    let last = performance.now();
    let handle = requestAnimationFrame(function step(now) {
      const dt = (now - last) / 1000;
      last = now;
      setT((cur) => {
        const next = cur + dt * speed;
        if (next >= battle.endT) { setPlaying(false); return battle.endT; }
        return next;
      });
      handle = requestAnimationFrame(step);
    });
    return () => cancelAnimationFrame(handle);
  }, [playing, speed, battle]);

  const scene = useMemo(() => (battle === undefined ? undefined : sceneAt(battle, t)), [battle, t]);
  const models = useMemo(() => modelsOf(battle, simOptions), [battle, simOptions]);
  const simDone = (name: string): void => {
    setSimOpen(false);
    fetchLogs().then((list) => { setLogs(list); openLog(name); }).catch((e: unknown) => setStatus(String(e)));
  };

  return (
    <div className="app">
      <header>
        <select value={logName} onChange={(e) => openLog(e.target.value)}>
          <option value="">选择游戏日志…</option>
          {logs.map((l) => <option key={l.name} value={l.name}>{logLabel(l)}</option>)}
        </select>
        <button type="button" onClick={refreshLogs}>刷新</button>
        <button type="button" onClick={() => setSimOpen(!simOpen)}>模拟一局</button>
        <button type="button" onClick={toggleVantage}>站位表</button>
        {battles.length > 1 && (
          <select value={battleIdx} onChange={(e) => setBattleIdx(Number(e.target.value))}>
            {battles.map((b, i) => (
              <option key={i} value={i}>{`第 ${i + 1} 局 ${b.level ?? '未知地图'}（${b.frames.length} 帧）`}</option>
            ))}
          </select>
        )}
        {(Object.keys(LAYER_LABELS) as (keyof Layers)[]).map((k) => (
          <label key={k}>
            <input type="checkbox" checked={layers[k]} onChange={(e) => setLayers({ ...layers, [k]: e.target.checked })} />
            {LAYER_LABELS[k]}
          </label>
        ))}
        <select value={look.view} onChange={(e) => setLook({ ...look, view: e.target.value as ViewMode })}>
          {(Object.keys(VIEW_LABELS) as ViewMode[]).map((v) => <option key={v} value={v}>{VIEW_LABELS[v]}</option>)}
        </select>
        <label><input type="checkbox" checked={look.navImage} onChange={(e) => setLook({ ...look, navImage: e.target.checked })} />导航网格</label>
        <label><input type="checkbox" checked={look.objects} onChange={(e) => setLook({ ...look, objects: e.target.checked })} />物体</label>
        <label><input type="checkbox" checked={look.crushable} onChange={(e) => setLook({ ...look, crushable: e.target.checked })} />可碾压物</label>
        <label><input type="checkbox" checked={exposure} onChange={(e) => setExposure(e.target.checked)} />暴露度</label>
        <label><input type="checkbox" checked={covers} onChange={(e) => setCovers(e.target.checked)} />掩体点</label>
        {status !== '' && <span className="status">{status}</span>}
        {battle !== undefined && battle.frames.length === 0 && <span className="status">这一局没有轨迹（游戏里没开 diagnostics.trace）。</span>}
      </header>
      <main>
        <Map3D mapScene={mapData?.scene} nav={mapLayer} battle={battle} scene={scene} selected={selected}
          layers={layers} look={look} models={models} onSelect={setSelected} onGround={onGround} />
        {vantageOpen && (
          <VantagePanel files={vantageFiles} file={vantageFile} vantage={vantage} view={vantageView} picked={picked}
            onFile={openVantage} onRefresh={refreshVantage} onView={setVantageView} onClose={() => setVantageOpen(false)} />
        )}
        {simOpen && <SimPanel options={simOptions} logs={logs} onClose={() => setSimOpen(false)} onDone={simDone} />}
        {battle !== undefined && <Inspector battle={battle} scene={scene} selected={selected} models={models} onSelect={setSelected} />}
      </main>
      {battle !== undefined && (
        <Timeline battle={battle} t={t} playing={playing} speed={speed} selected={selected}
          onSeek={setT} onPlaying={setPlaying} onSpeed={setSpeed} />
      )}
    </div>
  );
}
