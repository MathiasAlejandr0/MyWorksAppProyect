import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { isValidChileanRut, formatChileanRut, normalizeChileanRut } from './rut';

describe('Validador RUT chileno módulo 11', () => {
  it('acepta RUTs válidos con o sin puntos/guión y DV K o 0', () => {
    assert.equal(isValidChileanRut('11.111.111-1'), true);
    assert.equal(isValidChileanRut('111111111'), true);
    assert.equal(isValidChileanRut('76.086.428-5'), true);
    assert.equal(isValidChileanRut('12.345.678-5'), true);
    assert.equal(isValidChileanRut('16.000.004-K'), true);
    assert.equal(isValidChileanRut('16000004k'), true);
  });

  it('rechaza RUTs con dígito verificador incorrecto o formato inválido', () => {
    assert.equal(isValidChileanRut('11.111.111-2'), false);
    assert.equal(isValidChileanRut('12.345.678-9'), false);
    assert.equal(isValidChileanRut('0-0'), false);
    assert.equal(isValidChileanRut('123'), false);
    assert.equal(isValidChileanRut(''), false);
    assert.equal(isValidChileanRut(null), false);
  });

  it('normaliza y formatea correctamente', () => {
    assert.equal(normalizeChileanRut('12.345.678-k'), '12345678K');
    assert.equal(formatChileanRut('123456785'), '12.345.678-5');
  });
});
