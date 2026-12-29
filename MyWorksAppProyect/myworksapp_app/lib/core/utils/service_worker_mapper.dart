import '../database/models/service_model.dart';

/// Relaciona los 12 rubros canónicos de servicios con las profesiones de trabajadores.
class ServiceWorkerMapper {
  ServiceWorkerMapper._();

  static const Map<String, String> categoryLabels = {
    ServiceCategories.assembly: 'Armado de muebles',
    ServiceCategories.electrical: 'Electricidad',
    ServiceCategories.plumbing: 'Plomería',
    ServiceCategories.gasfiteria: 'Gasfitería (gas)',
    ServiceCategories.cleaning: 'Limpieza',
    ServiceCategories.painting: 'Pintura',
    ServiceCategories.gardening: 'Jardinería',
    ServiceCategories.locksmith: 'Cerrajería',
    ServiceCategories.construction: 'Construcción',
    ServiceCategories.techSupport: 'Soporte técnico',
    ServiceCategories.moving: 'Mudanzas',
    ServiceCategories.hvac: 'Climatización',
  };

  /// Profesiones disponibles al registrarse (los 12 rubros canónicos).
  static List<String> get registrationProfessions => [
        for (final cat in ServiceCategories.all) professionForCategory(cat),
      ];

  static String? labelForCategory(String? category) => categoryLabels[category];

  static String categoryForProfession(String profession) {
    final normalized = profession.trim().toLowerCase();
    for (final entry in categoryLabels.entries) {
      if (professionForCategory(entry.key).toLowerCase() == normalized) {
        return entry.key;
      }
    }
    if (normalized == 'gasfiter' || normalized == 'gasfíter') {
      return ServiceCategories.gasfiteria;
    }
    return ServiceCategories.assembly;
  }

  static String professionForCategory(String category) {
    switch (category) {
      case ServiceCategories.assembly:
        return 'Armador de Muebles';
      case ServiceCategories.electrical:
        return 'Electricista';
      case ServiceCategories.plumbing:
        return 'Plomero';
      case ServiceCategories.gasfiteria:
        return 'Gasfíter SEC';
      case ServiceCategories.cleaning:
        return 'Especialista en Limpieza';
      case ServiceCategories.painting:
        return 'Pintor';
      case ServiceCategories.gardening:
        return 'Jardinero';
      case ServiceCategories.locksmith:
        return 'Cerrajero';
      case ServiceCategories.construction:
        return 'Maestro Constructor';
      case ServiceCategories.techSupport:
        return 'Soporte Técnico';
      case ServiceCategories.moving:
        return 'Especialista en Mudanzas';
      case ServiceCategories.hvac:
        return 'Técnico en Climatización';
      default:
        return 'Técnico Especialista';
    }
  }
}
