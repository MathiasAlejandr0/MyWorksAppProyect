import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { calculateChangeOrderBreakdown, formatChileanRut } from '@myworksapp/shared';
import { consolePermissions } from '../../authAccess';
import { useAuth } from '../../context/auth-store';
import { friendlyError } from '../../lib/errors';
import { formatClp, formatDateTime, maskId, maskRut } from '../../lib/format';
import { totpFresh } from '../../lib/totp';
import { supabase } from '../../supabaseClient';
import { Gate } from '../../ui/acceso';
import { reverify } from '../../lib/reverify';
import { ConfirmDialog } from '../../ui/ConfirmDialog';
import { Badge, Button, CopyId, EmptyState, ErrorState, SkeletonRows } from '../../ui/kit';
import { useToast } from '../../ui/toast-store';
import { capturaActiva } from '../premium/captura';
import { alertasKycProfesional, requiereLicenciaSec, validarKycProfesional } from './kyc';

interface RubroRow {
  id: string;
  nombre: string;
  profesion: string | null;
  orden: number;
  activa: boolean;
}

export function RubrosPanel() {
  const toast = useToast();
  const client = useQueryClient();
  const [editando, setEditando] = useState<RubroRow | null>(null);
  const [confirmar, setConfirmar] = useState(false);

  const query = useQuery({
    queryKey: ['categorias-servicio-gestion'],
    queryFn: async () => {
      const { data, error } = await supabase
        .from('categorias_servicio')
        .select('id, nombre, profesion, orden, activa')
        .order('orden', { ascending: true });
      if (error) throw error;
      return (data ?? []) as RubroRow[];
    },
  });

  const guardar = useMutation({
    mutationFn: async (motivo: string) => {
      if (!editando) throw new Error('Sin rubro seleccionado');
      const { error } = await supabase.rpc('consola_gestionar_rubro', {
        p_id: editando.id,
        p_nombre: editando.nombre,
        p_profesion: editando.profesion ?? '',
        p_orden: editando.orden,
        p_activa: editando.activa,
        p_motivo: motivo,
      });
      if (error) throw error;
    },
    onSuccess: async () => {
      toast('Rubro actualizado.');
      setConfirmar(false);
      setEditando(null);
      await client.invalidateQueries({ queryKey: ['categorias-servicio-gestion'] });
      await client.invalidateQueries({ queryKey: ['categorias-servicio'] });
      await client.invalidateQueries({ queryKey: ['auditoria'] });
    },
    onError: (err) => toast(friendlyError(err, 'No se pudo actualizar el rubro.')),
  });

  return (
    <article className="panel stack">
      <h2>12 rubros oficiales (categorias_servicio)</h2>
      <p className="muted">Catálogo canónico nacional usado por clientes, profesionales, comisiones y motor legal.</p>
      {query.isLoading ? <SkeletonRows /> : null}
      {query.isError ? <ErrorState message="No se pudieron cargar los rubros." onRetry={() => void query.refetch()} /> : null}
      {(query.data ?? []).length > 0 ? (
        <div className="table-wrap">
          <table className="data">
            <thead>
              <tr><th>Orden</th><th>Slug</th><th>Nombre</th><th>Profesión</th><th>Activo</th><th></th></tr>
            </thead>
            <tbody>
              {(query.data ?? []).map((r) => (
                <tr key={r.id}>
                  <td className="nums">{r.orden}</td>
                  <td>{r.id}</td>
                  <td>{r.nombre}</td>
                  <td>{r.profesion ?? '—'}</td>
                  <td>{r.activa ? 'Sí' : 'No'}</td>
                  <td><Button variant="secondary" onClick={() => setEditando({ ...r })}>Editar</Button></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
      {editando ? (
        <div className="panel stack">
          <h3>Editar rubro: {editando.id}</h3>
          <div className="row">
            <label className="field">
              <span>Nombre</span>
              <input value={editando.nombre} onChange={(e) => setEditando({ ...editando, nombre: e.target.value })} />
            </label>
            <label className="field">
              <span>Profesión</span>
              <input value={editando.profesion ?? ''} onChange={(e) => setEditando({ ...editando, profesion: e.target.value })} />
            </label>
            <label className="field">
              <span>Orden</span>
              <input inputMode="numeric" value={String(editando.orden)} onChange={(e) => setEditando({ ...editando, orden: Number(e.target.value) || 0 })} />
            </label>
            <label className="field">
              <span>Activo</span>
              <select value={editando.activa ? 'true' : 'false'} onChange={(e) => setEditando({ ...editando, activa: e.target.value === 'true' })}>
                <option value="true">Sí</option>
                <option value="false">No</option>
              </select>
            </label>
          </div>
          <div className="row">
            <Button disabled={editando.nombre.trim().length < 2} onClick={() => setConfirmar(true)}>Guardar cambios</Button>
            <Button variant="secondary" onClick={() => setEditando(null)}>Cancelar</Button>
          </div>
        </div>
      ) : null}
      {confirmar && editando ? (
        <ConfirmDialog
          title={`Actualizar rubro ${editando.id}`}
          summary="El cambio se aplica al catálogo nacional y queda registrado en la bitácora."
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
    </article>
  );
}

interface OrdenCambioVista {
  id: string;
  id_trabajo: string;
  id_trabajador: string;
  tipo: string;
  titulo: string;
  descripcion: string;
  monto_clp: number;
  estado: string;
  creado_en: string;
  id_pago: string | null;
  tarifaClienteClp: number;
  comisionProfesionalClp: number;
  netoProfesionalClp: number;
  estadoPago: string | null;
}

async function cargarOrdenesCambio(idTrabajo?: string): Promise<OrdenCambioVista[]> {
  let req = supabase
    .from('ordenes_cambio')
    .select('id, id_trabajo, id_trabajador, tipo, titulo, descripcion, monto_clp, estado, creado_en, id_pago')
    .order('creado_en', { ascending: false })
    .limit(idTrabajo ? 100 : 300);
  if (idTrabajo) req = req.eq('id_trabajo', idTrabajo);
  const { data: ordenes, error } = await req;
  if (error) throw error;
  const lista = ordenes ?? [];
  const pagoIds = [...new Set(lista.map((o) => o.id_pago).filter((x): x is string => Boolean(x)))];
  const pagosMap = new Map<string, { estado: string; comision_cliente_clp: number | null; comision_clp: number | null; neto_profesional_clp: number | null; id_categoria: string | null }>();
  if (pagoIds.length) {
    const { data: pagos } = await supabase
      .from('pagos')
      .select('id, estado, comision_cliente_clp, comision_clp, neto_profesional_clp, id_categoria')
      .in('id', pagoIds);
    for (const p of pagos ?? []) pagosMap.set(p.id, p);
  }
  return lista.map((o) => {
    const pago = o.id_pago ? pagosMap.get(o.id_pago) : undefined;
    const est = calculateChangeOrderBreakdown(pago?.id_categoria ?? null, o.monto_clp, 0, 0);
    return {
      ...o,
      tarifaClienteClp: pago?.comision_cliente_clp ?? est.clientFeeClp,
      comisionProfesionalClp: pago?.comision_clp ?? est.workerCommissionClp,
      netoProfesionalClp: pago?.neto_profesional_clp ?? est.workerNetClp,
      estadoPago: pago?.estado ?? null,
    };
  });
}

export function OrdenesCambioPedidoSection({ idTrabajo }: { idTrabajo: string }) {
  const query = useQuery({
    queryKey: ['ordenes-cambio', idTrabajo],
    queryFn: () => cargarOrdenesCambio(idTrabajo),
  });
  return (
    <div className="stack">
      <h3>Órdenes de cambio</h3>
      {query.isLoading ? <SkeletonRows /> : null}
      {query.isError ? <p className="muted">No se pudieron cargar las órdenes de cambio.</p> : null}
      {!query.isLoading && (query.data ?? []).length === 0 ? <p className="muted">Sin órdenes de cambio registradas en este pedido.</p> : null}
      {(query.data ?? []).length > 0 ? (
        <div className="table-wrap">
          <table className="data">
            <thead>
              <tr><th>Título</th><th>Tipo</th><th>Base</th><th>Tarifa cliente</th><th>Comisión prof.</th><th>Neto prof.</th><th>Estado</th><th>Pago</th></tr>
            </thead>
            <tbody>
              {(query.data ?? []).map((o) => (
                <tr key={o.id}>
                  <td>{o.titulo}</td>
                  <td>{o.tipo}</td>
                  <td className="nums">{formatClp(o.monto_clp)}</td>
                  <td className="nums">{formatClp(o.tarifaClienteClp)}</td>
                  <td className="nums">{formatClp(o.comisionProfesionalClp)}</td>
                  <td className="nums">{formatClp(o.netoProfesionalClp)}</td>
                  <td><Badge value={o.estado} /></td>
                  <td>{o.estadoPago ? <Badge value={o.estadoPago} /> : '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
    </div>
  );
}

export function OrdenesCambioPage() {
  const { profile } = useAuth();
  const permissions = consolePermissions(profile?.role ?? '');
  const [filtroEstado, setFiltroEstado] = useState('');
  const query = useQuery({
    queryKey: ['ordenes-cambio-todas'],
    queryFn: () => cargarOrdenesCambio(),
  });
  const filas = (query.data ?? []).filter((o) => !filtroEstado || o.estado === filtroEstado);
  return (
    <Gate allow={permissions.viewOrders}>
      <section className="stack">
        <h1>Órdenes de cambio</h1>
        <p className="muted">Cobros adicionales sobre trabajos en curso. Tarifa cliente 3,5 % (mínimo $500) y comisión profesional por rubro respetando el tope combinado del trabajo.</p>
        <label className="field">
          <span>Estado</span>
          <select value={filtroEstado} onChange={(e) => setFiltroEstado(e.target.value)}>
            <option value="">Todos</option>
            <option value="pendiente">Pendiente</option>
            <option value="aceptada">Aceptada</option>
            <option value="pagada">Pagada</option>
            <option value="rechazada">Rechazada</option>
          </select>
        </label>
        {query.isLoading ? <SkeletonRows /> : null}
        {query.isError ? <ErrorState message="No se pudieron cargar las órdenes de cambio." onRetry={() => void query.refetch()} /> : null}
        {!query.isLoading && filas.length === 0 ? <EmptyState title="No hay órdenes de cambio con ese filtro." /> : null}
        {filas.length > 0 ? (
          <div className="table-wrap panel">
            <table className="data">
              <thead>
                <tr><th>Fecha</th><th>Pedido</th><th>Título</th><th>Tipo</th><th>Base</th><th>Tarifa cliente</th><th>Comisión prof.</th><th>Neto prof.</th><th>Estado</th><th>Pago</th></tr>
              </thead>
              <tbody>
                {filas.map((o) => (
                  <tr key={o.id}>
                    <td className="nums">{formatDateTime(o.creado_en)}</td>
                    <td><CopyId value={o.id_trabajo} /></td>
                    <td>{o.titulo}</td>
                    <td>{o.tipo}</td>
                    <td className="nums">{formatClp(o.monto_clp)}</td>
                    <td className="nums">{formatClp(o.tarifaClienteClp)}</td>
                    <td className="nums">{formatClp(o.comisionProfesionalClp)}</td>
                    <td className="nums">{formatClp(o.netoProfesionalClp)}</td>
                    <td><Badge value={o.estado} /></td>
                    <td>{o.estadoPago ? <Badge value={o.estadoPago} /> : '—'}</td>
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

interface PlanCancelacion {
  reembolso_cliente_clp?: number;
  retencion_plataforma_clp?: number;
  compensacion_profesional_clp?: number;
  tramo?: string;
  regla?: string;
  horas_anticipacion?: number;
}

export function PrevisualizacionCancelacion({ jobId, montoPago }: { jobId: string; montoPago: number }) {
  const query = useQuery({
    queryKey: ['preview-cancelacion', jobId],
    queryFn: async () => {
      const { data: job, error: jobErr } = await supabase
        .from('trabajos')
        .select('id, estado, fecha_programada')
        .eq('id', jobId)
        .maybeSingle();
      if (jobErr) throw jobErr;
      const { data: pago } = await supabase
        .from('pagos')
        .select('monto, comision_cliente_clp, monto_traslado_clp')
        .eq('id_trabajo', jobId)
        .order('creado_en', { ascending: false })
        .limit(1)
        .maybeSingle();
      const fechaProg = job?.fecha_programada ? Date.parse(job.fecha_programada) : Number.NaN;
      const horas = Number.isFinite(fechaProg) ? Math.max(0, Math.round(((fechaProg - Date.now()) / 3_600_000) * 10) / 10) : 24;
      const totalClp = Math.round(pago?.monto ?? montoPago);
      const { data: plan, error: planErr } = await supabase.rpc('calcular_politica_cancelacion', {
        p_estado_trabajo: job?.estado ?? 'aceptado',
        p_actor: 'cliente',
        p_horas_anticipacion: horas,
        p_monto_total_clp: totalClp,
        p_tarifa_cliente_clp: pago?.comision_cliente_clp ?? 0,
        p_traslado_clp: pago?.monto_traslado_clp ?? 0,
      });
      if (planErr) throw planErr;
      return { horas, plan: (plan ?? {}) as PlanCancelacion };
    },
  });

  if (query.isLoading) return <p className="muted">Calculando plan escalonado de cancelación…</p>;
  if (query.isError) return <p className="muted">No se pudo previsualizar el plan en servidor (webpay-refund-cancellation lo volverá a calcular).</p>;
  const p = query.data?.plan ?? {};
  return (
    <div className="panel stack">
      <strong>Plan escalonado calculado en servidor</strong>
      <p className="muted">Anticipación estimada: {query.data?.horas ?? '—'} h {p.tramo || p.regla ? `· ${p.tramo ?? p.regla}` : ''}</p>
      <div className="row">
        <span className="nums">Reembolso cliente: <strong>{formatClp(p.reembolso_cliente_clp)}</strong></span>
        <span className="nums">Retención plataforma: <strong>{formatClp(p.retencion_plataforma_clp)}</strong></span>
        <span className="nums">Compensación profesional: <strong>{formatClp(p.compensacion_profesional_clp)}</strong></span>
      </div>
    </div>
  );
}

export function CancelacionesPage() {
  const { profile } = useAuth();
  const permissions = consolePermissions(profile?.role ?? '');
  const query = useQuery({
    queryKey: ['cancelaciones-trabajo'],
    queryFn: async () => {
      const { data: cancels, error } = await supabase
        .from('cancelaciones_trabajo')
        .select('id, id_trabajo, cancelado_por, motivo, cancelado_en')
        .order('cancelado_en', { ascending: false })
        .limit(300);
      if (error) throw error;
      const lista = cancels ?? [];
      const jobIds = [...new Set(lista.map((c) => c.id_trabajo))];
      const pagosMap = new Map<string, { monto: number; monto_reembolsado_clp: number | null; monto_retenido_cancelacion_clp: number | null; compensacion_cancelacion_clp: number | null; estado: string }>();
      if (jobIds.length) {
        const { data: pagos } = await supabase
          .from('pagos')
          .select('id_trabajo, monto, monto_reembolsado_clp, monto_retenido_cancelacion_clp, compensacion_cancelacion_clp, estado')
          .in('id_trabajo', jobIds);
        for (const p of pagos ?? []) pagosMap.set(p.id_trabajo, p);
      }
      return lista.map((c) => ({ ...c, pago: pagosMap.get(c.id_trabajo) ?? null }));
    },
  });

  return (
    <Gate allow={permissions.viewOrders}>
      <section className="stack">
        <h1>Cancelaciones de trabajos</h1>
        <p className="muted">Historial de cancelaciones y desglose escalonado aplicado (reembolso, retención y compensación al profesional).</p>
        {query.isLoading ? <SkeletonRows /> : null}
        {query.isError ? <ErrorState message="No se pudieron cargar las cancelaciones." onRetry={() => void query.refetch()} /> : null}
        {!query.isLoading && (query.data ?? []).length === 0 ? <EmptyState title="No hay cancelaciones registradas." /> : null}
        {(query.data ?? []).length > 0 ? (
          <div className="table-wrap panel">
            <table className="data">
              <thead>
                <tr><th>Fecha</th><th>Pedido</th><th>Cancelado por</th><th>Motivo</th><th>Cobrado</th><th>Reembolsado</th><th>Retención</th><th>Compensación prof.</th><th>Estado pago</th></tr>
              </thead>
              <tbody>
                {(query.data ?? []).map((c) => (
                  <tr key={c.id}>
                    <td className="nums">{formatDateTime(c.cancelado_en)}</td>
                    <td><CopyId value={c.id_trabajo} /></td>
                    <td>{maskId(c.cancelado_por)}</td>
                    <td>{c.motivo}</td>
                    <td className="nums">{formatClp(c.pago?.monto)}</td>
                    <td className="nums">{formatClp(c.pago?.monto_reembolsado_clp)}</td>
                    <td className="nums">{formatClp(c.pago?.monto_retenido_cancelacion_clp)}</td>
                    <td className="nums">{formatClp(c.pago?.compensacion_cancelacion_clp)}</td>
                    <td>{c.pago ? <Badge value={c.pago.estado} /> : '—'}</td>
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

interface WorkerKycData {
  id_usuario: string;
  categoria_servicio: string | null;
  estado_verificacion: string;
  rut_profesional: string | null;
  rut_verificado: boolean;
  licencia_sec_numero: string | null;
  licencia_sec_verificada: boolean;
  verificacion_resuelta_en: string | null;
  documento_purgado_en: string | null;
}

export function KycProfesionalPanel({ worker, canAct }: { worker: WorkerKycData; canAct: boolean }) {
  const toast = useToast();
  const client = useQueryClient();
  const [rut, setRut] = useState(worker.rut_profesional ?? '');
  const [rutVer, setRutVer] = useState(worker.rut_verificado);
  const [secNum, setSecNum] = useState(worker.licencia_sec_numero ?? '');
  const [secVer, setSecVer] = useState(worker.licencia_sec_verificada);
  const [confirmar, setConfirmar] = useState(false);

  const accesos = useQuery({
    queryKey: ['auditoria-kyc', worker.id_usuario],
    enabled: canAct,
    queryFn: async () => {
      const { data, error } = await supabase
        .from('auditoria_acceso_verificacion')
        .select('id, accion, detalle, creado_en')
        .eq('id_trabajador', worker.id_usuario)
        .order('creado_en', { ascending: false })
        .limit(15);
      if (error) throw error;
      return data ?? [];
    },
  });

  const errores = validarKycProfesional({
    categoriaServicio: worker.categoria_servicio,
    rutProfesional: rut,
    rutVerificado: rutVer,
    licenciaSecNumero: secNum,
    licenciaSecVerificada: secVer,
  });
  const alertas = alertasKycProfesional(worker, accesos.dataUpdatedAt || undefined);
  const exigeSec = requiereLicenciaSec(worker.categoria_servicio);

  const guardar = useMutation({
    mutationFn: async (motivo: string) => {
      const rutFormateado = rut.trim() ? formatChileanRut(rut.trim()) : null;
      const { error } = await supabase.rpc('consola_actualizar_kyc_profesional', {
        p_id_usuario: worker.id_usuario,
        p_rut_profesional: rutFormateado,
        p_rut_verificado: rutVer,
        p_licencia_sec_numero: secNum.trim() || null,
        p_licencia_sec_verificada: secVer,
        p_motivo: motivo,
      });
      if (error) throw error;
    },
    onSuccess: async () => {
      toast('KYC y licencia SEC actualizados.');
      setConfirmar(false);
      await client.invalidateQueries({ queryKey: ['profesional', worker.id_usuario] });
      await client.invalidateQueries({ queryKey: ['profesionales'] });
      await client.invalidateQueries({ queryKey: ['auditoria-kyc', worker.id_usuario] });
      await client.invalidateQueries({ queryKey: ['auditoria'] });
    },
    onError: (err) => toast(friendlyError(err, 'No se pudo actualizar el KYC.')),
  });

  return (
    <div className="panel stack">
      <h3>KYC, RUT (módulo 11) y Licencia SEC</h3>
      <p className="muted">
        Rubro canónico: <strong>{worker.categoria_servicio ?? 'Sin asignar'}</strong>
        {exigeSec ? ' · Exige licencia SEC vigente' : ''}
      </p>
      {alertas.length > 0 ? (
        <ul className="stack">
          {alertas.map((a) => (
            <li key={a.texto}><span className={a.nivel === 'bad' ? 'badge badge-bad' : 'badge badge-warn'}>{a.texto}</span></li>
          ))}
        </ul>
      ) : <p className="muted">Sin alertas de cumplimiento KYC/SEC.</p>}
      <div className="row">
        <label className="field">
          <span>RUT profesional</span>
          <input disabled={!canAct} value={rut} placeholder="12.345.678-5" onChange={(e) => setRut(e.target.value)} />
        </label>
        <label className="field">
          <span>RUT verificado</span>
          <select disabled={!canAct} value={rutVer ? 'true' : 'false'} onChange={(e) => setRutVer(e.target.value === 'true')}>
            <option value="true">Sí</option>
            <option value="false">No</option>
          </select>
        </label>
        <label className="field">
          <span>Número licencia SEC</span>
          <input disabled={!canAct} value={secNum} placeholder="SEC-CL-..." onChange={(e) => setSecNum(e.target.value)} />
        </label>
        <label className="field">
          <span>Licencia SEC aprobada</span>
          <select disabled={!canAct} value={secVer ? 'true' : 'false'} onChange={(e) => setSecVer(e.target.value === 'true')}>
            <option value="true">Sí</option>
            <option value="false">No</option>
          </select>
        </label>
      </div>
      <p className="muted">
        RUT enmascarado actual: {worker.rut_profesional ? maskRut(worker.rut_profesional) : '—'} ·
        Resolución: {formatDateTime(worker.verificacion_resuelta_en)} ·
        Purga Ley 21.719: {worker.documento_purgado_en ? formatDateTime(worker.documento_purgado_en) : 'Pendiente / en plazo'}
      </p>
      {errores.length > 0 ? (
        <ul role="alert" className="stack">{errores.map((e) => <li key={e}>{e}</li>)}</ul>
      ) : null}
      {canAct ? (
        <div className="row">
          <Button disabled={errores.length > 0} onClick={() => setConfirmar(true)}>Guardar KYC / SEC</Button>
        </div>
      ) : null}
      {canAct && (accesos.data ?? []).length > 0 ? (
        <div className="stack">
          <strong>Auditoría de accesos KYC</strong>
          <ul className="timeline">
            {(accesos.data ?? []).map((a) => (
              <li key={a.id}>{formatDateTime(a.creado_en)} · {a.accion}{a.detalle ? ` · ${a.detalle}` : ''}</li>
            ))}
          </ul>
        </div>
      ) : null}
      {confirmar ? (
        <ConfirmDialog
          title="Actualizar KYC / Licencia SEC"
          summary="Se validará el RUT por módulo 11 en servidor y quedará registrado en auditoria_acceso_verificacion y auditoria_consola."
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

interface ReglaLegalRow {
  id_categoria: string;
  permitido: boolean;
  requiere_certificacion_sec: boolean;
  requiere_salvoconducto_ley_20227: boolean;
  requiere_protocolo_propiedad: boolean;
  limite_obra_menor_no_estructural: boolean;
  normativa_ref: string;
  nota_legal: string;
  actualizado_en: string;
}

interface ResumenPurga {
  dias_gracia: number;
  pendientes_count: number;
  purgados_count: number;
  pendientes: Array<{ id_usuario: string; estado_verificacion: string; verificacion_resuelta_en: string }>;
  ultimos_purgados: Array<{ id_usuario: string; estado_verificacion: string; verificacion_resuelta_en: string | null; documento_purgado_en: string }>;
}

export function CumplimientoLegalKycPage() {
  const { profile } = useAuth();
  const permissions = consolePermissions(profile?.role ?? '');
  const toast = useToast();
  const client = useQueryClient();
  const [tab, setTab] = useState<'legal' | 'purga' | 'auditoria'>('legal');
  const [editando, setEditando] = useState<ReglaLegalRow | null>(null);
  const [confirmar, setConfirmar] = useState(false);

  const reglas = useQuery({
    queryKey: ['reglas-legales-rubro'],
    queryFn: async () => {
      const { data, error } = await supabase.from('reglas_legales_rubro').select('*').order('id_categoria');
      if (error) throw error;
      return (data ?? []) as ReglaLegalRow[];
    },
  });

  const purga = useQuery({
    queryKey: ['purga-kyc-resumen'],
    enabled: permissions.people,
    queryFn: async () => {
      const { data, error } = await supabase.rpc('consola_purga_kyc_resumen', { p_dias_gracia: 30 });
      if (error) throw error;
      return data as unknown as ResumenPurga;
    },
  });

  const accesos = useQuery({
    queryKey: ['auditoria-acceso-verificacion'],
    enabled: permissions.people,
    queryFn: async () => {
      const { data, error } = await supabase
        .from('auditoria_acceso_verificacion')
        .select('id, id_trabajador, id_operador, accion, detalle, creado_en')
        .order('creado_en', { ascending: false })
        .limit(100);
      if (error) throw error;
      return data ?? [];
    },
  });

  const guardarRegla = useMutation({
    mutationFn: async (motivo: string) => {
      if (!editando) throw new Error('Sin regla seleccionada');
      const { error } = await supabase.rpc('consola_actualizar_regla_legal_rubro', {
        p_id_categoria: editando.id_categoria,
        p_permitido: editando.permitido,
        p_requiere_certificacion_sec: editando.requiere_certificacion_sec,
        p_requiere_salvoconducto_ley_20227: editando.requiere_salvoconducto_ley_20227,
        p_requiere_protocolo_propiedad: editando.requiere_protocolo_propiedad,
        p_limite_obra_menor_no_estructural: editando.limite_obra_menor_no_estructural,
        p_normativa_ref: editando.normativa_ref,
        p_nota_legal: editando.nota_legal,
        p_motivo: motivo,
      });
      if (error) throw error;
    },
    onSuccess: async () => {
      toast('Regla legal actualizada.');
      setConfirmar(false);
      setEditando(null);
      await client.invalidateQueries({ queryKey: ['reglas-legales-rubro'] });
      await client.invalidateQueries({ queryKey: ['auditoria'] });
    },
    onError: (err) => toast(friendlyError(err, 'No se pudo actualizar la regla legal.')),
  });

  return (
    <Gate allow={permissions.people}>
      <section className="stack">
        <h1>Cumplimiento legal y KYC (Chile)</h1>
        <p className="muted">Reglas fail-closed por rubro (SEC, Ley 20.227 mudanza, protocolo cerrajería, obra menor), monitoreo de purga KYC a 30 días (Ley 21.719) y bitácora de accesos a documentos.</p>
        <div className="tabs" role="tablist">
          <button type="button" role="tab" aria-selected={tab === 'legal'} className={tab === 'legal' ? 'is-active' : undefined} onClick={() => setTab('legal')}>Reglas legales (12 rubros)</button>
          <button type="button" role="tab" aria-selected={tab === 'purga'} className={tab === 'purga' ? 'is-active' : undefined} onClick={() => setTab('purga')}>Purga KYC 30 d (Ley 21.719)</button>
          <button type="button" role="tab" aria-selected={tab === 'auditoria'} className={tab === 'auditoria' ? 'is-active' : undefined} onClick={() => setTab('auditoria')}>Accesos a documentos KYC</button>
        </div>

        {tab === 'legal' ? (
          <div className="stack">
            {reglas.isLoading ? <SkeletonRows /> : null}
            {reglas.isError ? <ErrorState message="No se pudieron cargar las reglas legales." onRetry={() => void reglas.refetch()} /> : null}
            {(reglas.data ?? []).length > 0 ? (
              <div className="table-wrap panel">
                <table className="data">
                  <thead>
                    <tr><th>Rubro</th><th>Permitido</th><th>SEC</th><th>Mudanza 20.227</th><th>Propiedad</th><th>Obra menor</th><th>Normativa</th><th></th></tr>
                  </thead>
                  <tbody>
                    {(reglas.data ?? []).map((r) => (
                      <tr key={r.id_categoria}>
                        <td>{r.id_categoria}</td>
                        <td>{r.permitido ? 'Sí' : 'No'}</td>
                        <td>{r.requiere_certificacion_sec ? 'Obligatoria' : '—'}</td>
                        <td>{r.requiere_salvoconducto_ley_20227 ? 'Obligatorio' : '—'}</td>
                        <td>{r.requiere_protocolo_propiedad ? 'Obligatorio' : '—'}</td>
                        <td>{r.limite_obra_menor_no_estructural ? 'Sí' : '—'}</td>
                        <td>{r.normativa_ref}</td>
                        <td><Button variant="secondary" onClick={() => setEditando({ ...r })}>Editar</Button></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            ) : null}
            {editando ? (
              <article className="panel stack">
                <h2>Editar regla legal: {editando.id_categoria}</h2>
                <div className="row">
                  {([
                    ['permitido', 'Rubro permitido'],
                    ['requiere_certificacion_sec', 'Exige licencia SEC'],
                    ['requiere_salvoconducto_ley_20227', 'Exige salvoconducto Ley 20.227'],
                    ['requiere_protocolo_propiedad', 'Exige protocolo propiedad/posesión'],
                    ['limite_obra_menor_no_estructural', 'Límite obra menor no estructural'],
                  ] as const).map(([campo, label]) => (
                    <label className="field" key={campo}>
                      <span>{label}</span>
                      <select value={editando[campo] ? 'true' : 'false'} onChange={(e) => setEditando({ ...editando, [campo]: e.target.value === 'true' })}>
                        <option value="true">Sí</option>
                        <option value="false">No</option>
                      </select>
                    </label>
                  ))}
                </div>
                <label className="field"><span>Referencia normativa</span><input value={editando.normativa_ref} onChange={(e) => setEditando({ ...editando, normativa_ref: e.target.value })} /></label>
                <label className="field"><span>Nota legal</span><textarea value={editando.nota_legal} onChange={(e) => setEditando({ ...editando, nota_legal: e.target.value })} /></label>
                <div className="row">
                  <Button onClick={() => setConfirmar(true)}>Guardar regla</Button>
                  <Button variant="secondary" onClick={() => setEditando(null)}>Cancelar</Button>
                </div>
              </article>
            ) : null}
          </div>
        ) : null}

        {tab === 'purga' ? (
          <div className="stack">
            {purga.isLoading ? <SkeletonRows /> : null}
            {purga.isError ? <ErrorState message="No se pudo consultar el estado de purga KYC." onRetry={() => void purga.refetch()} /> : null}
            {purga.data ? (
              <>
                <div className="kpi-grid">
                  <article className="panel kpi"><span>Plazo legal de retención</span><strong className="nums">{purga.data.dias_gracia} días</strong><small>Ley 21.719</small></article>
                  <article className="panel kpi"><span>Pendientes de purga</span><strong className="nums">{purga.data.pendientes_count}</strong></article>
                  <article className="panel kpi"><span>Documentos ya purgados</span><strong className="nums">{purga.data.purgados_count}</strong></article>
                </div>
                <p className="muted">El workflow programado purga_kyc_30d.yml invoca diariamente la Edge Function purgar-verificacion con piso mínimo de 30 días.</p>
                <h3>Pendientes de purga</h3>
                {purga.data.pendientes.length === 0 ? <EmptyState title="No hay documentos vencidos pendientes de purga." /> : (
                  <div className="table-wrap panel">
                    <table className="data">
                      <thead><tr><th>Profesional</th><th>Estado verificación</th><th>Resuelta en</th></tr></thead>
                      <tbody>
                        {purga.data.pendientes.map((p) => (
                          <tr key={p.id_usuario}>
                            <td>{maskId(p.id_usuario)}</td>
                            <td><Badge value={p.estado_verificacion} /></td>
                            <td className="nums">{formatDateTime(p.verificacion_resuelta_en)}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                )}
                <h3>Últimos documentos purgados</h3>
                {purga.data.ultimos_purgados.length === 0 ? <EmptyState title="Aún no hay purgas registradas." /> : (
                  <div className="table-wrap panel">
                    <table className="data">
                      <thead><tr><th>Profesional</th><th>Estado</th><th>Resuelta</th><th>Purgado en</th></tr></thead>
                      <tbody>
                        {purga.data.ultimos_purgados.map((p) => (
                          <tr key={p.id_usuario}>
                            <td>{maskId(p.id_usuario)}</td>
                            <td><Badge value={p.estado_verificacion} /></td>
                            <td className="nums">{formatDateTime(p.verificacion_resuelta_en)}</td>
                            <td className="nums">{formatDateTime(p.documento_purgado_en)}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                )}
              </>
            ) : null}
          </div>
        ) : null}

        {tab === 'auditoria' ? (
          <div className="stack">
            {accesos.isLoading ? <SkeletonRows /> : null}
            {accesos.isError ? <ErrorState message="No se pudo cargar la auditoría KYC." onRetry={() => void accesos.refetch()} /> : null}
            {(accesos.data ?? []).length === 0 && !accesos.isLoading ? <EmptyState title="Sin accesos KYC registrados." /> : (
              <div className="table-wrap panel">
                <table className="data">
                  <thead><tr><th>Fecha</th><th>Acción</th><th>Profesional</th><th>Operador</th><th>Detalle</th></tr></thead>
                  <tbody>
                    {(accesos.data ?? []).map((a) => (
                      <tr key={a.id}>
                        <td className="nums">{formatDateTime(a.creado_en)}</td>
                        <td><Badge value={a.accion} /></td>
                        <td>{maskId(a.id_trabajador)}</td>
                        <td>{maskId(a.id_operador)}</td>
                        <td>{a.detalle ?? '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        ) : null}

        {confirmar && editando ? (
          <ConfirmDialog
            title={`Actualizar regla legal de ${editando.id_categoria}`}
            summary="Este cambio modifica el motor legal fail-closed y queda en la bitácora."
            requireTotp={!totpFresh()}
            busy={guardarRegla.isPending}
            onCancel={() => setConfirmar(false)}
            onConfirm={(motivo, code) => {
              void (async () => {
                if (capturaActiva()) { toast('Captura local: no se guardó.'); setConfirmar(false); return; }
                if (!(await reverify(code))) { toast('El código no es válido.'); return; }
                guardarRegla.mutate(motivo);
              })();
            }}
          />
        ) : null}
      </section>
    </Gate>
  );
}
