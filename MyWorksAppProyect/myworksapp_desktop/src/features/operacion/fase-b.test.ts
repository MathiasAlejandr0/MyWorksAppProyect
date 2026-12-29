import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { calcularSlaDisputa, insigniasEvidencia, POLITICA_SLA_DEFECTO } from './sla.ts';
import { alertasKycProfesional, requiereLicenciaSec, validarKycProfesional } from './kyc.ts';

describe('SLA legal de disputas (120 h + recordatorios 24/72/96 h)', () => {
  it('calcula vencimiento a 120 h y estado de hitos 24/72/96 h', () => {
    const creado = '2026-12-20T12:00:00.000Z';
    const aLas80h = Date.parse(creado) + 80 * 3_600_000;
    const sla = calcularSlaDisputa(creado, POLITICA_SLA_DEFECTO, aLas80h);
    assert.equal(sla.venceLegalEn, '2026-12-25T12:00:00.000Z');
    assert.equal(sla.horasTranscurridas, 80);
    assert.equal(sla.horasRestantes, 40);
    assert.equal(sla.vencido, false);
    assert.equal(sla.critico, false);
    assert.deepEqual(sla.hitos.map((h) => [h.hora, h.cumplido]), [[24, true], [72, true], [96, false]]);
  });

  it('marca crítico cuando restan <= 24 h y vencido cuando pasan 120 h', () => {
    const creado = '2026-12-20T12:00:00.000Z';
    const crit = calcularSlaDisputa(creado, POLITICA_SLA_DEFECTO, Date.parse(creado) + 100 * 3_600_000);
    assert.equal(crit.critico, true);
    assert.equal(crit.vencido, false);
    const venc = calcularSlaDisputa(creado, POLITICA_SLA_DEFECTO, Date.parse(creado) + 125 * 3_600_000);
    assert.equal(venc.vencido, true);
  });
});

describe('Insignias de evidencia O-1', () => {
  it('muestra hash verificado en servidor, GPS indiciario/mocked y duplicado', () => {
    const ok = insigniasEvidencia({ hash_verificado_servidor: true, gps_mocked: false, gps_indiciario: true, duplicado: false });
    assert.equal(ok.find((b) => b.id === 'hash')?.tono, 'ok');
    assert.equal(ok.find((b) => b.id === 'gps-ind')?.tono, 'warn');
    const sospechosa = insigniasEvidencia({ hash_verificado_servidor: false, gps_mocked: true, gps_indiciario: true, duplicado: true });
    assert.equal(sospechosa.find((b) => b.id === 'hash')?.tono, 'warn');
    assert.equal(sospechosa.find((b) => b.id === 'gps-mock')?.tono, 'bad');
    assert.equal(sospechosa.find((b) => b.id === 'dup')?.tono, 'bad');
  });
});

describe('KYC, RUT módulo 11, licencia SEC y purga 30 días Ley 21.719', () => {
  it('exige licencia SEC solo en electricidad y gasfiteria', () => {
    assert.equal(requiereLicenciaSec('electricidad'), true);
    assert.equal(requiereLicenciaSec('gasfiteria'), true);
    assert.equal(requiereLicenciaSec('limpieza'), false);
  });

  it('valida RUT módulo 11 y exige número antes de aprobar SEC', () => {
    assert.deepEqual(validarKycProfesional({
      categoriaServicio: 'electricidad',
      rutProfesional: '12.345.678-5',
      rutVerificado: true,
      licenciaSecNumero: 'SEC-998',
      licenciaSecVerificada: true,
    }), []);
    assert.ok(validarKycProfesional({
      categoriaServicio: 'electricidad',
      rutProfesional: '12.345.678-9',
      rutVerificado: true,
      licenciaSecNumero: '',
      licenciaSecVerificada: true,
    }).length >= 2);
  });

  it('emite alertas por falta de RUT, falta de SEC y purga vencida >= 30 días', () => {
    const ahora = Date.parse('2026-12-29T12:00:00.000Z');
    const alertas = alertasKycProfesional({
      categoria_servicio: 'gasfiteria',
      estado_verificacion: 'verificado',
      rut_profesional: null,
      rut_verificado: false,
      licencia_sec_numero: null,
      licencia_sec_verificada: false,
      verificacion_resuelta_en: '2026-11-20T12:00:00.000Z',
      documento_purgado_en: null,
    }, ahora);
    assert.equal(alertas.length, 3);
    assert.ok(alertas.some((a) => /RUT/.test(a.texto)));
    assert.ok(alertas.some((a) => /SEC/.test(a.texto)));
    assert.ok(alertas.some((a) => /Ley 21.719/.test(a.texto)));
  });
});
