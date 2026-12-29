import { Link } from 'react-router-dom';
import { APP_COMMIT, PUBLIC_SITE_URL } from '../site';

export function SiteFooter() {
  return (
    <footer className="v4-footer">
      <div className="v4-footer-inner">
        <div className="v4-footer-brand">
          <div className="v4-footer-brand-row">
            <img src="/brand/mark.svg" alt="" width={28} height={28} aria-hidden />
            <strong>MyWorksApp</strong>
          </div>
          <p>
            Profesionales de confianza para tu hogar en todo Chile. Oficios verificados con precio
            claro y pago protegido con PIN al llegar.
          </p>
          <p className="v4-footer-site">
            <a href={PUBLIC_SITE_URL}>{PUBLIC_SITE_URL.replace('https://', '')}</a>
          </p>
        </div>

        <nav className="v4-footer-nav" aria-label="Información legal y cuenta">
          <Link to="/terminos">Términos y condiciones</Link>
          <Link to="/privacidad">Política de privacidad</Link>
          <Link to="/aviso-legal">Pago protegido y aviso legal</Link>
          <Link to="/trabaja">Ofrece tus servicios</Link>
          <Link to="/cuenta">Mi cuenta</Link>
        </nav>

        <div className="v4-footer-meta">
          <p>Pagos procesados por Transbank (Webpay · Débito, crédito o CuentaRUT).</p>
          <p className="v4-footer-version">Versión {APP_COMMIT}</p>
        </div>
      </div>
    </footer>
  );
}
