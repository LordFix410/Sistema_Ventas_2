using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Logging;
using System;
using System.Collections.Generic;
using System.Data;
using System.Globalization;
using System.Threading.Tasks;

namespace ImagenPDF.Controllers
{
    internal static class PeriodosGasto
    {
        internal const string Instalar = @"
IF COL_LENGTH('dbo.GASTO_PERSONAL','MesInicio') IS NULL
 ALTER TABLE dbo.GASTO_PERSONAL ADD MesInicio date NULL;
IF COL_LENGTH('dbo.GASTO_PERSONAL','MesFin') IS NULL
 ALTER TABLE dbo.GASTO_PERSONAL ADD MesFin date NULL;";

        internal const string Fechas = @"SELECT CASE WHEN COL_LENGTH('dbo.GASTO_PERSONAL','MesInicio') IS NOT NULL
 AND COL_LENGTH('dbo.GASTO_PERSONAL','MesFin') IS NOT NULL THEN 1 ELSE 0 END";

        internal static async Task<bool> Generar(SqlConnection connection, SqlTransaction? tx = null)
        {
            await using var check = new SqlCommand(Fechas, connection, tx);
            bool conFechas = Convert.ToInt32(await check.ExecuteScalarAsync()) == 1;
            string vigencia = conFechas ? @" AND (g.MesInicio IS NULL OR g.MesInicio<=@mes)
 AND (g.MesFin IS NULL OR g.MesFin>=@mes)" : "";
            await using var command = new SqlCommand(@"
DECLARE @mes date=DATEFROMPARTS(YEAR(GETDATE()),MONTH(GETDATE()),1);
INSERT dbo.GASTO_PERSONAL_PERIODO(IdGastoPersonal,Anio,Mes,MontoProgramado,FechaVencimiento)
SELECT g.IdGastoPersonal,YEAR(@mes),MONTH(@mes),g.MontoMensual,
 CASE WHEN g.DiaVencimiento IS NULL THEN NULL WHEN g.DiaVencimiento>DAY(EOMONTH(@mes))
 THEN EOMONTH(@mes) ELSE DATEADD(day,g.DiaVencimiento-1,@mes) END
FROM dbo.GASTO_PERSONAL g WHERE g.Activo=1" + vigencia + @"
 AND NOT EXISTS(SELECT 1 FROM dbo.GASTO_PERSONAL_PERIODO p WITH(UPDLOCK,HOLDLOCK)
 WHERE p.IdGastoPersonal=g.IdGastoPersonal AND p.Anio=YEAR(@mes) AND p.Mes=MONTH(@mes));",connection,tx);
            await command.ExecuteNonQueryAsync();
            return conFechas;
        }
    }

    public sealed partial class FinanzasOperativasController
    {
        public sealed class GastoFijo
        {
            public int Id { get; set; }
            public string Nombre { get; set; } = "";
            public decimal Monto { get; set; }
            public int? Dia { get; set; }
            public string? Inicio { get; set; }
            public string? Fin { get; set; }
            public bool Activo { get; set; } = true;
            public bool ActualizarMes { get; set; }
        }

        [HttpGet("salidas/fijas")]
        public async Task<IActionResult> ListarFijas()
        {
            if (!UserId.HasValue) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503);
            await using var cn = new SqlConnection(ConnectionString);
            await cn.OpenAsync();
            var fechas = await PeriodosGasto.Generar(cn);
            var rows = new List<object>();
            var range = fechas ? "CONVERT(char(7),g.MesInicio,126),CONVERT(char(7),g.MesFin,126)" : "NULL,NULL";
            await using var cmd = new SqlCommand(@"
SELECT g.IdGastoPersonal,g.Nombre,g.MontoMensual,g.DiaVencimiento,g.Activo," + range + @",
 p.MontoProgramado,ISNULL(x.Pagado,0)
FROM dbo.GASTO_PERSONAL g
LEFT JOIN dbo.GASTO_PERSONAL_PERIODO p ON p.IdGastoPersonal=g.IdGastoPersonal AND p.Anio=YEAR(GETDATE()) AND p.Mes=MONTH(GETDATE())
OUTER APPLY(SELECT SUM(Monto) Pagado FROM dbo.PAGO_GASTO_PERSONAL WHERE IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal AND Anulado=0)x
ORDER BY g.Activo DESC,g.Nombre;",cn);
            await using var r = await cmd.ExecuteReaderAsync();
            while(await r.ReadAsync()) rows.Add(new {
                id=r.GetInt32(0), nombre=r.GetString(1), monto=r.GetDecimal(2), dia=r.IsDBNull(3)?(int?)null:Convert.ToInt32(r[3]),
                activo=r.GetBoolean(4), inicio=r[5].ToString(), fin=r[6].ToString(),
                cuota=r.IsDBNull(7)?0m:r.GetDecimal(7), pagado=r.GetDecimal(8)
            });
            return Ok(new { mes=DateTime.Today.ToString("yyyy-MM"), gastos=rows });
        }

        private static bool MesValido(string? valor, out DateTime mes) =>
            DateTime.TryParseExact(valor+"-01","yyyy-MM-dd",CultureInfo.InvariantCulture,DateTimeStyles.None,out mes);

