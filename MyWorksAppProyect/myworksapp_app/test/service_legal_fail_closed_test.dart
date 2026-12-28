import 'package:flutter_test/flutter_test.dart';
import 'package:myworksapp/core/database/models/service_model.dart';
import 'package:myworksapp/core/services/service_legal_validator.dart';
import 'package:myworksapp/core/utils/service_worker_mapper.dart';

void main() {
  final validator = ServiceLegalValidator.instance;

  group('Motor legal fail-closed y paridad de 12 rubros', () {
    test('ServiceWorkerMapper expone los 12 rubros y desacopla plomería de gasfitería', () {
      expect(ServiceCategories.all.length, 12);
      expect(ServiceWorkerMapper.registrationProfessions.length, 12);
      expect(ServiceWorkerMapper.professionForCategory(ServiceCategories.plumbing), 'Plomero');
      expect(ServiceWorkerMapper.professionForCategory(ServiceCategories.gasfiteria), 'Gasfíter SEC');
      expect(ServiceWorkerMapper.categoryLabels.length, 12);
    });

    test('bloquea categorías desconocidas o nulas (fail-closed)', () {
      expect(validator.validateCategoryRules(category: null).valid, isFalse);
      expect(validator.validateCategoryRules(category: '').valid, isFalse);
      expect(validator.validateCategoryRules(category: 'rubro_inexistente').valid, isFalse);
    });

    test('exige licencia SEC en electricidad y gasfitería cuando hay profesional asignado', () {
      expect(
        validator.validateCategoryRules(
          category: ServiceCategories.electrical,
          hasAssignedWorker: true,
          workerSecVerified: false,
        ).valid,
        isFalse,
      );
      expect(
        validator.validateCategoryRules(
          category: ServiceCategories.electrical,
          hasAssignedWorker: true,
          workerSecVerified: true,
        ).valid,
        isTrue,
      );
      expect(
        validator.validateCategoryRules(
          category: ServiceCategories.gasfiteria,
          hasAssignedWorker: true,
          workerSecVerified: false,
        ).valid,
        isFalse,
      );
      expect(
        validator.validateCategoryRules(
          category: ServiceCategories.gasfiteria,
          hasAssignedWorker: true,
          workerSecVerified: true,
        ).valid,
        isTrue,
      );
    });

    test('exige salvoconducto Ley 20.227 en mudanza, propiedad en cerrajería y obra menor en construcción', () {
      expect(validator.validateCategoryRules(category: ServiceCategories.moving).valid, isFalse);
      expect(
        validator.validateCategoryRules(
          category: ServiceCategories.moving,
          salvoconductoDeclared: true,
        ).valid,
        isTrue,
      );

      expect(validator.validateCategoryRules(category: ServiceCategories.locksmith).valid, isFalse);
      expect(
        validator.validateCategoryRules(
          category: ServiceCategories.locksmith,
          propertyProtocolAccepted: true,
        ).valid,
        isTrue,
      );

      expect(
        validator.validateCategoryRules(
          category: ServiceCategories.construction,
          isStructuralWork: true,
        ).valid,
        isFalse,
      );
      expect(
        validator.validateCategoryRules(
          category: ServiceCategories.construction,
          isStructuralWork: false,
        ).valid,
        isTrue,
      );
    });
  });
}
