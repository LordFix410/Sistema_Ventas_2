-- Prototipo local para un hogar. Importes en centavos de quetzal.
PRAGMA foreign_keys = ON;

CREATE TABLE integrante (
  id INTEGER PRIMARY KEY,
  nombre TEXT NOT NULL,
  activo INTEGER NOT NULL DEFAULT 1 CHECK (activo IN (0,1))
) STRICT;

CREATE TABLE vehiculo (
  id INTEGER PRIMARY KEY,
  nombre TEXT NOT NULL UNIQUE,
  tipo TEXT NOT NULL
) STRICT;

-- Instancias por periodo. El importe no se recalcula al cambiar la regla futura.
CREATE TABLE compromiso (
  id INTEGER PRIMARY KEY,
  integrante_id INTEGER NOT NULL REFERENCES integrante,
  concepto TEXT NOT NULL,
  mes TEXT NOT NULL CHECK (mes IS date(mes, 'start of month')),
  vence TEXT CHECK (vence IS NULL OR vence IS date(vence)),
  modalidad TEXT NOT NULL CHECK (modalidad IN ('fijo','flexible','voluntario')),
  meta INTEGER NOT NULL CHECK (meta >= 0),
  UNIQUE(integrante_id, concepto, mes)
) STRICT;

CREATE TABLE obligacion (
  id INTEGER PRIMARY KEY,
  concepto TEXT NOT NULL,
  mes TEXT NOT NULL CHECK (mes IS date(mes, 'start of month')),
  vence TEXT CHECK (vence IS NULL OR vence IS date(vence)),
  importe INTEGER NOT NULL CHECK (importe > 0),
  cumplimiento TEXT NOT NULL CHECK (cumplimiento IN ('entrega','pago'))
) STRICT;

-- Un préstamo es un saldo de referencia, no un aporte. Las cuotas se enlazan
-- a obligaciones del mes solo cuando corresponde cubrirlas con dinero familiar.
CREATE TABLE prestamo (
  id INTEGER PRIMARY KEY,
  acreedor TEXT NOT NULL,
  deudor TEXT NOT NULL,
  capital_inicial INTEGER NOT NULL CHECK (capital_inicial > 0),
  fecha TEXT NOT NULL CHECK (fecha IS date(fecha)),
  CHECK (acreedor <> deudor)
) STRICT;

CREATE TABLE movimiento (
  id INTEGER PRIMARY KEY,
  clave_unica TEXT NOT NULL UNIQUE CHECK (length(trim(clave_unica)) > 0),
  registrado_por INTEGER NOT NULL REFERENCES integrante,
  pagado_por INTEGER NOT NULL REFERENCES integrante,
  receptor INTEGER REFERENCES integrante,
  fecha TEXT NOT NULL CHECK (fecha IS date(fecha)),
  creado_utc TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  estado TEXT NOT NULL DEFAULT 'pendiente' CHECK (estado IN ('pendiente','confirmado','revertido','rechazado')),
  confirmado_por INTEGER REFERENCES integrante,
  confirmado_utc TEXT,
  clase TEXT NOT NULL CHECK (clase IN ('entrega','combustible','mantenimiento','otro','cuota_prestamo')),
  concepto TEXT NOT NULL,
  importe INTEGER NOT NULL CHECK (importe > 0),
  tratamiento TEXT NOT NULL CHECK (tratamiento IN ('cuota','extra','fondo_familiar','solo_registro')),
  compromiso_id INTEGER REFERENCES compromiso,
  obligacion_id INTEGER REFERENCES obligacion,
  vehiculo_id INTEGER REFERENCES vehiculo,
  prestamo_id INTEGER REFERENCES prestamo,
  abono_capital INTEGER NOT NULL DEFAULT 0 CHECK (abono_capital BETWEEN 0 AND importe),
  CHECK ((tratamiento='cuota') = (compromiso_id IS NOT NULL)),
  CHECK (tratamiento <> 'solo_registro' OR obligacion_id IS NULL),
  CHECK (clase <> 'combustible' OR vehiculo_id IS NOT NULL),
  CHECK ((clase='cuota_prestamo') = (prestamo_id IS NOT NULL)),
  CHECK (prestamo_id IS NOT NULL OR abono_capital=0),
  CHECK (clase <> 'entrega' OR (receptor IS NOT NULL AND receptor<>pagado_por)),
  CHECK (estado <> 'confirmado' OR (confirmado_por IS NOT NULL AND confirmado_utc IS NOT NULL)),
  CHECK (estado <> 'confirmado' OR clase <> 'entrega' OR confirmado_por=receptor),
  FOREIGN KEY (compromiso_id,pagado_por) REFERENCES compromiso(id,integrante_id)
) STRICT;
CREATE UNIQUE INDEX titular_compromiso ON compromiso(id,integrante_id);
CREATE INDEX por_vehiculo ON movimiento(vehiculo_id,fecha,estado);
CREATE INDEX por_compromiso ON movimiento(compromiso_id,estado);
CREATE INDEX por_obligacion ON movimiento(obligacion_id,estado);
CREATE INDEX por_prestamo ON movimiento(prestamo_id,estado);

