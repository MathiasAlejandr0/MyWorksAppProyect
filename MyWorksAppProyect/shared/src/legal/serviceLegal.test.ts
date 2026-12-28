import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { LEGAL_RULES_BY_CATEGORY, validateServiceLegal } from './serviceLegal';
import { SERVICE_CATEGORIES } from '../domain';

describe('Motor legal fail-closed (12 rubros)', () => {
  it('cubre exactamente los 12 rubros canónicos', () => {
    assert.equal(Object.keys(LEGAL_RULES_BY_CATEGORY).length, 12);
    for (const slug of SERVICE_CATEGORIES) {
      assert.ok(LEGAL_RULES_BY_CATEGORY[slug]);
    }
  });

  it('bloquea categorías desconocidas o vacías (fail-closed)', () => {
    assert.equal(validateServiceLegal({ category: 'desconocida' }).valid, false);
    assert.equal(validateServiceLegal({ category: '' }).valid, false);
    assert.equal(validateServiceLegal({ category: null }).valid, false);
  });

  it('exige licencia SEC en electricidad y gasfitería cuando hay profesional asignado', () => {
    assert.equal(validateServiceLegal({ category: 'electricidad', hasAssignedWorker: true, workerSecVerified: false }).valid, false);
    assert.equal(validateServiceLegal({ category: 'electricidad', hasAssignedWorker: true, workerSecVerified: true }).valid, true);
    assert.equal(validateServiceLegal({ category: 'gasfiteria', hasAssignedWorker: true, workerSecVerified: false }).valid, false);
    assert.equal(validateServiceLegal({ category: 'gasfiteria', hasAssignedWorker: true, workerSecVerified: true }).valid, true);
  });

  it('exige salvoconducto Ley 20.227 en mudanza, propiedad en cerrajería y obra menor en construcción', () => {
    assert.equal(validateServiceLegal({ category: 'mudanza' }).valid, false);
    assert.equal(validateServiceLegal({ category: 'mudanza', salvoconductoDeclared: true }).valid, true);

    assert.equal(validateServiceLegal({ category: 'cerrajeria' }).valid, false);
    assert.equal(validateServiceLegal({ category: 'cerrajeria', propertyProtocolAccepted: true }).valid, true);

    assert.equal(validateServiceLegal({ category: 'construccion', isStructuralWork: true }).valid, false);
    assert.equal(validateServiceLegal({ category: 'construccion', isStructuralWork: false }).valid, true);
  });
});
