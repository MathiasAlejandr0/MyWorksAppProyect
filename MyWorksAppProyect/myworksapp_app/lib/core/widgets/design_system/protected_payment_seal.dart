import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

/// Sello editorial de Pago protegido con PIN (DESIGN-TOKENS-V4.md §4.5).
///
/// Usa fondo alabastro (#FAF8F5), borde sutil y barra lateral izquierda de 3 px
/// en azul marino (#0B2239) sin tarjetas apiladas ni sombras.
class ProtectedPaymentSeal extends StatelessWidget {
  const ProtectedPaymentSeal._({
    super.key,
    required this.title,
    required this.body,
    required this.inlineHeader,
  });

  /// Variante Perfil del Profesional (02-app-perfil-v4.png).
  const ProtectedPaymentSeal.profile({Key? key})
      : this._(
          key: key,
          title: 'Pago protegido con PIN',
          body: 'Solo se libera el pago cuando confirmes que el trabajo quedó bien.',
          inlineHeader: false,
        );

  /// Variante Confirmación / Pago simple (03-app-pago-simple-v4.png).
  const ProtectedPaymentSeal.payment({Key? key})
      : this._(
          key: key,
          title: 'Tu dinero está protegido',
          body:
              'El profesional ingresa tu PIN al llegar.\nSolo se paga cuando confirmes el trabajo.',
          inlineHeader: true,
        );

  final String title;
  final String body;
  final bool inlineHeader;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        topRight: Radius.circular(8),
        bottomRight: Radius.circular(8),
      ),
      child: Stack(
        children: [
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.alabaster,
              border: Border.all(color: AppColors.sealBorder),
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(8),
                bottomRight: Radius.circular(8),
              ),
            ),
            padding: inlineHeader
                ? const EdgeInsets.fromLTRB(16, 13, 16, 13)
                : const EdgeInsets.fromLTRB(16, 12, 14, 12),
            child: inlineHeader
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.verified_user_outlined,
                            size: 20,
                            color: AppColors.navy,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              title,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        body,
                        style: const TextStyle(
                          fontSize: 14.5,
                          height: 1.4,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.verified_user_outlined,
                          size: 20,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              body,
                              style: const TextStyle(
                                fontSize: 14.5,
                                height: 1.4,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          const Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: AppColors.navy),
          ),
        ],
      ),
    );
  }
}
