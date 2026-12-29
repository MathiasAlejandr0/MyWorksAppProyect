import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { calculateChangeOrderBreakdown } from './commissions.ts';
import { changeOrderFeeClp } from '../geo/money.ts';
import { withLegalDeclarations } from '../repositories/jobs.ts';

describe('Orden de cambio: mínimo $500, tope combinado y neto profesional', () => {
  it('base $1.000: tarifa cliente mínima $500 y comisión profesional 4 % (limpieza)', () => {
    const oc = calculateChangeOrderBreakdown('limpieza', 1000);
    assert.equal(oc.clientFeeClp, 500);
    assert.equal(oc.clientTotalClp, 1500);
    assert.equal(oc.workerCommissionClp, 40);
    assert.equal(oc.workerNetClp, 960);
    assert.equal(changeOrderFeeClp(1000), 500);
  });

  it('base $20.000: tarifa cliente $700 y comisión profesional $800 (limpieza)', () => {
    const oc = calculateChangeOrderBreakdown('limpieza', 20000);
    assert.equal(oc.clientFeeClp, 700);
    assert.equal(oc.clientTotalClp, 20700);
    assert.equal(oc.workerCommissionClp, 800);
    assert.equal(oc.workerNetClp, 19200);
    assert.equal(changeOrderFeeClp(20000), 700);
  });

  it('base $100.000: tarifa cliente $3.500 y comisión profesional $4.000 (limpieza)', () => {
    const oc = calculateChangeOrderBreakdown('limpieza', 100000);
    assert.equal(oc.clientFeeClp, 3500);
    assert.equal(oc.clientTotalClp, 103500);
    assert.equal(oc.workerCommissionClp, 4000);
    assert.equal(oc.workerNetClp, 96000);
    assert.equal(changeOrderFeeClp(100000), 3500);
  });

  it('respeta el tope combinado del rubro con tarifas previas del trabajo', () => {
    const oc = calculateChangeOrderBreakdown('limpieza', 100000, 4000, 5000);
    assert.equal(oc.clientFeeClp, 500); // tope cliente 4.500 - 4.000 previas
    assert.equal(oc.workerCommissionClp, 1000); // tope profesional 6.000 - 5.000 previas
    assert.equal(oc.workerNetClp, 99000);
    assert.equal(changeOrderFeeClp(100000, { clientCapClp: 4500, previousClientFeesClp: 4000 }), 500);
    assert.equal(changeOrderFeeClp(1000, { clientCapClp: 4500, previousClientFeesClp: 4500 }), 0);
  });

  it('usa el % profesional del rubro (construcción 7 %)', () => {
    const oc = calculateChangeOrderBreakdown('construccion', 20000);
    assert.equal(oc.workerCommissionClp, 1400);
    assert.equal(oc.workerNetClp, 18600);
  });
});

describe('Declaraciones legales en el alta de trabajos (TS)', () => {
  it('mudanza conserva el salvoconducto y cerrajería el protocolo de propiedad aceptados', () => {
    assert.deepEqual(
      withLegalDeclarations('mudanza', { salvoconducto_declarado: true, legal_ack: true }),
      { salvoconducto_declarado: true, legal_ack: true },
    );
    assert.deepEqual(
      withLegalDeclarations('cerrajeria', { foo: 1, protocolo_propiedad_aceptado: true, legal_ack: true }),
      { foo: 1, protocolo_propiedad_aceptado: true, legal_ack: true },
    );
  });

  it('no genera aceptación automáticamente ni sobrescribe un rechazo', () => {
    assert.throws(() => withLegalDeclarations('mudanza', undefined), /salvoconducto/);
    assert.throws(() => withLegalDeclarations('cerrajeria', { foo: 1 }), /propiedad/);
    assert.throws(() => withLegalDeclarations('mudanza', { salvoconducto_declarado: false }), /salvoconducto/);
    assert.throws(() => withLegalDeclarations('cerrajeria', { protocolo_propiedad_aceptado: false }), /propiedad/);
  });

  it('no altera otros rubros ni las declaraciones existentes', () => {
    assert.equal(withLegalDeclarations('limpieza', undefined), undefined);
    assert.deepEqual(withLegalDeclarations('mudanza', { legal_ack: true }), { legal_ack: true });
  });
});