CREATE VIEW aportes AS
SELECT c.id,c.integrante_id,c.mes,c.concepto,c.modalidad,c.vence,c.meta,
  coalesce(sum(m.importe),0) aportado,
  CASE WHEN c.modalidad='fijo' THEN max(0,c.meta-coalesce(sum(m.importe),0)) ELSE 0 END exigible
FROM compromiso c LEFT JOIN movimiento m ON m.compromiso_id=c.id AND m.estado='confirmado'
GROUP BY c.id;

CREATE VIEW combustible_mes AS
SELECT substr(m.fecha,1,7) mes, m.vehiculo_id, m.pagado_por, count(*) cargas,
  sum(importe) total,
  sum(CASE WHEN tratamiento='fondo_familiar' THEN importe ELSE 0 END) del_fondo,
  sum(CASE WHEN tratamiento='extra' THEN importe ELSE 0 END) extras,
  sum(CASE WHEN tratamiento='cuota' THEN importe ELSE 0 END) a_cuota
FROM movimiento m WHERE m.estado='confirmado' AND m.clase='combustible'
GROUP BY substr(m.fecha,1,7),m.vehiculo_id,m.pagado_por;

CREATE VIEW obligaciones_mes AS
SELECT o.id,o.mes,o.concepto,o.importe,o.vence,
 coalesce(sum(m.importe),0) cubierto, max(0,o.importe-coalesce(sum(m.importe),0)) pendiente
FROM obligacion o LEFT JOIN movimiento m ON m.obligacion_id=o.id AND m.estado='confirmado'
 AND ((o.cumplimiento='entrega' AND m.clase='entrega') OR
      (o.cumplimiento='pago' AND m.clase<>'entrega'))
GROUP BY o.id;

CREATE VIEW deuda AS
SELECT p.id,p.acreedor,p.deudor,p.capital_inicial,
 p.capital_inicial-coalesce(sum(m.abono_capital),0) saldo,
 coalesce(sum(m.importe-m.abono_capital),0) intereses_y_cargos
FROM prestamo p LEFT JOIN movimiento m ON m.prestamo_id=p.id AND m.estado='confirmado'
GROUP BY p.id;

CREATE TRIGGER limite_prestamo_al_insertar BEFORE INSERT ON movimiento
WHEN NEW.estado='confirmado' AND NEW.abono_capital > (SELECT saldo FROM deuda WHERE id=NEW.prestamo_id)
BEGIN SELECT RAISE(ABORT,'El abono supera el capital pendiente'); END;
CREATE TRIGGER limite_prestamo_al_confirmar BEFORE UPDATE ON movimiento
WHEN NEW.estado='confirmado' AND NEW.prestamo_id IS NOT NULL AND
 NEW.abono_capital + coalesce((SELECT sum(abono_capital) FROM movimiento
   WHERE prestamo_id=NEW.prestamo_id AND estado='confirmado' AND id<>OLD.id),0)
 > (SELECT capital_inicial FROM prestamo WHERE id=NEW.prestamo_id)
BEGIN SELECT RAISE(ABORT,'El abono supera el capital pendiente'); END;

