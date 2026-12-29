import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  ACADEMIC_ACTION_NOTE,
  ACADEMIC_BANNER_TEXT,
  ACADEMIC_INDICATOR,
  ACADEMIC_META_DESCRIPTION,
} from './academicCopy.ts';

describe('copy legal y de pago protegido nacional v1', () => {
  it('usa lenguaje nacional sin referencias académicas ni jerga escrow', () => {
    const texts = [
      ACADEMIC_BANNER_TEXT,
      ACADEMIC_ACTION_NOTE,
      ACADEMIC_META_DESCRIPTION,
      ACADEMIC_INDICATOR,
    ];
    for (const text of texts) {
      assert.doesNotMatch(text, /Duoc UC|académic|prototipo|Puerto Montt|Puerto Varas|escrow/i);
    }
    assert.match(ACADEMIC_BANNER_TEXT, /Pago protegido con PIN/i);
    assert.match(ACADEMIC_BANNER_TEXT, /Transbank/);
    assert.match(ACADEMIC_ACTION_NOTE, /CuentaRUT/);
    assert.match(ACADEMIC_META_DESCRIPTION, /todo Chile/i);
  });
});
