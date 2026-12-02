using System;
using System.Data;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;

namespace ImagenPDF.Controllers
{
    [ApiController]
    [Route("api/finanzas/correcciones-cierres")]
    public sealed class FinanzasCorreccionesCierresController : ControllerBase
    {
        private readonly IConfiguration _configuration;
        private readonly ILogger<FinanzasCorreccionesCierresController> _logger;

        public FinanzasCorreccionesCierresController(IConfiguration configuration, ILogger<FinanzasCorreccionesCierresController> logger)
        {
            _configuration = configuration;
            _logger = logger;
        }

        private string? ConnectionString => _configuration.GetConnectionString("ProductDb");
        private int? UserId => HttpContext.Session.GetInt32("ProductUserId");

        [HttpGet]
        public async Task<IActionResult> History()
        {
            if (!UserId.HasValue) return Unauthorized(new { mensaje = "Inicia sesión para revisar correcciones de cierres." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503, new { mensaje = "Falta configurar SQL Server." });
            try
            {
                await using var connection = new SqlConnection(ConnectionString);
                await connection.OpenAsync();
                await using var command = new SqlCommand(@"
DECLARE @ultimoActivo int;
SELECT @ultimoActivo=MAX(c.IdCierreTemporal)
FROM dbo.FIN_CIERRE_TEMPORAL c
WHERE NOT EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_CORRECCION r WHERE r.IdCierreOriginal=c.IdCierreTemporal);
SELECT TOP(100) c.IdCierreTemporal,c.FechaCierre,c.Ventas,c.CapitalAsignado,c.PersonalAsignado,
       c.SalidasCapitalCaja,c.SalidasGananciaCaja,c.MontoCierresPendientes,c.Conciliado,u.NombreCompleto,
       CASE WHEN r.IdCorreccion IS NULL THEN CAST(0 AS bit) ELSE CAST(1 AS bit) END Revertido,
       r.IdCierreReemplazo,r.Motivo,r.FechaRegistro,ur.NombreCompleto UsuarioReversion,
       CASE WHEN EXISTS(SELECT 1 FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=x.IdLote WHERE x.IdCierreTemporal=c.IdCierreTemporal AND l.Anulado=0) THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END Depositado,
       CASE WHEN EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_VENTA_BANCO v WHERE v.IdCierreTemporal=c.IdCierreTemporal) THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END TieneVentaTransferencia,
       CASE WHEN c.IdCierreTemporal=@ultimoActivo AND c.Conciliado=0 AND r.IdCorreccion IS NULL
                  AND NOT EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_CORRECCION p WHERE p.IdCierreReemplazo IS NULL)
                  AND NOT EXISTS(SELECT 1 FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=x.IdLote WHERE x.IdCierreTemporal=c.IdCierreTemporal AND l.Anulado=0)
                  AND NOT EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_VENTA_BANCO v WHERE v.IdCierreTemporal=c.IdCierreTemporal)
            THEN CAST(1 AS bit) ELSE CAST(0 AS bit) END PuedeRevertir
FROM dbo.FIN_CIERRE_TEMPORAL c
LEFT JOIN dbo.USUARIO u ON u.IdUsuario=c.IdUsuario
LEFT JOIN dbo.FIN_CIERRE_CORRECCION r ON r.IdCierreOriginal=c.IdCierreTemporal
LEFT JOIN dbo.USUARIO ur ON ur.IdUsuario=r.IdUsuario
ORDER BY c.FechaCierre DESC,c.IdCierreTemporal DESC;", connection);
                var rows = new System.Collections.Generic.List<object>();
                await using var reader = await command.ExecuteReaderAsync();
                while (await reader.ReadAsync())
                {
                    rows.Add(new
                    {
                        id = reader.GetInt32(0),
                        fecha = reader.GetDateTime(1).ToString("dd/MM/yyyy HH:mm"),
                        ventas = reader.GetDecimal(2),
                        capital = reader.GetDecimal(3),
                        ganancia = reader.GetDecimal(4),
                        salidasCapital = reader.GetDecimal(5),
                        salidasGanancia = reader.GetDecimal(6),
                        cierresPendientesIncluidos = reader.GetDecimal(7),
                        conciliado = reader.GetBoolean(8),
                        responsable = reader.IsDBNull(9) ? "" : reader.GetString(9),
                        revertido = reader.GetBoolean(10),
                        idReemplazo = reader.IsDBNull(11) ? (int?)null : reader.GetInt32(11),
                        motivoReversion = reader.IsDBNull(12) ? "" : reader.GetString(12),
                        fechaReversion = reader.IsDBNull(13) ? "" : reader.GetDateTime(13).ToString("dd/MM/yyyy HH:mm"),
                        usuarioReversion = reader.IsDBNull(14) ? "" : reader.GetString(14),
                        depositado = reader.GetBoolean(15),
                        tieneVentaTransferencia = reader.GetBoolean(16),
                        puedeRevertir = reader.GetBoolean(17)
                    });
                }
                return Ok(new { cierres = rows });
            }
            catch (SqlException ex)
            {
                _logger.LogError(ex, "No se pudo consultar correcciones de cierres.");
                return StatusCode(503, new { mensaje = ex.Number is 207 or 208 ? "Aplica la migración de cierres pendientes y correcciones para abrir este módulo." : "No se pudo consultar el historial de cierres." });
            }
        }

        [HttpPost("{id:int}/revertir")]
        public async Task<IActionResult> Reverse(int id, [FromBody] ReverseClosingRequest request)
        {
            if (!UserId.HasValue) return Unauthorized(new { mensaje = "La sesión venció. Inicia sesión otra vez." });
            var reason = (request.Motivo ?? "").Trim();
            if (id <= 0 || reason.Length < 5 || reason.Length > 500)
                return BadRequest(new { mensaje = "Escribe un motivo claro de entre 5 y 500 caracteres." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return StatusCode(503, new { mensaje = "Falta configurar SQL Server." });

            try
            {
                await using var connection = new SqlConnection(ConnectionString);
                await connection.OpenAsync();
                using var transaction = connection.BeginTransaction(IsolationLevel.Serializable);
                try
                {
                    await using var command = new SqlCommand(@"
DECLARE @ultimoActivo int,@Conciliado bit,@Encontrado bit=0,@fechaOriginal datetime2(0),@fechaCorteAnterior datetime2(0),@ultimaConciliacion datetime2(0);
SELECT @ultimoActivo=MAX(c.IdCierreTemporal)
FROM dbo.FIN_CIERRE_TEMPORAL c WITH(UPDLOCK,HOLDLOCK)
WHERE NOT EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_CORRECCION r WHERE r.IdCierreOriginal=c.IdCierreTemporal);
SELECT @Conciliado=Conciliado,@Encontrado=1
FROM dbo.FIN_CIERRE_TEMPORAL WITH(UPDLOCK,HOLDLOCK) WHERE IdCierreTemporal=@id;
IF @Encontrado=0 THROW 51401,'No se encontró el cierre seleccionado.',1;
IF EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_CORRECCION WITH(UPDLOCK,HOLDLOCK) WHERE IdCierreOriginal=@id) THROW 51402,'Este cierre ya fue revertido. Cada cierre solo se puede revertir una vez.',1;
IF EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_CORRECCION WITH(UPDLOCK,HOLDLOCK) WHERE IdCierreReemplazo IS NULL) THROW 51403,'Primero guarda el cierre que reemplaza la corrección pendiente.',1;
IF @id<>@ultimoActivo THROW 51404,'Solo se puede revertir el cierre activo más reciente. Corrige primero los cierres posteriores.',1;
IF @Conciliado=1 THROW 51405,'Este cierre ya fue conciliado; no se puede revertir desde este módulo.',1;
IF EXISTS(SELECT 1 FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x WITH(UPDLOCK,HOLDLOCK) JOIN dbo.FIN_DEPOSITO_LOTE l ON l.IdLote=x.IdLote WHERE x.IdCierreTemporal=@id AND l.Anulado=0) THROW 51406,'Este cierre ya está incluido en un depósito. Anula ese depósito con su comprobante antes de corregir el cierre.',1;
IF EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_VENTA_BANCO WITH(UPDLOCK,HOLDLOCK) WHERE IdCierreTemporal=@id) THROW 51407,'Este cierre tiene una venta por transferencia vinculada a un banco; no se puede revertir sin corregir antes ese movimiento bancario.',1;
SELECT @fechaOriginal=FechaCierre FROM dbo.FIN_CIERRE_TEMPORAL WHERE IdCierreTemporal=@id;
SELECT @fechaCorteAnterior=MAX(c.FechaCierre) FROM dbo.FIN_CIERRE_TEMPORAL c
WHERE c.IdCierreTemporal<@id AND NOT EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_CORRECCION r WHERE r.IdCierreOriginal=c.IdCierreTemporal);
IF @fechaCorteAnterior IS NULL SET @fechaCorteAnterior=CONVERT(datetime2(0),CONVERT(date,@fechaOriginal));
SELECT @ultimaConciliacion=MAX(FechaRegistro) FROM dbo.FIN_CONCILIACION;
IF @ultimaConciliacion>@fechaCorteAnterior SET @fechaCorteAnterior=@ultimaConciliacion;
INSERT dbo.FIN_CIERRE_CORRECCION(IdCierreOriginal,Motivo,IdUsuario,FechaCorteAnterior,VentasOriginal,CapitalOriginal,GananciaOriginal,SalidasCajaOriginal,SalidasCapitalOriginal,SalidasGananciaOriginal,EfectivoInicialOriginal,EfectivoContadoOriginal,MontoCierresPendientesOriginal)
SELECT IdCierreTemporal,@motivo,@usuario,@fechaCorteAnterior,Ventas,CapitalAsignado,PersonalAsignado,ISNULL(SalidasCaja,0),SalidasCapitalCaja,SalidasGananciaCaja,EfectivoInicial,EfectivoContado,MontoCierresPendientes
FROM dbo.FIN_CIERRE_TEMPORAL WHERE IdCierreTemporal=@id;
SELECT SCOPE_IDENTITY();", connection, (SqlTransaction)transaction);
                    command.Parameters.Add("@id", SqlDbType.Int).Value = id;
                    command.Parameters.Add("@motivo", SqlDbType.VarChar, 500).Value = reason;
                    command.Parameters.Add("@usuario", SqlDbType.Int).Value = UserId.Value;
                    var correctionId = Convert.ToInt32(await command.ExecuteScalarAsync());
                    await transaction.CommitAsync();
                    return Ok(new { idCorreccion = correctionId, idCierre = id, mensaje = "Cierre revertido con auditoría. No se modificaron los bancos; el siguiente cierre guardado quedará vinculado como reemplazo." });
                }
                catch
                {
                    if (transaction.Connection != null) await transaction.RollbackAsync();
                    throw;
                }
            }
            catch (SqlException ex) when (ex.Number is >= 51401 and <= 51407)
            {
                return Conflict(new { mensaje = ex.Message });
            }
            catch (SqlException ex)
            {
                _logger.LogError(ex, "No se pudo revertir el cierre {ClosingId}.", id);
                return StatusCode(503, new { mensaje = ex.Number is 207 or 208 ? "Aplica la migración de cierres pendientes y correcciones para usar este módulo." : "No se pudo revertir el cierre. No se guardó ningún cambio." });
            }
        }

        public sealed class ReverseClosingRequest
        {
            public string? Motivo { get; set; }
        }
    }
}
