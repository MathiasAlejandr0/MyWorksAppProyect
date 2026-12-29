import '../models/change_order_model.dart';
import '../supabase_db.dart';
import '../../domain/pricing_constants.dart';

class ChangeOrderRepository {
  static const String _table = 'ordenes_cambio';

  Future<void> create(ChangeOrderModel order) async {
    await supabase.rpc('crear_orden_cambio', params: {
      'p_id': order.id,
      'p_id_trabajo': order.jobId,
      'p_tipo': order.tipo,
      'p_titulo': order.titulo,
      'p_descripcion': order.descripcion,
      'p_monto_clp': order.montoClp,
    });
  }

  Future<void> reject(String orderId) async {
    await supabase.rpc('rechazar_orden_cambio', params: {
      'p_id': orderId,
    });
  }

  Future<List<ChangeOrderModel>> getByJobId(String jobId) async {
    final rows = await supabase
        .from(_table)
        .select()
        .eq('id_trabajo', jobId)
        .order('creado_en', ascending: false);
    return rows.map<ChangeOrderModel>((m) => ChangeOrderModel.fromMap(m)).toList();
  }

  Future<int> countPendingClient(String jobId) async {
    final rows = await supabase
        .from(_table)
        .select('id')
        .eq('id_trabajo', jobId)
        .eq('estado', PricingConstants.changeOrderPending);
    return rows.length;
  }

  Future<int> countApprovedUnpaid(String jobId) async {
    final rows = await supabase
        .from(_table)
        .select('id')
        .eq('id_trabajo', jobId)
        .eq('estado', PricingConstants.changeOrderApproved);
    return rows.length;
  }

  @Deprecated('Escritura directa revocada por RLS; usa crear_orden_cambio o rechazar_orden_cambio.')
  Future<void> update(ChangeOrderModel order) async {
    if (order.estado == PricingConstants.changeOrderRejected) {
      await reject(order.id);
      return;
    }
    await supabase.from(_table).update(order.toMap()).eq('id', order.id);
  }
}