        [HttpPost("salidas/fijas")]
        public async Task<IActionResult> GuardarFija([FromBody] GastoFijo gasto)
        {
            if (!UserId.HasValue) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503);
            var nombre = gasto.Nombre?.Trim() ?? "";
            DateTime inicio=default,fin=default;
            if (gasto.Id<0 || nombre.Length is 0 or >100 || gasto.Monto<=0 || gasto.Monto>99999999.99m ||
                decimal.Round(gasto.Monto,2)!=gasto.Monto || gasto.Dia is <1 or >31 ||
                (!string.IsNullOrEmpty(gasto.Inicio) && !MesValido(gasto.Inicio,out inicio)) ||
                (!string.IsNullOrEmpty(gasto.Fin) && (!MesValido(gasto.Fin,out fin) || fin<inicio)))
                return BadRequest(new { mensaje="Verifica nombre, cuota, día y rango de meses." });
            try
            {
                await using var cn = new SqlConnection(ConnectionString);
                await cn.OpenAsync();
                using var tx = cn.BeginTransaction(IsolationLevel.Serializable);
                await using (var install = new SqlCommand(PeriodosGasto.Instalar,cn,tx))
                    await install.ExecuteNonQueryAsync();
                await PeriodosGasto.Generar(cn,tx);
                await using var cmd = new SqlCommand(@"
DECLARE @mes date=DATEFROMPARTS(YEAR(GETDATE()),MONTH(GETDATE()),1);
IF @activo=1 AND EXISTS(SELECT 1 FROM dbo.GASTO_PERSONAL WITH(UPDLOCK,HOLDLOCK)
 WHERE Nombre=@nombre AND IdGastoPersonal<>@id AND Activo=1
 AND (MesFin IS NULL OR MesFin>=ISNULL(@inicio,@mes)) AND (@fin IS NULL OR MesInicio IS NULL OR MesInicio<=@fin))
 THROW 51101,'Ya hay una cuota con ese nombre en esas fechas. Edita la existente.',1;
IF @id=0 BEGIN
 IF @fin<@mes THROW 51102,'La última cuota de un gasto nuevo debe ser de este mes o posterior.',1;
 INSERT dbo.GASTO_PERSONAL(Nombre,MontoMensual,DiaVencimiento,MesInicio,MesFin,Activo)
 VALUES(@nombre,@monto,@dia,ISNULL(@inicio,@mes),@fin,@activo);
 SET @id=CONVERT(int,SCOPE_IDENTITY());
END
ELSE BEGIN
 UPDATE dbo.GASTO_PERSONAL SET Nombre=@nombre,MontoMensual=@monto,DiaVencimiento=@dia,
 MesInicio=@inicio,MesFin=@fin,Activo=@activo WHERE IdGastoPersonal=@id;
 IF @@ROWCOUNT=0 THROW 51103,'No se encontró la cuota. Actualiza la lista.',1;
 DECLARE @vigente bit=CASE WHEN @activo=1 AND ISNULL(@inicio,@mes)<=@mes AND ISNULL(@fin,@mes)>=@mes THEN 1 ELSE 0 END;
 UPDATE p SET MontoProgramado=CASE WHEN @vigente=1 THEN @monto ELSE 0 END,
 FechaVencimiento=CASE WHEN @dia IS NULL OR @vigente=0 THEN NULL WHEN @dia>DAY(EOMONTH(@mes)) THEN EOMONTH(@mes) ELSE DATEADD(day,@dia-1,@mes) END
 FROM dbo.GASTO_PERSONAL_PERIODO p WHERE p.IdGastoPersonal=@id AND p.Anio=YEAR(@mes) AND p.Mes=MONTH(@mes)
 AND ((@vigente=1 AND (@aplicar=1 OR p.MontoProgramado=0))
 OR (@vigente=0 AND NOT EXISTS(SELECT 1 FROM dbo.PAGO_GASTO_PERSONAL WHERE IdPeriodoGastoPersonal=p.IdPeriodoGastoPersonal AND Anulado=0)));
END
SELECT @id;",cn,tx);
                cmd.Parameters.Add("@id",SqlDbType.Int).Value=gasto.Id;
                cmd.Parameters.Add("@nombre",SqlDbType.VarChar,100).Value=nombre;
                AddMoney(cmd,"@monto",gasto.Monto);
                cmd.Parameters.Add("@dia",SqlDbType.TinyInt).Value=(object?)gasto.Dia??DBNull.Value;
                cmd.Parameters.Add("@inicio",SqlDbType.Date).Value=inicio==default?DBNull.Value:(object)inicio;
                cmd.Parameters.Add("@fin",SqlDbType.Date).Value=fin==default?DBNull.Value:(object)fin;
                cmd.Parameters.Add("@activo",SqlDbType.Bit).Value=gasto.Activo;
                cmd.Parameters.Add("@aplicar",SqlDbType.Bit).Value=gasto.ActualizarMes;
                var id=Convert.ToInt32(await cmd.ExecuteScalarAsync());
                await PeriodosGasto.Generar(cn,tx);
                await tx.CommitAsync();
                return Ok(new { id });
            }
            catch(SqlException ex) when(ex.Number is 51101 or 51102 or 51103 or 1205)
            { return Conflict(new { mensaje=ex.Number==1205?"Otra sesión modificó los gastos. Actualiza la lista.":ex.Message }); }
            catch(SqlException ex)
            {
                _logger.LogError(ex,"No se pudo guardar la cuota mensual");
                return StatusCode(503,new { mensaje="No se pudo guardar. Revisa la conexión y el permiso para instalar las fechas de gastos fijos." });
            }
        }
    }
}
