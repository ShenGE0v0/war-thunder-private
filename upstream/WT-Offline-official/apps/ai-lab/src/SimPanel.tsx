/**
 * Starting a simulated battle from the page: level, mission and spawn variant, both line-ups (drawn
 * by the local server's AI pool rules, copied from a real battle's trace, or picked by hand, and
 * editable either way), seed and time limit. The finished run opens like any log.
 */
import { useEffect, useMemo, useState } from 'react';
import {
  logLineup, matchLineup, runScenario, runSim, type LogEntry, type SimOptions, type SimVehicle, type TeamLineup,
} from './data.ts';

interface Props {
  readonly options: SimOptions | undefined;
  readonly logs: readonly LogEntry[];
  readonly onClose: () => void;
  readonly onDone: (log: string) => void;
}

type Source = 'match' | 'log' | 'manual' | 'scenario';

const ROLE_ZH: Readonly<Record<string, string>> = { medium: '中坦', light: '轻坦', heavy: '重坦', td: '歼击车', spaa: '防空' };
const TEAM_ZH = ['', 'A 队（蓝）', 'B 队（红）'] as const;
const VARIANT_ZH: Readonly<Record<string, string>> = {
  arcade: '街机点位（arcade）',
  realistic: '历史点位（realistic）',
  hardcore: '全真点位（hardcore）',
  all: '默认',
};

function vehicleText(v: SimVehicle | undefined, name: string): string {
  if (v === undefined) return `${name}（快照里没有）`;
  const kind = [ROLE_ZH[v.role] ?? v.role, v.wheeled ? '轮式' : '', v.autocannon ? '机炮' : '', v.turret ? '' : '无炮塔'].filter(Boolean).join('·');
  return `${v.name}  ${v.country} ${v.br.toFixed(1)} ${kind}`;
}

function CountryPicks({ countries, picked, onChange }: {
  countries: readonly string[]; picked: readonly string[]; onChange: (next: string[]) => void;
}): React.JSX.Element {
  return (
    <span className="countries">
      {countries.map((c) => (
        <label key={c}>
          <input type="checkbox" checked={picked.includes(c)}
            onChange={(e) => onChange(e.target.checked ? [...picked, c] : picked.filter((x) => x !== c))} />
          {c}
        </label>
      ))}
    </span>
  );
}

function TeamList({ army, names, byName, onChange }: {
  army: 1 | 2; names: readonly string[]; byName: ReadonlyMap<string, SimVehicle>; onChange: (next: string[]) => void;
}): React.JSX.Element {
  const [draft, setDraft] = useState('');
  const add = (): void => {
    if (byName.has(draft)) { onChange([...names, draft]); setDraft(''); }
  };
  return (
    <div className="team">
      <h4>{TEAM_ZH[army]}（{names.length} 辆）</h4>
      {names.map((n, i) => (
        <div key={`${n}-${i}`} className="team-row">
          <span>{vehicleText(byName.get(n), n)}</span>
          <button type="button" onClick={() => onChange(names.filter((_, j) => j !== i))}>×</button>
        </div>
      ))}
      <div className="team-row">
        <input list="sim-vehicles" value={draft} placeholder="输入车型名添加" onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => { if (e.key === 'Enter') add(); }} />
        <button type="button" onClick={add} disabled={!byName.has(draft)}>添加</button>
      </div>
    </div>
  );
}

