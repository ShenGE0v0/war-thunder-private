import { z } from 'zod';
import { LocalizedNameSchema, SaveKeysSchema } from './saves.ts';

const CrewTypeSchema = z.enum(['air', 'tank', 'ship', 'human']);
const CrewIdSchema = z.number().int().nonnegative();
const CountrySchema = z.string().min(1);
const Level = z.number().nonnegative();

export const SaveCrewEditSchema = z.discriminatedUnion('action', [
  z.object({ action: z.literal('add') }),
  z.object({ action: z.literal('open'), crewId: CrewIdSchema }),
  z.object({ action: z.literal('close'), crewId: CrewIdSchema }),
  z.object({ action: z.literal('level'), crewId: CrewIdSchema, type: CrewTypeSchema, target: Level }),
]);

export const SaveCrewViewRequest = SaveKeysSchema.extend({ country: CountrySchema.optional() });
export const SaveCrewPreviewRequest = SaveKeysSchema.extend({ country: CountrySchema, edit: SaveCrewEditSchema });
export const SaveCrewApplyRequest = SaveCrewPreviewRequest.extend({ token: z.string().regex(/^[a-f\d]{64}$/) });

export const SaveCrewViewSchema = z.object({
  countries: z.array(z.object({ id: CountrySchema, name: LocalizedNameSchema })),
  selected: CountrySchema.nullable(),
  activeCount: z.number().int().nonnegative(),
  canAdd: z.boolean(),
  min: z.number().int().nonnegative(),
  max: z.number().int().nonnegative(),
  crews: z.array(z.object({
    id: CrewIdSchema, open: z.boolean(), canToggle: z.boolean(), vehicle: LocalizedNameSchema,
    levels: z.array(z.object({ type: CrewTypeSchema, level: Level, min: Level, max: Level })),
  })),
});

export const SaveCrewPreviewSchema = z.object({
  token: SaveCrewApplyRequest.shape.token,
  crewId: CrewIdSchema,
  vehicle: LocalizedNameSchema,
  restoredVehicle: LocalizedNameSchema,
  changed: z.boolean(),
  presets: z.array(z.object({ index: z.number().int().nonnegative(), title: z.string(), vehicle: LocalizedNameSchema, empty: z.boolean() })),
  levels: z.array(z.object({ type: CrewTypeSchema, before: Level, after: Level })),
});

export type SaveCrewEdit = z.output<typeof SaveCrewEditSchema>;
export type SaveCrewView = z.output<typeof SaveCrewViewSchema>;
export type SaveCrewPreview = z.output<typeof SaveCrewPreviewSchema>;
