/** Stock flight-model presets and the weapon triggers and modifications of their payloads. */
import type { BlkBlock } from '@wto/blk';
import { blockAt, boolField, numberField, stringField, stringList } from './blk-fields.ts';
import type { Dataset } from './dataset.ts';

const PACK = 'aces.vromfs.bin';
const MODEL_FILE = /^gamedata\/flightmodels\/([^/]+)\.blk$/;

export interface FlightModelPreset {
  readonly name: string;
  readonly auxiliary: boolean;
  readonly triggers: readonly string[];
  readonly requires: readonly string[];
  /** Air-to-air missiles with an active radar seeker in this preset. */
  readonly aamActiveRadar: number;
  /** Infrared / optical air-to-air missiles in this preset. */
  readonly aamInfrared: number;
  /** Anti-radiation missiles (radarSeeker.targetSignatureType === 'radarIntercept'). */
  readonly armCount: number;
  /** Non-ARM air-to-ground missiles (`trigger === 'atgm'`). */
  readonly atgmCount: number;
  /** Guided bombs (`trigger === 'guided bombs'`). */
  readonly guidedBombCount: number;
  /** Unguided rockets (`trigger === 'rockets'`). */
  readonly rocketCount: number;
  /** Unguided bombs (`trigger === 'bombs'`). */
  readonly bombCount: number;
  /** Bombs, guided bombs, rockets, ATGMs or torpedoes in this preset. */
  readonly groundStores: boolean;
}

export type FlightModelPresets = Readonly<Record<string, readonly FlightModelPreset[]>>;

type MountsBySlot = ReadonlyMap<number, ReadonlyMap<string, BlkBlock>>;
type WeaponBlockReader = (path: string) => BlkBlock | undefined;

const STRIKE_TRIGGERS = new Set(['bombs', 'guided bombs', 'rockets', 'atgm', 'torpedoes']);

export const flightModelPresets: Dataset<FlightModelPresets> = {
  id: 'flight-model-presets',
  version: 5,
  extract(source) {
    const files = new Set(source.listFiles(PACK));
    const payloads = new Map<string, BlkBlock>();
    const weaponBlocks = new Map<string, BlkBlock | undefined>();
    const readWeaponBlock: WeaponBlockReader = (path) => {
      const key = path.toLowerCase();
      if (weaponBlocks.has(key)) return weaponBlocks.get(key);
      let block: BlkBlock | undefined;
      if (files.has(key)) {
        try {
          block = source.readBlk(PACK, key);
        } catch {
          block = undefined;
        }
      }
      weaponBlocks.set(key, block);
      return block;
    };
    const entries: [string, FlightModelPreset[]][] = [];
    for (const file of files) {
      const unit = MODEL_FILE.exec(file)?.[1];
      if (unit === undefined) continue;
      const model = source.readBlk(PACK, file);
      const presets = blockAt(model, 'weapon_presets');
      if (!presets?.blocks.length) continue;
      const mounts = readMounts(model);
      entries.push([unit, presets.blocks.flatMap((preset) => {
        const name = stringField(preset, 'name');
        if (!name) return [];
        const path = stringField(preset, 'blk')?.toLowerCase();
        let payload = path === undefined ? undefined : payloads.get(path);
        if (path !== undefined && payload === undefined && files.has(path)) {
          payload = source.readBlk(PACK, path);
          payloads.set(path, payload);
        }
        // Some stock presets point to absent files. Keep their place in the list without
        // treating their unverified payload as a candidate.
        return [readPreset(name, preset, payload, mounts, readWeaponBlock)];
      })]);
    }
    return Object.fromEntries(entries);
  },
};

function readMounts(model: BlkBlock): MountsBySlot {
  const slots = new Map<number, Map<string, BlkBlock>>();
  for (const slot of blockAt(model, 'WeaponSlots')?.blocks ?? []) {
    const index = numberField(slot, 'index');
    if (slot.name !== 'WeaponSlot' || index === undefined) continue;
    const choices = new Map<string, BlkBlock>();
    for (const mount of slot.blocks) {
      const name = stringField(mount, 'name');
      if (name !== undefined) choices.set(name, mount);
    }
    slots.set(index, choices);
  }
  return slots;
}

