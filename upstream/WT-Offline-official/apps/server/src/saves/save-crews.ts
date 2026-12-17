import { createHash } from 'node:crypto';
import { emptyBlock, encodeBlk, type BlkBlock } from '@wto/blk';
import { AccountStore } from '../accounts/account-store.ts';
import { ClanStore } from '../clans/clan-store.ts';
import { CloudSettingsStore } from '../cloud-settings/cloud-settings-store.ts';
import { applyCrewLevelPlan, CREW_TYPE_BY_VEHICLE, crewLevels, crewLevelSkills, planCrewLevel, type CrewType } from '../crew/crew-levels.ts';
import { crewSkillData } from '../game-data/datasets/crew-skills.ts';
import { DatasetCache } from '../game-data/datasets/dataset-cache.ts';
import { crewSlotPrices } from '../game-data/datasets/rank-settings.ts';
import { uiLabels } from '../game-data/datasets/ui-labels.ts';
import { vehicleCatalogue } from '../game-data/datasets/vehicle-catalogue.ts';
import { GameFiles } from '../game-data/game-files.ts';
import {
  addCrew, allCrews, closeCrew, closedCrews, CLOSED_CREWS, CREWS, crewCountOf, crewCountry, crewIdOf, crewVehicle,
  crewVehiclesOfCountry, emptyCrewSlot, reopenCrew,
} from '../profile/profile-crews.ts';
import { ownsVehicle } from '../profile/profile-hangar.ts';
import { setUpProfiles } from '../profiles-setup.ts';
import { TechTree } from '../research/tech-tree.ts';
import { loadTuning } from '../tuning/tuning.ts';
import { cachedSettingsVersion } from './client-settings-cache.ts';
import { readSaveSnapshot, type SaveLocation } from './save-editor.ts';
import { loadSaveLabels, localizeVehicleName } from './save-labels.ts';
import { countrySlotbarPresets, removeCrewFromPresets } from './slotbar-presets.ts';

const SETTINGS_TYPE = 'GBT_GENERAL_SETTINGS';
const SETTINGS_FILE = 'global.blk';

export type SaveCrewEdit =
  | { readonly action: 'add' }
  | { readonly action: 'open' | 'close'; readonly crewId: number }
  | { readonly action: 'level'; readonly crewId: number; readonly type: CrewType; readonly target: number };

type CrewEditError = 'not-found' | 'invalid' | 'slot-limit' | 'stale';

function loadEditor(location: SaveLocation, userId: string) {
  const accounts = new AccountStore(location.dataFolder);
  if (!accounts.byUserId(userId)) return undefined;
  const gameFiles = new GameFiles(location.gameFolder);
  const datasets = new DatasetCache(location.dataFolder, gameFiles, () => {});
  const template = gameFiles.newAccountTemplate();
  const vehicles = datasets.load(vehicleCatalogue);
  const branchesByCountry = new Map<string, Set<CrewType>>();
  const skills = crewLevelSkills(datasets.load(crewSkillData));
  for (const { country, type: vehicleType } of new TechTree(vehicles).branches()) {
    const types = branchesByCountry.get(country) ?? new Set<CrewType>();
    const type = CREW_TYPE_BY_VEHICLE[vehicleType];
    if (type && skills.some((skill) => skill.types.includes(type))) types.add(type);
    branchesByCountry.set(country, types);
  }
  return {
    accounts, gameFiles, datasets, vehicles, branchesByCountry, skills, template,
    snapshot: readSaveSnapshot(location.dataFolder, userId) ?? template,
    slotPrices: datasets.load(crewSlotPrices), names: datasets.load(uiLabels),
    labels: loadSaveLabels(location.dataFolder, location.gameFolder),
    cloud: new CloudSettingsStore(location.dataFolder),
  };
}

type Editor = NonNullable<ReturnType<typeof loadEditor>>;

function countryCrews(profile: BlkBlock, country: string) {
  const active = allCrews(profile).filter((crew) => crewCountry(crew) === country);
  const archived = closedCrews(profile).filter((crew) => crewCountry(crew) === country);
  return { active, archived };
}

