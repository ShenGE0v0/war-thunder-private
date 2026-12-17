import { z } from 'zod';
import { AppReleaseVersionSchema, MAX_INSTALLER_BYTES } from './app-update.ts';
import { ActivePatchSetSchema, PackApplyResultSchema, PackCheckSchema, PackReleaseSchema } from './patch-pack.ts';

export const MAP_NAV_TAG_PREFIX = 'map-nav-';
export const MAP_NAV_FORMAT = 1;
export const MapNavVersionSchema = z.string().regex(/^\d{4}\.\d{2}\.\d{2}(\.[1-9]\d*)?$/);

export function mapNavReleaseFiles(version: string): { zip: string; signature: string; manifest: string } {
  const name = 'wtoffline-map-nav-' + MapNavVersionSchema.parse(version);
  return { zip: name + '.zip', signature: name + '.zip.sig', manifest: name + '.manifest.json' };
}

const Sha256 = z.string().regex(/^[0-9a-f]{64}$/);
const FileSize = z.number().int().positive().max(MAX_INSTALLER_BYTES);
const MapEntry = z.object({
  level: z.string().regex(/^(?!(?:con|prn|aux|nul|com[1-9]|lpt[1-9])$)[a-z0-9_]+$/),
  everSha1: z.string().regex(/^[0-9a-f]{40}$/),
  size: FileSize,
  sha256: Sha256,
  covers: z.number().int().nonnegative(),
});
const VantageEntry = z.object({
  file: z.string().regex(/^(?!(?:con|prn|aux|nul|com[1-9]|lpt[1-9])\.)[a-z0-9_]+\.[A-Za-z0-9_-]+\.(?:arcade|realistic|hardcore)\.wtovant$/),
  size: FileSize,
  sha256: Sha256,
});

const MAX_PACK_BYTES = MAX_INSTALLER_BYTES * 2;

const MapNavManifestBaseSchema = z.object({
  format: z.number().int().positive(),
  version: MapNavVersionSchema,
  minAppVersion: AppReleaseVersionSchema,
  gameVersions: z.array(z.string().regex(/^\d+\.\d+\.\d+\.\d+$/)).min(1),
  createdAt: z.iso.datetime(),
  maps: z.array(MapEntry).min(1).refine((maps) =>
    new Set(maps.map(({ level }) => level)).size === maps.length &&
    maps.reduce((size, entry) => size + entry.size, 0) <= MAX_PACK_BYTES),
  vantage: z.array(VantageEntry).refine((vantage) =>
    new Set(vantage.map(({ file }) => file.toLowerCase())).size === vantage.length &&
    vantage.reduce((size, entry) => size + entry.size, 0) <= MAX_PACK_BYTES).optional(),
});

function withinTotalPackSize(manifest: {
  maps: readonly { size: number }[];
  vantage?: readonly { size: number }[] | undefined;
}): boolean {
  const mapBytes = manifest.maps.reduce((size, entry) => size + entry.size, 0);
  const vantageBytes = (manifest.vantage ?? []).reduce((size, entry) => size + entry.size, 0);
  return mapBytes + vantageBytes <= MAX_PACK_BYTES;
}

export const MapNavManifestSchema = MapNavManifestBaseSchema.refine(withinTotalPackSize);

export const MapNavReleaseManifestSchema = MapNavManifestBaseSchema.extend({
  archive: z.object({ size: FileSize, sha256: Sha256 }),
}).refine(withinTotalPackSize);

/** The signature covers a release manifest with the size and SHA-256 of the ZIP. */
export function mapNavSignaturePayload(manifest: Uint8Array): Uint8Array {
  const domain = new TextEncoder().encode('WTOffline map navigation release v1\n');
  const bytes = new Uint8Array(domain.length + manifest.length);
  bytes.set(domain);
  bytes.set(manifest, domain.length);
  return bytes;
}

export const ActiveMapNavSchema = ActivePatchSetSchema.extend({
  source: z.enum(['bundled', 'downloaded', 'local']),
  mapCount: z.number().int().nonnegative(),
}).nullable();

export const MapNavReleaseSchema = PackReleaseSchema.extend({
  mapCount: z.number().int().positive(),
  size: FileSize,
});

export const MapNavCheckSchema = PackCheckSchema.extend({
  active: ActiveMapNavSchema,
  latest: MapNavReleaseSchema.nullable(),
});

export const MapNavApplyResultSchema = z.discriminatedUnion('ok', [
  z.object({ ok: z.literal(true), active: ActiveMapNavSchema }),
  PackApplyResultSchema.options[1],
]);

export type MapNavManifest = z.output<typeof MapNavManifestSchema>;
export type MapNavReleaseManifest = z.output<typeof MapNavReleaseManifestSchema>;
export type ActiveMapNav = z.output<typeof ActiveMapNavSchema>;
export type MapNavCheck = z.output<typeof MapNavCheckSchema>;
export type MapNavApplyResult = z.output<typeof MapNavApplyResultSchema>;
