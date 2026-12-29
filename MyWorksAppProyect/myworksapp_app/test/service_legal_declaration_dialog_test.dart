import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myworksapp/core/widgets/service_disclaimer_dialog.dart';

void main() {
  for (final category in ['mudanza', 'cerrajeria']) {
    testWidgets('requiere aceptar la declaración de $category', (tester) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await ServiceLegalDeclaration.confirmSpecific(
                    context,
                    category,
                  );
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(
        find.text(ServiceLegalDeclaration.textFor(category)!),
        findsOneWidget,
      );
      final accept = find.widgetWithText(ElevatedButton, 'Acepto y Continuar');
      expect(tester.widget<ElevatedButton>(accept).onPressed, isNull);

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(result, isFalse);

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(accept).onPressed, isNotNull);
      await tester.tap(accept);
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  }

  test('genera los campos legales solo para mudanza y cerrajería', () {
    expect(ServiceLegalDeclaration.acceptedMetadata('mudanza'), {
      'salvoconducto_declarado': true,
      'legal_ack': true,
    });
    expect(ServiceLegalDeclaration.acceptedMetadata('cerrajeria'), {
      'protocolo_propiedad_aceptado': true,
      'legal_ack': true,
    });
    expect(ServiceLegalDeclaration.acceptedMetadata('limpieza'), isEmpty);
  });
}
