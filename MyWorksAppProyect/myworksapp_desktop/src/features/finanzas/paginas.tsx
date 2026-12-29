import { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { edgeFunctionErrorMessage } from '@myworksapp/shared';
import { useAuth } from '../../context/auth-store';
import { friendlyError } from '../../lib/errors';
import { formatClp, formatDateTime, maskId } from '../../lib/format';
import { totpFresh } from '../../lib/totp';
import { downloadCsv, toCsv } from '../../lib/csv';
import { supabase } from '../../supabaseClient';
import { ConfirmDialog } from '../../ui/ConfirmDialog';
import { Button, EmptyState, ErrorState, SkeletonRows } from '../../ui/kit';
import { useToast } from '../../ui/toast-store';
import { Gate } from '../../ui/acceso';
import { reverify } from '../../lib/reverify';
import { construirLibroSii, csvLibroSii, resumirLibroSii, type RegistroContableSii } from './sii';
import { capturaActiva } from '../premium/captura';
import {
  armarLote,
  corteAnterior,
  ETIQUETA_RUT,
  normalizarEstadoRut,
  proximoCorte,
  totalesSeleccion,
  type EstadoRut,
  type PagoLiquidable,
} from './lotes';
import {
  bpsAPorcentaje,
  parseRecordatorios,
  simularOrdenCambio,
  simularServicio,
  validarPoliticaComercial,
  validarReglaComision,
  type ReglaComisionEditable,
} from './reglas';
import {
  conciliar,
  csvConciliacion,
  ETIQUETA_RESULTADO,
  filtrarConciliacion,
  RESULTADOS_DESCUADRE,
  resumirConciliacion,
  type LiquidacionConciliable,
  type PagoConciliable,
  type ResultadoConciliacion,
} from './conciliacion';
import { accesoFinanzas, puedeVerConciliacion } from './permisos';

interface ReglaRow extends ReglaComisionEditable {
  id: string;
  vigente_desde: string;
  vigente_hasta: string | null;
  version: number;
}

interface PoliticaRow {
  id: number;
  version: string;
  orden_cambio_cliente_pct: number;
  orden_cambio_cliente_minimo_clp: number;
  orden_cambio_profesional_aplica_pct_rubro: boolean;
  traslado_comision_profesional_pct: number;
  traslado_tarifa_km_clp: number;
  traslado_minimo_clp: number;
  traslado_maximo_clp: number;
  traslado_tope_km: number;
  cancel_cliente_libre_horas: number;
  cancel_cliente_tardia_horas: number;
  cancel_cliente_retencion_minima_clp: number;
  escrow_conformidad_auto_horas: number;
  escrow_recordatorios_horas: number[];
  garantia_legal_dias_habiles: number;
  payout_horas_habiles_post_liberacion_min: number;
  payout_exige_rut_titular_igual_verificado: boolean;
  actualizado_en: string;
}

function numero(value: string): number {
  const n = Number(value);
  return Number.isFinite(n) ? n : Number.NaN;
}

function numeroOpcional(value: string): number | null {
  return value.trim() === '' ? null : numero(value);
}

function Errores({ errores }: { errores: string[] }) {
  if (errores.length === 0) return null;
  return (
    <ul role="alert" className="stack">
      {errores.map((e) => <li key={e}>{e}</li>)}
    </ul>
  );
}

function rubroLabel(id: string | null): string {
  return id ?? 'Global (por defecto)';
}

export function ComisionesPoliticaPage() {
  const { profile } = useAuth();
  const acceso = accesoFinanzas(profile?.role ?? '');
  const [tab, setTab] = useState<'reglas' | 'politica'>('reglas');
  return (
    <Gate allow={acceso.ver}>
      <section className="stack">
        <h1>Comisiones y política comercial</h1>
        <p className="muted">
          Reglas por rubro (servicio y orden de cambio) y política comercial vigente. Solo administración puede editar; cada cambio exige motivo, queda en la bitácora y requiere sesión con verificación en dos pasos.
        </p>
        <div className="tabs" role="tablist">
          <button type="button" role="tab" aria-selected={tab === 'reglas'} className={tab === 'reglas' ? 'is-active' : undefined} onClick={() => setTab('reglas')}>Reglas de comisión</button>
          <button type="button" role="tab" aria-selected={tab === 'politica'} className={tab === 'politica' ? 'is-active' : undefined} onClick={() => setTab('politica')}>Política comercial</button>
        </div>
        {tab === 'reglas' ? <ReglasPanel puedeEditar={acceso.editar} /> : <PoliticaPanel puedeEditar={acceso.editar} />}
      </section>
    </Gate>
  );
}

function ReglasPanel({ puedeEditar }: { puedeEditar: boolean }) {
  const toast = useToast();
  const client = useQueryClient();
  const [editando, setEditando] = useState<ReglaRow | null>(null);
  const [borrador, setBorrador] = useState<ReglaComisionEditable | null>(null);
  const [confirmar, setConfirmar] = useState(false);
  const [verHistorial, setVerHistorial] = useState(false);
  const [simRubro, setSimRubro] = useState('limpieza');
  const [simTarifa, setSimTarifa] = useState('45000');
  const [simTraslado, setSimTraslado] = useState('5000');
  const [simOrden, setSimOrden] = useState('20000');
  const [simPrevias, setSimPrevias] = useState('0');

  const reglas = useQuery({
    queryKey: ['reglas-comision'],
    queryFn: async () => {
      const { data, error } = await supabase
        .from('reglas_comision')
        .select('id, id_categoria, tipo_cobro, tasa_profesional_bps, minimo_profesional_clp, tope_profesional_clp, tasa_cliente_bps, minimo_cliente_clp, tope_cliente_clp, traslado_comision_bps, vigente_desde, vigente_hasta, version')
        .order('vigente_desde', { ascending: false });
      if (error) throw error;
      return (data ?? []) as ReglaRow[];
    },
  });
  const categorias = useQuery({
    queryKey: ['categorias-servicio'],
    queryFn: async () => {
      const { data, error } = await supabase.from('categorias_servicio').select('id, nombre, orden').order('orden');
      if (error) throw error;
      return data ?? [];
    },
  });

  const todas = reglas.data ?? [];
  const vigentes = todas.filter((r) => Date.parse(r.vigente_desde) <= (reglas.dataUpdatedAt || Number.MAX_SAFE_INTEGER) && (r.vigente_hasta == null || Date.parse(r.vigente_hasta) > reglas.dataUpdatedAt));
  const orden = new Map((categorias.data ?? []).map((c, i) => [c.id, c.orden ?? i]));
  const nombre = new Map((categorias.data ?? []).map((c) => [c.id, c.nombre]));
  const ordenadas = [...vigentes].sort((a, b) => (a.tipo_cobro === b.tipo_cobro ? 0 : a.tipo_cobro === 'servicio' ? -1 : 1)
    || (orden.get(a.id_categoria ?? '') ?? -1) - (orden.get(b.id_categoria ?? '') ?? -1));
  const rubrosServicio = vigentes.filter((r) => r.tipo_cobro === 'servicio' && r.id_categoria);
  const reglaOrden = vigentes.find((r) => r.tipo_cobro === 'orden_cambio' && r.id_categoria == null) ?? null;

  const errores = borrador ? validarReglaComision(borrador) : [];

  const guardar = useMutation({
    mutationFn: async ({ motivo }: { motivo: string }) => {
      if (!editando || !borrador) throw new Error('Sin regla seleccionada');
      const { error } = await supabase.rpc('consola_versionar_regla_comision', {
        p_id_categoria: editando.id_categoria ?? '',
        p_tipo_cobro: editando.tipo_cobro,
        p_tasa_profesional_bps: borrador.tasa_profesional_bps,
        p_minimo_profesional_clp: borrador.minimo_profesional_clp,
        p_tope_profesional_clp: borrador.tope_profesional_clp as number,
        p_tasa_cliente_bps: borrador.tasa_cliente_bps,
        p_minimo_cliente_clp: borrador.minimo_cliente_clp,
        p_tope_cliente_clp: borrador.tope_cliente_clp as number,
        p_motivo: motivo,
      });
      if (error) throw error;
    },
    onSuccess: async () => {
      toast('Regla versionada. La versión anterior quedó cerrada.');
      setConfirmar(false);
      setEditando(null);
      setBorrador(null);
      await client.invalidateQueries({ queryKey: ['reglas-comision'] });
      await client.invalidateQueries({ queryKey: ['auditoria'] });
    },
    onError: (error) => toast(friendlyError(error, 'No se pudo guardar la regla.')),
  });

  const reglaSim = (() => {
    if (editando && borrador && editando.tipo_cobro === 'servicio' && (editando.id_categoria ?? '') === simRubro) return borrador;
    return vigentes.find((r) => r.tipo_cobro === 'servicio' && r.id_categoria === simRubro)
      ?? vigentes.find((r) => r.tipo_cobro === 'servicio' && r.id_categoria == null)
      ?? null;
  })();
  const ordenSim = editando && borrador && editando.tipo_cobro === 'orden_cambio' ? borrador : reglaOrden;
  const servicio = reglaSim ? simularServicio(reglaSim, numero(simTarifa), numero(simTraslado)) : null;
  const cambio = reglaSim ? simularOrdenCambio(reglaSim, ordenSim, numero(simOrden), numero(simPrevias) || 0, 0) : null;

  if (reglas.isLoading) return <SkeletonRows />;
  if (reglas.isError) return <ErrorState message="No se pudieron cargar las reglas de comisión." onRetry={() => void reglas.refetch()} />;

  return (
    <div className="stack">
      <div className="spread">
        <p className="muted">{rubrosServicio.length} rubros con regla propia · traslado con 0 % de comisión profesional · orden de cambio con mínimo $500 y tope combinado por rubro.</p>
        <Button variant="secondary" onClick={() => setVerHistorial((v) => !v)}>{verHistorial ? 'Ocultar historial' : 'Ver historial de versiones'}</Button>
      </div>
      {ordenadas.length === 0 ? <EmptyState title="No hay reglas de comisión vigentes." /> : (
        <div className="table-wrap panel">
          <table className="data">
            <thead>
              <tr>
                <th>Rubro</th><th>Tipo</th><th>Profesional</th><th>Mín. prof.</th><th>Tope prof.</th>
                <th>Cliente</th><th>Mín. cliente</th><th>Tope cliente</th><th>Traslado</th><th>Versión</th><th>Vigente desde</th><th></th>
              </tr>
            </thead>
            <tbody>
              {ordenadas.map((r) => (
                <tr key={r.id}>
                  <td>{r.id_categoria ? (nombre.get(r.id_categoria) ?? r.id_categoria) : rubroLabel(null)}</td>
                  <td>{r.tipo_cobro === 'servicio' ? 'Servicio' : 'Orden de cambio'}</td>
                  <td className="nums">{bpsAPorcentaje(r.tasa_profesional_bps)}</td>
                  <td className="nums">{formatClp(r.minimo_profesional_clp)}</td>
                  <td className="nums">{r.tope_profesional_clp == null ? 'Sin tope' : formatClp(r.tope_profesional_clp)}</td>
                  <td className="nums">{bpsAPorcentaje(r.tasa_cliente_bps)}</td>
                  <td className="nums">{formatClp(r.minimo_cliente_clp)}</td>
                  <td className="nums">{r.tope_cliente_clp == null ? 'Sin tope' : formatClp(r.tope_cliente_clp)}</td>
                  <td className="nums">{bpsAPorcentaje(r.traslado_comision_bps)}</td>
                  <td className="nums">v{r.version}</td>
                  <td>{formatDateTime(r.vigente_desde)}</td>
                  <td>
                    {puedeEditar ? (
                      <Button variant="secondary" onClick={() => { setEditando(r); setBorrador({ ...r }); }}>Editar</Button>
                    ) : 'Solo lectura'}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {editando && borrador ? (
        <article className="panel stack">
          <h2>Nueva versión: {editando.id_categoria ? (nombre.get(editando.id_categoria) ?? editando.id_categoria) : rubroLabel(null)} · {editando.tipo_cobro === 'servicio' ? 'Servicio' : 'Orden de cambio'}</h2>
          <p className="muted">Se cierra la vigencia de la versión v{editando.version} y se crea la v{editando.version + 1}. Los pagos ya cobrados conservan su snapshot.</p>
          <div className="row">
            {([
              ['tasa_profesional_bps', 'Tasa profesional (bps)'],
              ['minimo_profesional_clp', 'Mínimo profesional (CLP)'],
              ['tope_profesional_clp', 'Tope profesional (CLP, vacío = sin tope)'],
              ['tasa_cliente_bps', 'Tasa cliente (bps)'],
              ['minimo_cliente_clp', 'Mínimo cliente (CLP)'],
              ['tope_cliente_clp', 'Tope cliente (CLP, vacío = sin tope)'],
            ] as const).map(([campo, label]) => (
              <label className="field" key={campo}>
                <span>{label}</span>
                <input
                  inputMode="numeric"
                  value={borrador[campo] == null ? '' : String(borrador[campo])}
                  onChange={(event) => {
                    const v = event.target.value;
                    setBorrador({
                      ...borrador,
                      [campo]: campo.startsWith('tope') ? numeroOpcional(v) : numero(v),
                    });
                  }}
                />
              </label>
            ))}
            <label className="field">
              <span>Traslado (bps)</span>
              <input value="0" readOnly aria-readonly="true" />
            </label>
          </div>
          <Errores errores={errores} />
          <div className="row">
            <Button disabled={errores.length > 0} onClick={() => setConfirmar(true)}>Guardar nueva versión</Button>
            <Button variant="secondary" onClick={() => { setEditando(null); setBorrador(null); }}>Cancelar</Button>
          </div>
        </article>
      ) : null}

      <article className="panel stack">
        <h2>Simulación en vivo</h2>
        <div className="row">
          <label className="field">
            <span>Rubro</span>
            <select value={simRubro} onChange={(event) => setSimRubro(event.target.value)}>
              {rubrosServicio.map((r) => <option key={r.id} value={r.id_categoria ?? ''}>{nombre.get(r.id_categoria ?? '') ?? r.id_categoria}</option>)}
            </select>
          </label>
          <label className="field"><span>Tarifa servicio (CLP)</span><input inputMode="numeric" value={simTarifa} onChange={(e) => setSimTarifa(e.target.value)} /></label>
          <label className="field"><span>Traslado (CLP)</span><input inputMode="numeric" value={simTraslado} onChange={(e) => setSimTraslado(e.target.value)} /></label>
          <label className="field"><span>Orden de cambio, monto base (CLP)</span><input inputMode="numeric" value={simOrden} onChange={(e) => setSimOrden(e.target.value)} /></label>
          <label className="field"><span>Tarifas cliente previas del trabajo (CLP)</span><input inputMode="numeric" value={simPrevias} onChange={(e) => setSimPrevias(e.target.value)} /></label>
        </div>
        {servicio && cambio ? (
          <div className="table-wrap">
            <table className="data">
              <thead><tr><th>Concepto</th><th>Servicio</th><th>Orden de cambio</th></tr></thead>
              <tbody>
                <tr><td>Monto base</td><td className="nums">{formatClp(servicio.tarifaClp)}</td><td className="nums">{formatClp(cambio.montoBaseClp)}</td></tr>
                <tr><td>Traslado (0 % comisión profesional)</td><td className="nums">{formatClp(servicio.trasladoClp)}</td><td>—</td></tr>
                <tr><td>Tarifa cliente</td><td className="nums">{formatClp(servicio.tarifaClienteClp)}</td><td className="nums">{formatClp(cambio.tarifaClienteClp)}</td></tr>
                <tr><td>Total que paga el cliente</td><td className="nums">{formatClp(servicio.totalClienteClp)}</td><td className="nums">{formatClp(cambio.totalClienteClp)}</td></tr>
                <tr><td>Comisión profesional</td><td className="nums">{formatClp(servicio.comisionProfesionalClp)}</td><td className="nums">{formatClp(cambio.comisionProfesionalClp)}</td></tr>
                <tr><td>Neto profesional</td><td className="nums">{formatClp(servicio.netoProfesionalClp)}</td><td className="nums">{formatClp(cambio.netoProfesionalClp)}</td></tr>
              </tbody>
            </table>
          </div>
        ) : <p className="muted">No hay regla vigente para simular.</p>}
        {editando ? <p className="muted">La simulación usa el borrador en edición cuando corresponde al rubro o tipo seleccionado.</p> : null}
      </article>

      {verHistorial ? (
        <div className="table-wrap panel">
          <table className="data">
            <thead><tr><th>Rubro</th><th>Tipo</th><th>Versión</th><th>Desde</th><th>Hasta</th><th>Profesional</th><th>Cliente</th></tr></thead>
            <tbody>
              {todas.map((r) => (
                <tr key={r.id}>
                  <td>{r.id_categoria ? (nombre.get(r.id_categoria) ?? r.id_categoria) : rubroLabel(null)}</td>
                  <td>{r.tipo_cobro === 'servicio' ? 'Servicio' : 'Orden de cambio'}</td>
                  <td className="nums">v{r.version}</td>
                  <td>{formatDateTime(r.vigente_desde)}</td>
                  <td>{r.vigente_hasta ? formatDateTime(r.vigente_hasta) : 'Vigente'}</td>
                  <td className="nums">{bpsAPorcentaje(r.tasa_profesional_bps)}</td>
                  <td className="nums">{bpsAPorcentaje(r.tasa_cliente_bps)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}

      {confirmar && editando && borrador ? (
        <ConfirmDialog
          title="Versionar regla de comisión"
          summary={`Se cerrará la versión v${editando.version} y se creará la v${editando.version + 1}. El cambio queda en la bitácora.`}
          requireTotp={!totpFresh()}
          busy={guardar.isPending}
          onCancel={() => setConfirmar(false)}
          onConfirm={(motivo, code) => {
            void (async () => {
              if (capturaActiva()) { toast('Captura local: no se guardó.'); setConfirmar(false); return; }
              if (!(await reverify(code))) { toast('El código no es válido.'); return; }
              guardar.mutate({ motivo });
            })();
          }}
        />
      ) : null}
    </div>
  );
}

const CAMPOS_POLITICA: { campo: keyof PoliticaRow; label: string; tipo: 'numero' | 'decimal' | 'bool' | 'lista' }[] = [
  { campo: 'orden_cambio_cliente_pct', label: 'Tarifa orden de cambio al cliente (%)', tipo: 'decimal' },
  { campo: 'orden_cambio_cliente_minimo_clp', label: 'Mínimo tarifa orden de cambio (CLP, mínimo $500)', tipo: 'numero' },
  { campo: 'orden_cambio_profesional_aplica_pct_rubro', label: 'Orden de cambio: comisión profesional según % del rubro', tipo: 'bool' },
  { campo: 'traslado_tarifa_km_clp', label: 'Traslado: tarifa por km (CLP)', tipo: 'numero' },
  { campo: 'traslado_minimo_clp', label: 'Traslado mínimo (CLP)', tipo: 'numero' },
  { campo: 'traslado_maximo_clp', label: 'Traslado máximo (CLP)', tipo: 'numero' },
  { campo: 'traslado_tope_km', label: 'Traslado: tope km', tipo: 'numero' },
  { campo: 'cancel_cliente_libre_horas', label: 'Cancelación cliente sin costo (horas antes)', tipo: 'numero' },
  { campo: 'cancel_cliente_tardia_horas', label: 'Cancelación cliente tardía (horas antes)', tipo: 'numero' },
  { campo: 'cancel_cliente_retencion_minima_clp', label: 'Retención mínima por cancelación (CLP)', tipo: 'numero' },
  { campo: 'escrow_conformidad_auto_horas', label: 'Plazo de liberación del pago protegido (horas, 120 = 5 días)', tipo: 'numero' },
  { campo: 'escrow_recordatorios_horas', label: 'Recordatorios (horas, separadas por coma)', tipo: 'lista' },
  { campo: 'garantia_legal_dias_habiles', label: 'Garantía legal (días hábiles)', tipo: 'numero' },
  { campo: 'payout_horas_habiles_post_liberacion_min', label: 'Horas hábiles mínimas para liquidar tras liberar', tipo: 'numero' },
  { campo: 'payout_exige_rut_titular_igual_verificado', label: 'Liquidar solo si el RUT del titular coincide con el RUT verificado', tipo: 'bool' },
];

function PoliticaPanel({ puedeEditar }: { puedeEditar: boolean }) {
  const toast = useToast();
  const client = useQueryClient();
  const [draft, setDraft] = useState<Record<string, string> | null>(null);
  const [confirmar, setConfirmar] = useState(false);
  const politica = useQuery({
    queryKey: ['politica-comercial'],
    queryFn: async () => {
      const { data, error } = await supabase.from('politica_comercial').select('*').eq('id', 1).maybeSingle();
      if (error) throw error;
      return data as PoliticaRow | null;
    },
  });
  const p = politica.data;

  const valores = useMemo(() => {
    if (!p) return null;
    const base: Record<string, string> = {};
    for (const c of CAMPOS_POLITICA) {
      const v = p[c.campo];
      base[c.campo] = Array.isArray(v) ? v.join(', ') : String(v);
    }
    return { ...base, ...(draft ?? {}) };
  }, [p, draft]);

  const cambios = useMemo(() => {
    if (!p || !valores) return {} as Record<string, unknown>;
    const out: Record<string, unknown> = {};
    for (const c of CAMPOS_POLITICA) {
      const v = valores[c.campo] ?? '';
      if (c.tipo === 'lista') {
        const lista = parseRecordatorios(v);
        if (JSON.stringify(lista) !== JSON.stringify(p.escrow_recordatorios_horas)) out[c.campo] = lista;
      } else if (c.tipo === 'bool') {
        if ((v === 'true') !== Boolean(p[c.campo])) out[c.campo] = v === 'true';
      } else if (numero(v) !== Number(p[c.campo])) {
        out[c.campo] = numero(v);
      }
    }
    return out;
  }, [p, valores]);

  const errores = p && valores ? validarPoliticaComercial({
    orden_cambio_cliente_pct: numero(valores.orden_cambio_cliente_pct ?? ''),
    orden_cambio_cliente_minimo_clp: numero(valores.orden_cambio_cliente_minimo_clp ?? ''),
    traslado_comision_profesional_pct: Number(p.traslado_comision_profesional_pct),
    cancel_cliente_libre_horas: numero(valores.cancel_cliente_libre_horas ?? ''),
    cancel_cliente_tardia_horas: numero(valores.cancel_cliente_tardia_horas ?? ''),
    escrow_conformidad_auto_horas: numero(valores.escrow_conformidad_auto_horas ?? ''),
    escrow_recordatorios_horas: parseRecordatorios(valores.escrow_recordatorios_horas ?? ''),
    garantia_legal_dias_habiles: numero(valores.garantia_legal_dias_habiles ?? ''),
    payout_exige_rut_titular_igual_verificado: valores.payout_exige_rut_titular_igual_verificado === 'true',
  }) : [];

  const guardar = useMutation({
    mutationFn: async (motivo: string) => {
      const { error } = await supabase.rpc('consola_actualizar_politica_comercial', { p_cambios: cambios as never, p_motivo: motivo });
      if (error) throw error;
    },
    onSuccess: async () => {
      toast('Política comercial actualizada.');
      setConfirmar(false);
      setDraft(null);
      await client.invalidateQueries({ queryKey: ['politica-comercial'] });
      await client.invalidateQueries({ queryKey: ['auditoria'] });
    },
    onError: (error) => toast(friendlyError(error, 'No se pudo guardar la política.')),
  });

  if (politica.isLoading) return <SkeletonRows />;
  if (politica.isError) return <ErrorState message="No se pudo cargar la política comercial." onRetry={() => void politica.refetch()} />;
  if (!p || !valores) return <EmptyState title="No hay política comercial registrada." />;

  const nCambios = Object.keys(cambios).length;
  return (
    <div className="stack">
      <div className="kpi-grid">
        <article className="panel kpi"><span>Plazo de liberación</span><strong className="nums">{p.escrow_conformidad_auto_horas} h</strong><small>5 días corridos</small></article>
        <article className="panel kpi"><span>Recordatorios</span><strong className="nums">{p.escrow_recordatorios_horas.join(' / ')} h</strong></article>
        <article className="panel kpi"><span>Garantía legal</span><strong className="nums">{p.garantia_legal_dias_habiles} días hábiles</strong></article>
        <article className="panel kpi"><span>Purga de documentos KYC</span><strong className="nums">30 días</strong><small>Ley 21.719</small></article>
        <article className="panel kpi"><span>Traslado</span><strong className="nums">{Number(p.traslado_comision_profesional_pct)} % comisión</strong></article>
      </div>
      <p className="muted">Versión {p.version} · actualizada {formatDateTime(p.actualizado_en)}. La purga KYC a 30 días es un mínimo legal y no se edita aquí.</p>
      <article className="panel stack">
        {CAMPOS_POLITICA.map((c) => (
          <label className="field" key={c.campo}>
            <span>{c.label}</span>
            {c.tipo === 'bool' ? (
              <select disabled={!puedeEditar} value={valores[c.campo]} onChange={(e) => setDraft({ ...(draft ?? {}), [c.campo]: e.target.value })}>
                <option value="true">Sí</option>
                <option value="false">No</option>
              </select>
            ) : (
              <input
                disabled={!puedeEditar}
                inputMode={c.tipo === 'lista' ? 'text' : 'numeric'}
                value={valores[c.campo] ?? ''}
                onChange={(e) => setDraft({ ...(draft ?? {}), [c.campo]: e.target.value })}
              />
            )}
          </label>
        ))}
        <Errores errores={draft ? errores : []} />
        {puedeEditar ? (
          <div className="row">
            <Button disabled={nCambios === 0 || errores.length > 0} onClick={() => setConfirmar(true)}>Guardar {nCambios > 0 ? `(${nCambios} cambios)` : ''}</Button>
            <Button variant="secondary" disabled={!draft} onClick={() => setDraft(null)}>Descartar</Button>
          </div>
        ) : <p className="muted">Solo lectura para tu rol.</p>}
      </article>
      {confirmar ? (
        <ConfirmDialog
          title="Actualizar política comercial"
          summary={`Se aplicarán ${nCambios} cambios: ${Object.keys(cambios).join(', ')}. Queda registrado en la bitácora.`}
          requireTotp={!totpFresh()}
          busy={guardar.isPending}
          onCancel={() => setConfirmar(false)}
          onConfirm={(motivo, code) => {
            void (async () => {
              if (capturaActiva()) { toast('Captura local: no se guardó.'); setConfirmar(false); return; }
              if (!(await reverify(code))) { toast('El código no es válido.'); return; }
              guardar.mutate(motivo);
            })();
          }}
        />
      ) : null}
    </div>
  );
}

interface ResultadoLote { idPago: string; ok: boolean; mensaje: string }

export function LotesLiquidacionPanel() {
  const { profile } = useAuth();
  const acceso = accesoFinanzas(profile?.role ?? '');
  const toast = useToast();
  const client = useQueryClient();
  const [seleccion, setSeleccion] = useState<Set<string>>(new Set());
  const [confirmar, setConfirmar] = useState(false);
  const [resultados, setResultados] = useState<ResultadoLote[]>([]);
  const [ejecutando, setEjecutando] = useState(false);
  const [montadoEn] = useState(() => Date.now());

  const query = useQuery({
    queryKey: ['lote-liquidacion'],
    queryFn: async () => {
      const held = await supabase
        .from('cobros_profesional')
        .select('id_pago, id_trabajador, estado_pago, bruto_clp, comision_clp, neto_clp, liberado_en, creado_en')
        .in('estado_pago', ['retenido', 'autorizado'])
        .limit(1000);
      if (held.error) throw held.error;
      const ids = [...new Set((held.data ?? []).map((r) => r.id_trabajador).filter((x): x is string => Boolean(x)))];
      const accounts = ids.length
        ? await supabase.from('cuentas_bancarias').select('id_usuario').in('id_usuario', ids)
        : { data: [], error: null };
      if (accounts.error) throw accounts.error;
      const conCuenta = new Set((accounts.data ?? []).map((a) => a.id_usuario));
      const estados = new Map<string, EstadoRut>();
      if (ids.length) {
        const { data, error } = await supabase.rpc('consola_estado_rut_liquidacion', { p_ids: ids });
        if (error) throw error;
        for (const row of data ?? []) estados.set(row.id_trabajador, normalizarEstadoRut(row.estado_rut));
      }
      return (held.data ?? []).map((r): PagoLiquidable => ({
        idPago: String(r.id_pago),
        idTrabajador: r.id_trabajador,
        estadoPago: String(r.estado_pago),
        brutoClp: Math.round(r.bruto_clp ?? 0),
        comisionClp: Math.round(r.comision_clp ?? 0),
        netoClp: Math.round(r.neto_clp ?? 0),
        disponibleDesde: r.liberado_en ?? r.creado_en,
        tieneCuenta: r.id_trabajador ? conCuenta.has(r.id_trabajador) : false,
        estadoRut: r.id_trabajador ? (estados.get(r.id_trabajador) ?? 'desconocido') : 'sin_profesional',
      }));
    },
  });

  const ahora = useMemo(() => new Date(query.dataUpdatedAt || montadoEn), [query.dataUpdatedAt, montadoEn]);
  const lote = armarLote(query.data ?? [], ahora);
  const anterior = corteAnterior(ahora);
  const totales = totalesSeleccion(lote.items, seleccion);

  async function ejecutar(motivo: string) {
    setEjecutando(true);
    const salida: ResultadoLote[] = [];
    for (const item of lote.elegibles.filter((i) => seleccion.has(i.idPago))) {
      if (capturaActiva()) { salida.push({ idPago: item.idPago, ok: false, mensaje: 'Captura local: no se envió dinero.' }); continue; }
      const { error } = await supabase.functions.invoke('webpay-release', {
        body: {
          paymentId: item.idPago,
          confirmExternal: true,
          transferRef: `LOTE-${motivo}`.slice(0, 40),
          motivo: `Lote ${lote.corte.etiqueta}: ${motivo}`.slice(0, 500),
          provider: 'manual',
        },
      });
      salida.push({
        idPago: item.idPago,
        ok: !error,
        mensaje: error ? await edgeFunctionErrorMessage(error, 'No se pudo liquidar.') : 'Liquidado',
      });
    }
    setResultados(salida);
    setEjecutando(false);
    setConfirmar(false);
    setSeleccion(new Set());
    toast(`Lote procesado: ${salida.filter((s) => s.ok).length} liquidados, ${salida.filter((s) => !s.ok).length} rechazados.`);
    await client.invalidateQueries({ queryKey: ['lote-liquidacion'] });
    await client.invalidateQueries({ queryKey: ['por-liquidar'] });
    await client.invalidateQueries({ queryKey: ['auditoria'] });
  }

  function exportar() {
    const csv = toCsv(
      ['Pago', 'Profesional', 'Bruto', 'Comisión', 'Neto', 'Estado RUT', 'Elegible', 'Motivo bloqueo', 'Arrastrado'],
      lote.items.map((i) => [i.idPago, i.idTrabajador, i.brutoClp, i.comisionClp, i.netoClp, ETIQUETA_RUT[i.estadoRut], i.elegible ? 'sí' : 'no', i.motivoBloqueo ?? '', i.arrastrado ? 'sí' : 'no']),
    );
    downloadCsv(`lote-liquidacion-${lote.corte.dia}.csv`, csv);
  }

  return (
    <article className="panel stack">
      <div className="spread">
        <div>
          <h2>Lote de liquidación · {lote.corte.etiqueta}</h2>
          <p className="muted">Cortes martes y viernes a las 16:00, hora de Chile. Corte anterior: {anterior.etiqueta}. Próximo corte: {proximoCorte(ahora).etiqueta}.</p>
        </div>
        <Button variant="secondary" onClick={exportar} disabled={lote.items.length === 0}>Exportar lote CSV</Button>
      </div>
      {query.isLoading ? <SkeletonRows /> : null}
      {query.isError ? <ErrorState message="No se pudo armar el lote." onRetry={() => void query.refetch()} /> : null}
      <div className="kpi-grid">
        <article className="panel kpi"><span>Elegibles</span><strong className="nums">{lote.elegibles.length}</strong></article>
        <article className="panel kpi"><span>Bloqueados</span><strong className="nums">{lote.bloqueados.length}</strong></article>
        <article className="panel kpi"><span>Bruto elegible</span><strong className="nums">{formatClp(lote.totales.brutoClp)}</strong></article>
        <article className="panel kpi"><span>Comisión</span><strong className="nums">{formatClp(lote.totales.comisionClp)}</strong></article>
        <article className="panel kpi"><span>Neto a transferir</span><strong className="nums">{formatClp(lote.totales.netoClp)}</strong></article>
      </div>
      {lote.items.length === 0 && !query.isLoading ? <EmptyState title="No hay pagos retenidos para este lote." /> : null}
      {lote.items.length > 0 ? (
        <div className="table-wrap">
          <table className="data">
            <thead>
              <tr>
                <th>
                  <input
                    type="checkbox"
                    aria-label="Seleccionar todos los elegibles"
                    checked={lote.elegibles.length > 0 && lote.elegibles.every((i) => seleccion.has(i.idPago))}
                    onChange={(e) => setSeleccion(e.target.checked ? new Set(lote.elegibles.map((i) => i.idPago)) : new Set())}
                  />
                </th>
                <th>Pago</th><th>Bruto</th><th>Comisión</th><th>Neto</th><th>RUT titular</th><th>Estado</th>
              </tr>
            </thead>
            <tbody>
              {lote.items.map((i) => (
                <tr key={i.idPago}>
                  <td>
                    <input
                      type="checkbox"
                      aria-label={`Seleccionar pago ${maskId(i.idPago)}`}
                      disabled={!i.elegible || !acceso.editar}
                      checked={seleccion.has(i.idPago)}
                      onChange={(e) => {
                        const next = new Set(seleccion);
                        if (e.target.checked) next.add(i.idPago); else next.delete(i.idPago);
                        setSeleccion(next);
                      }}
                    />
                  </td>
                  <td>{maskId(i.idPago)}{i.arrastrado ? <span className="muted"> · de un corte anterior</span> : null}</td>
                  <td className="nums">{formatClp(i.brutoClp)}</td>
                  <td className="nums">{formatClp(i.comisionClp)}</td>
                  <td className="nums">{formatClp(i.netoClp)}</td>
                  <td>{i.estadoRut === 'coincide' ? 'Coincide' : 'No coincide'}</td>
                  <td>{i.elegible ? 'Elegible' : i.motivoBloqueo}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
      {acceso.editar ? (
        <div className="spread">
          <p className="nums">Seleccionados: {totales.cantidad} · bruto {formatClp(totales.brutoClp)} · comisión {formatClp(totales.comisionClp)} · neto {formatClp(totales.netoClp)}</p>
          <Button disabled={totales.cantidad === 0 || ejecutando} onClick={() => setConfirmar(true)}>Ejecutar lote seleccionado</Button>
        </div>
      ) : null}
      {resultados.length > 0 ? (
        <ul className="stack">
          {resultados.map((r) => <li key={r.idPago}>{maskId(r.idPago)}: {r.mensaje}</li>)}
        </ul>
      ) : null}
      {confirmar ? (
        <ConfirmDialog
          title="Ejecutar lote de liquidación"
          summary={`Se liquidarán ${totales.cantidad} pagos por un neto de ${formatClp(totales.netoClp)}. Confirma solo si las transferencias ya se hicieron. Cada pago se registra en la bitácora y el servidor vuelve a validar el RUT.`}
          irreversible
          confirmPhrase="LIQUIDAR LOTE"
          requireTotp={!totpFresh()}
          busy={ejecutando}
          onCancel={() => setConfirmar(false)}
          onConfirm={(motivo, code) => {
            void (async () => {
              if (!(await reverify(code))) { toast('El código no es válido.'); return; }
              await ejecutar(motivo);
            })();
          }}
        />
      ) : null}
    </article>
  );
}

export function ConciliacionTransbankPage() {
  const { profile } = useAuth();
  const [desde, setDesde] = useState('');
  const [hasta, setHasta] = useState('');
  const [estado, setEstado] = useState('');
  const [resultado, setResultado] = useState<ResultadoConciliacion | 'descuadres' | ''>('');
  const query = useQuery({
    queryKey: ['conciliacion'],
    queryFn: async () => {
      const pagos = await supabase
        .from('pagos')
        .select('id, id_trabajo, tipo_pago, estado, monto, buy_order, token_tbk, creado_en, comision_clp, neto_profesional_clp, monto_reembolsado_clp')
        .order('creado_en', { ascending: false })
        .limit(5000);
      if (pagos.error) throw pagos.error;
      const liqs = await supabase
        .from('liquidaciones')
        .select('id, id_pago, monto_clp, bruto_clp, comision_clp, neto_clp, estado_transferencia, referencia_transferencia, creado_en')
        .order('creado_en', { ascending: false })
        .limit(5000);
      if (liqs.error) throw liqs.error;
      return conciliar((pagos.data ?? []) as PagoConciliable[], (liqs.data ?? []) as LiquidacionConciliable[]);
    },
  });
  const filas = filtrarConciliacion(query.data ?? [], { desde, hasta, estadoPago: estado, resultado });
  const resumen = resumirConciliacion(filas);
  const estados = [...new Set((query.data ?? []).map((f) => f.estadoPago).filter((x): x is string => Boolean(x)))].sort();

  return (
    <Gate allow={puedeVerConciliacion(profile?.role ?? '')}>
      <section className="stack">
        <div className="spread">
          <div>
            <h1>Conciliación Transbank</h1>
            <p className="muted">Cruza los pagos (orden de compra, token Webpay, monto y estado) con las liquidaciones. Consultar no cobra ni libera dinero.</p>
          </div>
          <Button variant="secondary" disabled={filas.length === 0} onClick={() => downloadCsv('conciliacion-transbank.csv', csvConciliacion(filas))}>Exportar CSV</Button>
        </div>
        <div className="row">
          <label className="field"><span>Desde</span><input type="date" value={desde} onChange={(e) => setDesde(e.target.value)} /></label>
          <label className="field"><span>Hasta</span><input type="date" value={hasta} onChange={(e) => setHasta(e.target.value)} /></label>
          <label className="field">
            <span>Estado del pago</span>
            <select value={estado} onChange={(e) => setEstado(e.target.value)}>
              <option value="">Todos</option>
              {estados.map((e) => <option key={e} value={e}>{e}</option>)}
            </select>
          </label>
          <label className="field">
            <span>Resultado</span>
            <select value={resultado} onChange={(e) => setResultado(e.target.value as ResultadoConciliacion | 'descuadres' | '')}>
              <option value="">Todos</option>
              <option value="descuadres">Solo descuadres</option>
              {(Object.keys(ETIQUETA_RESULTADO) as ResultadoConciliacion[]).map((k) => <option key={k} value={k}>{ETIQUETA_RESULTADO[k]}</option>)}
            </select>
          </label>
        </div>
        {query.isLoading ? <SkeletonRows /> : null}
        {query.isError ? <ErrorState message="No se pudo cargar la conciliación." onRetry={() => void query.refetch()} /> : null}
        <div className="kpi-grid">
          <article className="panel kpi"><span>Filas</span><strong className="nums">{resumen.total}</strong></article>
          <article className="panel kpi"><span>Conciliados</span><strong className="nums">{resumen.conciliados}</strong></article>
          <article className="panel kpi"><span>Descuadres</span><strong className="nums">{resumen.descuadres}</strong></article>
          <article className="panel kpi"><span>Pendientes de liquidar</span><strong className="nums">{resumen.pendientes}</strong></article>
          <article className="panel kpi"><span>Monto pagos</span><strong className="nums">{formatClp(resumen.montoPagosClp)}</strong></article>
          <article className="panel kpi"><span>Neto liquidado</span><strong className="nums">{formatClp(resumen.netoLiquidadoClp)}</strong></article>
        </div>
        {filas.length === 0 && !query.isLoading ? <EmptyState title="No hay movimientos con esos filtros." /> : null}
        {filas.length > 0 ? (
          <div className="table-wrap panel">
            <table className="data">
              <thead>
                <tr>
                  <th>Fecha</th><th>Pago</th><th>Orden de compra</th><th>Estado pago</th><th>Monto pago</th>
                  <th>Bruto liq.</th><th>Comisión</th><th>Neto liq.</th><th>Transferencia</th><th>Resultado</th>
                </tr>
              </thead>
              <tbody>
                {filas.slice(0, 500).map((f) => (
                  <tr key={f.id}>
                    <td>{formatDateTime(f.fecha)}</td>
                    <td>{maskId(f.idPago)}</td>
                    <td>{f.buyOrder ?? '—'}</td>
                    <td>{f.estadoPago ?? '—'}</td>
                    <td className="nums">{formatClp(f.montoPagoClp)}</td>
                    <td className="nums">{formatClp(f.brutoLiquidacionClp)}</td>
                    <td className="nums">{formatClp(f.comisionClp)}</td>
                    <td className="nums">{formatClp(f.netoLiquidacionClp)}</td>
                    <td>{f.estadoTransferencia ?? '—'}</td>
                    <td>
                      <span className={RESULTADOS_DESCUADRE.includes(f.resultado) ? 'badge badge-bad' : 'badge'}>{ETIQUETA_RESULTADO[f.resultado]}</span>
                      {f.detalle ? <p className="muted">{f.detalle}</p> : null}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : null}
      </section>
    </Gate>
  );
}

export function ExportacionSiiPanel() {
  const [desde, setDesde] = useState('');
  const [hasta, setHasta] = useState('');
  const query = useQuery({
    queryKey: ['libro-sii'],
    queryFn: async () => {
      const { data: pagos, error: pErr } = await supabase
        .from('pagos')
        .select('id, id_trabajo, tipo_pago, estado, monto, buy_order, creado_en, comision_clp, neto_profesional_clp, monto_reembolsado_clp')
        .in('estado', ['liberado', 'reembolsado', 'reembolso_parcial'])
        .order('creado_en', { ascending: false })
        .limit(3000);
      if (pErr) throw pErr;
      const lista = pagos ?? [];
      const pagoIds = lista.map((p) => p.id);
      const liqMap = new Map<string, { id_trabajador: string | null; bruto_clp: number | null; comision_clp: number | null; neto_clp: number | null; estado_transferencia: string; referencia_transferencia: string; creado_en: string }>();
      if (pagoIds.length) {
        const { data: liqs } = await supabase
          .from('liquidaciones')
          .select('id_pago, id_trabajador, bruto_clp, comision_clp, neto_clp, estado_transferencia, referencia_transferencia, creado_en')
          .in('id_pago', pagoIds);
        for (const l of liqs ?? []) liqMap.set(l.id_pago, l);
      }
      const workerIds = [...new Set([...liqMap.values()].map((l) => l.id_trabajador).filter((x): x is string => Boolean(x)))];
      const rutMap = new Map<string, string | null>();
      if (workerIds.length) {
        const { data: workers } = await supabase
          .from('trabajadores')
          .select('id_usuario, rut_profesional')
          .in('id_usuario', workerIds);
        for (const w of workers ?? []) rutMap.set(w.id_usuario, w.rut_profesional);
      }
      const registros: RegistroContableSii[] = lista.map((p) => {
        const l = liqMap.get(p.id);
        const bruto = Math.round(l?.bruto_clp ?? p.monto ?? 0);
        const comision = Math.round(l?.comision_clp ?? p.comision_clp ?? 0);
        const neto = Math.round(l?.neto_clp ?? p.neto_profesional_clp ?? Math.max(0, bruto - comision));
        return {
          fechaIso: l?.creado_en ?? p.creado_en,
          folioOrden: p.buy_order ?? p.id,
          idPago: p.id,
          tipoPago: p.tipo_pago,
          rutProfesional: l?.id_trabajador ? (rutMap.get(l.id_trabajador) ?? null) : null,
          brutoClp: bruto,
          comisionPlataformaClp: comision,
          netoProfesionalClp: neto,
          reembolsadoClp: Math.round(p.monto_reembolsado_clp ?? 0),
          estadoTransferencia: l?.estado_transferencia ?? p.estado,
          referencia: l?.referencia_transferencia ?? '',
        };
      });
      return construirLibroSii(registros);
    },
  });

  const desdeMs = desde ? Date.parse(`${desde}T00:00:00-03:00`) : Number.NaN;
  const hastaMs = hasta ? Date.parse(`${hasta}T23:59:59-03:00`) : Number.NaN;
  const filas = (query.data ?? []).filter((f) => {
    const t = Date.parse(f.fechaIso);
    if (Number.isFinite(desdeMs) && t < desdeMs) return false;
    if (Number.isFinite(hastaMs) && t > hastaMs) return false;
    return true;
  });
  const resumen = resumirLibroSii(filas);

  return (
    <article className="panel stack">
      <div className="spread">
        <div>
          <h2>Exportación contable / SII</h2>
          <p className="muted">Libro de comisiones y liquidaciones con RUT verificado, fecha CLT, IVA 19 % y protección contra inyección de fórmulas CSV.</p>
        </div>
        <Button variant="secondary" disabled={filas.length === 0} onClick={() => downloadCsv('libro-contable-sii.csv', csvLibroSii(filas))}>
          Exportar libro SII (CSV)
        </Button>
      </div>
      <div className="row">
        <label className="field"><span>Desde</span><input type="date" value={desde} onChange={(e) => setDesde(e.target.value)} /></label>
        <label className="field"><span>Hasta</span><input type="date" value={hasta} onChange={(e) => setHasta(e.target.value)} /></label>
      </div>
      {query.isLoading ? <SkeletonRows /> : null}
      {query.isError ? <ErrorState message="No se pudo construir el libro contable SII." onRetry={() => void query.refetch()} /> : null}
      <div className="kpi-grid">
        <article className="panel kpi"><span>Movimientos</span><strong className="nums">{resumen.cantidad}</strong></article>
        <article className="panel kpi"><span>Bruto período</span><strong className="nums">{formatClp(resumen.brutoClp)}</strong></article>
        <article className="panel kpi"><span>Comisión neta</span><strong className="nums">{formatClp(resumen.comisionNetaClp)}</strong></article>
        <article className="panel kpi"><span>IVA 19 %</span><strong className="nums">{formatClp(resumen.ivaComisionClp)}</strong></article>
        <article className="panel kpi"><span>Neto profesionales</span><strong className="nums">{formatClp(resumen.netoProfesionalClp)}</strong></article>
      </div>
    </article>
  );
}
