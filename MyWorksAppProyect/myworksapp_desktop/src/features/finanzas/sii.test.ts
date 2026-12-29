import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { construirLibroSii, csvLibroSii, desglosarIvaComision, resumirLibroSii } from './sii.ts';

describe('Exportación contable / SII (Chile)', () => {
  it('desglosa IVA 19 % de la comisión de plataforma manteniendo suma exacta', () => {
    const d = desglosarIvaComision(11900);
    assert.equal(d.neta, 10000);
    assert.equal(d.iva, 1900);
    const d2 = desglosarIvaComision(2000);
    assert.equal(d2.neta + d2.iva, 2000);
  });

  it('construye libro SII, resume totales y neutraliza fórmulas CSV', () => {
    const filas = construirLibroSii([
      {
        fechaIso: '2026-12-28T19:00:00.000Z',
        folioOrden: '=CMD|calc',
        idPago: 'p-1',
        tipoPago: 'principal',
        rutProfesional: '12.345.678-5',
        brutoClp: 50000,
        comisionPlataformaClp: 2000,
        netoProfesionalClp: 48000,
        reembolsadoClp: 0,
        estadoTransferencia: 'transferido',
        referencia: '+REF-01',
      },
    ]);
    const res = resumirLibroSii(filas);
    assert.equal(res.cantidad, 1);
    assert.equal(res.brutoClp, 50000);
    assert.equal(res.comisionNetaClp + res.ivaComisionClp, 2000);
    const csv = csvLibroSii(filas);
    assert.equal(csv.charCodeAt(0), 0xfeff);
    assert.ok(csv.includes('"\'=CMD|calc"'));
    assert.ok(csv.includes('"\'+REF-01"'));
    assert.ok(csv.includes('"12.345.678-5"'));
  });
});
