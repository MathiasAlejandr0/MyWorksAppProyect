import { lazy, Suspense, useEffect, useRef, useState } from 'react';
import { Link } from 'react-router-dom';
import { ChevronDown, MapPin, Search as SearchIcon } from 'lucide-react';
import { categoriesWithPros, jobStatusLabel } from '@myworksapp/shared';
import {
  ALL_SERVICE_CATEGORIES,
  type ServiceCategory,
} from '../data/serviceCategories';

const AuthModal = lazy(() =>
  import('../components/AuthModal').then((m) => ({ default: m.AuthModal })),
);

const NATIONAL_COMUNAS = [
  'Todo Chile',
  'Providencia',
  'Santiago',
  'Las Condes',
  'Ñuñoa',
  'Viña del Mar',
  'Valparaíso',
  'Concepción',
  'La Serena',
  'Antofagasta',
  'Temuco',
  'Valdivia',
  'Rancagua',
  'Talca',
  'Punta Arenas',
] as const;

type ShowcaseItem = {
  id: string;
  categoryId: string;
  name: string;
  rating: string;
  tradeDesc: string;
  availability: string;
  availableToday: boolean;
  comuna: string;
  price: string;
  unit: string;
  photo: string;
};

const NATIONAL_SHOWCASE: ShowcaseItem[] = [
  {
    id: 'gas-1',
    categoryId: 'gasfiteria',
    name: 'Carlos Méndez',
    rating: '4,9',
    tradeDesc: 'Gas y calefont · Licencia SEC vigente',
    availability: 'Disponible hoy · 15:00',
    availableToday: true,
    comuna: 'Providencia',
    price: '$38.000',
    unit: 'por visita',
    photo: '/profesionales/carlos-mendez-calefont.webp',
  },
  {
    id: 'plom-1',
    categoryId: 'plomeria',
    name: 'Rodrigo Paredes',
    rating: '4,8',
    tradeDesc: 'Agua y grifería · Reparaciones',
    availability: 'Disponible hoy · 16:30',
    availableToday: true,
    comuna: 'Viña del Mar',
    price: '$35.000',
    unit: 'por visita',
    photo: '/categories/plomeria.webp',
  },
  {
    id: 'elec-1',
    categoryId: 'electricidad',
    name: 'Camilo Navarro',
    rating: '4,9',
    tradeDesc: 'Electricidad · Licencia SEC vigente',
    availability: 'Disponible mañana · 09:30',
    availableToday: false,
    comuna: 'Concepción',
    price: '$42.000',
    unit: 'por visita',
    photo: '/categories/electricidad-instalacion.webp',
  },
  {
    id: 'limp-1',
    categoryId: 'limpieza',
    name: 'Patricia Soto',
    rating: '5,0',
    tradeDesc: 'Limpieza profunda de hogar',
    availability: 'Disponible hoy · 14:00',
    availableToday: true,
    comuna: 'La Serena',
    price: '$32.000',
    unit: 'por jornada',
    photo: '/categories/limpieza.webp',
  },
  {
    id: 'jard-1',
    categoryId: 'jardineria',
    name: 'Héctor Morales',
    rating: '4,9',
    tradeDesc: 'Jardinería · Poda y mantención',
    availability: 'Disponible hoy · 17:00',
    availableToday: true,
    comuna: 'Temuco',
    price: '$30.000',
    unit: 'por visita',
    photo: '/categories/jardineria-mantencion.webp',
  },
  {
    id: 'arm-1',
    categoryId: 'ensamblaje',
    name: 'Diego Fuentes',
    rating: '4,8',
    tradeDesc: 'Armado de muebles y estanterías',
    availability: 'Disponible mañana · 10:00',
    availableToday: false,
    comuna: 'Ñuñoa',
    price: '$28.000',
    unit: 'por visita',
    photo: '/categories/armado.webp',
  },
  {
    id: 'pint-1',
    categoryId: 'pintura',
    name: 'Marcela Rojas',
    rating: '4,9',
    tradeDesc: 'Pintura de interiores y fachadas',
    availability: 'Disponible mañana · 11:00',
    availableToday: false,
    comuna: 'Valdivia',
    price: '$45.000',
    unit: 'por jornada',
    photo: '/categories/pintura-rodillo.webp',
  },
  {
    id: 'clim-1',
    categoryId: 'climatizacion',
    name: 'Andrés Silva',
    rating: '4,9',
    tradeDesc: 'Climatización · Aire acondicionado',
    availability: 'Disponible hoy · 16:00',
    availableToday: true,
    comuna: 'Antofagasta',
    price: '$40.000',
    unit: 'por visita',
    photo: '/categories/climatizacion-aire.webp',
  },
];

