import 'package:flutter/material.dart';
import 'package:myworksapp/core/widgets/design_system/app_gradient_app_bar.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/design_system/layout_utils.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Página de Términos y Condiciones
///
/// Cumple con GDPR - Consentimiento informado
class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const AppGradientAppBar(
        title: Text('Términos y Condiciones'),
      ),
      body: SingleChildScrollView(
        padding: LayoutUtils.scrollPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Términos y Condiciones',
              style: AppTextStyles.displaySmall(),
            ),
            const SizedBox(height: 8),
            Text(
              'Versión 1.0 - Última actualización: ${DateTime.now().toString().split(' ')[0]}',
              style: AppTextStyles.bodySmall(),
            ),
            const SizedBox(height: 24),
            _buildSection(
              '1. Aceptación de Términos',
              '''
Al usar MyWorksApp, aceptas estos términos y condiciones.
Si no estás de acuerdo, no uses la aplicación.
              ''',
            ),
            _buildSection(
              '2. Uso del Servicio',
              '''
• Debes ser mayor de 18 años
• Proporcionar información veraz y actualizada
• Usar el servicio de forma legal y ética
• No compartir tu cuenta con otros
• Respetar a otros usuarios
              ''',
            ),
            _buildSection(
              '3. Responsabilidades',
              '''
Como Usuario:
• Describes con precisión el trabajo necesario
• Pagas los servicios acordados
• Calificas de forma honesta

Como Trabajador:
• Cumples con los trabajos aceptados
• Proporcionas servicios de calidad
• Respetas los acuerdos establecidos
              ''',
            ),
            _buildSection(
              '4. Pago Protegido con PIN',
              '''
• Los pagos de los servicios contratados se realizan en MyWorksApp a través de Transbank. El pago es Pago Protegido con PIN: el profesional ingresa tu PIN al llegar.
• MyWorksApp cobra al cliente por cuenta del profesional y mantiene el pago retenido, descontando la comisión de intermediación pactada.
• Antes de pagar verás el desglose completo: tarifa del servicio, traslado si corresponde y cargo por uso de la plataforma.
• Cuando el profesional informa el término del servicio, el cliente puede confirmarlo y los fondos se liberan de inmediato. Si informa un problema, los fondos permanecen retenidos hasta resolverlo.
• Si el cliente no confirma ni reclama, recibe recordatorios a las 24, 72 y 96 horas. Transcurridos 5 días corridos (120 horas) desde el aviso de término, MyWorksApp podrá liberar administrativamente los fondos.
• La falta de respuesta no significa aceptación del servicio. Se mantiene la garantía legal de 30 días hábiles desde el término del servicio y el derecho a reclamar después de la liberación.
• Todo reclamo o disputa es revisado por una persona del equipo de MyWorksApp, cualquiera sea el monto. Según el resultado, los fondos retenidos se liberan al profesional, se devuelven total o parcialmente al cliente o se distribuyen según lo acordado.
• Los reembolsos se realizan por el mismo medio de pago utilizado, a través de Transbank.
• El Pago Protegido no es un seguro de daños a personas o bienes, no es una cuenta bancaria en custodia y no reemplaza la garantía legal ni los derechos del consumidor.
              ''',
            ),
            _buildSection(
              '5. Propiedad Intelectual',
              '''
• El contenido de la app es propiedad de MyWorksApp
• No puedes copiar, modificar o distribuir sin autorización
• Las fotos subidas permanecen propiedad del usuario
              ''',
            ),
            _buildSection(
              '6. Naturaleza de la Plataforma (IMPORTANTE)',
              '''
MyWorksApp es una plataforma tecnológica de intermediación que permite encontrar, contratar y pagar a profesionales independientes que prestan servicios del hogar en todo Chile.

• MyWorksApp no presta directamente los servicios contratados. El profesional es responsable de ejecutar el servicio.
• Los profesionales son independientes y no tienen relación laboral con MyWorksApp.
• El profesional otorga a MyWorksApp un mandato de cobro por cuenta de terceros. MyWorksApp cobra a través de Transbank y entrega el remanente al profesional conforme a las reglas del Pago Protegido.
• MyWorksApp emite la boleta o factura electrónica correspondiente a su comisión de intermediación y tarifa de servicio.
• El profesional emite directamente al cliente el documento tributario por el 100% del servicio contratado y puede adjuntarlo en la plataforma al cerrar el servicio.
              ''',
            ),
            _buildSection(
              '7. Responsabilidad y derechos del consumidor',
              '''
• El profesional responde por la correcta ejecución del servicio, por los daños que cause por su acción u omisión y por el cumplimiento de las normas aplicables a su rubro.
• MyWorksApp responde por el funcionamiento de la plataforma y por sus obligaciones como intermediario y mandatario de cobro.
• Estas condiciones no limitan los derechos irrenunciables que la Ley 19.496 reconoce a los consumidores. El cliente puede reclamar ante MyWorksApp, el SERNAC o los tribunales competentes.
              ''',
            ),
            _buildSection(
              '8. Modificaciones',
              '''
Nos reservamos el derecho de:
• Modificar estos términos en cualquier momento
• Notificar cambios importantes
• Requerir nueva aceptación si hay cambios sustanciales
              ''',
            ),
            _buildSection(
              '9. Terminación',
              '''
Podemos suspender o terminar tu cuenta si:
• Violas estos términos
• Realizas actividades fraudulentas
• No cumples con tus obligaciones
              ''',
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: () => context.pop(),
              child: const Text('Entendido'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(String title, String content) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTextStyles.titleLarge(),
          ),
          const SizedBox(height: 8),
          Text(
            content,
            style: AppTextStyles.bodyMedium(),
          ),
        ],
      ),
    );
  }
}
