import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  COMMISSION_RULES_V1,
  COMMERCIAL_POLICY_V1,
  calculateCommissionClp,
  calculateOrderBreakdown,
  calculateChangeOrderBreakdown,
  evaluateCancellationPolicy,
} from './commissions';
import { SERVICE_CATEGORIES } from '../domain';

describe('Motor de comisiones por rubro v1', () => {
  it('cubre exactamente los 12 rubros canónicos', () => {
    assert.equal(Object.keys(COMMISSION_RULES_V1).length, 12);
    for (const slug of SERVICE_CATEGORIES) {
      assert.ok(COMMISSION_RULES_V1[slug], `Falta regla para ${slug}`);
    }
  });

  it('aplica redondeo half-up entero exacto en casos .5', () => {
    // 550 bps sobre 1000 = 55.0 -> 55; 450 bps sobre 111 = 4.995 -> 5; 500 bps sobre 10 = 0.5 -> 1
    assert.equal(calculateCommissionClp(10, 500, 0, null), 1);
    assert.equal(calculateCommissionClp(30, 500, 0, null), 2); // 1.5 -> 2
    assert.equal(calculateCommissionClp(50, 500, 0, null), 3); // 2.5 -> 3
    assert.equal(calculateCommissionClp(0, 500, 1000, 15000), 0);
    assert.equal(calculateCommissionClp(-1000, 500, 1000, 15000), 0);
  });

  it('traslado tiene 0% de comisión profesional (100% íntegro para el trabajador)', () => {
    const res = calculateOrderBreakdown('limpieza', 45000, 6000);
    // limpieza: worker 4% de 45000 = 1800 (NO sobre 51000 que sería 2040)
    assert.equal(res.workerCommissionClp, 1800);
    // cliente: 3% de (45000 + 6000) = 1530
    assert.equal(res.clientFeeClp, 1530);
    assert.equal(res.clientTotalClp, 52530);
    assert.equal(res.workerNetClp, 45000 - 1800 + 6000);
  });

  it('respeta mínimos y topes por rubro (ej. limpieza, cerrajería, construcción)', () => {
    // limpieza: 4% mín 1000 tope 6000; cliente 3% mín 500 tope 4500
    assert.equal(calculateOrderBreakdown('limpieza', 10000).workerCommissionClp, 1000);
    assert.equal(calculateOrderBreakdown('limpieza', 300000).workerCommissionClp, 6000);
    assert.equal(calculateOrderBreakdown('limpieza', 300000).clientFeeClp, 4500);
    // cerrajeria: 6% mín 1500 tope 10000
    assert.equal(calculateOrderBreakdown('cerrajeria', 15000).workerCommissionClp, 1500);
    assert.equal(calculateOrderBreakdown('cerrajeria', 500000).workerCommissionClp, 10000);
    // construccion: 7% mín 1500 tope 35000; cliente tope 18000
    assert.equal(calculateOrderBreakdown('construccion', 1000000).workerCommissionClp, 35000);
    assert.equal(calculateOrderBreakdown('construccion', 1000000).clientFeeClp, 18000);
    // nunca supera el monto base
    assert.equal(calculateOrderBreakdown('limpieza', 500).workerCommissionClp, 500);
  });

  it('orden de cambio aplica 3.5% cliente (mín $500) y % rubro profesional respetando tope combinado', () => {
    const oc = calculateChangeOrderBreakdown('limpieza', 20000, 1350, 1800);
    assert.equal(oc.clientFeeClp, 700); // 3.5% de 20000
    assert.equal(oc.workerCommissionClp, 800); // 4% de 20000
    // Si ya alcanzó tope cliente ($4500) y profesional ($6000), cobra 0 adicional
    const capped = calculateChangeOrderBreakdown('limpieza', 50000, 4500, 6000);
    assert.equal(capped.clientFeeClp, 0);
    assert.equal(capped.workerCommissionClp, 0);
  });

  it('política comercial respeta plazo legal de 120 h (5 días) y recordatorios 24/72/96 h', () => {
    assert.equal(COMMERCIAL_POLICY_V1.escrowAutoReleaseHours, 120);
    assert.deepEqual([...COMMERCIAL_POLICY_V1.escrowReminderHours], [24, 72, 96]);
    assert.equal(COMMERCIAL_POLICY_V1.legalGuaranteeBusinessDays, 30);
    assert.equal(COMMERCIAL_POLICY_V1.idDocumentPurgeDays, 30);
  });

  it('política de cancelación escalonada bloquea reembolso auto en en_curso y compensa en en_camino', () => {
    const inProg = evaluateCancellationPolicy({ jobStatus: 'en_curso', actor: 'cliente', totalPaidClp: 50000 });
    assert.equal(inProg.allowedAuto, false);
    assert.equal(inProg.requiresDispute, true);
    assert.equal(inProg.clientRefundClp, 0);

    const early = evaluateCancellationPolicy({ jobStatus: 'aceptado', actor: 'cliente', hoursNotice: 36, totalPaidClp: 50000, clientFeeClp: 1500 });
    assert.equal(early.allowedAuto, true);
    assert.equal(early.clientRefundClp, 50000);

    const mid = evaluateCancellationPolicy({ jobStatus: 'aceptado', actor: 'cliente', hoursNotice: 12, totalPaidClp: 50000, clientFeeClp: 1500 });
    assert.equal(mid.platformRetentionClp, 2000);
    assert.equal(mid.clientRefundClp, 48000);

    const late = evaluateCancellationPolicy({ jobStatus: 'en_camino', actor: 'cliente', hoursNotice: 1, totalPaidClp: 50000, travelClp: 4000 });
    assert.equal(late.workerCompensationClp, 12500); // max(4000+5000=9000, min(15000, 25% de 50000 = 12500))
    assert.equal(late.clientRefundClp, 37500);

    const proLate = evaluateCancellationPolicy({ jobStatus: 'aceptado', actor: 'profesional', hoursNotice: 4, totalPaidClp: 50000 });
    assert.equal(proLate.clientRefundClp, 50000);
    assert.equal(proLate.penalizeWorker, true);
  });
});
