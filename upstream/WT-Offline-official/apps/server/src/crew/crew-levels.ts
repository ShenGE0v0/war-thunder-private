import type { BlkBlock } from '@wto/blk';
import type { CrewSkillData } from '../game-data/datasets/crew-skills.ts';
import { setSkillLevel, skillLevel } from '../profile/profile-crew-skills.ts';
import type { VehicleType } from '../research/vehicle-types.ts';

const CREW_TYPES = ['air', 'tank', 'ship', 'human'] as const;
export type CrewType = (typeof CREW_TYPES)[number];

// Stock baseunittypes.nut assigns the same crew type to aircraft and helicopters, ships and boats.
export const CREW_TYPE_BY_VEHICLE: Readonly<Partial<Record<VehicleType, CrewType>>> = {
  Aircraft: 'air', Helicopter: 'air', Tank: 'tank', Ship: 'ship', Boat: 'ship', Human: 'human',
};

// crew.nut getSkillCrewLevel rounds each contribution to 0.01; crewwndhandler.nut displays half levels.
const LEVEL_SCALE = 100;
const DISPLAY_STEP = 0.5;

export interface CrewLevelSkill {
  readonly page: string;
  readonly skill: string;
  readonly types: readonly CrewType[];
  readonly min: number;
  readonly max: number;
  readonly step: number;
  readonly contributions: readonly number[];
}

export function crewLevelSkills(data: CrewSkillData): CrewLevelSkill[] {
  const { levelRatio, levelSteps } = data;
  if (levelRatio === null || !Number.isFinite(levelRatio) || levelRatio <= 0 ||
      levelSteps === null || !Number.isSafeInteger(levelSteps) || levelSteps < 1) {
    throw new Error('Invalid crew level ratio or step count in config/crew_skills.blk.');
  }

  return data.pages.flatMap((page) => page.skills.flatMap((skill) => {
    const tags = (skill.type || page.type).split(/[; ]+/);
    const types = CREW_TYPES.filter((type) => tags.includes(type));
    if (!types.length) return [];
    const max = skill.levelCosts.length;
    const min = skill.minLevel;
    if (!max || !Number.isSafeInteger(min) || min < 0 || min > max) {
      throw new Error(`Invalid crew skill range for ${page.name}/${skill.name}.`);
    }
    const step = Math.ceil(max / Math.min(levelSteps, max));
    const contributions = Array.from({ length: max + 1 }, (_, value) => Math.round(value / max * levelRatio * LEVEL_SCALE));
    return [{ page: page.name, skill: skill.name, types, min, max, step, contributions }];
  })).sort((a, b) => a.page.localeCompare(b.page, 'en') || a.skill.localeCompare(b.skill, 'en'));
}

export function crewSkillValue(crew: BlkBlock | undefined, skill: CrewLevelSkill): number {
  return crew ? Math.min(skill.max, Math.max(skill.min, skillLevel(crew, skill.page, skill.skill))) : skill.min;
}

export function displayedCrewLevel(contribution: number): number {
  return Math.round(contribution / (LEVEL_SCALE * DISPLAY_STEP)) * DISPLAY_STEP;
}

export function crewLevels(crew: BlkBlock | undefined, skills: readonly CrewLevelSkill[], types: readonly CrewType[]) {
  return types.map((type) => {
    const applicable = skills.filter((skill) => skill.types.includes(type));
    const levelAt = (valueOf: (skill: CrewLevelSkill) => number) => displayedCrewLevel(
      applicable.reduce((total, skill) => total + skill.contributions[valueOf(skill)]!, 0),
    );
    return {
      type, level: levelAt((skill) => crewSkillValue(crew, skill)),
      min: levelAt((skill) => skill.min), max: levelAt((skill) => skill.max),
    };
  });
}

export interface CrewSkillChange {
  readonly page: string;
  readonly skill: string;
  readonly value: number;
}

interface Allocation {
  readonly shared: number;
  readonly movement: number;
  readonly value: number;
  readonly previous?: Allocation;
}

function compareChanges(a: Allocation, b: Allocation): number {
  return a.shared - b.shared || a.movement - b.movement;
}

function nextAllocations(sums: ReadonlyMap<number, Allocation>, skill: CrewLevelSkill, current: number, direction: number): Map<number, Allocation> {
  // Existing saves may hold an intermediate value from a different version of the game.
  const choices = new Set([current, skill.min, skill.max]);
  for (let value = skill.step; value < skill.max; value += skill.step) if (value > skill.min) choices.add(value);
  const next = new Map<number, Allocation>();
  for (const value of choices) {
    if ((value - current) * direction < 0) continue;
    const contribution = skill.contributions[value]!;
    const movement = Math.abs(contribution - skill.contributions[current]!);
    const shared = skill.types.length > 1 ? movement : 0;
    for (const [sum, previous] of sums) {
      const total = sum + contribution;
      const change = { value, shared: previous.shared + shared, movement: previous.movement + movement ** 2, previous };
      const other = next.get(total);
      if (!other || compareChanges(change, other) < 0) next.set(total, change);
    }
  }
  return next;
}

/** Find the closest displayed level, preferring smaller changes to skills shared by crew types. */
export function planCrewLevel(crew: BlkBlock, skills: readonly CrewLevelSkill[], type: CrewType, target: number): CrewSkillChange[] {
  const applicable = skills.filter((skill) => skill.types.includes(type));
  const current = applicable.map((skill) => crewSkillValue(crew, skill));
  const total = applicable.reduce((sum, skill, index) => sum + skill.contributions[current[index]!]!, 0);
  const direction = Math.sign(target - displayedCrewLevel(total));
  if (!direction) return [];
  let sums = new Map<number, Allocation>([[0, { value: 0, shared: 0, movement: 0 }]]);
  for (const [index, skill] of applicable.entries()) sums = nextAllocations(sums, skill, current[index]!, direction);

  let best: { distance: number; allocation: Allocation } | undefined;
  for (const [sum, allocation] of sums) {
    const distance = Math.abs(displayedCrewLevel(sum) - target);
    if (!best || distance < best.distance || (distance === best.distance && compareChanges(allocation, best.allocation) < 0)) {
      best = { distance, allocation };
    }
  }

  const changes: CrewSkillChange[] = [];
  let allocation = best?.allocation;
  for (let index = applicable.length - 1; index >= 0 && allocation; index -= 1) {
    const { page, skill } = applicable[index]!;
    if (allocation.value !== current[index]) changes.push({ page, skill, value: allocation.value });
    allocation = allocation.previous;
  }
  return changes;
}

export function applyCrewLevelPlan(crew: BlkBlock, changes: readonly CrewSkillChange[]): void {
  for (const { page, skill, value } of changes) setSkillLevel(crew, page, skill, value);
}