function slotLimits(editor: Editor, country: string, active: number, archived: number) {
  const min = crewCountOf(editor.template, country);
  const max = editor.slotPrices.length;
  const canOpen = editor.slotPrices[active] != null;
  return { min, max, canOpen, canAdd: canOpen && active + archived < max };
}

function viewOf(editor: Editor, profile: BlkBlock, selection?: string) {
  const countries = [...editor.branchesByCountry.keys()].map((id) => ({ id, name: editor.names[id] ?? { en: id, zh: id } }));
  const selected = countries.find(({ id }) => id === selection)?.id ?? countries[0]?.id ?? null;
  const { active, archived } = countryCrews(profile, selected ?? '');
  const { min, max, canOpen, canAdd } = slotLimits(editor, selected ?? '', active.length, archived.length);
  const types = [...(selected ? editor.branchesByCountry.get(selected) ?? [] : [])];
  const crews = [...active, ...archived].sort((a, b) => crewIdOf(a) - crewIdOf(b)).map((crew) => {
    const open = active.includes(crew);
    return {
      id: crewIdOf(crew), open, canToggle: open ? active.length > min : canOpen,
      vehicle: localizeVehicleName(crewVehicle(crew), editor.labels),
      levels: crewLevels(crew, editor.skills, types),
    };
  });
  return { countries, selected, activeCount: active.length, min, max, canAdd, crews };
}

export function readSaveCrews(location: SaveLocation, userId: string, country?: string) {
  const editor = loadEditor(location, userId);
  return editor ? viewOf(editor, editor.snapshot, country) : null;
}

function applySlotEdit(editor: Editor, profile: BlkBlock, country: string, edit: Exclude<SaveCrewEdit, { action: 'level' }>):
  { crew: BlkBlock; vehicle: string } | { error: CrewEditError } {
  const { active, archived } = countryCrews(profile, country);
  const limits = slotLimits(editor, country, active.length, archived.length);
  if (edit.action === 'add') {
    if (!limits.canAdd) return { error: 'slot-limit' };
    const id = addCrew(profile, country);
    return { crew: allCrews(profile).find((entry) => crewIdOf(entry) === id)!, vehicle: '' };
  }

  const crew = (edit.action === 'close' ? active : archived).find((entry) => crewIdOf(entry) === edit.crewId);
  if (!crew) return { error: 'invalid' };
  const vehicle = crewVehicle(crew);
  if (edit.action === 'close') {
    if (active.length <= limits.min) return { error: 'slot-limit' };
    closeCrew(profile, crew);
  } else {
    if (!limits.canOpen) return { error: 'slot-limit' };
    if (vehicle && (!ownsVehicle(profile, vehicle) || crewVehiclesOfCountry(profile, country).includes(vehicle))) emptyCrewSlot(crew);
    reopenCrew(profile, crew);
  }
  return { crew, vehicle };
}

function applyLevelEdit(editor: Editor, profile: BlkBlock, country: string, edit: Extract<SaveCrewEdit, { action: 'level' }>) {
  const { active, archived } = countryCrews(profile, country);
  const crew = [...active, ...archived].find((entry) => crewIdOf(entry) === edit.crewId);
  const types = [...editor.branchesByCountry.get(country)!];
  if (!crew || !types.includes(edit.type) || !Number.isFinite(edit.target)) return { error: 'invalid' } as const;

  const before = crewLevels(crew, editor.skills, types);
  const range = before.find(({ type }) => type === edit.type)!;
  if (edit.target < range.min || edit.target > range.max) return { error: 'invalid' } as const;
  const changes = planCrewLevel(crew, editor.skills, edit.type, edit.target);
  applyCrewLevelPlan(crew, changes);
  const levels = crewLevels(crew, editor.skills, types).map(({ type, level }, index) => ({ type, before: before[index]!.level, after: level }));
  return { crew, levels, changed: changes.length > 0 };
}

function isCrewBlock({ name }: BlkBlock): boolean {
  return name === CREWS || name === CLOSED_CREWS;
}