export function SimPanel({ options, logs, onClose, onDone }: Props): React.JSX.Element {
  const [level, setLevel] = useState('');
  const [mission, setMission] = useState('');
  const [variant, setVariant] = useState('');
  const [source, setSource] = useState<Source>('match');
  const [countries1, setCountries1] = useState<string[]>(['ussr']);
  const [countries2, setCountries2] = useState<string[]>(['germany']);
  const [br, setBr] = useState(4.0);
  const [size, setSize] = useState(8);
  const [logPick, setLogPick] = useState('');
  const [teams, setTeams] = useState<[string[], string[]]>([[], []]);
  const [seed, setSeed] = useState(1);
  const [timeLimit, setTimeLimit] = useState(900);
  const [scenarioId, setScenarioId] = useState('');
  const [busy, setBusy] = useState('');
  const [error, setError] = useState('');

  const byName = useMemo(() => new Map((options?.vehicles ?? []).map((v) => [v.name, v])), [options]);
  // The game's BR steps (x.0, x.3, x.7) as the snapshot's vehicles have them, not a numeric step.
  const brs = useMemo(() => [...new Set((options?.vehicles ?? []).map((v) => v.br))].sort((a, b) => a - b), [options]);
  const levelEntry = options?.levels.find((l) => l.level === level);
  const missionEntry = levelEntry?.missions.find((m) => m.name === mission);
  useEffect(() => {
    const first = options?.levels[0];
    if (level === '' && first !== undefined) setLevel(first.level);
  }, [options, level]);
  useEffect(() => {
    if (levelEntry !== undefined && !levelEntry.missions.some((m) => m.name === mission)) setMission(levelEntry.missions[0]?.name ?? '');
  }, [levelEntry, mission]);
  useEffect(() => {
    if (missionEntry !== undefined && !missionEntry.variants.includes(variant)) setVariant(missionEntry.variants[0] ?? '');
  }, [missionEntry, variant]);

  const work = (label: string, job: () => Promise<void>): void => {
    setBusy(label);
    setError('');
    job().catch((e: unknown) => setError(e instanceof Error ? e.message : String(e))).finally(() => setBusy(''));
  };
  const take = (lineups: TeamLineup[]): void => {
    setTeams([[...(lineups.find((t) => t.army === 1)?.vehicles ?? [])], [...(lineups.find((t) => t.army === 2)?.vehicles ?? [])]]);
  };
  const draw = (): void => work('正在抽阵容…', async () => take(await matchLineup({ countries1, countries2, br, size, seed })));
  const copy = (): void => work('正在读取对局阵容…', async () => {
    const lineups = await logLineup(logPick);
    if (lineups.every((t) => t.vehicles.length === 0)) throw new Error('这份日志里没有阵容记录（游戏轨迹从本次更新起才记录每辆车的车型）。');
    take(lineups);
  });
  const start = (): void => work('正在模拟，一局通常要十几秒到半分钟…', async () => {
    if (source === 'scenario') { onDone(await runScenario(scenarioId, seed)); return; }
    onDone(await runSim({ level, mission, variant, seed, timeLimit, teams: [{ army: 1, vehicles: teams[0] }, { army: 2, vehicles: teams[1] }] }));
  });
  const scenario = options?.scenarios.find((s) => s.id === scenarioId);

  if (options === undefined) return <div className="sim-panel"><p>正在读取模拟器选项…</p></div>;
  if (options.snapshot === null) {
    return (
      <div className="sim-panel">
        <p>还没有车辆数据快照。在工作树运行 <code>node scripts/build-sim-data.ts --game &lt;游戏目录&gt;</code> 后再打开。</p>
        <button type="button" onClick={onClose}>关闭</button>
      </div>
    );
  }
  const ready = busy === '' && (source === 'scenario' ? scenario !== undefined
    : mission !== '' && teams[0].length > 0 && teams[1].length > 0);
  return (
    <div className="sim-panel">
      <datalist id="sim-vehicles">
        {options.vehicles.map((v) => <option key={v.name} value={v.name}>{vehicleText(v, v.name)}</option>)}
      </datalist>
      <div className="sim-head">
        <b>模拟一局</b>
        <span className="hint">车辆数据：游戏 {options.snapshot}</span>
        <button type="button" onClick={onClose}>关闭</button>
      </div>
      <div className="sim-row">
        <label>地图 <select value={level} onChange={(e) => setLevel(e.target.value)}>
          {options.levels.map((l) => <option key={l.level} value={l.level}>{l.level}</option>)}
        </select></label>
        <label>模式 <select value={mission} onChange={(e) => setMission(e.target.value)}>
          {levelEntry?.missions.map((m) => <option key={m.name} value={m.name}>{`${m.name}（${m.caps} 个点）`}</option>)}
        </select></label>
        <label>点位难度 <select value={variant} onChange={(e) => setVariant(e.target.value)}>
          {missionEntry?.variants.map((v) => <option key={v} value={v}>{VARIANT_ZH[v] ?? v}</option>)}
        </select></label>
      </div>
      <div className="sim-row">
        阵容来源
        {(['match', 'log', 'manual', 'scenario'] as const).map((s) => (
          <label key={s}><input type="radio" checked={source === s} onChange={() => setSource(s)} />
            {s === 'match' ? '按游戏匹配规则' : s === 'log' ? '照搬真实对局' : s === 'manual' ? '手动挑车' : '问题场景'}</label>
        ))}
      </div>
      {source === 'scenario' && (
        <div className="sim-box">
          <select value={scenarioId} onChange={(e) => setScenarioId(e.target.value)}>
            <option value="">选择一个场景…</option>
            {options.scenarios.map((s) => <option key={s.id} value={s.id}>{s.title}</option>)}
          </select>
          {scenario !== undefined && <span className="hint">{scenario.description}</span>}
          <span className="hint">场景自带地图、车辆、位置和控制方式，上面的地图和下面的阵容不用填；种子可以改。</span>
        </div>
      )}
      {source === 'match' && (
        <div className="sim-box">
          <div>A 队国家 <CountryPicks countries={options.countries} picked={countries1} onChange={setCountries1} /></div>
          <div>B 队国家 <CountryPicks countries={options.countries} picked={countries2} onChange={setCountries2} /></div>
          <label>BR <select value={br} onChange={(e) => setBr(Number(e.target.value))}>
            {brs.map((b) => <option key={b} value={b}>{b.toFixed(1)}</option>)}
          </select></label>
          <label>每队 <input type="number" min={1} max={16} value={size} onChange={(e) => setSize(Number(e.target.value))} /> 辆</label>
          <button type="button" onClick={draw} disabled={busy !== '' || countries1.length === 0 || countries2.length === 0}>按规则抽取</button>
          <span className="hint">和本地服务器给 AI 选车同一套规则（BR 窗口、国家、车型权重），同一个种子抽出同样的阵容。</span>
        </div>
      )}
      {source === 'log' && (
        <div className="sim-box">
          <select value={logPick} onChange={(e) => setLogPick(e.target.value)}>
            <option value="">选择一份日志…</option>
            {logs.map((l) => <option key={l.name} value={l.name}>{l.name}</option>)}
          </select>
          <button type="button" onClick={copy} disabled={busy !== '' || logPick === ''}>读取这局的阵容</button>
          <span className="hint">取最后一局开局 90 秒内出现的车（之后出现的算重生）。玩家的车也算进去，由 AI 来开。</span>
        </div>
      )}
      {source !== 'scenario' && <div className="teams">
        <TeamList army={1} names={teams[0]} byName={byName} onChange={(n) => setTeams([n, teams[1]])} />
        <TeamList army={2} names={teams[1]} byName={byName} onChange={(n) => setTeams([teams[0], n])} />
      </div>}
      <div className="sim-row">
        <label>种子 <input type="number" value={seed} onChange={(e) => setSeed(Math.trunc(Number(e.target.value)))} /></label>
        <label>时长 <input type="number" min={30} max={3600} value={timeLimit} onChange={(e) => setTimeLimit(Number(e.target.value))} /> 秒</label>
        <button type="button" className="primary" onClick={start} disabled={!ready}>开始模拟</button>
        {busy !== '' && <span className="status">{busy}</span>}
        {error !== '' && <span className="error">{error}</span>}
      </div>
    </div>
  );
}
