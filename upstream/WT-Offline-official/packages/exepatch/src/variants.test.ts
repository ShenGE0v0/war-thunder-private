import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { chooseVariant } from './variants.ts';

const variants = [{ writtenFor: '2.61.0.37' }, { writtenFor: '2.63.0.11' }];

describe('chooseVariant version preference', () => {
  it('selects the unique preferred variant and marks the ambiguity', () => {
    const chosen = chooseVariant(
      variants,
      (variant) => variant.writtenFor,
      (variant) => variant.writtenFor.startsWith('2.63.'),
    );
    assert.equal(chosen.variant.writtenFor, '2.63.0.11');
    assert.equal(chosen.byPreference, true);
  });

  it('still rejects an ambiguous choice when no preferred variant matches', () => {
    assert.throws(
      () => chooseVariant(variants, (variant) => variant.writtenFor, () => false),
      /choice is ambiguous/,
    );
  });

  it('still rejects an ambiguous choice when several preferred variants match', () => {
    assert.throws(
      () => chooseVariant(variants, (variant) => variant.writtenFor, () => true),
      /choice is ambiguous/,
    );
  });

});
