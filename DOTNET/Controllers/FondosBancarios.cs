namespace ImagenPDF.Controllers
{
    internal static class FondosBancarios
    {
        // Recalcular desde el último corte permite revertir movimientos sin duplicar la compensación.
        // Solo cruzamos fondos ya registrados en bancos, nunca efectivo pendiente de depósito.
        internal const string Consulta = @"
DECLARE @corteId int=(SELECT MAX(IdConciliacion) FROM dbo.FIN_CONCILIACION),@corte datetime2(0);
SELECT @corte=FechaRegistro FROM dbo.FIN_CONCILIACION WHERE IdConciliacion=@corteId;
;WITH Saldos AS (
SELECT b.IdBanco,b.Nombre,b.SaldoInicial,b.SaldoCapitalInicial,b.SaldoGananciaInicial,
 CAST(cap.Capital AS decimal(18,2)) Capital,CAST(gan.Ganancia AS decimal(18,2)) Ganancia,
 CASE WHEN UPPER(b.Nombre) LIKE '%BANRURAL%' THEN 'Banrural'
      WHEN UPPER(b.Nombre) LIKE '%BAM%' THEN 'BAM' END Banco
FROM dbo.FIN_BANCO_TEMPORAL b
OUTER APPLY(SELECT COALESCE((SELECT TOP(1) d.SaldoReal FROM dbo.FIN_CONCILIACION_DETALLE d WHERE d.IdConciliacion=@corteId AND d.IdBanco=b.IdBanco AND d.Fondo='Capital'),b.SaldoCapitalInicial)
 +ISNULL((SELECT SUM(l.MontoTotal) FROM dbo.FIN_DEPOSITO_LOTE l WHERE l.IdBanco=b.IdBanco AND l.CapitalDirecto=1 AND l.Anulado=0 AND (@corte IS NULL OR l.FechaRegistro>@corte)),0)
 +ISNULL((SELECT SUM(x.CapitalDepositado) FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=x.IdLote WHERE l.IdBanco=b.IdBanco AND l.Anulado=0 AND (@corte IS NULL OR l.FechaRegistro>@corte)),0)
 +ISNULL((SELECT SUM(r.CapitalAcreditado) FROM dbo.FIN_CIERRE_VENTA_BANCO r WHERE r.IdBanco=b.IdBanco AND r.AfectaSaldo=1 AND (@corte IS NULL OR r.FechaRegistro>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.FIN_TRANSFERENCIA_BANCARIA WHERE IdBancoOrigen=b.IdBanco AND Fondo='Capital' AND AfectaSaldo=1 AND (@corte IS NULL OR FechaRegistro>@corte)),0)
 +ISNULL((SELECT SUM(Monto) FROM dbo.FIN_TRANSFERENCIA_BANCARIA WHERE IdBancoDestino=b.IdBanco AND Fondo='Capital' AND AfectaSaldo=1 AND (@corte IS NULL OR FechaRegistro>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE IdBanco=b.IdBanco AND Anulado=0 AND CuentaOrigen IN ('Capital','Caja') AND (@corte IS NULL OR FechaRegistro>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE IdBanco=b.IdBanco AND Anulado=0 AND CuentaOrigen='Capital' AND (@corte IS NULL OR FechaRegistro>@corte)),0) Capital) cap
OUTER APPLY(SELECT COALESCE((SELECT TOP(1) d.SaldoReal FROM dbo.FIN_CONCILIACION_DETALLE d WHERE d.IdConciliacion=@corteId AND d.IdBanco=b.IdBanco AND d.Fondo='Ganancia'),b.SaldoGananciaInicial)
 +ISNULL((SELECT SUM(x.GananciaDepositada) FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=x.IdLote WHERE l.IdBanco=b.IdBanco AND l.Anulado=0 AND (@corte IS NULL OR l.FechaRegistro>@corte)),0)
 +ISNULL((SELECT SUM(r.GananciaAcreditada) FROM dbo.FIN_CIERRE_VENTA_BANCO r WHERE r.IdBanco=b.IdBanco AND r.AfectaSaldo=1 AND (@corte IS NULL OR r.FechaRegistro>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.FIN_TRANSFERENCIA_BANCARIA WHERE IdBancoOrigen=b.IdBanco AND Fondo IN ('Ganancia','Personal') AND AfectaSaldo=1 AND (@corte IS NULL OR FechaRegistro>@corte)),0)
 +ISNULL((SELECT SUM(Monto) FROM dbo.FIN_TRANSFERENCIA_BANCARIA WHERE IdBancoDestino=b.IdBanco AND Fondo IN ('Ganancia','Personal') AND AfectaSaldo=1 AND (@corte IS NULL OR FechaRegistro>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE IdBanco=b.IdBanco AND Anulado=0 AND CuentaOrigen='Personal' AND (@corte IS NULL OR FechaRegistro>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE IdBanco=b.IdBanco AND Anulado=0 AND CuentaOrigen='Personal' AND (@corte IS NULL OR FechaRegistro>@corte)),0) Ganancia) gan
WHERE b.Activo=1
), Cruce AS (
 SELECT MAX(CASE WHEN Banco='BAM' THEN Capital END) CapitalBam,
        MAX(CASE WHEN Banco='Banrural' THEN Ganancia END) GananciaBanrural
 FROM Saldos
 HAVING COUNT(CASE WHEN Banco='BAM' THEN 1 END)=1
    AND COUNT(CASE WHEN Banco='Banrural' THEN 1 END)=1
), Fondos AS (
 SELECT s.IdBanco,s.Nombre,s.SaldoInicial,s.SaldoCapitalInicial,s.SaldoGananciaInicial,s.Banco,
        s.Capital+aj.Cambio Capital,s.Ganancia-aj.Cambio Ganancia,aj.Cambio AjusteCapital
 FROM Saldos s LEFT JOIN Cruce c ON 1=1
 CROSS APPLY (SELECT CASE WHEN c.CapitalBam>0 AND c.GananciaBanrural>0
   THEN CASE WHEN c.CapitalBam<c.GananciaBanrural THEN c.CapitalBam ELSE c.GananciaBanrural END
   ELSE 0 END Monto) neto
 CROSS APPLY (SELECT CASE s.Banco WHEN 'BAM' THEN -neto.Monto WHEN 'Banrural' THEN neto.Monto ELSE 0 END Cambio) aj
)
";

        internal const string Disponibles = Consulta + @"
SELECT IdBanco,Nombre,CASE Banco WHEN 'Banrural' THEN 'Capital' ELSE 'Ganancia' END,
 CASE Banco WHEN 'Banrural' THEN Capital ELSE Ganancia END
FROM Fondos WHERE Banco IS NOT NULL ORDER BY Banco,IdBanco;";
    }
}
