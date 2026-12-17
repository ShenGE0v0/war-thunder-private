/**
 * Playback controls and, for the selected bot, three strips over the whole battle: its behavior,
 * the reason it did not fire, and why its turret pointed where it did. Click a strip to seek.
 */
import type { TraceBattle } from '@wto/ground-sim';
import { useEffect, useRef } from 'react';
import { BEHAVIOR_COLORS, DENY_COLORS, DUEL_COLORS, LOOK_COLORS } from './labels.ts';

interface Props {
  readonly battle: TraceBattle;
  readonly t: number;
  readonly playing: boolean;
  readonly speed: number;
  readonly selected: string | undefined;
  readonly onSeek: (t: number) => void;
  readonly onPlaying: (playing: boolean) => void;
  readonly onSpeed: (speed: number) => void;
}

const SPEEDS = [0.5, 1, 2, 4, 8, 16];
const STRIP_H = 10;

function drawStrips(canvas: HTMLCanvasElement, battle: TraceBattle, eid: string | undefined, t: number): void {
  const ctx = canvas.getContext('2d');
  if (ctx === null) return;
  const w = canvas.width;
  const span = Math.max(1, battle.endT - battle.startT);
  ctx.fillStyle = '#16181a';
  ctx.fillRect(0, 0, w, canvas.height);
  if (eid !== undefined) {
    const frames = battle.frames;
    for (let i = 0; i < frames.length; i++) {
      const f = frames[i];
      const bot = f?.bots.get(eid);
      if (f === undefined || bot === undefined) continue;
      const x0 = ((f.t - battle.startT) / span) * w;
      const x1 = (((frames[i + 1]?.t ?? f.t + 0.5) - battle.startT) / span) * w;
      const bw = Math.max(1, x1 - x0);
      ctx.fillStyle = BEHAVIOR_COLORS[bot.behavior] ?? '#444';
      ctx.fillRect(x0, 0, bw, STRIP_H);
      ctx.fillStyle = DENY_COLORS[bot.deny] ?? '#444';
      ctx.fillRect(x0, STRIP_H + 2, bw, STRIP_H);
      ctx.fillStyle = LOOK_COLORS[bot.lookReason] ?? '#444';
      ctx.fillRect(x0, 2 * (STRIP_H + 2), bw, STRIP_H);
      ctx.fillStyle = DUEL_COLORS[bot.duel] ?? '#2a2d30';
      ctx.fillRect(x0, 3 * (STRIP_H + 2), bw, STRIP_H);
    }
  }
  const cx = ((t - battle.startT) / span) * w;
  ctx.fillStyle = '#fff';
  ctx.fillRect(cx - 1, 0, 2, canvas.height);
}

export function Timeline({ battle, t, playing, speed, selected, onSeek, onPlaying, onSpeed }: Props): React.JSX.Element {
  const stripRef = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const c = stripRef.current;
    if (c === null) return;
    c.width = Math.max(1, Math.floor(c.getBoundingClientRect().width));
    drawStrips(c, battle, selected, t);
  }, [battle, selected, t]);

  return (
    <div className="timeline">
      <div className="controls">
        <button type="button" onClick={() => onPlaying(!playing)}>{playing ? '暂停' : '播放'}</button>
        <select value={speed} onChange={(e) => onSpeed(Number(e.target.value))}>
          {SPEEDS.map((s) => <option key={s} value={s}>{s}×</option>)}
        </select>
        <span className="time">{t.toFixed(1)} s / {battle.endT.toFixed(0)} s</span>
        <input
          type="range" min={battle.startT} max={battle.endT} step={0.1} value={t}
          onChange={(e) => onSeek(Number(e.target.value))}
        />
      </div>
      <div className="strip-labels"><span>行为</span><span>拒绝开火</span><span>炮塔依据</span><span>对决处置</span></div>
      <canvas
        ref={stripRef}
        className="strips"
        height={4 * (STRIP_H + 2)}
        onClick={(e) => {
          const w = e.currentTarget.width;
          onSeek(battle.startT + (e.nativeEvent.offsetX / w) * (battle.endT - battle.startT));
        }}
      />
    </div>
  );
}
