/**
 * Crews in the profile, as in Gaijin's config/default_user.blk:
 *
 *   crews{
 *     c0{
 *       country:t="country_usa"
 *       aircrafts{ trained:t="bf2c_1"  trained:t="p-26a_34_m2"  current:t="bf2c_1" }
 *     }
 *   }
 *
 * "trained" lists the vehicles the crew is trained for (repeated), "current" is the vehicle
 * in its slot.
 */
import { emptyBlock, ensureBlock, findBlock, type BlkBlock } from '@wto/blk';
import { stringField } from './blk-fields.ts';

export const CREWS = 'crews';
export const CLOSED_CREWS = 'wtoClosedCrews';
const VEHICLES = 'aircrafts';
const TRAINED = 'trained';
const CURRENT = 'current';

const CREW_NAME = /^c(\d+)$/;

export function crewOf(profile: BlkBlock, crewId: number): BlkBlock | undefined {
  return findBlock(profile, CREWS)?.blocks.find((crew) => crew.name === `c${crewId}`);
}

/** Every crew block, in profile order. */
export function allCrews(profile: BlkBlock): readonly BlkBlock[] {
  return (findBlock(profile, CREWS)?.blocks ?? []).filter((crew) => CREW_NAME.test(crew.name));
}

export function closedCrews(profile: BlkBlock): readonly BlkBlock[] {
  return (findBlock(profile, CLOSED_CREWS)?.blocks ?? []).filter((crew) => CREW_NAME.test(crew.name));
}

export function crewIdOf(crew: BlkBlock): number {
  return Number(CREW_NAME.exec(crew.name)?.[1] ?? -1);
}

export function crewCountry(crew: BlkBlock): string {
  return stringField(crew, 'country');
}

export function crewVehicle(crew: BlkBlock): string {
  const vehicles = findBlock(crew, VEHICLES);
  return vehicles ? stringField(vehicles, CURRENT) : '';
}

export function crewCountOf(profile: BlkBlock, country: string): number {
  return allCrews(profile).filter((crew) => crewCountry(crew) === country).length;
}

/** Non-empty vehicles currently slotted in the country's crews, in profile order. */
export function crewVehiclesOfCountry(profile: BlkBlock, country: string): string[] {
  return allCrews(profile)
    .filter((crew) => crewCountry(crew) === country)
    .map(crewVehicle)
    .filter(Boolean);
}

/** Vehicle slotted in the country's `slotIndex`-th crew (`idInCountry`), if non-empty. */
export function crewSlotVehicleOfCountry(profile: BlkBlock, country: string, slotIndex: number): string | undefined {
  if (!Number.isInteger(slotIndex) || slotIndex < 0) return undefined;
  const crew = allCrews(profile).filter((entry) => crewCountry(entry) === country)[slotIndex];
  return crew ? (crewVehicle(crew) || undefined) : undefined;
}

/** Crew block in `country` currently equipping `vehicle` (or trained for it as fallback). */
export function crewForVehicleInCountry(profile: BlkBlock, country: string, vehicle: string): BlkBlock | undefined {
  const crews = allCrews(profile).filter((entry) => crewCountry(entry) === country);
  const slotted = crews.find((entry) => crewVehicle(entry) === vehicle);
  if (slotted) return slotted;
  return crews.find((entry) =>
    (entry.blocks.find((block) => block.name === VEHICLES)?.params ?? []).some(
      (param) => param.name === TRAINED && param.value.type === 'string' && param.value.value === vehicle,
    ));
}

/** Add an empty crew with an ID above the active and archived IDs. */
export function addCrew(profile: BlkBlock, country: string): number {
  const crews = ensureBlock(profile, CREWS);
  const id = Math.max(-1, ...crews.blocks.map(crewIdOf), ...closedCrews(profile).map(crewIdOf)) + 1;
  crews.blocks.push({ name: `c${id}`, params: [{ name: 'country', value: { type: 'string', value: country } }], blocks: [emptyBlock(VEHICLES)] });
  return id;
}

export function closeCrew(profile: BlkBlock, crew: BlkBlock): void {
  const active = ensureBlock(profile, CREWS);
  active.blocks = active.blocks.filter((entry) => entry !== crew);
  ensureBlock(profile, CLOSED_CREWS).blocks.push(crew);
}

export function reopenCrew(profile: BlkBlock, crew: BlkBlock): number {
  const closed = ensureBlock(profile, CLOSED_CREWS);
  closed.blocks = closed.blocks.filter((entry) => entry !== crew);
  const active = ensureBlock(profile, CREWS);
  const id = crewIdOf(crew);
  const position = active.blocks.findIndex((entry) => crewIdOf(entry) > id);
  if (position < 0) active.blocks.push(crew);
  else active.blocks.splice(position, 0, crew);
  return id;
}

/** A newly purchased or imported slot can reuse the country's first archived crew. */
export function openNextCrew(profile: BlkBlock, country: string): number {
  const closed = closedCrews(profile).filter((crew) => crewCountry(crew) === country).sort((a, b) => crewIdOf(a) - crewIdOf(b))[0];
  if (!closed) return addCrew(profile, country);
  // Buying a slot leaves it empty. Its trained vehicles and qualifications stay available.
  emptyCrewSlot(closed);
  return reopenCrew(profile, closed);
}

/** The native crew vector is indexed by the c<N> suffix. Keep vacant IDs out of country lists. */
export function crewsForClient(profile: BlkBlock, active: BlkBlock): BlkBlock {
  const closed = closedCrews(profile);
  if (!closed.length) return active;
  const vacant = closed.map(({ name }): BlkBlock => ({
    name, params: [{ name: 'country', value: { type: 'string', value: '' } }], blocks: [emptyBlock(VEHICLES)],
  }));
  return { ...active, blocks: [...active.blocks, ...vacant].sort((a, b) => crewIdOf(a) - crewIdOf(b)) };
}

/** Leave the crew's slot empty; the vehicles it is trained for stay trained. */
export function emptyCrewSlot(crew: BlkBlock): void {
  const vehicles = crew.blocks.find((block) => block.name === VEHICLES);
  if (vehicles) vehicles.params = vehicles.params.filter((param) => param.name !== CURRENT);
}

/** Train the crew for the vehicle, if it is not yet; the vehicle in its slot stays. "current" stays last, as in Gaijin's profiles. */
export function trainCrewFor(crew: BlkBlock, vehicle: string): void {
  const vehicles = ensureBlock(crew, VEHICLES);
  const trained = vehicles.params.some((param) => param.name === TRAINED && param.value.type === 'string' && param.value.value === vehicle);
  if (trained) return;
  const current = vehicles.params.filter((param) => param.name === CURRENT);
  vehicles.params = [...vehicles.params.filter((param) => param.name !== CURRENT), { name: TRAINED, value: { type: 'string', value: vehicle } }, ...current];
}

/** Train the crew for the vehicle (if it is not yet) and put the vehicle in its slot. */
export function putVehicleInCrew(crew: BlkBlock, vehicle: string): void {
  emptyCrewSlot(crew);
  trainCrewFor(crew, vehicle);
  ensureBlock(crew, VEHICLES).params.push({ name: CURRENT, value: { type: 'string', value: vehicle } });
}
