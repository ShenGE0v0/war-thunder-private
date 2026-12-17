/**
 * Viewing a vantage bake: which bake, for which team and capture zone, coloured by which measure,
 * and what the picked place sees. A click on the map picks the nearest place.
 */
import { useMemo } from 'react';
import type { LogEntry } from './data.ts';
import {
  METRIC_ZH, PLACE_KIND_ZH, enemyTargets, scorePlace, type Vantage, type VantageMetric, type VantageView,
} from './vantage.ts';

interface Props {
  readonly files: readonly LogEntry[];
  readonly file: string;
  readonly vantage: Vantage | undefined;
  readonly view: VantageView;
  readonly picked: number | undefined;
  readonly onFile: (name: string) => void;
  readonly onRefresh: () => void;
  readonly onView: (view: VantageView) => void;
  readonly onClose: () => void;
}

const pct = (v: number): string => `${Math.round(v * 100)}%`;

export function VantagePanel({ files, file, vantage, view, picked, onFile, onRefresh, onView, onClose }: Props): React.JSX.Element {
  const place = picked === undefined ? undefined : vantage?.places[picked];
  const score = useMemo(() => {
    if (vantage === undefined || place === undefined) return undefined;
    return scorePlace(vantage, place, vantage.zones[view.zone]?.targets ?? [], enemyTargets(vantage, view));
  }, [vantage, place, view]);
  const routes = vantage?.routes.filter((r) => r.zone === view.zone) ?? [];
  return (
    <div className="sim-panel vantage-panel">
      <div className="sim-head">
        <b>站位表</b>
        <button type="button" onClick={onClose}>关闭</button>
      </div>
      <div className="sim-row">
        <select value={file} onChange={(e) => onFile(e.target.value)}>
          <option value="">选择烘焙文件…</option>
          {files.map((f) => <option key={f.name} value={f.name}>{f.name}</option>)}
        </select>
        <button type="button" onClick={onRefresh}>刷新</button>
      </div>
      {vantage !== undefined && (
        <>
          <div className="sim-row">
            我方
            {[1, 2].map((a) => (
              <label key={a}><input type="radio" checked={view.army === a} onChange={() => onView({ ...view, army: a })} />{a === 1 ? 'A 队' : 'B 队'}</label>
            ))}
            <label>点 <select value={view.zone} onChange={(e) => onView({ ...view, zone: Number(e.target.value) })}>
              {vantage.zones.map((z, i) => <option key={z.name} value={i}>{z.name}</option>)}
            </select></label>
          </div>
          <div className="sim-row">
            着色
            {(Object.keys(METRIC_ZH) as VantageMetric[]).map((m) => (
              <label key={m}><input type="radio" checked={view.metric === m} onChange={() => onView({ ...view, metric: m })} />{METRIC_ZH[m]}</label>
            ))}
          </div>
          <div className="hint">
            红线：敌方到这个点的来路（{routes.filter((r) => r.army !== view.army).map((r) => `${r.lengthM} m`).join('、')}）；蓝线：我方的。
            站位颜色从红到绿表示指标从差到好（「被敌方来路看到」越少越绿）。只画看得到点内或来路的站位。
          </div>
          {place !== undefined && score !== undefined && (
            <div className="vantage-place">
              <div>{PLACE_KIND_ZH[place.kind]}（{place.x.toFixed(0)}, {place.z.toFixed(0)}），离点中心 {Math.hypot(place.x - (vantage.zones[view.zone]?.x ?? 0), place.z - (vantage.zones[view.zone]?.z ?? 0)).toFixed(0)} m</div>
              <div>看得到点内 {pct(score.zone)}，看得到敌方来路 {pct(score.routes)}，看到的目标里只露炮塔 {pct(score.hidden)}，被敌方来路看到车体 {pct(score.exposed)}</div>
              <div>撤退：{place.retreat >= 0 ? `${place.retreatM.toFixed(0)} m 车程外有可退遮挡点（青色折线与圆点）` : '附近无顺畅退路'}</div>
              <div className="hint">绿线：看得到、对方看不到我车体；橙线：互相看得到车体。</div>
            </div>
          )}
        </>
      )}
    </div>
  );
}
