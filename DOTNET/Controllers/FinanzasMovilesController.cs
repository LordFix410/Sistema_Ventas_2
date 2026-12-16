using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;

namespace ImagenPDF.Controllers
{
    [ApiController]
    [Route("api/finanzas")]
    public sealed class FinanzasMovilesController : ControllerBase
    {
        private const decimal CapitalShare = 0.61m;
        private const decimal QuarterPeso = 0.25m;
        private const decimal MaxAmount = 999999999.99m;
        private readonly IConfiguration _configuration;
        private readonly ILogger<FinanzasMovilesController> _logger;

        public FinanzasMovilesController(IConfiguration configuration, ILogger<FinanzasMovilesController> logger)
        { _configuration = configuration; _logger = logger; }

        private string? ConnectionString => _configuration.GetConnectionString("ProductDb");
        private int? UserId => HttpContext.Session.GetInt32("ProductUserId");
        private string UserName => HttpContext.Session.GetString("ProductUserName") ?? "Usuario";

        [HttpGet("resumen")]
        public async Task<IActionResult> Summary([FromQuery] bool tendencias = false)
        {
            if (!UserId.HasValue) return Unauthorized(new { mensaje = "Inicia sesión para abrir Finanzas." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503, new { mensaje = "Falta configurar la conexión de SQL Server." });
            var databaseName = "desconocida";
            try
            {
                await using var connection = new SqlConnection(ConnectionString);
                await connection.OpenAsync();
                databaseName = connection.Database;
                await PeriodosGasto.Generar(connection);

                var response = new FinanceSummary { Responsable = UserName, Fecha = DateTime.Today.ToString("yyyy-MM-dd"), Mes = DateTime.Today.ToString("yyyy-MM") };
                const string totalsSql = @"
DECLARE @inicio date=DATEFROMPARTS(YEAR(GETDATE()),MONTH(GETDATE()),1), @fin date=DATEADD(month,1,DATEFROMPARTS(YEAR(GETDATE()),MONTH(GETDATE()),1));
DECLARE @ultimoCierre datetime2(0)=(SELECT MAX(FechaCierre) FROM dbo.VW_FIN_CIERRE_ACTIVO);
DECLARE @corteCorreccion datetime2(0)=(SELECT TOP(1) FechaCorteAnterior FROM dbo.FIN_CIERRE_CORRECCION WHERE IdCierreReemplazo IS NULL ORDER BY FechaRegistro DESC);
IF @corteCorreccion IS NOT NULL SET @ultimoCierre=@corteCorreccion;
ELSE BEGIN
 IF @ultimoCierre IS NULL SET @ultimoCierre=CONVERT(datetime2(0),CONVERT(date,GETDATE()));
 DECLARE @ultimaConciliacion datetime2(0)=(SELECT MAX(FechaRegistro) FROM dbo.FIN_CONCILIACION);
 IF @ultimaConciliacion>@ultimoCierre SET @ultimoCierre=@ultimaConciliacion;
END;
SELECT
  CAST(150.00+ISNULL((SELECT SUM(CapitalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO),0)+ISNULL((SELECT SUM(Monto) FROM dbo.FIN_AJUSTE_CUENTA_TEMPORAL WHERE Cuenta='Capital'),0)+ISNULL((SELECT SUM(Ajuste) FROM dbo.FIN_CONCILIACION_DETALLE WHERE Fondo='Capital'),0)-ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE CuentaOrigen IN ('Capital','Caja') AND Anulado=0),0)-ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE CuentaOrigen='Capital' AND Anulado=0),0) AS decimal(12,2)) Capital,
 CAST(ISNULL((SELECT SUM(CapitalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO),0)+ISNULL((SELECT SUM(Monto) FROM dbo.FIN_AJUSTE_CUENTA_TEMPORAL WHERE Cuenta='Capital'),0) AS decimal(12,2)) CapitalGeneradoTotal,
 CAST(100.00+ISNULL((SELECT SUM(PersonalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO),0)+ISNULL((SELECT SUM(Monto) FROM dbo.FIN_AJUSTE_CUENTA_TEMPORAL WHERE Cuenta='Personal'),0)+ISNULL((SELECT SUM(Ajuste) FROM dbo.FIN_CONCILIACION_DETALLE WHERE Fondo='Ganancia'),0)-ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE CuentaOrigen='Personal' AND Anulado=0),0)-ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE CuentaOrigen='Personal' AND Anulado=0),0) AS decimal(12,2)) Personal,
 CAST(ISNULL((SELECT SUM(PersonalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO),0)+ISNULL((SELECT SUM(Monto) FROM dbo.FIN_AJUSTE_CUENTA_TEMPORAL WHERE Cuenta='Personal'),0) AS decimal(12,2)) PersonalGeneradoTotal,
 CAST(ISNULL((SELECT SUM(b.SaldoCapitalInicial)+SUM(ISNULL(x.Depositos,0))-SUM(ISNULL(x.TransferenciasSalientes,0))+SUM(ISNULL(x.TransferenciasEntrantes,0))-SUM(ISNULL(x.Salidas,0))+SUM(ISNULL(x.Ajustes,0)) FROM dbo.FIN_BANCO_TEMPORAL b OUTER APPLY(SELECT (SELECT SUM(c.CapitalDepositado) FROM dbo.FIN_DEPOSITO_LOTE_CIERRE c JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=c.IdLote WHERE l.IdBanco=b.IdBanco AND l.Anulado=0) Depositos,(SELECT SUM(Monto) FROM dbo.FIN_TRANSFERENCIA_BANCARIA WHERE IdBancoOrigen=b.IdBanco AND Fondo='Capital' AND AfectaSaldo=1) TransferenciasSalientes,(SELECT SUM(Monto) FROM dbo.FIN_TRANSFERENCIA_BANCARIA WHERE IdBancoDestino=b.IdBanco AND Fondo='Capital' AND AfectaSaldo=1) TransferenciasEntrantes,ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE IdBanco=b.IdBanco AND CuentaOrigen IN ('Capital','Caja') AND Anulado=0),0)+ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE IdBanco=b.IdBanco AND CuentaOrigen='Capital' AND Anulado=0),0) Salidas,(SELECT SUM(Ajuste) FROM dbo.FIN_CONCILIACION_DETALLE WHERE IdBanco=b.IdBanco AND Fondo='Capital') Ajustes) x),0) AS decimal(12,2)) DepositadoCapital,
 CAST(ISNULL((SELECT SUM(b.SaldoGananciaInicial)+SUM(ISNULL(x.Depositos,0))-SUM(ISNULL(x.TransferenciasSalientes,0))+SUM(ISNULL(x.TransferenciasEntrantes,0))-SUM(ISNULL(x.Salidas,0))+SUM(ISNULL(x.Ajustes,0)) FROM dbo.FIN_BANCO_TEMPORAL b OUTER APPLY(SELECT (SELECT SUM(c.GananciaDepositada) FROM dbo.FIN_DEPOSITO_LOTE_CIERRE c JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=c.IdLote WHERE l.IdBanco=b.IdBanco AND l.Anulado=0) Depositos,(SELECT SUM(Monto) FROM dbo.FIN_TRANSFERENCIA_BANCARIA WHERE IdBancoOrigen=b.IdBanco AND Fondo='Personal' AND AfectaSaldo=1) TransferenciasSalientes,(SELECT SUM(Monto) FROM dbo.FIN_TRANSFERENCIA_BANCARIA WHERE IdBancoDestino=b.IdBanco AND Fondo='Personal' AND AfectaSaldo=1) TransferenciasEntrantes,ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE IdBanco=b.IdBanco AND CuentaOrigen='Personal' AND Anulado=0),0)+ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE IdBanco=b.IdBanco AND CuentaOrigen='Personal' AND Anulado=0),0) Salidas,(SELECT SUM(Ajuste) FROM dbo.FIN_CONCILIACION_DETALLE WHERE IdBanco=b.IdBanco AND Fondo='Ganancia') Ajustes) x),0) AS decimal(12,2)) DepositadoPersonal,
 CAST(150.00+ISNULL((SELECT SUM(CapitalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO),0)+ISNULL((SELECT SUM(Monto) FROM dbo.FIN_AJUSTE_CUENTA_TEMPORAL WHERE Cuenta='Capital'),0)+ISNULL((SELECT SUM(Ajuste) FROM dbo.FIN_CONCILIACION_DETALLE WHERE Fondo='Capital'),0)-ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE CuentaOrigen IN ('Capital','Caja') AND Anulado=0),0)-ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE CuentaOrigen='Capital' AND Anulado=0),0) AS decimal(12,2)) CapitalDepositosMasCaja,
 CAST(100.00+ISNULL((SELECT SUM(PersonalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO),0)+ISNULL((SELECT SUM(Monto) FROM dbo.FIN_AJUSTE_CUENTA_TEMPORAL WHERE Cuenta='Personal'),0)+ISNULL((SELECT SUM(Ajuste) FROM dbo.FIN_CONCILIACION_DETALLE WHERE Fondo='Ganancia'),0)-ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE CuentaOrigen='Personal' AND Anulado=0),0)-ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE CuentaOrigen='Personal' AND Anulado=0),0) AS decimal(12,2)) GananciaDepositosMasCaja,
 CAST(ISNULL((SELECT SUM(MontoProgramado) FROM dbo.GASTO_PERSONAL_PERIODO WHERE Anio=YEAR(GETDATE()) AND Mes=MONTH(GETDATE())),0) AS decimal(12,2)) ObligacionesMes,
 CAST(ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL p JOIN dbo.GASTO_PERSONAL_PERIODO per ON per.IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal WHERE p.Anulado=0 AND per.Anio=YEAR(GETDATE()) AND per.Mes=MONTH(GETDATE())),0) AS decimal(12,2)) PagadoPersonal,
 CAST(ISNULL((SELECT SUM(PersonalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO WHERE FechaCierre>=@inicio AND FechaCierre<@fin),0) AS decimal(12,2)) AsignadoPersonalMes,
 CAST(ISNULL((SELECT SUM(Ventas) FROM dbo.VW_FIN_CIERRE_ACTIVO WHERE FechaCierre>=@inicio AND FechaCierre<@fin),0) AS decimal(12,2)) VentasManualMes,
 CAST(ISNULL((SELECT SUM(Ventas) FROM dbo.VW_FIN_CIERRE_ACTIVO WHERE FechaCierre>=@inicio AND FechaCierre<@fin),0) AS decimal(12,2)) VentasMesTotal,
 CAST(ISNULL((SELECT SUM(CapitalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO WHERE FechaCierre>=@inicio AND FechaCierre<@fin),0) AS decimal(12,2)) CapitalGeneradoMes,
  CAST(ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE CuentaOrigen='Capital' AND Anulado=0 AND Fecha>=@inicio AND Fecha<@fin),0)+ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE CuentaOrigen='Capital' AND Anulado=0 AND FechaPago>=@inicio AND FechaPago<@fin),0) AS decimal(12,2)) SalidasCapitalMes,
  CAST(ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE CuentaOrigen='Personal' AND Anulado=0 AND Fecha>=@inicio AND Fecha<@fin),0)+ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE CuentaOrigen='Personal' AND Anulado=0 AND FechaPago>=@inicio AND FechaPago<@fin),0) AS decimal(12,2)) SalidasPersonalMes,
 CAST(ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE IdBanco IS NULL AND OrigenEfectivo IN ('Caja','Capital','Ganancia') AND Anulado=0 AND FechaRegistro>@ultimoCierre),0)+ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE IdBanco IS NULL AND OrigenEfectivo IN ('Caja','Capital','Ganancia') AND Anulado=0 AND FechaRegistro>@ultimoCierre),0) AS decimal(12,2)) SalidasEfectivoPendientes,
  CAST(ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE IdBanco IS NULL AND OrigenEfectivo IN ('Caja','Capital','Ganancia') AND CuentaOrigen<>'Personal' AND Anulado=0 AND FechaRegistro>@ultimoCierre),0)+ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE IdBanco IS NULL AND OrigenEfectivo IN ('Caja','Capital','Ganancia') AND CuentaOrigen='Capital' AND Anulado=0 AND FechaRegistro>@ultimoCierre),0) AS decimal(12,2)) SalidasCapitalEfectivoPendientes,
  CAST(ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE IdBanco IS NULL AND OrigenEfectivo IN ('Caja','Capital','Ganancia') AND CuentaOrigen='Personal' AND Anulado=0 AND FechaRegistro>@ultimoCierre),0)+ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE IdBanco IS NULL AND OrigenEfectivo IN ('Caja','Capital','Ganancia') AND CuentaOrigen='Personal' AND Anulado=0 AND FechaRegistro>@ultimoCierre),0) AS decimal(12,2)) SalidasGananciaEfectivoPendientes,
 CAST(ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE PagadoDesdeCaja=1 AND OrigenEfectivo='Caja' AND Anulado=0 AND FechaRegistro>@ultimoCierre),0)+ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE PagadoDesdeCaja=1 AND OrigenEfectivo='Caja' AND Anulado=0 AND FechaRegistro>@ultimoCierre),0) AS decimal(12,2)) SalidasCajaVentasPendientes,
 (SELECT TOP (1) g.Nombre FROM dbo.GASTO_PERSONAL_PERIODO p JOIN dbo.GASTO_PERSONAL g ON g.IdGastoPersonal=p.IdGastoPersonal LEFT JOIN (SELECT IdPeriodoGastoPersonal,SUM(Monto) Pagado FROM dbo.PAGO_GASTO_PERSONAL WHERE Anulado=0 GROUP BY IdPeriodoGastoPersonal) x ON x.IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal WHERE p.Anio=YEAR(GETDATE()) AND p.Mes=MONTH(GETDATE()) AND p.MontoProgramado>ISNULL(x.Pagado,0) ORDER BY p.FechaVencimiento,p.IdPeriodoGastoPersonal) ProximoGasto,
 (SELECT TOP (1) CONVERT(varchar(10),p.FechaVencimiento,23) FROM dbo.GASTO_PERSONAL_PERIODO p JOIN dbo.GASTO_PERSONAL g ON g.IdGastoPersonal=p.IdGastoPersonal LEFT JOIN (SELECT IdPeriodoGastoPersonal,SUM(Monto) Pagado FROM dbo.PAGO_GASTO_PERSONAL WHERE Anulado=0 GROUP BY IdPeriodoGastoPersonal) x ON x.IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal WHERE p.Anio=YEAR(GETDATE()) AND p.Mes=MONTH(GETDATE()) AND p.MontoProgramado>ISNULL(x.Pagado,0) ORDER BY p.FechaVencimiento,p.IdPeriodoGastoPersonal) FechaProximoGasto;";
                await using (var command = new SqlCommand(totalsSql, connection))
                await using (var reader = await command.ExecuteReaderAsync())
                {
                    if (await reader.ReadAsync())
                    {
                        response.Capital = Money(reader, "Capital"); response.CapitalGeneradoTotal = Money(reader, "CapitalGeneradoTotal"); response.Personal = Money(reader, "Personal"); response.PersonalGeneradoTotal = Money(reader, "PersonalGeneradoTotal");
                        response.DepositadoCapital = Money(reader, "DepositadoCapital"); response.DepositadoPersonal = Money(reader, "DepositadoPersonal");
                        response.CapitalDepositosMasCaja = Money(reader, "CapitalDepositosMasCaja"); response.GananciaDepositosMasCaja = Money(reader, "GananciaDepositosMasCaja");
                        response.ObligacionesMes = Money(reader, "ObligacionesMes"); response.PagadoPersonal = Money(reader, "PagadoPersonal");
                        response.AsignadoPersonalMes = Money(reader, "AsignadoPersonalMes"); response.VentasManualMes = Money(reader, "VentasManualMes");
                        response.VentasMesTotal = Money(reader, "VentasMesTotal"); response.CapitalGeneradoMes = Money(reader, "CapitalGeneradoMes");
                        response.SalidasCapitalMes = Money(reader, "SalidasCapitalMes"); response.SalidasPersonalMes = Money(reader, "SalidasPersonalMes");
                        response.SalidasEfectivoPendientes = Money(reader, "SalidasEfectivoPendientes");
                        response.SalidasCapitalEfectivoPendientes = Money(reader, "SalidasCapitalEfectivoPendientes");
                        response.SalidasGananciaEfectivoPendientes = Money(reader, "SalidasGananciaEfectivoPendientes");
                        response.SalidasCajaVentasPendientes = Money(reader, "SalidasCajaVentasPendientes");
                        response.ProximoGasto = reader.IsDBNull(reader.GetOrdinal("ProximoGasto")) ? "Sin pendientes" : reader.GetString(reader.GetOrdinal("ProximoGasto"));
                        response.FechaProximoGasto = reader.IsDBNull(reader.GetOrdinal("FechaProximoGasto")) ? "" : reader.GetString(reader.GetOrdinal("FechaProximoGasto"));
                    }
                }

                const string bankSummarySql = FondosBancarios.Consulta +
                    "SELECT IdBanco,Nombre,Capital,Ganancia,AjusteCapital FROM Fondos ORDER BY Nombre;";
                await using (var command = new SqlCommand(bankSummarySql, connection))
                await using (var reader = await command.ExecuteReaderAsync())
                    while (await reader.ReadAsync()) response.Bancos.Add(new FinanceBankBalance { IdBanco = reader.GetInt32(0), Nombre = reader.GetString(1), Capital = reader.GetDecimal(2), Ganancia = reader.GetDecimal(3), AjusteCapital = reader.GetDecimal(4) });

                const string reconciledTotalsSql = @"
