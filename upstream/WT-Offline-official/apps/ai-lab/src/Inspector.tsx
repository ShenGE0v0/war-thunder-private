/**
 * Details of the selected vehicle at the current time and its recent log events, or the list of
 * vehicles to pick one from; and the legends.
 */
import type { TraceBattle, TraceEvent } from '@wto/ground-sim';
import { eventsBetween, type SceneAt, type UnitAt } from './frames.ts';
import type { ModelInfo } from './three/tanks.ts';
import {
  BEHAVIOR_COLORS, BEHAVIOR_ZH, CLASS_ZH, COMMAND_ZH, DENY_COLORS, DENY_ZH, DUEL_ZH, LANE_ZH, LOOK_COLORS, LOOK_ZH,
  noEid, STATE_ZH, URGENCY_ZH, zh,
} from './labels.ts';

interface Props {
  readonly battle: TraceBattle;
  readonly scene: SceneAt | undefined;
  readonly selected: string | undefined;
  readonly models: ReadonlyMap<string, ModelInfo>;
  readonly onSelect: (eid: string | undefined) => void;
}

const RECENT_SEC = 20;

function angleDiff(a: number, b: number): number {
  return Math.abs(((((a - b) % 360) + 540) % 360) - 180);
}

function involves(e: TraceEvent, eid: string): boolean {
  return e.eid === eid || e.fields['tgt'] === eid || e.fields['off'] === eid || e.fields['target'] === eid;
}

function eventText(e: TraceEvent): string {
  return Object.entries(e.fields)
    .filter(([k]) => k !== 't' && k !== 'eid')
    .map(([k, v]) => `${k}=${v}`)
    .join(' ');
}

function Legend({ names, colors }: { names: readonly string[]; colors: readonly string[] }): React.JSX.Element {
  return (
    <div className="legend">
      {names.map((n, i) => (
        <span key={n}><i style={{ background: colors[i] ?? '#444' }} />{n}</span>
      ))}
    </div>
  );
}

function Row({ k, v }: { k: string; v: string }): React.JSX.Element {
  return <tr><th>{k}</th><td>{v}</td></tr>;
}

/** Every vehicle of the moment by team; a click selects it. */
function UnitList({ scene, models, onSelect }: {
  scene: SceneAt; models: ReadonlyMap<string, ModelInfo>; onSelect: (eid: string) => void;
}): React.JSX.Element {
  const row = (u: UnitAt): React.JSX.Element => {
    const b = u.bot;
    return (
      <div key={u.unit.eid} className={`unit-row${u.unit.alive ? '' : ' dead'}`} onClick={() => onSelect(u.unit.eid)}>
        <i style={{ background: u.unit.army === 1 ? '#4aa3ff' : '#ff5c5c' }} />
        <span>{models.get(u.unit.eid)?.name ?? u.unit.eid}</span>
        {b !== undefined && <i title={zh(DENY_ZH, b.deny)} style={{ background: DENY_COLORS[b.deny] ?? '#444' }} />}
        <span className="hint">{u.unit.human ? '玩家' : b !== undefined ? zh(BEHAVIOR_ZH, b.behavior) : ''}</span>
      </div>
    );
  };
  const units = [...scene.units.values()].sort((a, c) => a.unit.army - c.unit.army || Number(c.unit.alive) - Number(a.unit.alive));
  return <div className="unit-list">{units.map(row)}</div>;
}

