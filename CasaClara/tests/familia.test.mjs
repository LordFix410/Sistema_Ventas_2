import { test } from 'node:test';
import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { readFileSync } from 'node:fs';

function hogar(t) {
  const db = new DatabaseSync(':memory:');
  t.after(() => db.close());
  db.exec(readFileSync(new URL('../migrations/0001_familia.sql', import.meta.url), 'utf8'));
  db.exec(`
    INSERT INTO integrante(id,nombre) VALUES(1,'Jair'),(2,'Mamá'),(3,'Papá');
    INSERT INTO vehiculo VALUES(1,'Moto roja','moto'),(2,'Moto azul','moto');
    INSERT INTO compromiso VALUES(1,1,'Casa','2026-12-01','2026-12-05','fijo',100000);
    INSERT INTO obligacion VALUES(1,'Taller','2026-12-01','2026-12-10',50000,'pago');
    INSERT INTO prestamo VALUES(1,'Banco','Familia',100000,'2026-12-01');
  `);
  const add = db.prepare(`INSERT INTO movimiento(clave_unica,registrado_por,pagado_por,receptor,fecha,
    clase,concepto,importe,tratamiento,compromiso_id,obligacion_id,vehiculo_id,prestamo_id,abono_capital)
    VALUES(?,1,?,?,'2026-12-04',?,'Prueba',?,?,?,?,?,?,?)`);
  function registrar(key, tipo, cantidad, uso, {persona=1,receptor=null, cuota=null, gasto=null, moto=null, credito=null, capital=0}={}) {
    add.run(key,persona,receptor,tipo,cantidad,uso,cuota,gasto,moto,credito,capital);
  }
  function confirmar(key,persona=2) {
    return db.prepare("UPDATE movimiento SET estado='confirmado',confirmado_por=?,confirmado_utc=CURRENT_TIMESTAMP WHERE clave_unica=? AND estado='pendiente'").run(persona,key).changes;
  }
  return {db,registrar,confirmar,ver:sql=>db.prepare('SELECT * FROM '+sql).get()};
}

test('Gasolina por moto y persona. Registrar no reduce cuota',t=>{
  const {registrar,confirmar,ver}=hogar(t);
  registrar('a','combustible',7500,'solo_registro',{moto:1});
  registrar('b','combustible',4000,'extra',{moto:1});
  registrar('c','combustible',3000,'fondo_familiar',{moto:1,persona:3});
  registrar('d','combustible',6000,'cuota',{moto:2,cuota:1});
  for(const key of ['a','b','c']) confirmar(key);
  assert.equal(ver('aportes').exigible,100000);
  const fila=ver('combustible_mes WHERE pagado_por=1 AND vehiculo_id=1');
  assert.deepEqual([fila.cargas,fila.total,fila.extras],[2,11500,4000]);
  assert.equal(ver('combustible_mes WHERE pagado_por=3').del_fondo,3000);
  confirmar('d');
  assert.equal(ver('aportes').exigible,94000);
  assert.throws(()=>registrar('e','combustible',5000,'cuota',{moto:1,persona:3,cuota:1}));
});

test('Aporte extra para mamá, sin adelantar enero ni duplicar la entrega',t=>{
  const {registrar,confirmar,ver}=hogar(t);
  registrar('1','entrega',100000,'cuota',{receptor:2,cuota:1});
  registrar('2','entrega',20000,'extra',{receptor:2});
  assert.throws(()=>confirmar('1',1));
  assert.equal(ver('aportes').aportado,0);
  assert.equal(confirmar('1'),1);
  assert.equal(confirmar('1'),0);
  confirmar('2');
  assert.equal(ver('aportes').aportado,100000);
  assert.throws(()=>registrar('2','entrega',20000,'extra',{receptor:2}));
});

test('Entregar para el taller no implica que ya se pagó',t=>{
  const {registrar,confirmar,ver,db}=hogar(t);
  registrar('1','entrega',50000,'cuota',{receptor:3,cuota:1,gasto:1});
  confirmar('1',3);
  assert.equal(ver('obligaciones_mes').pendiente,50000);
  registrar('2','mantenimiento',50000,'fondo_familiar',{persona:3,gasto:1,moto:1});
  confirmar('2',3);
  assert.equal(ver('obligaciones_mes').pendiente,0);
  assert.equal(ver('aportes').aportado,50000);
  db.exec("UPDATE movimiento SET estado='revertido' WHERE clave_unica='2'");
  assert.equal(ver('obligaciones_mes').pendiente,50000);
});

test('Préstamo con intereses y límite al capital',t=>{
  const {registrar,confirmar,ver}=hogar(t);
  registrar('1','cuota_prestamo',25000,'fondo_familiar',{credito:1,capital:20000});
  confirmar('1');
  assert.equal(ver('deuda').saldo,80000);
  assert.equal(ver('deuda').intereses_y_cargos,5000);
  registrar('2','cuota_prestamo',90000,'fondo_familiar',{credito:1,capital:90000});
  assert.throws(()=>confirmar('2'),/capital pendiente/);
  assert.equal(ver('deuda').saldo,80000);
});