DECLARE @corteId int=(SELECT MAX(IdConciliacion) FROM dbo.FIN_CONCILIACION),@corte datetime2(0);
SELECT @corte=FechaRegistro FROM dbo.FIN_CONCILIACION WHERE IdConciliacion=@corteId;
SELECT CAST(COALESCE((SELECT SUM(SaldoReal) FROM dbo.FIN_CONCILIACION_DETALLE WHERE IdConciliacion=@corteId AND Fondo='Capital'),(SELECT ISNULL(SUM(SaldoCapitalInicial),0)+150.00 FROM dbo.FIN_BANCO_TEMPORAL WHERE Activo=1))
 +ISNULL((SELECT SUM(CapitalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO WHERE @corte IS NULL OR FechaRegistro>@corte),0)
 +ISNULL((SELECT SUM(MontoTotal) FROM dbo.FIN_DEPOSITO_LOTE WHERE CapitalDirecto=1 AND Anulado=0 AND (@corte IS NULL OR FechaRegistro>@corte)),0)
 +ISNULL((SELECT SUM(Monto) FROM dbo.FIN_AJUSTE_CUENTA_TEMPORAL WHERE Cuenta='Capital' AND (@corte IS NULL OR Fecha>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE CuentaOrigen IN ('Capital','Caja') AND Anulado=0 AND (@corte IS NULL OR FechaRegistro>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE CuentaOrigen='Capital' AND Anulado=0 AND (@corte IS NULL OR FechaRegistro>@corte)),0) AS decimal(12,2)) Capital,
 CAST(COALESCE((SELECT SUM(SaldoReal) FROM dbo.FIN_CONCILIACION_DETALLE WHERE IdConciliacion=@corteId AND Fondo='Ganancia'),(SELECT ISNULL(SUM(SaldoGananciaInicial),0)+100.00 FROM dbo.FIN_BANCO_TEMPORAL WHERE Activo=1))
 +ISNULL((SELECT SUM(PersonalAsignado) FROM dbo.VW_FIN_CIERRE_ACTIVO WHERE @corte IS NULL OR FechaRegistro>@corte),0)
 +ISNULL((SELECT SUM(Monto) FROM dbo.FIN_AJUSTE_CUENTA_TEMPORAL WHERE Cuenta='Personal' AND (@corte IS NULL OR Fecha>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.FIN_MOVIMIENTO WHERE CuentaOrigen='Personal' AND Anulado=0 AND (@corte IS NULL OR FechaRegistro>@corte)),0)
 -ISNULL((SELECT SUM(Monto) FROM dbo.PAGO_GASTO_PERSONAL WHERE CuentaOrigen='Personal' AND Anulado=0 AND (@corte IS NULL OR FechaRegistro>@corte)),0) AS decimal(12,2)) Ganancia,
  ISNULL((SELECT SUM(c.CapitalAsignado-c.SalidasCapitalCaja-ISNULL(v.CapitalAcreditado,0)) FROM dbo.VW_FIN_CIERRE_ACTIVO c OUTER APPLY(SELECT SUM(r.CapitalAcreditado) CapitalAcreditado FROM dbo.FIN_CIERRE_VENTA_BANCO r WHERE r.IdCierreTemporal=c.IdCierreTemporal) v WHERE c.Conciliado=0 AND (@corte IS NULL OR c.FechaRegistro>@corte) AND NOT EXISTS(SELECT 1 FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=x.IdLote WHERE x.IdCierreTemporal=c.IdCierreTemporal AND l.Anulado=0)),0) PendienteCapital,
  ISNULL((SELECT SUM(c.PersonalAsignado-c.SalidasGananciaCaja-ISNULL(v.GananciaAcreditada,0)) FROM dbo.VW_FIN_CIERRE_ACTIVO c OUTER APPLY(SELECT SUM(r.GananciaAcreditada) GananciaAcreditada FROM dbo.FIN_CIERRE_VENTA_BANCO r WHERE r.IdCierreTemporal=c.IdCierreTemporal) v WHERE c.Conciliado=0 AND (@corte IS NULL OR c.FechaRegistro>@corte) AND NOT EXISTS(SELECT 1 FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=x.IdLote WHERE x.IdCierreTemporal=c.IdCierreTemporal AND l.Anulado=0)),0) PendienteGanancia;";
                await using (var command = new SqlCommand(reconciledTotalsSql, connection))
                await using (var reader = await command.ExecuteReaderAsync())
                    if (await reader.ReadAsync())
                    {
                        response.Capital = response.CapitalDepositosMasCaja = reader.GetDecimal(0);
                        response.Personal = response.GananciaDepositosMasCaja = reader.GetDecimal(1);
                        response.PendienteDepositoCapital = reader.GetDecimal(2);
                        response.PendienteDepositoGanancia = reader.GetDecimal(3);
                        response.DepositadoCapital = response.Bancos.Sum(bank => bank.Capital);
                        response.DepositadoPersonal = response.Bancos.Sum(bank => bank.Ganancia);
                    }

                const string cashOutflowDetailsSql = @"
DECLARE @ultimoCierre datetime2(0)=(SELECT MAX(FechaCierre) FROM dbo.VW_FIN_CIERRE_ACTIVO);
DECLARE @corteCorreccion datetime2(0)=(SELECT TOP(1) FechaCorteAnterior FROM dbo.FIN_CIERRE_CORRECCION WHERE IdCierreReemplazo IS NULL ORDER BY FechaRegistro DESC);
IF @corteCorreccion IS NOT NULL SET @ultimoCierre=@corteCorreccion;
ELSE BEGIN
 IF @ultimoCierre IS NULL SET @ultimoCierre=CONVERT(datetime2(0),CONVERT(date,GETDATE()));
 DECLARE @ultimaConciliacion datetime2(0)=(SELECT MAX(FechaRegistro) FROM dbo.FIN_CONCILIACION);
 IF @ultimaConciliacion>@ultimoCierre SET @ultimoCierre=@ultimaConciliacion;
END;
DECLARE @momento datetime2(0)=SYSDATETIME();
SELECT Clave,Concepto,Monto,CuentaOrigen,OrigenEfectivo,FechaRegistro FROM (
 SELECT CAST('M:'+CONVERT(varchar(20),m.IdMovimiento) AS varchar(30)) Clave,m.Concepto,m.Monto,m.CuentaOrigen,m.OrigenEfectivo,m.FechaRegistro
 FROM dbo.FIN_MOVIMIENTO m
 WHERE m.IdBanco IS NULL AND m.OrigenEfectivo IN ('Caja','Capital','Ganancia') AND m.Anulado=0 AND m.FechaRegistro>@ultimoCierre AND m.FechaRegistro<=@momento
 UNION ALL
 SELECT CAST('P:'+CONVERT(varchar(20),p.IdPagoGastoPersonal) AS varchar(30)),COALESCE(NULLIF(p.Observaciones,''),g.Nombre,'Pago registrado'),p.Monto,p.CuentaOrigen,p.OrigenEfectivo,p.FechaRegistro
 FROM dbo.PAGO_GASTO_PERSONAL p
 LEFT JOIN dbo.GASTO_PERSONAL_PERIODO gp ON gp.IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal
 LEFT JOIN dbo.GASTO_PERSONAL g ON g.IdGastoPersonal=gp.IdGastoPersonal
 WHERE p.IdBanco IS NULL AND p.OrigenEfectivo IN ('Caja','Capital','Ganancia') AND p.Anulado=0 AND p.FechaRegistro>@ultimoCierre AND p.FechaRegistro<=@momento
) s ORDER BY FechaRegistro;";
                await using (var command = new SqlCommand(cashOutflowDetailsSql, connection))
                await using (var reader = await command.ExecuteReaderAsync())
                    while (await reader.ReadAsync()) response.SalidasEfectivoDetalle.Add(new CashOutflowDetail
                    {
                        Clave = reader.GetString(0),
                        Concepto = reader.IsDBNull(1) ? "Pago registrado" : reader.GetString(1),
                        Monto = reader.GetDecimal(2),
                        Fondo = reader.IsDBNull(3) ? "Sin fondo" : reader.GetString(3) == "Personal" ? "Ganancia" : reader.GetString(3),
                        Origen = reader.IsDBNull(4) ? "Caja" : reader.GetString(4),
                        Fecha = reader.GetDateTime(5).ToString("dd/MM HH:mm")
                    });

                const string pendingClosingsSql = @"
SELECT c.IdCierreTemporal,c.FechaCierre,c.CapitalAsignado-c.SalidasCapitalCaja-ISNULL(v.CapitalAcreditado,0) CapitalPendiente,
       c.PersonalAsignado-c.SalidasGananciaCaja-ISNULL(v.GananciaAcreditada,0) GananciaPendiente,u.NombreCompleto
FROM dbo.VW_FIN_CIERRE_ACTIVO c LEFT JOIN dbo.USUARIO u ON u.IdUsuario=c.IdUsuario
OUTER APPLY(SELECT SUM(r.CapitalAcreditado) CapitalAcreditado,SUM(r.GananciaAcreditada) GananciaAcreditada FROM dbo.FIN_CIERRE_VENTA_BANCO r WHERE r.IdCierreTemporal=c.IdCierreTemporal) v
WHERE c.Conciliado=0
 AND c.CapitalAsignado-c.SalidasCapitalCaja-ISNULL(v.CapitalAcreditado,0)+c.PersonalAsignado-c.SalidasGananciaCaja-ISNULL(v.GananciaAcreditada,0)>0
 AND NOT EXISTS(SELECT 1 FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=x.IdLote WHERE x.IdCierreTemporal=c.IdCierreTemporal AND l.Anulado=0)
ORDER BY c.FechaCierre,c.IdCierreTemporal;";
                await using (var command = new SqlCommand(pendingClosingsSql, connection))
                await using (var reader = await command.ExecuteReaderAsync())
                    while (await reader.ReadAsync()) response.CierresPendientes.Add(new PendingClosingCash
                    {
                        Id = reader.GetInt32(0), Fecha = reader.GetDateTime(1).ToString("dd/MM/yyyy HH:mm"),
                        CapitalNeto = reader.GetDecimal(2), GananciaNeta = reader.GetDecimal(3),
                        Responsable = reader.IsDBNull(4) ? "" : reader.GetString(4)
                    });

                await using (var command = new SqlCommand(@"SELECT TOP(1) r.IdCierreOriginal,c.FechaCierre
FROM dbo.FIN_CIERRE_CORRECCION r JOIN dbo.FIN_CIERRE_TEMPORAL c ON c.IdCierreTemporal=r.IdCierreOriginal
WHERE r.IdCierreReemplazo IS NULL ORDER BY r.FechaRegistro DESC;", connection))
                await using (var reader = await command.ExecuteReaderAsync())
                    if (await reader.ReadAsync()) response.CorreccionPendiente = new PendingCloseCorrection { IdCierreOriginal = reader.GetInt32(0), Fecha = reader.GetDateTime(1).ToString("dd/MM/yyyy HH:mm") };

                const string obligationsSql = @"
SELECT p.IdPeriodoGastoPersonal,g.Nombre,p.MontoProgramado-ISNULL(x.Pagado,0) Saldo
FROM dbo.GASTO_PERSONAL_PERIODO p JOIN dbo.GASTO_PERSONAL g ON g.IdGastoPersonal=p.IdGastoPersonal
LEFT JOIN (SELECT IdPeriodoGastoPersonal,SUM(Monto) Pagado FROM dbo.PAGO_GASTO_PERSONAL WHERE Anulado=0 GROUP BY IdPeriodoGastoPersonal) x ON x.IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal
WHERE p.Anio=YEAR(GETDATE()) AND p.Mes=MONTH(GETDATE()) AND p.MontoProgramado>ISNULL(x.Pagado,0)
ORDER BY p.FechaVencimiento,g.Nombre;";
                await using (var command = new SqlCommand(obligationsSql, connection))
                await using (var reader = await command.ExecuteReaderAsync())
                    while (await reader.ReadAsync()) response.Gastos.Add(new PersonalExpense { IdPeriodo = reader.GetInt32(0), Nombre = reader.GetString(1), Saldo = Money(reader, 2) });

                if (tendencias)
                {
                    await LeerTendencias(connection, response);
                    try
                    {
                        await using var top = new SqlCommand(@"DECLARE @hoy date=CONVERT(date,GETDATE());
DECLARE @desde date=DATEADD(day,-89,@hoy);
WITH Dev AS (SELECT IdDetalleVenta,SUM(Cantidad) Unidades,SUM(SubTotal) Importe
 FROM dbo.DETALLE_DEVOLUCION_VENTA GROUP BY IdDetalleVenta),
Ventas AS (
 SELECT d.IdProducto,SUM(d.Cantidad-ISNULL(r.Unidades,0)) Unidades,
 CASE WHEN SUM(CASE WHEN ISNULL(d.PrecioCompra,0)<=0 AND d.Cantidad>ISNULL(r.Unidades,0) THEN 1 ELSE 0 END)=0
 THEN SUM(d.SubTotal-ISNULL(r.Importe,0)-(d.Cantidad-ISNULL(r.Unidades,0))*d.PrecioCompra) END Utilidad
 FROM dbo.DETALLE_VENTA d JOIN dbo.VENTA v ON v.IdVenta=d.IdVenta LEFT JOIN Dev r ON r.IdDetalleVenta=d.IdDetalleVenta
 WHERE v.FechaRegistro>=@desde AND v.FechaRegistro<DATEADD(day,1,@hoy) GROUP BY d.IdProducto)
SELECT TOP(5) p.Nombre,v.Unidades FROM Ventas v JOIN dbo.PRODUCTO p ON p.IdProducto=v.IdProducto
WHERE v.Unidades>0 ORDER BY v.Unidades DESC,p.Nombre;",connection);
                        await using var reader = await top.ExecuteReaderAsync();
                        while(await reader.ReadAsync()) response.MasVendidos.Add(new { nombre=reader[0].ToString(),cantidad=reader.GetInt32(1) });
                    }
                    catch (SqlException ex) { _logger.LogWarning(ex,"No se pudo consultar la clasificación de productos"); }
                }
                return Ok(response);
            }
            catch (SqlException ex)
            {
                _logger.LogError(ex, "No se pudo cargar el resumen temporal de Finanzas.");
                var message = ex.Number is 208 or 207
                    ? $"SQL Server no encuentra una tabla o columna requerida en la base '{databaseName}': {ex.Message}"
                    : "No se pudo consultar Finanzas. Revisa la conexión y permisos de SQL Server.";
                return StatusCode(503, new { mensaje = message });
            }
        }

        [HttpGet("cierres")]
        public async Task<IActionResult> AuditClosings([FromQuery] DateTime? desde, [FromQuery] DateTime? hasta, [FromQuery] string tipo = "Cierres")
        {
            if (!UserId.HasValue) return Unauthorized(new { mensaje = "Inicia sesión para consultar la auditoría." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503, new { mensaje = "Falta configurar la conexión de SQL Server." });
            if (desde.HasValue && hasta.HasValue && desde.Value.Date > hasta.Value.Date)
                return BadRequest(new { mensaje = "La fecha inicial no puede ser posterior a la fecha final." });
            try
            {
                var cierres = new List<CloseAudit>();
                var filter = (tipo ?? "Cierres").Trim();
                if (!string.Equals(filter, "Cierres", StringComparison.OrdinalIgnoreCase))
                    return BadRequest(new { mensaje = "Este historial muestra cierres. Consulta depósitos y salidas en sus módulos." });
                await using var connection = new SqlConnection(ConnectionString);
                await connection.OpenAsync();
                await using var command = new SqlCommand(@"
SELECT TOP (10) c.IdCierreTemporal,c.FechaCierre,'Cierre' Tipo,c.Ventas,c.CapitalAsignado,c.PersonalAsignado,u.NombreCompleto,
       CAST(NULL AS varchar(15)) Cuenta,CAST(NULL AS varchar(100)) Comprobante,CAST(CASE WHEN r.IdCorreccion IS NULL THEN 0 ELSE 1 END AS bit) Anulado,
       c.SalidasCapitalCaja,c.SalidasGananciaCaja,c.MontoCierresPendientes,r.IdCierreReemplazo,r.Motivo,c.VentasTransferencia,b.Nombre BancoTransferencia
FROM dbo.FIN_CIERRE_TEMPORAL c LEFT JOIN dbo.USUARIO u ON u.IdUsuario=c.IdUsuario
LEFT JOIN dbo.FIN_CIERRE_CORRECCION r ON r.IdCierreOriginal=c.IdCierreTemporal
 LEFT JOIN dbo.FIN_CIERRE_VENTA_BANCO v ON v.IdCierreTemporal=c.IdCierreTemporal LEFT JOIN dbo.FIN_BANCO_TEMPORAL b ON b.IdBanco=v.IdBanco
WHERE (@desde IS NULL OR c.FechaCierre>=@desde) AND (@hasta IS NULL OR c.FechaCierre<DATEADD(day,1,@hasta))
ORDER BY c.FechaCierre DESC,c.IdCierreTemporal DESC;", connection);
                command.Parameters.Add("@desde", SqlDbType.Date).Value = desde.HasValue ? (object)desde.Value.Date : DBNull.Value;
                command.Parameters.Add("@hasta", SqlDbType.Date).Value = hasta.HasValue ? (object)hasta.Value.Date : DBNull.Value;
                await using var reader = await command.ExecuteReaderAsync();
                while (await reader.ReadAsync())
                    cierres.Add(new CloseAudit
                    {
                        Id = Convert.ToInt32(reader[0]),
                        Fecha = Convert.ToDateTime(reader[1]).ToString("dd/MM/yyyy HH:mm"), FechaIso = Convert.ToDateTime(reader[1]).ToString("yyyy-MM-dd"),
                        Tipo = Convert.ToString(reader[2]) ?? "Cierre", Ventas = Convert.ToDecimal(reader[3]),
                        Capital = reader.IsDBNull(4) ? (decimal?)null : Convert.ToDecimal(reader[4]),
                        Ganancia = reader.IsDBNull(5) ? (decimal?)null : Convert.ToDecimal(reader[5]),
                        Responsable = reader.IsDBNull(6) ? "" : Convert.ToString(reader[6]) ?? "",
                        Cuenta = reader.IsDBNull(7) ? "" : Convert.ToString(reader[7]) ?? "",
                        Comprobante = reader.IsDBNull(8) ? "" : Convert.ToString(reader[8]) ?? "",
                        Anulado = Convert.ToBoolean(reader[9]), SalidasCapital = Convert.ToDecimal(reader[10]), SalidasGanancia = Convert.ToDecimal(reader[11]),
                        CierresPendientesIncluidos = Convert.ToDecimal(reader[12]),
                        IdCierreReemplazo = reader.IsDBNull(13) ? (int?)null : Convert.ToInt32(reader[13]),
                        MotivoAnulacion = reader.IsDBNull(14) ? "" : Convert.ToString(reader[14]) ?? "",
                         VentasTransferencia = reader.IsDBNull(15) ? 0m : Convert.ToDecimal(reader[15]),
                         BancoTransferencia = reader.IsDBNull(16) ? "" : Convert.ToString(reader[16]) ?? ""
                    });
                return Ok(new { actividades = cierres });
            }
            catch (SqlException ex)
            {
                _logger.LogError(ex, "No se pudo consultar la auditoría de cierres.");
                return StatusCode(503, new { mensaje = "No se pudo consultar la auditoría. Revisa la conexión y las tablas de Finanzas." });
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Falló la lectura de cierres recientes.");
                return StatusCode(500, new { mensaje = "No se pudieron mostrar los cierres recientes. Actualiza la página y, si continúa, revisa el registro del servidor." });
            }
        }

        [HttpPost("cierres")]
        public async Task<IActionResult> SaveClosing([FromBody] ClosingRequest request)
        {
            if (!UserId.HasValue) return Unauthorized(new { mensaje = "La sesión venció. Inicia sesión otra vez." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503, new { mensaje = "Falta configurar SQL Server." });
            if (request.EfectivoInicial != 250m || request.EfectivoContado < 0 || request.SalidasEfectivoEsperadas < 0 || request.CapitalContado < 0 || request.GananciaContada < 0 || request.EfectivoVentasContado < 0 || request.VentasTransferencia < 0 || request.VentasTransferencia > MaxAmount || (request.VentasTransferencia > 0 && (!request.IdBancoTransferencia.HasValue || request.IdBancoTransferencia <= 0)) || request.EfectivoContado > MaxAmount || request.SalidasEfectivoEsperadas > MaxAmount || request.CapitalContado > MaxAmount || request.GananciaContada > MaxAmount || request.EfectivoVentasContado > MaxAmount || Math.Abs(request.EfectivoContado - (request.CapitalContado + request.GananciaContada + request.EfectivoVentasContado)) > 0.01m || request.SalidasVisibles == null || request.SalidasAjustar == null || request.CierresDepositoVisibles == null || request.CierresDepositoIncluidos == null || request.SalidasVisibles.Count > 500 || request.CierresDepositoVisibles.Count > 500 || request.CierresDepositoIncluidos.Count > 500) return BadRequest(new { mensaje = "Revisa el efectivo, las ventas recibidas por transferencia, las salidas y los cierres anteriores." });
            try
            {
                await using var connection = new SqlConnection(ConnectionString); await connection.OpenAsync();
                using var transaction = connection.BeginTransaction(IsolationLevel.Serializable);
                try
                {
                    if (request.VentasTransferencia > 0)
                    {
                        await using var bankCheck = new SqlCommand("SELECT COUNT(*) FROM dbo.FIN_BANCO_TEMPORAL WITH(UPDLOCK,HOLDLOCK) WHERE IdBanco=@banco AND Activo=1;", connection, transaction);
                        bankCheck.Parameters.Add("@banco", SqlDbType.Int).Value = request.IdBancoTransferencia!.Value;
                        if (Convert.ToInt32(await bankCheck.ExecuteScalarAsync()) != 1)
                        {
                            await transaction.RollbackAsync();
                            return BadRequest(new { mensaje = "Selecciona el banco activo donde recibiste la transferencia." });
                        }
                    }
                    decimal cashOutflows = 0m, cashCapitalOutflows = 0m, cashGainOutflows = 0m, cashCarryover = 0m;
                    decimal previousDeposits;
                    int? replacedClosingId = null;
                    var carryoverFunds = new Dictionary<int, (decimal Capital, decimal Ganancia)>();
                    var pending = new Dictionary<string, (decimal Amount, bool IsGain, string Concept, string Origin)>(StringComparer.OrdinalIgnoreCase);
                    var selectedKeys = request.SalidasAjustar ?? new List<string>();
                    DateTime closeAt;
                    await using (var pendingCommand = new SqlCommand(@"
DECLARE @momento datetime2(0)=SYSDATETIME();
DECLARE @ultimoCierre datetime2(0)=(SELECT MAX(c.FechaCierre) FROM dbo.FIN_CIERRE_TEMPORAL c WITH (UPDLOCK,HOLDLOCK)
 WHERE NOT EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_CORRECCION r WHERE r.IdCierreOriginal=c.IdCierreTemporal));
DECLARE @corteCorreccion datetime2(0)=(SELECT TOP(1) FechaCorteAnterior FROM dbo.FIN_CIERRE_CORRECCION WITH(UPDLOCK,HOLDLOCK) WHERE IdCierreReemplazo IS NULL ORDER BY FechaRegistro DESC);
IF @corteCorreccion IS NOT NULL SET @ultimoCierre=@corteCorreccion;
ELSE BEGIN
 IF @ultimoCierre IS NULL SET @ultimoCierre=CONVERT(datetime2(0),CONVERT(date,@momento));
 DECLARE @ultimaConciliacion datetime2(0)=(SELECT MAX(FechaRegistro) FROM dbo.FIN_CONCILIACION);
 IF @ultimaConciliacion>@ultimoCierre SET @ultimoCierre=@ultimaConciliacion;
END;
SELECT @momento MomentoCierre;
SELECT Clave,Monto,CuentaOrigen,Concepto,OrigenEfectivo FROM (
 SELECT CAST('M:'+CONVERT(varchar(20),m.IdMovimiento) AS varchar(30)) Clave,m.Monto,m.CuentaOrigen,m.Concepto,m.OrigenEfectivo,m.FechaRegistro
 FROM dbo.FIN_MOVIMIENTO m WITH(UPDLOCK,HOLDLOCK)
 WHERE m.IdBanco IS NULL AND m.OrigenEfectivo IN ('Caja','Capital','Ganancia') AND m.Anulado=0 AND m.FechaRegistro>@ultimoCierre AND m.FechaRegistro<=@momento
 UNION ALL
 SELECT CAST('P:'+CONVERT(varchar(20),p.IdPagoGastoPersonal) AS varchar(30)),p.Monto,p.CuentaOrigen,COALESCE(NULLIF(p.Observaciones,''),g.Nombre,'Pago registrado'),p.OrigenEfectivo,p.FechaRegistro
 FROM dbo.PAGO_GASTO_PERSONAL p WITH(UPDLOCK,HOLDLOCK)
 LEFT JOIN dbo.GASTO_PERSONAL_PERIODO gp ON gp.IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal
 LEFT JOIN dbo.GASTO_PERSONAL g ON g.IdGastoPersonal=gp.IdGastoPersonal
 WHERE p.IdBanco IS NULL AND p.OrigenEfectivo IN ('Caja','Capital','Ganancia') AND p.Anulado=0 AND p.FechaRegistro>@ultimoCierre AND p.FechaRegistro<=@momento
 ) pending ORDER BY FechaRegistro;
SELECT c.IdCierreTemporal,c.CapitalAsignado-c.SalidasCapitalCaja-ISNULL(v.CapitalAcreditado,0),c.PersonalAsignado-c.SalidasGananciaCaja-ISNULL(v.GananciaAcreditada,0)
FROM dbo.VW_FIN_CIERRE_ACTIVO c
OUTER APPLY(SELECT SUM(r.CapitalAcreditado) CapitalAcreditado,SUM(r.GananciaAcreditada) GananciaAcreditada FROM dbo.FIN_CIERRE_VENTA_BANCO r WHERE r.IdCierreTemporal=c.IdCierreTemporal) v
WHERE c.Conciliado=0 AND c.CapitalAsignado-c.SalidasCapitalCaja-ISNULL(v.CapitalAcreditado,0)+c.PersonalAsignado-c.SalidasGananciaCaja-ISNULL(v.GananciaAcreditada,0)>0
 AND NOT EXISTS(SELECT 1 FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=x.IdLote WHERE x.IdCierreTemporal=c.IdCierreTemporal AND l.Anulado=0)
ORDER BY c.FechaCierre,c.IdCierreTemporal;", connection, transaction))
                    await using (var reader = await pendingCommand.ExecuteReaderAsync())
                    {
                        await reader.ReadAsync();
                        closeAt = reader.GetDateTime(0);
                        await reader.NextResultAsync();
                        while (await reader.ReadAsync()) pending[reader.GetString(0)] = (reader.GetDecimal(1), !reader.IsDBNull(2) && reader.GetString(2) == "Personal", reader.IsDBNull(3) ? "Pago registrado" : reader.GetString(3), reader.IsDBNull(4) ? "Caja" : reader.GetString(4));
                        var visibleList = request.SalidasVisibles ?? new List<string>();
                        var visibleKeys = new HashSet<string>(visibleList, StringComparer.OrdinalIgnoreCase);
                        if (visibleKeys.Count != visibleList.Count || !visibleKeys.SetEquals(pending.Keys) || selectedKeys.Count != selectedKeys.Distinct(StringComparer.OrdinalIgnoreCase).Count() || selectedKeys.Any(key => string.IsNullOrWhiteSpace(key) || !pending.ContainsKey(key)))
                        {
                            await transaction.RollbackAsync();
                            return Conflict(new { mensaje = "La lista de salidas pendientes cambió. Actualiza el cierre y revisa de nuevo." });
                        }
                        foreach (var key in selectedKeys)
                        {
                            var item = pending[key];
                            cashOutflows += item.Amount;
                            if (item.IsGain) cashGainOutflows += item.Amount; else cashCapitalOutflows += item.Amount;
                        }
                        await reader.NextResultAsync();
                        var closings = new Dictionary<int, (decimal Capital, decimal Ganancia)>();
                        while (await reader.ReadAsync()) closings[reader.GetInt32(0)] = (reader.GetDecimal(1), reader.GetDecimal(2));
                        previousDeposits = closings.Values.Sum(x => x.Capital + x.Ganancia);
                        var visibleClosings = request.CierresDepositoVisibles ?? new List<int>();
                        var visibleClosingIds = new HashSet<int>(visibleClosings);
                        var selectedClosings = request.CierresDepositoIncluidos ?? new List<int>();
                        if (visibleClosingIds.Count != visibleClosings.Count || !visibleClosingIds.SetEquals(closings.Keys) || selectedClosings.Count != selectedClosings.Distinct().Count() || selectedClosings.Any(id => !closings.ContainsKey(id)))
                        {
                            await transaction.RollbackAsync();
                            return Conflict(new { mensaje = "La lista de depósitos pendientes cambió. Actualiza el cierre y revisa cuáles están dentro del efectivo contado." });
                        }
                        foreach (var closingId in selectedClosings)
                        {
                            var item = closings[closingId];
                            // El arrastre solo describe efectivo físico. Si un fondo quedó en déficit,
                            // el cierre original conserva su desglose firmado para el depósito conjunto.
                            var physical = item.Capital + item.Ganancia;
                            var physicalCapital = Math.Min(physical, Math.Max(0m, item.Capital));
                            carryoverFunds[closingId] = (physicalCapital, physical - physicalCapital);
                            cashCarryover += physical;
                        }
                    }
                    if (Math.Abs(cashOutflows - request.SalidasEfectivoEsperadas) >= 0.005m)
                    {
                        await transaction.RollbackAsync();
                        return Conflict(new { mensaje = "Se registraron nuevos pagos en efectivo desde que abriste el cierre. Actualiza el resumen y vuelve a revisar el cálculo." });
                    }

                    var cashForDeposit = request.EfectivoContado - cashCarryover - request.EfectivoInicial;
                    if (cashForDeposit < 0)
                    {
                        await transaction.RollbackAsync();
                        return BadRequest(new { mensaje = "Revisa el conteo. El efectivo no cubre el fondo fijo y los cierres incluidos." });
                    }
                    var sales = cashForDeposit + cashOutflows + request.VentasTransferencia;
                    if (sales < 0 || sales > MaxAmount)
                    {
                        await transaction.RollbackAsync();
                        return BadRequest(new { mensaje = "El cálculo da ventas negativas o supera el límite. Revisa el efectivo contado, las salidas y el efectivo inicial." });
                    }
                    // Capital recibe 61%; se redondea al múltiplo de Q0.25 más cercano.
                    // Ganancia absorbe el residuo para conservar exactamente el total vendido.
                    var capital = Math.Round((sales * CapitalShare) / QuarterPeso, 0, MidpointRounding.AwayFromZero) * QuarterPeso;
                    capital = Math.Min(capital, sales);
                    var personal = sales - capital;
                    var netCapital = capital - cashCapitalOutflows;
                    var netGain = personal - cashGainOutflows;
                    var transferGain = Math.Min(request.VentasTransferencia, Math.Max(0m, netGain));
                    var transferCapital = request.VentasTransferencia - transferGain;
                    if (transferCapital > Math.Max(0m, netCapital))
                    {
                        await transaction.RollbackAsync();
                        return BadRequest(new { mensaje = "La transferencia supera la Ganancia y el Capital disponibles de esta venta después de las salidas. Revisa el monto." });
                    }
                    await using var command = new SqlCommand(@"INSERT dbo.FIN_CIERRE_TEMPORAL(FechaCierre,Ventas,CapitalAsignado,PersonalAsignado,IdUsuario,EfectivoInicial,EfectivoContado,SalidasCaja,SalidasCapitalCaja,SalidasGananciaCaja,VentasTransferencia,MontoCierresPendientes)
VALUES(@fecha,@ventas,@capital,@personal,@usuario,@efectivoInicial,@efectivoContado,@salidasCaja,@salidasCapital,@salidasGanancia,@ventasTransferencia,@cierresPendientes); SELECT CONVERT(int,SCOPE_IDENTITY());", connection, transaction);
                    command.Parameters.Add("@fecha", SqlDbType.DateTime2).Value = closeAt;
                    AddMoney(command, "@ventas", sales); AddMoney(command, "@capital", capital); AddMoney(command, "@personal", personal);
                    AddMoney(command, "@efectivoInicial", request.EfectivoInicial); AddMoney(command, "@efectivoContado", request.EfectivoContado); AddMoney(command, "@salidasCaja", cashOutflows);
                    AddMoney(command, "@salidasCapital", cashCapitalOutflows); AddMoney(command, "@salidasGanancia", cashGainOutflows);
                    AddMoney(command, "@ventasTransferencia", request.VentasTransferencia);
                    AddMoney(command, "@cierresPendientes", cashCarryover);
                    command.Parameters.Add("@usuario", SqlDbType.Int).Value = UserId.Value;
                    var id = Convert.ToInt32(await command.ExecuteScalarAsync());
                    if (request.VentasTransferencia > 0)
                    {
                        await using var transferSale = new SqlCommand(@"INSERT dbo.FIN_CIERRE_VENTA_BANCO(IdCierreTemporal,IdBanco,Monto,CapitalAcreditado,GananciaAcreditada,AfectaSaldo,IdUsuario)
VALUES(@cierre,@banco,@monto,@capital,@ganancia,@afectaSaldo,@usuario);", connection, transaction);
                        transferSale.Parameters.Add("@cierre", SqlDbType.Int).Value = id;
                        transferSale.Parameters.Add("@banco", SqlDbType.Int).Value = request.IdBancoTransferencia!.Value;
                        AddMoney(transferSale, "@monto", request.VentasTransferencia);
                        AddMoney(transferSale, "@capital", transferCapital);
                        AddMoney(transferSale, "@ganancia", transferGain);
                        transferSale.Parameters.Add("@afectaSaldo", SqlDbType.Bit).Value = !request.TransferenciaIncluidaConciliacion;
                        transferSale.Parameters.Add("@usuario", SqlDbType.Int).Value = UserId.Value;
                        await transferSale.ExecuteNonQueryAsync();
                    }
                    foreach (var pair in pending)
                    {
                        var key = pair.Key;
                        var separator = key.IndexOf(':');
                        if (separator <= 0 || !int.TryParse(key.Substring(separator + 1), out var sourceId)) throw new InvalidOperationException("No se pudo identificar una salida para guardar su detalle de auditoría.");
                        var isMovement = key.StartsWith("M:", StringComparison.OrdinalIgnoreCase);
                        var adjusted = selectedKeys.Contains(key, StringComparer.OrdinalIgnoreCase);
                        await using var detail = new SqlCommand(@"INSERT dbo.FIN_CIERRE_SALIDA(IdCierreTemporal,IdMovimiento,IdPagoGastoPersonal,Concepto,Monto,Fondo,OrigenEfectivo,Ajustada)
VALUES(@cierre,@movimiento,@pago,@concepto,@monto,@fondo,@origen,@ajustada);", connection, transaction);
                        detail.Parameters.Add("@cierre", SqlDbType.Int).Value = id;
                        detail.Parameters.Add("@movimiento", SqlDbType.Int).Value = isMovement ? (object)sourceId : DBNull.Value;
                        detail.Parameters.Add("@pago", SqlDbType.Int).Value = isMovement ? DBNull.Value : (object)sourceId;
                        detail.Parameters.Add("@concepto", SqlDbType.VarChar, 150).Value = pair.Value.Concept;
                        AddMoney(detail, "@monto", pair.Value.Amount);
                        detail.Parameters.Add("@fondo", SqlDbType.VarChar, 12).Value = pair.Value.IsGain ? "Ganancia" : "Capital";
                        detail.Parameters.Add("@origen", SqlDbType.VarChar, 20).Value = pair.Value.Origin;
                        detail.Parameters.Add("@ajustada", SqlDbType.Bit).Value = adjusted;
                        await detail.ExecuteNonQueryAsync();
                    }
                    foreach (var item in carryoverFunds)
                    {
                        await using var detail = new SqlCommand(@"INSERT dbo.FIN_CIERRE_ARRASTRE(IdCierreNuevo,IdCierrePendiente,CapitalNeto,GananciaNeta)
VALUES(@nuevo,@pendiente,@capital,@ganancia);", connection, transaction);
                        detail.Parameters.Add("@nuevo", SqlDbType.Int).Value = id;
                        detail.Parameters.Add("@pendiente", SqlDbType.Int).Value = item.Key;
                        AddMoney(detail, "@capital", item.Value.Capital);
                        AddMoney(detail, "@ganancia", item.Value.Ganancia);
                        await detail.ExecuteNonQueryAsync();
                    }
                    await using (var correctionCommand = new SqlCommand(@"SELECT TOP(1) IdCierreOriginal FROM dbo.FIN_CIERRE_CORRECCION WITH(UPDLOCK,HOLDLOCK) WHERE IdCierreReemplazo IS NULL ORDER BY FechaRegistro DESC;", connection, transaction))
                    {
                        var pendingCorrection = await correctionCommand.ExecuteScalarAsync();
                        if (pendingCorrection != null && pendingCorrection != DBNull.Value)
                        {
                            replacedClosingId = Convert.ToInt32(pendingCorrection);
                            await using var link = new SqlCommand("UPDATE dbo.FIN_CIERRE_CORRECCION SET IdCierreReemplazo=@nuevo WHERE IdCierreOriginal=@original AND IdCierreReemplazo IS NULL;", connection, transaction);
                            link.Parameters.Add("@nuevo", SqlDbType.Int).Value = id;
                            link.Parameters.Add("@original", SqlDbType.Int).Value = replacedClosingId.Value;
                            if (await link.ExecuteNonQueryAsync() != 1) throw new InvalidOperationException("El vínculo de corrección cambió. Actualiza la página y vuelve a guardar el cierre.");
                        }
                    }
                    await transaction.CommitAsync();
                    return Ok(new { id, ventas = sales, depositoHoy = cashForDeposit, depositoTotal = previousDeposits + cashForDeposit, ventasTransferencia = request.VentasTransferencia, capital, personal, transferenciaCapital = transferCapital, transferenciaGanancia = transferGain, salidasEfectivo = cashOutflows, salidasIncluidasEnVentas = cashOutflows, cierresPendientesDescontados = cashCarryover, reemplazaCierre = replacedClosingId, mensaje = "Cierre guardado." });
                }
                catch
                {
                    if (transaction.Connection != null) await transaction.RollbackAsync();
                    throw;
                }
            }
            catch (SqlException ex)
            { _logger.LogError(ex, "No se pudo guardar el cierre temporal."); return StatusCode(503, new { mensaje = ex.Number is 207 or 208 ? "Aplica la nueva migración de conciliación de caja antes de guardar cierres." : "No se pudo guardar el cierre. Revisa la conexión y las tablas de Finanzas." }); }
        }

        [HttpPost("depositos")]
        public async Task<IActionResult> SaveDeposit([FromBody] DepositRequest request)
        {
            if (!UserId.HasValue) return Unauthorized(new { mensaje = "La sesión venció. Inicia sesión otra vez." });
            var account = NormalizeAccount(request.Cuenta); var receipt = (request.Comprobante ?? "").Trim();
            if ((account != "Capital" && account != "Personal") || request.Monto <= 0 || request.Monto > MaxAmount || string.IsNullOrWhiteSpace(receipt) || receipt.Length > 100 || request.Fecha.Date > DateTime.Today)
                return BadRequest(new { mensaje = "Indica la cuenta, un monto válido, fecha y número de comprobante." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503, new { mensaje = "Falta configurar SQL Server." });
            try
            {
                await using var connection = new SqlConnection(ConnectionString); await connection.OpenAsync();
                await using var command = new SqlCommand(@"INSERT dbo.FIN_DEPOSITO_TEMPORAL(Cuenta,Monto,Fecha,Comprobante,IdUsuario) VALUES(@cuenta,@monto,@fecha,@comprobante,@usuario); SELECT CONVERT(int,SCOPE_IDENTITY());", connection);
                command.Parameters.Add("@cuenta", SqlDbType.VarChar, 15).Value = account; AddMoney(command, "@monto", request.Monto);
                command.Parameters.Add("@fecha", SqlDbType.Date).Value = request.Fecha.Date;
                command.Parameters.Add("@comprobante", SqlDbType.VarChar, 100).Value = receipt;
                command.Parameters.Add("@usuario", SqlDbType.Int).Value = UserId.Value;
                var id = Convert.ToInt32(await command.ExecuteScalarAsync());
                return Ok(new { id, responsable = UserName, mensaje = "Depósito guardado." });
            }
            catch (SqlException ex)
            { _logger.LogError(ex, "No se pudo guardar el depósito temporal."); return StatusCode(503, new { mensaje = "No se pudo guardar el depósito. Revisa que esté aplicada la migración." }); }
        }

        [HttpPut("depositos/{id:int}")]
        public async Task<IActionResult> CorrectDeposit(int id, [FromBody] DepositCorrectionRequest request)
        {
            if (!UserId.HasValue) return Unauthorized(new { mensaje = "La sesión venció. Inicia sesión otra vez." });
            var account = NormalizeAccount(request.Cuenta); var receipt = (request.Comprobante ?? "").Trim(); var reason = (request.Motivo ?? "").Trim();
            if (id <= 0 || (account != "Capital" && account != "Personal") || request.Monto <= 0 || request.Monto > MaxAmount || request.Fecha.Date > DateTime.Today || receipt.Length is 0 or > 100 || reason.Length is 0 or > 250)
                return BadRequest(new { mensaje = "Revisa cuenta, monto, fecha, comprobante y motivo de la corrección." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503, new { mensaje = "Falta configurar SQL Server." });
            try
            {
                await using var connection = new SqlConnection(ConnectionString); await connection.OpenAsync();
                using var transaction = connection.BeginTransaction(IsolationLevel.Serializable);
                try
                {
                    await using var command = new SqlCommand(@"
DECLARE @Cuenta varchar(15),@Monto decimal(12,2),@Fecha date,@Comprobante varchar(100),@Anulado bit;
SELECT @Cuenta=Cuenta,@Monto=Monto,@Fecha=Fecha,@Comprobante=Comprobante,@Anulado=Anulado
FROM dbo.FIN_DEPOSITO_TEMPORAL WITH(UPDLOCK,HOLDLOCK) WHERE IdDepositoTemporal=@id;
IF @Cuenta IS NULL THROW 51031,'No se encontró el depósito.',1;
IF @Anulado=1 THROW 51032,'Este depósito ya está anulado.',1;
INSERT dbo.FIN_DEPOSITO_TEMPORAL_AUDITORIA(IdDepositoTemporal,Accion,CuentaAnterior,MontoAnterior,FechaAnterior,ComprobanteAnterior,CuentaNueva,MontoNuevo,FechaNueva,ComprobanteNuevo,Motivo,IdUsuario)
VALUES(@id,'Correccion',@Cuenta,@Monto,@Fecha,@Comprobante,@cuenta,@monto,@fecha,@comprobante,@motivo,@usuario);
UPDATE dbo.FIN_DEPOSITO_TEMPORAL SET Cuenta=@cuenta,Monto=@monto,Fecha=@fecha,Comprobante=@comprobante WHERE IdDepositoTemporal=@id;", connection, (SqlTransaction)transaction);
                    command.Parameters.Add("@id", SqlDbType.Int).Value = id; command.Parameters.Add("@cuenta", SqlDbType.VarChar, 15).Value = account;
                    AddMoney(command, "@monto", request.Monto); command.Parameters.Add("@fecha", SqlDbType.Date).Value = request.Fecha.Date;
                    command.Parameters.Add("@comprobante", SqlDbType.VarChar, 100).Value = receipt; command.Parameters.Add("@motivo", SqlDbType.VarChar, 250).Value = reason;
                    command.Parameters.Add("@usuario", SqlDbType.Int).Value = UserId.Value;
                    await command.ExecuteNonQueryAsync(); await transaction.CommitAsync();
                    return Ok(new { mensaje = "Depósito corregido; el cambio quedó en auditoría." });
                }
                catch { if (transaction.Connection != null) await transaction.RollbackAsync(); throw; }
            }
            catch (SqlException ex) when (ex.Number is 51031 or 51032) { return Conflict(new { mensaje = ex.Message }); }
            catch (SqlException ex) { _logger.LogError(ex, "No se pudo corregir el depósito {DepositId}.", id); return StatusCode(503, new { mensaje = "No se pudo corregir el depósito. Revisa que esté aplicada la migración de auditoría." }); }
        }

        [HttpPost("depositos/{id:int}/anular")]
        public async Task<IActionResult> CancelDeposit(int id, [FromBody] DepositCancelRequest request)
        {
            if (!UserId.HasValue) return Unauthorized(new { mensaje = "La sesión venció. Inicia sesión otra vez." });
            var reason = (request.Motivo ?? "").Trim();
            if (id <= 0 || reason.Length is 0 or > 250) return BadRequest(new { mensaje = "Escribe el motivo de la anulación (máximo 250 caracteres)." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503, new { mensaje = "Falta configurar SQL Server." });
            try
            {
                await using var connection = new SqlConnection(ConnectionString); await connection.OpenAsync();
                using var transaction = connection.BeginTransaction(IsolationLevel.Serializable);
                await using var command = new SqlCommand(@"
DECLARE @Cuenta varchar(15),@Monto decimal(12,2),@Fecha date,@Comprobante varchar(100),@Anulado bit;
SELECT @Cuenta=Cuenta,@Monto=Monto,@Fecha=Fecha,@Comprobante=Comprobante,@Anulado=Anulado
FROM dbo.FIN_DEPOSITO_TEMPORAL WITH(UPDLOCK,HOLDLOCK) WHERE IdDepositoTemporal=@id;
IF @Cuenta IS NULL THROW 51031,'No se encontró el depósito.',1;
IF @Anulado=1 THROW 51032,'Este depósito ya está anulado.',1;
INSERT dbo.FIN_DEPOSITO_TEMPORAL_AUDITORIA(IdDepositoTemporal,Accion,CuentaAnterior,MontoAnterior,FechaAnterior,ComprobanteAnterior,CuentaNueva,MontoNuevo,FechaNueva,ComprobanteNuevo,Motivo,IdUsuario)
VALUES(@id,'Anulacion',@Cuenta,@Monto,@Fecha,@Comprobante,@Cuenta,@Monto,@Fecha,@Comprobante,@motivo,@usuario);
UPDATE dbo.FIN_DEPOSITO_TEMPORAL SET Anulado=1 WHERE IdDepositoTemporal=@id;", connection, (SqlTransaction)transaction);
                command.Parameters.Add("@id", SqlDbType.Int).Value = id; command.Parameters.Add("@motivo", SqlDbType.VarChar, 250).Value = reason;
                command.Parameters.Add("@usuario", SqlDbType.Int).Value = UserId.Value; await command.ExecuteNonQueryAsync(); await transaction.CommitAsync();
                return Ok(new { mensaje = "Depósito anulado; el registro original se conserva en auditoría." });
            }
            catch (SqlException ex) when (ex.Number is 51031 or 51032) { return Conflict(new { mensaje = ex.Message }); }
            catch (SqlException ex) { _logger.LogError(ex, "No se pudo anular el depósito {DepositId}.", id); return StatusCode(503, new { mensaje = "No se pudo anular el depósito. Revisa que esté aplicada la migración de auditoría." }); }
        }

        // La misma consulta determina qué se puede corregir al consultar y al guardar.
        private const string RecentExpensesSql = @"
DECLARE @cierre datetime2(0)=(SELECT MAX(FechaCierre) FROM dbo.VW_FIN_CIERRE_ACTIVO);
DECLARE @conciliacion datetime2(0)=(SELECT MAX(FechaRegistro) FROM dbo.FIN_CONCILIACION);
;WITH salidas AS (
 SELECT 'M:'+CONVERT(varchar(12),IdMovimiento) Clave,Fecha,FechaRegistro,Concepto,Monto,IdBanco,OrigenEfectivo,
        Referencia,IdUsuario,Anulado,0 Periodo,CASE WHEN Tipo='Empresa' AND IdCompra IS NULL THEN 1 ELSE 0 END Editable
 FROM dbo.FIN_MOVIMIENTO
 UNION ALL
 SELECT 'P:'+CONVERT(varchar(12),p.IdPagoGastoPersonal),p.FechaPago,p.FechaRegistro,COALESCE(NULLIF(p.Observaciones,''),g.Nombre),
        p.Monto,p.IdBanco,p.OrigenEfectivo,p.Referencia,p.IdUsuario,p.Anulado,p.IdPeriodoGastoPersonal,1
 FROM dbo.PAGO_GASTO_PERSONAL p JOIN dbo.GASTO_PERSONAL_PERIODO per ON per.IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal
 JOIN dbo.GASTO_PERSONAL g ON g.IdGastoPersonal=per.IdGastoPersonal
)
SELECT TOP (30) s.Clave,s.Fecha,s.FechaRegistro,s.Concepto,s.Monto,s.Periodo,s.IdBanco,s.Referencia,u.NombreCompleto,
 CASE WHEN s.IdBanco IS NULL THEN s.OrigenEfectivo WHEN UPPER(b.Nombre) LIKE '%BANRURAL%' THEN 'Banrural'
      WHEN UPPER(b.Nombre) LIKE '%BAM%' THEN 'BAM' ELSE b.Nombre END Origen,
 CASE WHEN s.Anulado=1 THEN 'Anulada'
      WHEN s.Editable=0 OR (s.IdBanco IS NULL AND s.OrigenEfectivo IS NULL) THEN 'Gestionar en el módulo de origen'
      WHEN s.FechaRegistro<=@conciliacion THEN 'Incluida en una conciliación'
      WHEN s.IdBanco IS NULL AND s.FechaRegistro<=@cierre THEN 'Requiere revertir el cierre primero'
      ELSE '' END Bloqueo
INTO #recientes FROM salidas s LEFT JOIN dbo.USUARIO u ON u.IdUsuario=s.IdUsuario
LEFT JOIN dbo.FIN_BANCO_TEMPORAL b ON b.IdBanco=s.IdBanco
ORDER BY s.FechaRegistro DESC,s.Clave DESC;";

        [HttpGet("salidas/recientes")]
        public async Task<IActionResult> RecentExpenses()
        {
            if (!UserId.HasValue) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503);
            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            await using var command = new SqlCommand(RecentExpensesSql +
                "SELECT * FROM #recientes ORDER BY FechaRegistro DESC,Clave DESC;", connection);
            await using var reader = await command.ExecuteReaderAsync();
            var rows = new List<object>();
            while (await reader.ReadAsync()) rows.Add(new {
                clave = reader["Clave"], fecha = ((DateTime)reader["Fecha"]).ToString("yyyy-MM-dd"),
                concepto = reader["Concepto"], monto = reader["Monto"], periodo = reader["Periodo"],
                idBanco = reader["IdBanco"] as int?, comprobante = reader["Referencia"].ToString(),
                responsable = reader["NombreCompleto"].ToString(), origen = reader["Origen"].ToString(),
                bloqueo = reader["Bloqueo"]
            });
            return Ok(rows);
        }

        private static async Task VoidExpense(SqlConnection connection, SqlTransaction transaction, string key)
        {
            if (key.Length > 16 || key.Length < 3 || !int.TryParse(key.Substring(2), out var id) || id <= 0 ||
                (key != $"M:{id}" && key != $"P:{id}")) throw new InvalidOperationException("Salida inválida.");
            await using var command = new SqlCommand(RecentExpensesSql + @"
IF NOT EXISTS(SELECT 1 FROM #recientes WHERE Clave=@clave AND Bloqueo='')
 THROW 51021,'La salida ya no se puede modificar. Actualiza el historial y revisa el cierre o la conciliación.',1;
IF LEFT(@clave,1)='M'
 UPDATE dbo.FIN_MOVIMIENTO SET Anulado=1 WHERE IdMovimiento=@id AND Anulado=0;
ELSE
 UPDATE dbo.PAGO_GASTO_PERSONAL SET Anulado=1 WHERE IdPagoGastoPersonal=@id AND Anulado=0;
IF @@ROWCOUNT<>1 THROW 51021,'La salida cambió. Actualiza el historial.',1;", connection, transaction);
            command.Parameters.Add("@clave", SqlDbType.VarChar, 16).Value = key;
            command.Parameters.Add("@id", SqlDbType.Int).Value = id;
            await command.ExecuteNonQueryAsync();
        }

        [HttpPost("salidas/{clave}/anular")]
        public async Task<IActionResult> CancelExpense(string clave)
        {
            if (!UserId.HasValue) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503);
            try
            {
                await using var connection = new SqlConnection(ConnectionString);
                await connection.OpenAsync();
                using var transaction = connection.BeginTransaction(IsolationLevel.Serializable);
                await VoidExpense(connection, transaction, clave);
                await transaction.CommitAsync();
                _logger.LogInformation("Salida {Clave} anulada por {Usuario}", clave, UserId);
                return NoContent();
            }
            catch (InvalidOperationException ex) { return Conflict(new { mensaje = ex.Message }); }
            catch (SqlException ex) when (ex.Number == 51021) { return Conflict(new { mensaje = ex.Message }); }
        }

        [HttpPost("salidas")]
        public async Task<IActionResult> SaveExpense([FromBody] ExpenseRequest request)
        {
            if (!UserId.HasValue) return Unauthorized(new { mensaje = "La sesión venció. Inicia sesión otra vez." });
            var source = (request.OrigenPago ?? "").Trim();
            var concept = (request.Concepto ?? "").Trim();
            var receipt = (request.Comprobante ?? "").Trim();
            var isCash = source is "Caja" or "Capital" or "Ganancia";
            var isBank = source is "BAM" or "Banrural";
            var sourceAccount = isBank ? (source == "BAM" ? "Personal" : "Capital")
                : source == "Capital" ? "Capital"
                : source == "Ganancia" ? "Personal"
                : request.IdPeriodoGastoPersonal > 0 ? "Personal" : "Capital";
            var pagos = request.Distribucion ?? new List<PagoCuota>();
            if (pagos.Count == 0 && request.IdPeriodoGastoPersonal > 0)
                pagos.Add(new PagoCuota { Periodo=request.IdPeriodoGastoPersonal, Monto=request.Monto });
            if (pagos.Count > 0 && (pagos.Count>100 || pagos.Any(p=>p==null || p.Periodo<=0 || p.Monto<=0 || p.Monto>99999999.99m || decimal.Round(p.Monto,2)!=p.Monto)
                || pagos.Select(p=>p.Periodo).Distinct().Count()!=pagos.Count || pagos.Sum(p=>p.Monto)!=request.Monto
                || pagos[0].Periodo!=request.IdPeriodoGastoPersonal))
                return BadRequest(new { mensaje="Revisa las cuotas y el total del pago." });
            var cashSource = isCash ? source : null;
            var paidFromCash = source == "Caja";
            if (request.Monto <= 0 || request.Monto > MaxAmount || request.Fecha == default || request.Fecha.Date > DateTime.Today || (!isCash && !isBank) || receipt.Length > 100 || (isBank && (string.IsNullOrWhiteSpace(receipt) || !request.IdBanco.HasValue || request.IdBanco <= 0)) || (isCash && request.IdBanco.HasValue))
                return BadRequest(new { mensaje = "Indica un monto, gasto, origen y fecha válidos. Las salidas bancarias requieren comprobante." });
            if (request.IdPeriodoGastoPersonal <= 0 && (concept.Length is 0 or > 150))
                return BadRequest(new { mensaje = "Si seleccionas Otros, escribe el concepto (máximo 150 caracteres)." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503, new { mensaje = "Falta configurar SQL Server." });
            try
            {
                await using var connection = new SqlConnection(ConnectionString);
                await connection.OpenAsync();
                using var transaction = connection.BeginTransaction(IsolationLevel.Serializable);
                try
                {
                    if (request.Reemplaza != null) await VoidExpense(connection, transaction, request.Reemplaza);
                    if (isBank)
                    {
                        await using var bankCommand = new SqlCommand(FondosBancarios.Consulta + @"
SELECT Nombre,CASE Banco WHEN 'Banrural' THEN 'Capital' ELSE 'Personal' END,
 CASE Banco WHEN 'Banrural' THEN Capital ELSE Ganancia END
FROM Fondos WHERE IdBanco=@idBanco AND Banco=@source;", connection, transaction);
                        bankCommand.Parameters.Add("@idBanco", SqlDbType.Int).Value = request.IdBanco!.Value;
                        bankCommand.Parameters.Add("@source", SqlDbType.VarChar, 20).Value = source;
                        await using var bankReader = await bankCommand.ExecuteReaderAsync();
                        if (!await bankReader.ReadAsync()) throw new InvalidOperationException("No se encontró el banco seleccionado. Revisa la cuenta BAM o Banrural en Depósitos.");
                        var bankFund = bankReader.GetString(1);
                        var available = bankReader.GetDecimal(2);
                        await bankReader.CloseAsync();
                        if (bankFund != sourceAccount) throw new InvalidOperationException("El banco seleccionado no corresponde al fondo configurado.");
                        if (request.Monto > available) throw new InvalidOperationException($"El saldo disponible de {source} es Q {available:N2}; no alcanza para esta salida.");
                    }
                    if (pagos.Count > 0)
                    {
                      foreach (var pago in pagos.OrderBy(p=>p.Periodo))
                      {
                        await using var command = new SqlCommand(@"
DECLARE @concepto varchar(250);
SELECT @concepto=g.Nombre
FROM dbo.GASTO_PERSONAL_PERIODO p WITH(UPDLOCK,HOLDLOCK)
JOIN dbo.GASTO_PERSONAL g ON g.IdGastoPersonal=p.IdGastoPersonal
WHERE (p.MontoProgramado>0 OR (g.Activo=1 AND g.MontoMensual=0)) AND p.IdPeriodoGastoPersonal=@periodo AND p.Anio=YEAR(@fecha) AND p.Mes=MONTH(@fecha);
IF @concepto IS NULL THROW 51023,'La fecha debe pertenecer al período actual para registrar un gasto de la lista.',1;
INSERT dbo.PAGO_GASTO_PERSONAL(IdPeriodoGastoPersonal,IdUsuario,Monto,FechaPago,MedioPago,Referencia,Observaciones,CuentaOrigen,PagadoDesdeCaja,IdBanco,OrigenEfectivo)
VALUES(@periodo,@usuario,@monto,@fecha,@medioPago,@referencia,@concepto,@cuentaOrigen,@pagadoDesdeCaja,@idBanco,@origenEfectivo);", connection, transaction);
                        command.Parameters.Add("@periodo", SqlDbType.Int).Value = pago.Periodo;
                        command.Parameters.Add("@usuario", SqlDbType.Int).Value = UserId.Value;
                        AddMoney(command, "@monto", pago.Monto);
                        command.Parameters.Add("@fecha", SqlDbType.DateTime2).Value = request.Fecha.Date;
                        command.Parameters.Add("@medioPago", SqlDbType.VarChar, 20).Value = isCash ? "Efectivo" : "Transferencia";
                        command.Parameters.Add("@referencia", SqlDbType.VarChar, 100).Value = receipt.Length == 0 ? (object)DBNull.Value : receipt;
                        command.Parameters.Add("@cuentaOrigen", SqlDbType.VarChar, 15).Value = sourceAccount;
                        command.Parameters.Add("@pagadoDesdeCaja", SqlDbType.Bit).Value = paidFromCash;
                        command.Parameters.Add("@idBanco", SqlDbType.Int).Value = request.IdBanco.HasValue ? (object)request.IdBanco.Value : DBNull.Value;
                        command.Parameters.Add("@origenEfectivo", SqlDbType.VarChar, 20).Value = cashSource == null ? (object)DBNull.Value : cashSource;
                        await command.ExecuteNonQueryAsync();
                      }
                    }
                    else
                    {
                        await using var command = new SqlCommand("INSERT dbo.FIN_MOVIMIENTO(Tipo,IdCompra,IdUsuario,Fecha,Concepto,Monto,MedioPago,Referencia,CuentaOrigen,PagadoDesdeCaja,IdBanco,OrigenEfectivo) VALUES('Empresa',NULL,@usuario,@fecha,@concepto,@monto,@medioPago,@referencia,@cuentaOrigen,@pagadoDesdeCaja,@idBanco,@origenEfectivo);", connection, transaction);
                        command.Parameters.Add("@usuario", SqlDbType.Int).Value = UserId.Value;
                        command.Parameters.Add("@fecha", SqlDbType.DateTime2).Value = request.Fecha.Date;
                        command.Parameters.Add("@medioPago", SqlDbType.VarChar, 20).Value = isCash ? "Efectivo" : "Transferencia";
                        command.Parameters.Add("@referencia", SqlDbType.VarChar, 100).Value = receipt.Length == 0 ? (object)DBNull.Value : receipt;
                        command.Parameters.Add("@cuentaOrigen", SqlDbType.VarChar, 15).Value = sourceAccount;
                        command.Parameters.Add("@pagadoDesdeCaja", SqlDbType.Bit).Value = paidFromCash;
                        command.Parameters.Add("@idBanco", SqlDbType.Int).Value = request.IdBanco.HasValue ? (object)request.IdBanco.Value : DBNull.Value;
                        command.Parameters.Add("@origenEfectivo", SqlDbType.VarChar, 20).Value = cashSource == null ? (object)DBNull.Value : cashSource;
                        command.Parameters.Add("@concepto", SqlDbType.VarChar, 150).Value = concept;
                        AddMoney(command, "@monto", request.Monto);
                        await command.ExecuteNonQueryAsync();
                    }
                    await transaction.CommitAsync();
                    if (request.Reemplaza != null) _logger.LogInformation("Salida {Clave} reemplazada por {Usuario}", request.Reemplaza, UserId);
                    return Ok(new { responsable = UserName, mensaje = "Salida registrada." });
                }
                catch { await transaction.RollbackAsync(); throw; }
            }
            catch (SqlException ex) when (ex.Number is 51021 or 51022 or 51023)
            { return Conflict(new { mensaje = ex.Message }); }
            catch (InvalidOperationException ex) { return Conflict(new { mensaje = ex.Message }); }
            catch (SqlException ex)
            { _logger.LogError(ex, "No se pudo registrar la salida de Finanzas."); return StatusCode(503, new { mensaje = "No se pudo registrar la salida. Revisa la conexión y las tablas de Finanzas." }); }
        }


        private static async Task LeerTendencias(SqlConnection cn, FinanceSummary resumen)
        {
            const string sql = @"
DECLARE @hoy date=CONVERT(date,GETDATE()), @mes date=DATEFROMPARTS(YEAR(GETDATE()),MONTH(GETDATE()),1);
DECLARE @inicio date=DATEADD(month,-5,@mes), @fin date=DATEADD(day,1,@hoy);
SELECT @hoy;
SELECT CONVERT(date,FechaCierre),SUM(Ventas),SUM(CapitalAsignado),SUM(PersonalAsignado)
FROM dbo.VW_FIN_CIERRE_ACTIVO WHERE FechaCierre>=@inicio AND FechaCierre<@fin
GROUP BY CONVERT(date,FechaCierre) ORDER BY 1;
SELECT CONVERT(char(7),Fecha,126),SUM(Monto) FROM (
 SELECT Fecha,Monto FROM dbo.FIN_MOVIMIENTO WHERE CuentaOrigen='Personal' AND Anulado=0 AND Fecha>=@inicio AND Fecha<@fin
 UNION ALL SELECT FechaPago,Monto FROM dbo.PAGO_GASTO_PERSONAL WHERE CuentaOrigen='Personal' AND Anulado=0 AND FechaPago>=@inicio AND FechaPago<@fin
) x GROUP BY CONVERT(char(7),Fecha,126);
SELECT g.Nombre,p.MontoProgramado,ISNULL(x.Pagado,0),p.FechaVencimiento
FROM dbo.GASTO_PERSONAL_PERIODO p JOIN dbo.GASTO_PERSONAL g ON g.IdGastoPersonal=p.IdGastoPersonal
OUTER APPLY (SELECT SUM(Monto) Pagado FROM dbo.PAGO_GASTO_PERSONAL WHERE IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal AND Anulado=0)x
WHERE p.Anio=YEAR(@mes) AND p.Mes=MONTH(@mes) AND (p.MontoProgramado>0 OR x.Pagado>0)
ORDER BY CASE WHEN p.FechaVencimiento IS NULL THEN 1 ELSE 0 END,p.FechaVencimiento,g.Nombre;";
            await using var cmd = new SqlCommand(sql,cn);
            await using var r = await cmd.ExecuteReaderAsync();
            await r.ReadAsync();
            resumen.Fecha=r.GetDateTime(0).ToString("yyyy-MM-dd");
            resumen.Mes=resumen.Fecha.Substring(0,7);
            await r.NextResultAsync();
            while(await r.ReadAsync()) resumen.Dias.Add(new { fecha=r.GetDateTime(0).ToString("yyyy-MM-dd"),
                ventas=Money(r,1),capital=Money(r,2),ganancia=Money(r,3) });
            await r.NextResultAsync();
            while(await r.ReadAsync()) resumen.Egresos[r.GetString(0)]=Money(r,1);
            await r.NextResultAsync();
            while(await r.ReadAsync()) resumen.Cuotas.Add(new { nombre=r.GetString(0),monto=Money(r,1),
                pagado=Money(r,2),vence=r.IsDBNull(3)?null:r.GetDateTime(3).ToString("yyyy-MM-dd") });
        }

        private static decimal Money(SqlDataReader reader, string name) => reader.IsDBNull(reader.GetOrdinal(name)) ? 0m : Convert.ToDecimal(reader[name]);
        private static string NormalizeAccount(string? account) => (account ?? "").Trim() switch { "Ganancia" => "Personal", var value => value };
        private static decimal Money(SqlDataReader reader, int ordinal) => reader.IsDBNull(ordinal) ? 0m : Convert.ToDecimal(reader.GetValue(ordinal));
        private static void AddMoney(SqlCommand command, string name, decimal value)
        { var p = command.Parameters.Add(name, SqlDbType.Decimal); p.Precision = 12; p.Scale = 2; p.Value = value; }

        public sealed class ClosingRequest { public decimal EfectivoInicial { get; set; } public decimal EfectivoContado { get; set; } public decimal SalidasEfectivoEsperadas { get; set; } public decimal CapitalContado { get; set; } public decimal GananciaContada { get; set; } public decimal EfectivoVentasContado { get; set; } public decimal VentasTransferencia { get; set; } public int? IdBancoTransferencia { get; set; } public bool TransferenciaIncluidaConciliacion { get; set; } public List<string>? SalidasVisibles { get; set; } public List<string>? SalidasAjustar { get; set; } public List<int>? CierresDepositoVisibles { get; set; } public List<int>? CierresDepositoIncluidos { get; set; } }
        public class DepositRequest { public string? Cuenta { get; set; } public decimal Monto { get; set; } public DateTime Fecha { get; set; } public string? Comprobante { get; set; } }
        public sealed class DepositCorrectionRequest : DepositRequest { public string? Motivo { get; set; } }
        public sealed class DepositCancelRequest { public string? Motivo { get; set; } }
        public sealed class PagoCuota { public int Periodo { get; set; } public decimal Monto { get; set; } }
        public sealed class ExpenseRequest { public List<PagoCuota>? Distribucion { get; set; } public string? Reemplaza { get; set; } public string? OrigenPago { get; set; } public int? IdBanco { get; set; } public int IdPeriodoGastoPersonal { get; set; } public decimal Monto { get; set; } public DateTime Fecha { get; set; } public string? Concepto { get; set; } public string? Comprobante { get; set; } }
        public sealed class PersonalExpense { public int IdPeriodo { get; set; } public string Nombre { get; set; } = ""; public decimal Saldo { get; set; } }
        public sealed class CloseAudit { public int Id { get; set; } public string Fecha { get; set; } = ""; public string FechaIso { get; set; } = ""; public string Tipo { get; set; } = ""; public decimal Ventas { get; set; } public decimal VentasTransferencia { get; set; } public string BancoTransferencia { get; set; } = ""; public decimal? Capital { get; set; } public decimal? Ganancia { get; set; } public string Responsable { get; set; } = ""; public string Cuenta { get; set; } = ""; public string Comprobante { get; set; } = ""; public bool Anulado { get; set; } public decimal SalidasCapital { get; set; } public decimal SalidasGanancia { get; set; } public decimal CierresPendientesIncluidos { get; set; } public int? IdCierreReemplazo { get; set; } public string MotivoAnulacion { get; set; } = ""; }
        public sealed class PendingClosingCash { public int Id { get; set; } public string Fecha { get; set; } = ""; public decimal CapitalNeto { get; set; } public decimal GananciaNeta { get; set; } public string Responsable { get; set; } = ""; }
        public sealed class PendingCloseCorrection { public int IdCierreOriginal { get; set; } public string Fecha { get; set; } = ""; }
        public sealed class FinanceSummary
        {
            public string Responsable { get; set; } = ""; public string Fecha { get; set; } = ""; public string Mes { get; set; } = "";
            public decimal Capital { get; set; } public decimal CapitalGeneradoTotal { get; set; } public decimal Personal { get; set; } public decimal PersonalGeneradoTotal { get; set; } public decimal DepositadoCapital { get; set; } public decimal DepositadoPersonal { get; set; } public decimal CapitalDepositosMasCaja { get; set; } public decimal GananciaDepositosMasCaja { get; set; }
            public decimal ObligacionesMes { get; set; } public decimal PagadoPersonal { get; set; } public decimal AsignadoPersonalMes { get; set; } public decimal VentasManualMes { get; set; }
            public decimal VentasMesTotal { get; set; } public decimal CapitalGeneradoMes { get; set; } public decimal SalidasCapitalMes { get; set; } public decimal SalidasPersonalMes { get; set; } public decimal SalidasEfectivoPendientes { get; set; } public decimal SalidasCapitalEfectivoPendientes { get; set; } public decimal SalidasGananciaEfectivoPendientes { get; set; } public decimal SalidasCajaVentasPendientes { get; set; }
            public decimal PendienteDepositoCapital { get; set; } public decimal PendienteDepositoGanancia { get; set; } public List<FinanceBankBalance> Bancos { get; } = new List<FinanceBankBalance>(); public List<CashOutflowDetail> SalidasEfectivoDetalle { get; } = new List<CashOutflowDetail>(); public List<PendingClosingCash> CierresPendientes { get; } = new List<PendingClosingCash>(); public PendingCloseCorrection? CorreccionPendiente { get; set; }
            public string ProximoGasto { get; set; } = ""; public string FechaProximoGasto { get; set; } = "";
            public List<object> MasVendidos { get; } = new List<object>();
            public List<object> Dias { get; } = new List<object>();
            public Dictionary<string,decimal> Egresos { get; } = new Dictionary<string,decimal>();
            public List<object> Cuotas { get; } = new List<object>();
            public List<PersonalExpense> Gastos { get; } = new List<PersonalExpense>();
        }
        public sealed class CashOutflowDetail { public string Clave { get; set; } = ""; public string Concepto { get; set; } = ""; public decimal Monto { get; set; } public string Fondo { get; set; } = ""; public string Origen { get; set; } = ""; public string Fecha { get; set; } = ""; }
        public sealed class FinanceBankBalance { public decimal AjusteCapital { get; set; } public int IdBanco { get; set; } public string Nombre { get; set; } = ""; public decimal Capital { get; set; } public decimal Ganancia { get; set; } }
    }
}