export function Inspector({ battle, scene, selected, models, onSelect }: Props): React.JSX.Element {
  const nameOf = (eid: string): string => models.get(eid)?.name ?? eid;
  const u = selected !== undefined ? scene?.units.get(selected) : undefined;
  const b = u?.bot;
  const recent = selected !== undefined && scene !== undefined
    ? eventsBetween(battle, scene.t - RECENT_SEC, scene.t).filter((e) => involves(e, selected)).reverse()
    : [];
  return (
    <aside className="inspector">
      {u === undefined && <p className="hint">点地图上的车辆或下面的列表查看详情。黄线是炮塔想瞄的方向，白线是实际炮管，两线夹角就是瞄准偏差；青线是观察方向（相当于按 C 自由视角或 B 车长视角），紫线是炮塔守着的警戒方向；指向目标的线按开火判定上色。</p>}
      {u === undefined && scene !== undefined && <UnitList scene={scene} models={models} onSelect={onSelect} />}
      {u !== undefined && <button type="button" onClick={() => onSelect(undefined)}>返回车辆列表</button>}
      {u !== undefined && (
        <table>
          <tbody>
            <Row k="车辆" v={`${nameOf(u.unit.eid)}（${u.unit.eid}，${u.unit.army} 队，${u.unit.human ? '玩家' : u.unit.bot ? 'AI' : '原版 AI'}）`} />
            <Row k="存活" v={u.unit.alive ? '是' : '否'} />
            <Row k="车速" v={`${u.unit.speed.toFixed(1)} m/s`} />
            {b !== undefined && <>
              <Row k="车型" v={zh(CLASS_ZH, b.vehicleClass)} />
              <Row k="任务" v={b.hasOrder ? `${zh(COMMAND_ZH, b.command)}，紧迫度${zh(URGENCY_ZH, b.urgency)}，点 ${b.capIdx}，${zh(LANE_ZH, b.lane)}` : '无'} />
              <Row k="行为" v={`${zh(BEHAVIOR_ZH, b.behavior)}（分数 ${b.behaviorScore.toFixed(2)}）`} />
              <Row k="状态" v={zh(STATE_ZH, b.state)} />
              <Row k="对决处置" v={zh(DUEL_ZH, b.duel)} />
              <Row k="车速 期望/实际" v={`${b.wantSpeed.toFixed(1)} / ${b.forwardSpeed.toFixed(1)} m/s${b.reverseTravel ? '，倒车跟路' : ''}`} />
              <Row k="处置对象" v={noEid(b.focus) ? '无' : nameOf(b.focus)} />
              <Row k="交战目标" v={noEid(b.target) ? '无' : `${nameOf(b.target)}${b.targetInSight ? '（看清）' : '（看不见）'}`} />
              <Row k="威胁表" v={`${b.threatCount} 项，最高 ${b.topThreat}，最高可见 ${b.topVisibleThreat}`} />
              <Row k="炮塔依据" v={`${zh(LOOK_ZH, b.lookReason)}${noEid(b.lookAt) ? '' : ` → ${b.lookAt}`}`} />
              <Row k="观察方向" v={b.observeYaw === undefined || b.gunYaw === undefined ? '—' : `离炮管 ${angleDiff(b.observeYaw, b.gunYaw).toFixed(0)}°（青线）`} />
              <Row k="警戒方向" v={b.holdYaw === undefined || b.gunYaw === undefined ? '—' : `离炮管 ${angleDiff(b.holdYaw, b.gunYaw).toFixed(0)}°（紫线）`} />
              <Row k="炮塔偏差" v={b.gunYaw === undefined ? '—' : `离想看的方向 ${angleDiff(b.gunYaw, b.wishYaw).toFixed(0)}°，离车头 ${angleDiff(b.gunYaw, u.yaw).toFixed(0)}°`} />
              <Row k="主炮" v={b.reloading ? '装填中' : b.gunReady ? '就绪' : '未就绪'} />
              <Row k="开火判定" v={`${zh(DENY_ZH, b.deny)}，命中概率 ${(b.hitProb * 100).toFixed(0)}% / 门槛 ${(b.threshold * 100).toFixed(0)}%`} />
              <Row k="扳机要求车速" v={b.requestedSpeed >= 99 ? '不限' : `${b.requestedSpeed.toFixed(1)} m/s`} />
            </>}
          </tbody>
        </table>
      )}
      {recent.length > 0 && (
        <div className="events">
          <h4>最近 {RECENT_SEC} 秒的日志</h4>
          {recent.map((e, i) => (
            <div key={`${e.t}-${i}`}><b>{e.t.toFixed(1)}</b> {e.kind} <span>{eventText(e)}</span></div>
          ))}
        </div>
      )}
      <h4>行为</h4>
      <Legend names={BEHAVIOR_ZH} colors={BEHAVIOR_COLORS} />
      <h4>拒绝开火</h4>
      <Legend names={DENY_ZH} colors={DENY_COLORS} />
      <h4>炮塔依据</h4>
      <Legend names={LOOK_ZH} colors={LOOK_COLORS} />
    </aside>
  );
}