function prepareEdit(editor: Editor, userId: string, country: string, edit: SaveCrewEdit) {
  if (!editor.branchesByCountry.has(country)) return { error: 'invalid' } as const;
  const original = editor.snapshot;
  const draft = { ...original, blocks: original.blocks.map((block) => isCrewBlock(block) ? structuredClone(block) : block) };
  const result = edit.action === 'level' ? applyLevelEdit(editor, draft, country, edit) : applySlotEdit(editor, draft, country, edit);
  if ('error' in result) return { error: result.error };

  const cloud = edit.action === 'close' ? editor.cloud.loadSavedContainer(userId, SETTINGS_TYPE) : undefined;
  const presets = cloud && countrySlotbarPresets(cloud, userId, country);
  const previousPresets = presets && encodeBlk(presets);
  const affected = presets && edit.action === 'close' ? removeCrewFromPresets(presets, edit.crewId) : [];
  const preview = {
    crewId: crewIdOf(result.crew),
    vehicle: localizeVehicleName('vehicle' in result ? result.vehicle : '', editor.labels),
    restoredVehicle: localizeVehicleName(edit.action === 'open' ? crewVehicle(result.crew) : '', editor.labels),
    presets: affected.map((preset) => ({ ...preset, vehicle: localizeVehicleName(preset.vehicle, editor.labels) })),
    levels: 'levels' in result ? result.levels : [],
    changed: 'changed' in result ? result.changed : true,
  };
  const hash = createHash('sha256').update(JSON.stringify({ userId, country, edit, preview }));
  hash.update(encodeBlk({ ...emptyBlock(), blocks: original.blocks.filter(isCrewBlock) }));
  hash.update(encodeBlk({ ...emptyBlock(), blocks: draft.blocks.filter(isCrewBlock) }));
  if (previousPresets) hash.update(previousPresets);
  return { draft, cloud: affected.length ? cloud : undefined, preview: { ...preview, token: hash.digest('hex') } };
}

export function previewSaveCrewEdit(location: SaveLocation, userId: string, country: string, edit: SaveCrewEdit) {
  const editor = loadEditor(location, userId);
  if (!editor) return { error: 'not-found' } as const;
  const plan = prepareEdit(editor, userId, country, edit);
  return 'error' in plan ? { error: plan.error } : { preview: plan.preview };
}

export function editSaveCrew(
  location: SaveLocation, userId: string, country: string, edit: SaveCrewEdit, token: string, cacheFolders: readonly string[],
) {
  const editor = loadEditor(location, userId);
  if (!editor) return { error: 'not-found' } as const;
  const plan = prepareEdit(editor, userId, country, edit);
  if ('error' in plan) return { error: plan.error };
  if (plan.preview.token !== token) return { error: 'stale' } as const;
  if (!plan.preview.changed) return { view: viewOf(editor, editor.snapshot, country) };

  const tuning = loadTuning(location.dataFolder, () => {});
  const clans = new ClanStore(location.dataFolder, tuning.clans);
  const { profiles } = setUpProfiles(location.dataFolder, editor.gameFiles, editor.datasets, tuning, { accounts: editor.accounts, clans }, editor.vehicles);
  const saved = profiles.update(userId, (profile) => {
    profile.blocks = [...profile.blocks.filter((block) => !isCrewBlock(block)), ...plan.draft.blocks.filter(isCrewBlock)];
  });
  if (plan.cloud) editor.cloud.replaceContainer(userId, SETTINGS_TYPE, plan.cloud, cachedSettingsVersion(cacheFolders, SETTINGS_FILE));
  return { view: viewOf(editor, saved, country) };
}

/** Make restored presets take precedence over the offline game's newer cached settings. */
export function syncRestoredCrewPresets(dataFolder: string, userId: string, cacheFolders: readonly string[]): void {
  const cloud = new CloudSettingsStore(dataFolder);
  const settings = cloud.loadSavedContainer(userId, SETTINGS_TYPE);
  if (settings) cloud.replaceContainer(userId, SETTINGS_TYPE, settings, cachedSettingsVersion(cacheFolders, SETTINGS_FILE));
}