type LandingHomeProps = {
  activeNav: string;
  setActiveNav: (value: 'servicios' | 'como-funciona') => void;
  profile: { name: string } | null;
  setShowAuth: (open: boolean) => void;
  logout: () => void;
  authError: string | null;
  clearError: () => void;
  goToCategories: () => void;
  openCategory: (cat: ServiceCategory) => void;
  onSearch?: (query: string) => void;
  showAuth: boolean;
  authInitialEmail?: string;
  availableCategoryIds: ReadonlySet<string> | null;
  checkoutNotice?: string | null;
  clearCheckoutNotice?: () => void;
  onShowOrders?: () => void;
  orders?: { id: string; status: string; address: string | null; description: string | null }[] | null;
  ordersError?: string | null;
  onOpenOrder?: (jobId: string) => void;
  onCloseOrders?: () => void;
};

export function LandingHome({
  setActiveNav,
  profile,
  setShowAuth,
  logout,
  authError,
  clearError,
  goToCategories,
  openCategory,
  onSearch,
  showAuth,
  authInitialEmail = '',
  availableCategoryIds,
  checkoutNotice = null,
  clearCheckoutNotice,
  onShowOrders,
  orders = null,
  ordersError = null,
  onOpenOrder,
  onCloseOrders,
}: LandingHomeProps) {
  const [selectedTradeId, setSelectedTradeId] = useState<string>('gasfiteria');
  const [selectedComuna, setSelectedComuna] = useState<string>('Todo Chile');
  const [searchText, setSearchText] = useState<string>('');
  const [openPicker, setOpenPicker] = useState<'header' | 'search' | null>(null);
  const [isMobileSearch, setIsMobileSearch] = useState(
    () => typeof window !== 'undefined' && window.matchMedia('(max-width: 640px)').matches,
  );
  const tradesWrapRef = useRef<HTMLDivElement>(null);
  const [tradesFade, setTradesFade] = useState(false);

  const visibleTrades = categoriesWithPros(ALL_SERVICE_CATEGORIES, availableCategoryIds);
  const trades = visibleTrades.length > 0 ? visibleTrades : ALL_SERVICE_CATEGORIES;
  const activeTrade = trades.find((t) => t.id === selectedTradeId) ?? trades[0];

  useEffect(() => {
    const media = window.matchMedia('(max-width: 640px)');
    const update = () => setIsMobileSearch(media.matches);
    update();
    media.addEventListener('change', update);
    return () => media.removeEventListener('change', update);
  }, []);

  useEffect(() => {
    const el = tradesWrapRef.current;
    if (!el) return;
    const update = () => {
      const remaining = el.scrollWidth - el.clientWidth - el.scrollLeft;
      setTradesFade(el.scrollWidth > el.clientWidth + 1 && remaining > 1);
    };
    update();
    el.addEventListener('scroll', update, { passive: true });
    const observer = new ResizeObserver(update);
    observer.observe(el);
    if (el.firstElementChild) observer.observe(el.firstElementChild);
    return () => {
      el.removeEventListener('scroll', update);
      observer.disconnect();
    };
  }, [trades.length, selectedTradeId]);

  const handleSelectComuna = (comuna: string) => {
    setSelectedComuna(comuna);
    setOpenPicker(null);
  };

  const handleSearchSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const q = searchText.trim() || activeTrade.searchQuery;
    if (onSearch) {
      onSearch(q);
    } else {
      openCategory(activeTrade);
    }
  };

  const orderedShowcase = [...NATIONAL_SHOWCASE].sort((a, b) => {
    const aMatch = a.categoryId === activeTrade.id ? 0 : 1;
    const bMatch = b.categoryId === activeTrade.id ? 0 : 1;
    return aMatch - bMatch;
  });

  const zoneLabel = selectedComuna === 'Todo Chile' ? 'tu zona' : selectedComuna;

  return (
    <div className="v4-page-shell">
      <header className="web-header">
        <div className="web-header-inner">
          <div className="web-brand-group">
            <a href="#inicio" className="web-brand-link" aria-label="MyWorksApp Inicio">
              <img src="/brand/mark.svg" alt="" width={30} height={30} aria-hidden />
              <span>MyWorksApp</span>
            </a>

            <span className="web-brand-sep" aria-hidden />

            <div className="web-zone-picker">
              <button
                type="button"
                className="web-zone-btn"
                aria-expanded={openPicker === 'header'}
                aria-haspopup="listbox"
                onClick={() => setOpenPicker(openPicker === 'header' ? null : 'header')}
              >
                <MapPin size={15} aria-hidden />
                <span>{selectedComuna}</span>
                <ChevronDown size={14} aria-hidden />
              </button>

              {openPicker === 'header' && (
                <div className="web-comuna-popover" role="listbox" aria-label="Seleccionar comuna">
                  {NATIONAL_COMUNAS.map((comuna) => (
                    <button
                      key={comuna}
                      type="button"
                      role="option"
                      aria-selected={selectedComuna === comuna}
                      className={selectedComuna === comuna ? 'web-comuna-option is-active' : 'web-comuna-option'}
                      onClick={() => handleSelectComuna(comuna)}
                    >
                      <span>{comuna}</span>
                    </button>
                  ))}
                </div>
              )}
            </div>
          </div>

          <nav className="web-nav" aria-label="Navegación principal">
            <a
              href="#como-funciona"
              className="web-nav-link"
              onClick={() => setActiveNav('como-funciona')}
            >
              Cómo funciona
            </a>
            <Link to="/trabaja" className="web-nav-link">
              Ofrece tus servicios
            </Link>

            {profile ? (
              <>
                <button
                  type="button"
                  className="web-nav-link"
                  onClick={() => onShowOrders?.()}
                >
                  Mis pedidos
                </button>
                <button
                  type="button"
                  className="web-login-btn"
                  onClick={() => void logout()}
                >
                  Salir
                </button>
              </>
            ) : (
              <button
                type="button"
                className="web-login-btn"
                onClick={() => setShowAuth(true)}
              >
                Ingresar
              </button>
            )}
          </nav>
        </div>
      </header>

      <section id="inicio" className="web-hero" aria-labelledby="v4-hero-title">
        <div className="web-hero-inner">
          <h1 id="v4-hero-title" className="web-hero-title">
            Profesionales de confianza para tu hogar
          </h1>
          <p className="web-hero-sub">
            Oficios verificados con precio claro y pago protegido con PIN al llegar.
          </p>

          <form className="web-search" role="search" onSubmit={handleSearchSubmit}>
            <div className="web-search-field">
              <SearchIcon size={18} color="#3E4C5E" aria-hidden />
              <label htmlFor="v4-search-input" className="sr-only">
                Buscar servicio
              </label>
              <input
                id="v4-search-input"
                type="search"
                className="web-search-input"
                placeholder={isMobileSearch ? '¿Qué servicio necesitas?' : '¿Qué servicio necesitas? Ej.: calefont, llave'}
                value={searchText}
                onChange={(e) => setSearchText(e.target.value)}
              />
            </div>

            <span className="web-search-sep" aria-hidden />

            <div className="web-search-comuna-wrap">
              <button
                type="button"
                className="web-search-comuna"
                aria-expanded={openPicker === 'search'}
                aria-haspopup="listbox"
                onClick={() => setOpenPicker(openPicker === 'search' ? null : 'search')}
              >
                <span>Comuna:</span>
                <strong>{selectedComuna === 'Todo Chile' ? 'Tu comuna' : selectedComuna}</strong>
                <ChevronDown size={15} color="#0B2239" aria-hidden />
              </button>

              {openPicker === 'search' && (
                <div className="web-comuna-popover" role="listbox" aria-label="Seleccionar comuna en buscador">
                  {NATIONAL_COMUNAS.map((comuna) => (
                    <button
                      key={comuna}
                      type="button"
                      role="option"
                      aria-selected={selectedComuna === comuna}
                      className={selectedComuna === comuna ? 'web-comuna-option is-active' : 'web-comuna-option'}
                      onClick={() => handleSelectComuna(comuna)}
                    >
                      <span>{comuna}</span>
                    </button>
                  ))}
                </div>
              )}
            </div>

            <button type="submit" className="web-search-btn">
              Buscar
            </button>
          </form>

          <div ref={tradesWrapRef} className={tradesFade ? 'web-trades-wrap has-more' : 'web-trades-wrap'}>
            <div className="web-trades" role="tablist" aria-label="Oficios disponibles">
              {trades.map((trade, index) => {
                const isActive = trade.id === activeTrade.id;
                const nextExists = index < trades.length - 1;
                const showSep = nextExists && !isActive;
                return (
                  <span key={trade.id} style={{ display: 'inline-flex', alignItems: 'center' }}>
                    <button
                      type="button"
                      role="tab"
                      aria-selected={isActive}
                      className={isActive ? 'web-trade active' : 'web-trade'}
                      onClick={() => setSelectedTradeId(trade.id)}
                    >
                      {trade.title}
                    </button>
                    {showSep && <span className="web-trade-sep" aria-hidden />}
                  </span>
                );
              })}
            </div>
          </div>
        </div>
      </section>

      {checkoutNotice && (
        <div className="v4-notice-bar" role="status">
          <span>{checkoutNotice}</span>
          {clearCheckoutNotice && (
            <button type="button" className="web-trade" onClick={clearCheckoutNotice}>
              Cerrar
            </button>
          )}
        </div>
      )}

      {authError && (
        <div className="v4-notice-bar" role="alert">
          <span>{authError}</span>
          <button type="button" className="web-trade" onClick={clearError}>
            Cerrar
          </button>
        </div>
      )}

      {orders !== null && (
        <section className="v4-orders-panel" aria-label="Mis pedidos">
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
            <h2 className="web-section-title">Mis pedidos</h2>
            <button type="button" className="web-trade" onClick={onCloseOrders}>
              Cerrar
            </button>
          </div>
          {ordersError && <p>{ordersError}</p>}
          {orders.length === 0 ? (
            <p style={{ marginTop: 8, color: 'var(--muted)' }}>
              Aún no tienes pedidos activos.
            </p>
          ) : (
            <ul className="v4-orders-list">
              {orders.map((order) => (
                <li key={order.id}>
                  <button
                    type="button"
                    className="v4-order-item"
                    onClick={() => onOpenOrder?.(order.id)}
                  >
                    <span>
                      <strong>{order.description || 'Servicio solicitado'}</strong>
                      {order.address ? ' · ' + order.address : ''}
                    </span>
                    <span className="v4-tabular">{jobStatusLabel(order.status)}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </section>
      )}

      <main id="categorias" className="web-main">
        <div className="web-section-head">
          <h2 className="web-section-title web-feed-title">
            <span>{activeTrade.title}</span>
            <span className="web-feed-title-sep">{" · "}</span>
            <span>Disponibles en {zoneLabel}</span>
          </h2>
          <div className="web-pin-note">
            <svg
              width="16"
              height="16"
              viewBox="0 0 24 24"
              fill="none"
              stroke="#0B2239"
              strokeWidth="1.9"
              strokeLinecap="round"
              strokeLinejoin="round"
              aria-hidden="true"
            >
              <path d="M12 3 4.5 6v5.2c0 4.6 3.1 8.3 7.5 9.8 4.4-1.5 7.5-5.2 7.5-9.8V6L12 3Z" />
              <path d="m8.8 12.1 2.2 2.2 4.3-4.4" />
            </svg>
            <span>
              <strong>Pago protegido</strong> con PIN al llegar
            </span>
          </div>
        </div>

        <div className="web-grid">
          {orderedShowcase.map((item) => {
            const cat =
              ALL_SERVICE_CATEGORIES.find((c) => c.id === item.categoryId) ?? activeTrade;
            const displayComuna =
              selectedComuna === 'Todo Chile' ? item.comuna : selectedComuna;
            return (
              <button
                key={item.id}
                type="button"
                className="web-listing"
                onClick={() => openCategory(cat)}
              >
                <div className="photo-frame web-listing-photo">
                  <img
                    src={item.photo}
                    alt={item.name + ' — ' + item.tradeDesc}
                    loading="lazy"
                    decoding="async"
                  />
                </div>
                <div className="web-listing-meta">
                  <div className="web-listing-top">
                    <span className="web-listing-name">{item.name}</span>
                    <span className="web-listing-rating v4-tabular">
                      <span aria-hidden="true">★</span> {item.rating}
                    </span>
                  </div>
                  <p className="web-listing-desc">{item.tradeDesc}</p>
                  <p className="web-avail-row v4-tabular">
                    {item.availableToday && <span className="web-avail-dot" aria-hidden />}
                    <span className={item.availableToday ? 'web-avail-today' : ''}>
                      {item.availability}
                    </span>
                    <span>· {displayComuna}</span>
                  </p>
                  <p className="web-listing-price v4-tabular">
                    <strong>{item.price}</strong>
                    <span>{item.unit}</span>
                  </p>
                </div>
              </button>
            );
          })}
        </div>
      </main>

      <section id="como-funciona" className="v4-how-band" aria-labelledby="v4-how-title">
        <div className="v4-how-inner">
          <div className="v4-how-head">
            <div>
              <h2 id="v4-how-title">Cómo funciona el Pago protegido con PIN</h2>
              <p>
                Sin sorpresas ni letras chicas: conoces el precio antes de agendar y tu dinero solo
                se libera cuando confirmas que el trabajo quedó bien.
              </p>
            </div>
            <button type="button" className="v4-cta-primary" onClick={goToCategories}>
              Explorar los 12 oficios
            </button>
          </div>

          <div className="v4-how-steps">
            <div className="v4-how-step">
              <span className="v4-how-num v4-tabular">PASO 01</span>
              <h3>Elige oficio y horario</h3>
              <p>
                Revisa profesionales verificados con identidad validada, licencia SEC cuando
                corresponde y precio claro desde el inicio.
              </p>
            </div>
            <div className="v4-how-step">
              <span className="v4-how-num v4-tabular">PASO 02</span>
              <h3>Entrega tu PIN al llegar</h3>
              <p>
                Pagas con Transbank (débito, crédito o CuentaRUT). El profesional ingresa tu PIN de
                inicio al llegar a tu domicilio.
              </p>
            </div>
            <div className="v4-how-step">
              <span className="v4-how-num v4-tabular">PASO 03</span>
              <h3>Confirma y se libera el pago</h3>
              <p>
                Al terminar el trabajo, confirmas tu conformidad. Cuentas con 5 días corridos para
                revisar o abrir un reclamo con revisión humana.
              </p>
            </div>
          </div>
        </div>
      </section>

      {showAuth && (
        <Suspense fallback={null}>
          <AuthModal
            open={showAuth}
            initialEmail={authInitialEmail}
            onClose={() => setShowAuth(false)}
          />
        </Suspense>
      )}
    </div>
  );
}
