import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { sameVersionLine } from './native-resolve.ts';

describe('sameVersionLine', () => {
  it('treats build/revision differences within the same major.minor as compatible', () => {
    assert.equal(sameVersionLine('2.63.0.11', '2.63.0.13'), true);
    assert.equal(sameVersionLine('2.61.0.37', '2.61.0.69'), true);
  });

  it('separates different major or minor versions', () => {
    assert.equal(sameVersionLine('2.61.0.37', '2.63.0.13'), false);
    assert.equal(sameVersionLine('2.63.0.11', '2.62.0.1'), false);
  });

  it('does not prefer a variant when the target version is unavailable', () => {
    assert.equal(sameVersionLine('2.63.0.11', null), false);
  });
});
