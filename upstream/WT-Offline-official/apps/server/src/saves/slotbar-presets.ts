import { findBlock, type BlkBlock } from '@wto/blk';

export interface SlotbarPreset {
  readonly selectedCrewId: number;
  readonly units: readonly { crewId: number; vehicle: string }[];
  readonly slotCrewOrder: readonly number[];
  readonly title: string;
  readonly gameModeId: string;
  readonly extraFields: readonly string[];
}

function parseCrewId(text: string): number | undefined {
  const id = Number(text);
  return /^\d+$/.test(text) && Number.isSafeInteger(id) ? id : undefined;
}

/** The fields serialized by saveCountryPreset in scripts/slotbar/slotbarpresets.nut. */
export function parseSlotbarPreset(raw: string): SlotbarPreset | undefined {
  const fields = raw.split('|');
  if (fields.length < 3) return undefined;
  const [selected = '', crews = '', vehicles = '', title = '', gameModeId = '', order = '', ...extraFields] = fields;
  const crewIds = crews.split(',');
  const units = vehicles.split(',').flatMap((name, index) => {
    const vehicle = name.trim();
    const crewId = parseCrewId(crewIds[index]?.trim() ?? '');
    return vehicle && crewId !== undefined ? [{ crewId, vehicle }] : [];
  });
  const slotIds = order.split(',').map(parseCrewId).filter((id) => id !== undefined);
  return { selectedCrewId: parseCrewId(selected) ?? -1, units, slotCrewOrder: [...new Set(slotIds)], title, gameModeId, extraFields };
}

export function formatSlotbarPreset(preset: SlotbarPreset): string {
  return [
    preset.selectedCrewId,
    preset.units.map(({ crewId }) => crewId).join(','),
    preset.units.map(({ vehicle }) => vehicle).join(','),
    preset.title, preset.gameModeId,
    preset.slotCrewOrder.join(','),
    ...preset.extraFields,
  ].join('|');
}

export function namedBlock(block: BlkBlock, name: string): BlkBlock | undefined {
  if (block.name === name) return block;
  for (const child of block.blocks) {
    const found = namedBlock(child, name);
    if (found) return found;
  }
  return undefined;
}

export function findSlotbarAccounts(content: BlkBlock): BlkBlock | undefined {
  const settings = findBlock(content, 'settings');
  const customSettings = settings && findBlock(settings, 'customSettings');
  return (customSettings && findBlock(customSettings, 'accounts')) ?? namedBlock(content, 'accounts');
}

export function countrySlotbarPresets(container: BlkBlock, userId: string, country: string): BlkBlock | undefined {
  const content = findBlock(container, 'content');
  const accounts = content && findSlotbarAccounts(content);
  const account = accounts && findBlock(accounts, `${userId}.production`);
  const countries = account && findBlock(account, 'slotbar_presets');
  return countries && findBlock(countries, country);
}

/** Remove a closed crew from the paired crew/vehicle arrays and the preset's slot order. */
export function removeCrewFromPresets(country: BlkBlock, crewId: number) {
  const removed: { index: number; title: string; vehicle: string; empty: boolean }[] = [];
  let index = 0;
  for (const parameter of country.params) {
    if (parameter.name !== 'preset' || parameter.value.type !== 'string') continue;
    const presetIndex = index++;
    const preset = parseSlotbarPreset(parameter.value.value);
    if (!preset) continue;
    const assignment = preset.units.find((unit) => unit.crewId === crewId);
    if (!assignment && preset.selectedCrewId !== crewId && !preset.slotCrewOrder.includes(crewId)) continue;

    const units = preset.units.filter((unit) => unit.crewId !== crewId);
    parameter.value = { type: 'string', value: formatSlotbarPreset({
      ...preset, units,
      selectedCrewId: preset.selectedCrewId === crewId ? (units[0]?.crewId ?? -1) : preset.selectedCrewId,
      slotCrewOrder: preset.slotCrewOrder.filter((id) => id !== crewId),
    }) };
    removed.push({ index: presetIndex, title: preset.title, vehicle: assignment?.vehicle ?? '', empty: Boolean(assignment && units.length === 0) });
  }
  return removed;
}
