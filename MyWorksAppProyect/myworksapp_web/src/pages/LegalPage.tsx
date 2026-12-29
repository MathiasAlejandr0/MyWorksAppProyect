import { Link } from 'react-router-dom';
import { SiteFooter } from '../components/SiteFooter';
import { usePageMeta } from '../hooks/usePageMeta';
import { ACADEMIC_META_DESCRIPTION } from '../legal/academicCopy';

type Kind = 'aviso' | 'terminos' | 'privacidad';

const TITLES: Record<Kind, string> = {
  aviso: 'Pago protegido y aviso legal',
  terminos: 'Términos y condiciones',
  privacidad: 'Política de privacidad',
};

export function LegalPage({ kind }: { kind: Kind }) {
  usePageMeta(TITLES[kind], ACADEMIC_META_DESCRIPTION);
  return (
    <div className="v4-page-shell">
      <header className="web-header">
        <div className="web-header-inner">
          <div className="web-brand-group">
            <Link to="/" className="web-brand-link" aria-label="Volver al inicio de MyWorksApp">
              <img src="/brand/mark.svg" alt="" width={30} height={30} aria-hidden />
              <span>MyWorksApp</span>
            </Link>
          </div>
          <nav className="web-nav" aria-label="Navegación legal">
            <Link to="/" className="web-nav-link">
              Volver al inicio
            </Link>
          </nav>
        </div>
      </header>

      <main className="v4-legal-main">
        <p className="v4-legal-kicker">MARCO LEGAL Y TRANSPARENCIA · CHILE</p>
        <h1>{TITLES[kind]}</h1>
        {kind === 'privacidad' ? (
          <PrivacyBody />
        ) : kind === 'aviso' ? (
          <ProtectedPaymentBody />
        ) : (
          <TermsBody />
        )}
        <p className="v4-legal-back">
          <Link to="/">← Volver al inicio</Link>
        </p>
      </main>
      <SiteFooter />
    </div>
  );
}

function ProtectedPaymentBody() {
  return (
    <>
      <h2>¿Cómo funciona el Pago protegido con PIN?</h2>
      <p>
        Al confirmar tu pedido en MyWorksApp, pagas de forma segura a través de Transbank (débito,
        crédito o CuentaRUT). Tu dinero queda retenido hasta que el profesional ingrese tu PIN de
        llegada y tú confirmes que el trabajo quedó bien.
      </p>
      <h2>Plazos de confirmación y liberación</h2>
      <p>
        Una vez que el profesional marca el servicio como terminado, cuentas con hasta{' '}
        <strong>5 días corridos (120 horas)</strong> para confirmar conformidad o abrir un reclamo,
        con recordatorios a las 24, 72 y 96 horas. Si abres un reclamo, el pago permanece retenido
        mientras nuestro equipo realiza una revisión humana.
      </p>
      <h2>Alcance del sello Profesional Verificado</h2>
      <p>
        El sello <strong>Profesional Verificado</strong> indica que el trabajador validó su
        identidad con RUT y cédula de identidad, y en rubros regulados (electricidad y gas y
        calefont) cuenta con licencia SEC vigente verificada. El Pago Protegido no constituye un
        seguro de daños.
      </p>
    </>
  );
}

function TermsBody() {
  return (
    <>
      <h2>1. Objeto y rol de MyWorksApp</h2>
      <p>
        MyWorksApp es una plataforma tecnológica de intermediación que conecta a personas que
        requieren servicios domiciliarios en Chile con profesionales independientes verificados en
        12 oficios del hogar.
      </p>
      <h2>2. Precio claro y Pago protegido con PIN</h2>
      <p>
        Antes de pagar verás el desglose completo: tarifa del servicio, traslado si corresponde y
        cargo por uso de la plataforma. El pago se procesa mediante Transbank y se retiene hasta
        tu confirmación o el cumplimiento del plazo administrativo de 5 días corridos (120 horas),
        con revisión humana ante cualquier reclamo.
      </p>
      <h2>3. Garantía legal y derechos del consumidor (Ley 19.496)</h2>
      <p>
        En conformidad con la Ley N.° 19.496 sobre Protección de los Derechos de los Consumidores,
        cuentas con garantía legal de 30 días hábiles respecto de la prestación deficiente del
        servicio y derecho a información veraz y oportuna.
      </p>
      <h2>4. Habilitaciones por rubro</h2>
      <p>
        Los servicios de <strong>Electricidad</strong> y <strong>Gas y calefont</strong> exigen
        licencia vigente de la Superintendencia de Electricidad y Combustibles (SEC). Para{' '}
        <strong>Mudanza</strong> se solicita declaración de salvoconducto (Ley 20.227) y para{' '}
        <strong>Cerrajería</strong> declaración de propiedad o posesión del inmueble.
      </p>
      <h2>5. Cancelaciones y reembolsos</h2>
      <p>
        Las cancelaciones anticipadas antes de la visita se reembolsan según la ventana de aviso
        previo informada al agendar, procesando las devoluciones por el mismo medio de pago de
        Transbank.
      </p>
    </>
  );
}

function PrivacyBody() {
  return (
    <>
      <h2>1. Protección de datos personales (Ley 19.628 y Ley 21.719)</h2>
      <p>
        Tratamos tus datos personales únicamente para gestionar solicitudes de servicio, validar la
        identidad de profesionales, procesar pagos protegidos con Transbank y atender reclamos o
        soporte.
      </p>
      <h2>2. Datos recopilados y minimización</h2>
      <p>
        Recopilamos datos de contacto, dirección del servicio, historial de pedidos y, en el caso
        de profesionales, antecedentes de verificación de identidad y licencias habilitantes. No
        almacenamos los números completos de tus tarjetas bancarias.
      </p>
      <h2>3. Purga automática de documentos de identidad</h2>
      <p>
        Las fotografías de cédula de identidad y selfie utilizadas para verificar la identidad de
        profesionales se eliminan automáticamente en un plazo máximo de{' '}
        <strong>30 días</strong> desde la resolución de la verificación, conservando únicamente el
        estado de validación y metadatos mínimos de auditoría.
      </p>
      <h2>4. Derechos ARCOP</h2>
      <p>
        Puedes solicitar acceso, rectificación, cancelación, oposición o portabilidad de tus datos
        desde tu cuenta o escribiendo a soporte@myworksapp.cl.
      </p>
    </>
  );
}