function readPreset(name: string, definition: BlkBlock, payload: BlkBlock | undefined, mounts: MountsBySlot, readWeaponBlock: WeaponBlockReader): FlightModelPreset {
  const requires = new Set(stringList(definition, 'reqModification'));
  const triggers = new Set<string>();
  const visitedMounts = new Set<BlkBlock>();
  let aamActiveRadar = 0;
  let aamInfrared = 0;
  let armCount = 0;
  let atgmCount = 0;
  let guidedBombCount = 0;
  let rocketCount = 0;
  let bombCount = 0;
  let groundStores = false;

  function resolveProjectile(weaponPath: string, visited: Set<string>): BlkBlock | undefined {
    const key = weaponPath.toLowerCase();
    if (visited.has(key)) return undefined;
    visited.add(key);
    const block = readWeaponBlock(key);
    if (block === undefined) return undefined;
    if (boolField(block, 'container') === true) {
      const innerPath = stringField(block, 'blk');
      if (innerPath !== undefined) return resolveProjectile(innerPath, visited);
    }
    return block;
  }

  function isAntiRadiationMissile(projectile: BlkBlock): boolean {
    const seeker = blockAt(projectile, 'guidance', 'radarSeeker');
    return seeker !== undefined && stringField(seeker, 'targetSignatureType') === 'radarIntercept';
  }

  function readWeapons(block: BlkBlock): void {
    for (const weapon of block.blocks) {
      if (weapon.name !== 'Weapon' && weapon.name !== 'DependentWeaponPreset') continue;
      const trigger = stringField(weapon, 'trigger');
      if (trigger !== undefined) {
        triggers.add(trigger);
        if (STRIKE_TRIGGERS.has(trigger)) groundStores = true;
      }
      const slot = numberField(weapon, 'slot');
      const preset = stringField(weapon, 'preset');
      if (slot !== undefined && preset !== undefined) {
        const mount = mounts.get(slot)?.get(preset);
        if (mount !== undefined && !visitedMounts.has(mount)) {
          visitedMounts.add(mount);
          for (const requirement of stringList(mount, 'reqModification')) requires.add(requirement);
          readWeapons(mount);
        }
      }
      const weaponPath = stringField(weapon, 'blk');
      if (weaponPath !== undefined) {
        const rawBlock = readWeaponBlock(weaponPath);
        const containerBullets = rawBlock !== undefined && boolField(rawBlock, 'container') === true
          ? numberField(rawBlock, 'bullets')
          : undefined;
        const bullets = Math.max(0, Math.trunc(numberField(weapon, 'bullets') ?? containerBullets ?? 1));
        const resolved = resolveProjectile(weaponPath, new Set());
        if (resolved !== undefined) {
          const projectile = blockAt(resolved, 'rocket') ?? resolved;
          const bulletType = stringField(projectile, 'bulletType');
          // ARM first: some anti-radiation missiles (LD-10, AGM-122) carry bulletType "aam"
          // with a radarIntercept seeker and no semiActive flag, so they must not fall into
          // the air-to-air branch and disappear from both counters.
          if (isAntiRadiationMissile(projectile)) {
            armCount += bullets;
          } else if (trigger === 'aam' || bulletType === 'aam') {
            const kind = airToAirKind(projectile);
            if (kind === 'activeRadar') aamActiveRadar += bullets;
            else if (kind === 'infrared') aamInfrared += bullets;
          } else if (trigger === 'atgm') {
            atgmCount += bullets;
          } else if (trigger === 'guided bombs') {
            guidedBombCount += bullets;
          } else if (trigger === 'rockets') {
            rocketCount += bullets;
          } else if (trigger === 'bombs') {
            bombCount += bullets;
          }
        } else if (trigger === 'atgm') {
          atgmCount += bullets;
        } else if (trigger === 'guided bombs') {
          guidedBombCount += bullets;
        } else if (trigger === 'rockets') {
          rocketCount += bullets;
        } else if (trigger === 'bombs') {
          bombCount += bullets;
        }
      }
    }
  }

  if (payload !== undefined) readWeapons(payload);
  return {
    name,
    auxiliary: boolField(blockAt(definition, 'tags'), 'aux') === true,
    triggers: [...triggers],
    requires: [...requires],
    aamActiveRadar,
    aamInfrared,
    armCount,
    atgmCount,
    guidedBombCount,
    rocketCount,
    bombCount,
    groundStores,
  };
}

function airToAirKind(block: BlkBlock): 'activeRadar' | 'infrared' | undefined {
  const guidanceType = stringField(block, 'guidanceType');
  if (guidanceType === 'radar') {
    const seeker = blockAt(block, 'guidance', 'radarSeeker');
    return seeker !== undefined && boolField(seeker, 'semiActive') === false ? 'activeRadar' : undefined;
  }
  if (guidanceType === 'optical' || guidanceType === 'infrared') return 'infrared';
  return undefined;
}
