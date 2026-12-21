import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, it } from 'node:test';
import { ALL_BOT_FIELDS, BOT_TUNING_GROUPS } from './bot-tuning-fields.ts';

interface Locale {
  tuning?: { botFields?: Record<string, Record<string, unknown> | undefined> };
}

function readLocale(name: string): Locale {
  const path = fileURLToPath(new URL(`../../i18n/locales/${name}`, import.meta.url));
  return JSON.parse(readFileSync(path, 'utf8')) as Locale;
}

function label(locale: Locale, section: string, field: string): unknown {
  return locale.tuning?.botFields?.[section]?.[field];
}

describe('weak point tuning UI fields', () => {
  it('exposes the four weak point settings in the fireControl group', () => {
    const group = BOT_TUNING_GROUPS.find((candidate) => candidate.id === 'fireControl');
    assert.ok(group);
    const specs = group.fields.filter((spec) => 'field' in spec && spec.field.startsWith('weakPoint'));
    assert.deepEqual(specs, [
      { id: 'groundAi.fireControl.weakPointAim', section: 'fireControl', field: 'weakPointAim', kind: 'bool' },
      { id: 'groundAi.fireControl.weakPointRefreshSec', section: 'fireControl', field: 'weakPointRefreshSec', kind: 'number', min: 0.25, max: 10, unit: 's' },
      { id: 'groundAi.fireControl.weakPointMaxCandidates', section: 'fireControl', field: 'weakPointMaxCandidates', kind: 'int', min: 4, max: 32 },
      { id: 'groundAi.fireControl.weakPointMaxRangeM', section: 'fireControl', field: 'weakPointMaxRangeM', kind: 'number', min: 200, max: 3000, unit: 'm' },
    ]);
  });

  it('keeps the weak point fields in the global field list', () => {
    for (const field of ['weakPointAim', 'weakPointRefreshSec', 'weakPointMaxCandidates', 'weakPointMaxRangeM']) {
      assert.ok(ALL_BOT_FIELDS.some((spec) => spec.id === `groundAi.fireControl.${field}`), field);
    }
  });

  it('exposes the splitSam group with all 13 fields', () => {
    const group = BOT_TUNING_GROUPS.find((candidate) => candidate.id === 'splitSam');
    assert.ok(group);
    assert.equal(group.fields.length, 13);
  });
});

describe('bot tuning localisation coverage', () => {
  const locales = { 'en.json': readLocale('en.json'), 'zh-CN.json': readLocale('zh-CN.json') };

  for (const [name, locale] of Object.entries(locales)) {
    it(`${name} labels every bot tuning field`, () => {
      const missing: string[] = [];
      for (const spec of ALL_BOT_FIELDS) {
        if (spec.kind === 'groundAiMode' || spec.kind === 'flatInt') continue;
        const text = label(locale, spec.section, spec.field);
        if (typeof text !== 'string' || text.trim() === '') missing.push(`${spec.section}.${spec.field}`);
      }
      assert.deepEqual(missing, []);
    });

    it(`${name} labels the weak point settings`, () => {
      for (const field of ['weakPointAim', 'weakPointRefreshSec', 'weakPointMaxCandidates', 'weakPointMaxRangeM']) {
        const text = label(locale, 'fireControl', field);
        assert.equal(typeof text, 'string', field);
        assert.ok((text as string).trim().length > 0, field);
      }
    });
  }
});
