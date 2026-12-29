import { SERVICE_CATEGORIES, type ServiceCategoryId } from '@myworksapp/shared';

/** Catálogo completo de los 12 oficios canónicos MyWorksApp (v4 nacional). */

export type ServiceCategory = {
  id: ServiceCategoryId;
  title: string;
  subtitle: string;
  photo: string;
  /** Texto de búsqueda / matching con backend */
  searchQuery: string;
};

export const ALL_SERVICE_CATEGORIES: ServiceCategory[] = [
  {
    id: 'gasfiteria',
    title: 'Gas y calefont',
    subtitle: 'Mantención y reparación de calefont y gas SEC',
    photo: '/categories/gasfiteria.webp',
    searchQuery: 'gasfitería',
  },
  {
    id: 'plomeria',
    title: 'Agua y grifería',
    subtitle: 'Fugas de agua, cañerías y cambio de grifería',
    photo: '/categories/plomeria.webp',
    searchQuery: 'plomería',
  },
  {
    id: 'electricidad',
    title: 'Electricidad',
    subtitle: 'Instalaciones y reparaciones eléctricas SEC',
    photo: '/categories/electricidad-instalacion.webp',
    searchQuery: 'electricidad',
  },
  {
    id: 'limpieza',
    title: 'Limpieza',
    subtitle: 'Limpieza de hogares y oficinas, periódica o profunda',
    photo: '/categories/limpieza.webp',
    searchQuery: 'limpieza',
  },
  {
    id: 'jardineria',
    title: 'Jardinería',
    subtitle: 'Poda, riego y mantención de áreas verdes',
    photo: '/categories/jardineria-mantencion.webp',
    searchQuery: 'jardinería',
  },
  {
    id: 'ensamblaje',
    title: 'Armado',
    subtitle: 'Armado de muebles, estanterías y más',
    photo: '/categories/armado.webp',
    searchQuery: 'armado muebles',
  },
  {
    id: 'pintura',
    title: 'Pintura',
    subtitle: 'Pintura de interiores y exteriores',
    photo: '/categories/pintura-rodillo.webp',
    searchQuery: 'pintura',
  },
  {
    id: 'cerrajeria',
    title: 'Cerrajería',
    subtitle: 'Apertura de puertas y cambio de cerraduras',
    photo: '/categories/cerrajeria.webp',
    searchQuery: 'cerrajería',
  },
  {
    id: 'construccion',
    title: 'Construcción',
    subtitle: 'Remodelaciones y obras menores en el hogar',
    photo: '/categories/construccion-obra.webp',
    searchQuery: 'construcción',
  },
  {
    id: 'soporte_tecnico',
    title: 'Soporte TI',
    subtitle: 'Computadores, redes Wi-Fi y dispositivos',
    photo: '/categories/soporte-tecnico-redes.webp',
    searchQuery: 'soporte técnico',
  },
  {
    id: 'mudanza',
    title: 'Mudanza',
    subtitle: 'Embalaje y traslado de muebles en el hogar',
    photo: '/categories/mudanza-cajas.webp',
    searchQuery: 'mudanza',
  },
  {
    id: 'climatizacion',
    title: 'Climatización',
    subtitle: 'Instalación y mantención de calefacción y aire',
    photo: '/categories/climatizacion-aire.webp',
    searchQuery: 'climatización',
  },
];

export const FEATURED_CATEGORIES: ServiceCategory[] = ALL_SERVICE_CATEGORIES.slice(0, 4);

export function categoryById(id: string): ServiceCategory | undefined {
  const canonical = SERVICE_CATEGORIES.find((c) => c === id);
  if (!canonical) return undefined;
  return ALL_SERVICE_CATEGORIES.find((c) => c.id === canonical);
}
