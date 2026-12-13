// Los saldos del servidor ya incluyen la compensación. Aquí solo se proyectan movimientos futuros.
window.Fondos = (() => {
  const centavos = monto => Math.round(Number(monto || 0) * 100);
  function calcular(bancos, movimientos = []) {
    const buscar = patron => bancos.filter(b => patron.test(b.nombre || b.banco));
    const bam = buscar(/bam/i), rural = buscar(/banrural/i);
    if (bam.length !== 1 || rural.length !== 1 || bam[0].idBanco === rural[0].idBanco) return null;
    let capital = centavos(bam[0].capital), ganancia = centavos(rural[0].ganancia);
    for (const movimiento of movimientos) {
      if (movimiento.idBanco === bam[0].idBanco) capital += centavos(movimiento.capital);
      if (movimiento.idBanco === rural[0].idBanco) ganancia += centavos(movimiento.ganancia);
    }
    if (capital < 0 || ganancia < 0 || centavos(bam[0].ganancia) < 0 || centavos(rural[0].capital) < 0) return null;
    const diferencia = ganancia - capital;
    return {
      banrural: rural[0].idBanco,
      origen: diferencia > 0 ? rural[0].idBanco : bam[0].idBanco,
      destino: diferencia > 0 ? bam[0].idBanco : rural[0].idBanco,
      fondo: diferencia > 0 ? 'Ganancia' : 'Capital',
      monto: Math.abs(diferencia) / 100,
      compensado: centavos(rural[0].ajusteCapital) / 100,
      adicional: Math.min(capital, ganancia) / 100
    };
  }
  function resumen(plan, moneda) {
    if (!plan) return 'Revisa las cuentas y los saldos de BAM y Banrural.';
    if (!plan.monto) return 'No hace falta transferir entre bancos.';
    return plan.fondo === 'Ganancia'
      ? moneda.format(plan.monto) + ' de Banrural a BAM (ganancia).'
      : moneda.format(plan.monto) + ' de capital en BAM. Se compensará con las próximas ganancias en Banrural.';
  }
  return { calcular, resumen, centavos };
})();
