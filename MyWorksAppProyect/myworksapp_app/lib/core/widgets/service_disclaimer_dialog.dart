import 'package:flutter/material.dart';

import '../design_system/app_radius.dart';
import '../design_system/app_spacing.dart';
import '../services/service_legal_validator.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Declaración específica que el cliente debe aceptar antes de crear el trabajo.
class ServiceLegalDeclaration {
  static String? textFor(String? category) {
    if (category == 'mudanza') {
      return 'Confirmo que cuento o contaré antes de la mudanza con el salvoconducto de mudanza exigido por la Ley 20.227, y entiendo que MyWorksApp no ofrece seguro de carga.';
    }
    if (category == 'cerrajeria') {
      return 'Declaro que soy propietario, arrendatario o tengo derecho a acceder al inmueble o vehículo, y que presentaré mi cédula de identidad y un documento que lo acredite antes de la apertura.';
    }
    return null;
  }

  static Map<String, dynamic> acceptedMetadata(String? category) {
    if (category == 'mudanza') {
      return {'salvoconducto_declarado': true, 'legal_ack': true};
    }
    if (category == 'cerrajeria') {
      return {'protocolo_propiedad_aceptado': true, 'legal_ack': true};
    }
    return {};
  }

  static Future<bool> confirmSpecific(
    BuildContext context,
    String? category,
  ) async {
    final text = textFor(category);
    if (text == null) return true;
    var checked = false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Declaración del cliente'),
          content: SingleChildScrollView(
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: checked,
              onChanged: (value) => setState(() => checked = value ?? false),
              title: Text(text),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed:
                  checked ? () => Navigator.of(dialogContext).pop(true) : null,
              child: const Text('Acepto y Continuar'),
            ),
          ],
        ),
      ),
    );
    return result ?? false;
  }
}

/// Diálogo de confirmación legal antes de solicitar servicio.
class ServiceDisclaimerDialog extends StatefulWidget {
  final String serviceId;
  final String serviceName;
  final int? chargeAmountClp;
  final String? category;

  const ServiceDisclaimerDialog({
    super.key,
    required this.serviceId,
    required this.serviceName,
    this.chargeAmountClp,
    this.category,
  });

  @override
  State<ServiceDisclaimerDialog> createState() =>
      _ServiceDisclaimerDialogState();

  static Future<bool> show(
    BuildContext context, {
    required String serviceId,
    required String serviceName,
    int? chargeAmountClp,
    String? category,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ServiceDisclaimerDialog(
        serviceId: serviceId,
        serviceName: serviceName,
        chargeAmountClp: chargeAmountClp,
        category: category,
      ),
    );
    return result ?? false;
  }
}

class _ServiceDisclaimerDialogState extends State<ServiceDisclaimerDialog> {
  bool _declarationAccepted = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.info_outline, color: AppColors.brandOrange),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Confirmación Legal',
              style: AppTextStyles.titleLarge(),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Antes de continuar, debes aceptar lo siguiente:',
              style: AppTextStyles.bodyMedium().copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FutureBuilder<String>(
              future: ServiceLegalValidator.instance.buildConfirmationText(
                serviceId: widget.serviceId,
                serviceName: widget.serviceName,
              ),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return Text(
                  snapshot.data ?? ServiceLegalValidator.platformDisclaimer,
                  style: AppTextStyles.bodySmall(),
                );
              },
            ),
            if (ServiceLegalDeclaration.textFor(widget.category) != null) ...[
              const SizedBox(height: AppSpacing.lg),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _declarationAccepted,
                onChanged: (value) =>
                    setState(() => _declarationAccepted = value ?? false),
                title: Text(ServiceLegalDeclaration.textFor(widget.category)!),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.payment_outlined,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      ServiceLegalValidator.paymentNotice(
                        chargeAmountClp: widget.chargeAmountClp,
                      ),
                      style: AppTextStyles.bodySmall().copyWith(
                        color: AppColors.grayDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: ServiceLegalDeclaration.textFor(widget.category) == null ||
                  _declarationAccepted
              ? () => Navigator.of(context).pop(true)
              : null,
          child: const Text('Acepto y Continuar'),
        ),
      ],
    );
  }
}
