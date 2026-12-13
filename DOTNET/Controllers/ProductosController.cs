using System;
using System.Collections.Generic;
using System.Data;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using ImagenPDF.Infrastructure;

namespace ImagenPDF.Controllers
{
    [ApiController]
    [Route("api/productos")]
    public sealed class ProductosController : ControllerBase
    {
        private static readonly string[] WebPageCodes = { "dashboard.html", "finanzas.html", "depositos.html", "salidas.html", "conciliacion.html", "productos.html", "venta.html", "corregir-cierres.html" };
        private readonly IConfiguration _configuration;
        private readonly ILogger<ProductosController> _logger;
        private readonly IWebHostEnvironment _environment;
        public ProductosController(IConfiguration configuration, ILogger<ProductosController> logger, IWebHostEnvironment environment)
        {
            _configuration = configuration;
            _logger = logger;
            _environment = environment;
        }

        private string? ConnectionString => _configuration.GetConnectionString("ProductDb");
        private bool IsSignedIn => HttpContext.Session.GetInt32("ProductUserId").HasValue;

        [HttpGet("sesion")]
        public IActionResult SessionStatus() => Ok(new { autenticado = IsSignedIn,
            nombre = HttpContext.Session.GetString("ProductUserName") });

        [HttpPost("sesion")]
        public async Task<IActionResult> Login([FromBody] LoginRequest request)
        {
            if (string.IsNullOrEmpty(request.Clave))
                return BadRequest(new { mensaje = "Escribe tu contraseña." });
            if (!WebPageCodes.Contains(request.Pagina ?? string.Empty, StringComparer.OrdinalIgnoreCase))
                return BadRequest(new { mensaje = "No se pudo identificar la página que intenta abrirse." });
            if (string.IsNullOrWhiteSpace(ConnectionString))
                return StatusCode(503, new { mensaje = "Falta configurar la conexión de SQL Server en el servidor." });

            try
            {
                await using var connection = new SqlConnection(ConnectionString);
                await connection.OpenAsync();
                await using var command = new SqlCommand(@"SELECT TOP (2) IdUsuario, NombreCompleto, EsAdministradorPrincipal
                    FROM dbo.USUARIO WHERE Estado = 1 AND UPPER(Clave) = UPPER(@clave) ORDER BY IdUsuario", connection);
                command.Parameters.Add("@clave", SqlDbType.VarChar, 50).Value = request.Clave.ToUpperInvariant();
                await using var reader = await command.ExecuteReaderAsync();
                if (!await reader.ReadAsync()) return Unauthorized(new { mensaje = "Usuario o contraseña incorrectos." });
                var userId = reader.GetInt32(0);
                var userName = reader.IsDBNull(1) ? "Usuario" : reader.GetString(1);
                var isPrincipal = reader.GetBoolean(2);
                var duplicate = await reader.ReadAsync();
                await reader.CloseAsync();
                if (duplicate) return Unauthorized(new { mensaje = "Esta contraseña corresponde a más de una cuenta. Pide que las contraseñas de usuario sean distintas." });
                if (!isPrincipal)
                {
                    await using var permission = new SqlCommand(@"SELECT CASE WHEN EXISTS(
SELECT 1 FROM dbo.PERMISO_PAGINA_WEB p INNER JOIN dbo.PAGINA_WEB w ON w.CodigoPagina=p.CodigoPagina AND w.Activa=1
WHERE p.IdUsuario=@usuario AND p.CodigoPagina=@pagina) THEN 1 ELSE 0 END;", connection);
                    permission.Parameters.Add("@usuario", SqlDbType.Int).Value = userId;
                    permission.Parameters.Add("@pagina", SqlDbType.VarChar, 100).Value = request.Pagina;
                    if (Convert.ToInt32(await permission.ExecuteScalarAsync()) != 1)
                        return StatusCode(StatusCodes.Status403Forbidden, new { mensaje = "Tu usuario no tiene permiso para abrir esta página. Pide al administrador principal que te habilite el acceso." });
                }
                HttpContext.Session.SetInt32("ProductUserId", userId);
                HttpContext.Session.SetString("ProductUserName", userName);
                return Ok(new { autenticado = true, nombre = HttpContext.Session.GetString("ProductUserName") });
            }
            catch (SqlException ex)
            {
                _logger.LogError(ex, "Error SQL durante el inicio de sesión. Código SQL {SqlErrorNumber}.", ex.Number);
                var detail = ex.Number switch
                {
                    -2 => "La conexión a SQL Server agotó el tiempo de espera.",
                    53 or 11001 => "No se pudo encontrar SQL Server en la dirección configurada.",
                    18456 => "SQL Server rechazó las credenciales configuradas para la aplicación.",
                    229 => "El usuario SQL no tiene permiso para consultar dbo.USUARIO.",
                    207 or 208 => "La tabla o las columnas de usuario no coinciden con el esquema esperado.",
                    _ => $"SQL Server devolvió el error {ex.Number} al validar el usuario."
                };
                return StatusCode(503, new { mensaje = $"No se pudo validar el acceso. {detail} Revisa el registro del servidor para ver el detalle." });
            }
        }

        [HttpDelete("sesion")]
        public IActionResult Logout()
        {
            HttpContext.Session.Clear();
            return Ok(new { autenticado = false });
        }

        [HttpGet("catalogos")]
        public async Task<IActionResult> Catalogs()
        {
            if (!IsSignedIn) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            var result = new CatalogResponse();
            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            result.Categorias.AddRange(await ReadRowsAsync(connection, "SELECT IdCategoria, Descripcion FROM dbo.CATEGORIA WHERE Estado = 1 ORDER BY Descripcion", r => new OptionItem(r.GetInt32(0), r.GetString(1)), "categorías", result.Avisos));
            result.GruposReposicion.AddRange(await ReadRowsAsync(connection, "SELECT IdGrupoReposicion, Nombre, CantidadMinima, CantidadMaxima FROM dbo.GRUPO_REPOSICION WHERE Activo = 1 ORDER BY Nombre", r => new ReplenishmentItem(r.GetInt32(0), r.GetString(1), r.GetInt32(2), r.GetInt32(3)), "grupos de productos", result.Avisos));
            result.GruposProveedor.AddRange(await ReadRowsAsync(connection, "SELECT IdGrupoProveedor, Nombre FROM dbo.GRUPO_PROVEEDOR WHERE Activo = 1 ORDER BY Nombre", r => new OptionItem(r.GetInt32(0), r.GetString(1)), "grupos de proveedores", result.Avisos));
            result.Proveedores.AddRange(await ReadRowsAsync(connection, "SELECT IdProveedor, RazonSocial FROM dbo.PROVEEDOR WHERE Estado = 1 ORDER BY RazonSocial", r => new OptionItem(r.GetInt32(0), r.GetString(1)), "proveedores", result.Avisos));
            return Ok(result);
        }

        [HttpGet("administracion")]
        public async Task<IActionResult> AdministrationCatalogs()
        {
            if (!IsSignedIn) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            var result = new AdministrationResponse();
            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            result.Categorias.AddRange(await ReadRowsAsync(connection, "SELECT IdCategoria, Descripcion, Estado FROM dbo.CATEGORIA ORDER BY Descripcion", r => new ManagedItem(r.GetInt32(0), r.GetString(1), !r.IsDBNull(2) && r.GetBoolean(2)), "categorías", result.Avisos));
            result.GruposProducto.AddRange(await ReadRowsAsync(connection, "SELECT IdGrupoReposicion, Nombre, Activo, CantidadMinima, CantidadMaxima FROM dbo.GRUPO_REPOSICION ORDER BY Nombre", r => new ProductGroupAdminItem(r.GetInt32(0), r.GetString(1), r.GetBoolean(2), r.GetInt32(3), r.GetInt32(4)), "grupos de productos", result.Avisos));
            result.GruposProveedor.AddRange(await ReadRowsAsync(connection, "SELECT IdGrupoProveedor, Nombre, Activo FROM dbo.GRUPO_PROVEEDOR ORDER BY Nombre", r => new SupplierGroupAdminItem(r.GetInt32(0), r.GetString(1), r.GetBoolean(2)), "grupos de proveedores", result.Avisos));
            var details = await ReadRowsAsync(connection, "SELECT IdGrupoProveedor, IdProveedor FROM dbo.GRUPO_PROVEEDOR_DETALLE ORDER BY IdGrupoProveedor, IdProveedor", r => new KeyValuePair<int, int>(r.GetInt32(0), r.GetInt32(1)), "asociaciones de proveedores", result.Avisos);
            var byId = new Dictionary<int, SupplierGroupAdminItem>(); foreach (var item in result.GruposProveedor) byId[item.Id] = item;
            foreach (var detail in details) if (byId.TryGetValue(detail.Key, out var group)) group.Proveedores.Add(detail.Value);
            result.Proveedores.AddRange(await ReadRowsAsync(connection, "SELECT IdProveedor, RazonSocial FROM dbo.PROVEEDOR WHERE Estado = 1 ORDER BY RazonSocial", r => new OptionItem(r.GetInt32(0), r.GetString(1)), "proveedores", result.Avisos));
            return Ok(result);
        }

        [HttpGet("listado")]
        public async Task<IActionResult> ListProducts([FromQuery] string? q = null, [FromQuery] int pagina = 1,
            [FromQuery] int tamano = 25, [FromQuery] string estado = "todos")
        {
            if (!IsSignedIn) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            q = q?.Trim() ?? string.Empty;
            if (q.Length > 500) return BadRequest(new { mensaje = "La búsqueda admite hasta 500 caracteres." });
            pagina = Math.Max(1, pagina);
            tamano = Math.Clamp(tamano, 1, 50);
            estado = (estado ?? "todos").Trim().ToLowerInvariant();
            if (estado != "todos" && estado != "activos" && estado != "inactivos")
                return BadRequest(new { mensaje = "El filtro de estado no es válido." });

            var escaped = q.Replace("~", "~~").Replace("%", "~%").Replace("_", "~_").Replace("[", "~[");
            var pattern = "%" + escaped + "%";
            var stateFilter = estado == "activos" ? " AND p.Estado=1" : estado == "inactivos" ? " AND p.Estado=0" : string.Empty;
            try
            {
                await using var connection = new SqlConnection(ConnectionString);
                await connection.OpenAsync();
                long total;
                await using (var count = new SqlCommand($@"SELECT COUNT_BIG(*) FROM dbo.PRODUCTO p
                    WHERE (@q='' OR p.Codigo LIKE @pattern ESCAPE '~' OR p.Nombre LIKE @pattern ESCAPE '~'
                        OR ISNULL(p.Equivalencia,'') LIKE @pattern ESCAPE '~' OR ISNULL(p.Descripcion,'') LIKE @pattern ESCAPE '~'){stateFilter};", connection))
                {
                    count.Parameters.Add("@q", SqlDbType.VarChar, 500).Value = q;
                    count.Parameters.Add("@pattern", SqlDbType.VarChar, 1002).Value = pattern;
                    total = Convert.ToInt64(await count.ExecuteScalarAsync());
                }

                var items = new List<ProductListItem>();
                await using (var command = new SqlCommand($@"SELECT p.IdProducto, p.Codigo, p.Nombre, p.Equivalencia,
                        ISNULL(c.Descripcion,''), p.Stock, p.PrecioVenta, p.Estado, p.ImagenRuta
                    FROM dbo.PRODUCTO p LEFT JOIN dbo.CATEGORIA c ON c.IdCategoria=p.IdCategoria
                    WHERE (@q='' OR p.Codigo LIKE @pattern ESCAPE '~' OR p.Nombre LIKE @pattern ESCAPE '~'
                        OR ISNULL(p.Equivalencia,'') LIKE @pattern ESCAPE '~' OR ISNULL(p.Descripcion,'') LIKE @pattern ESCAPE '~'){stateFilter}
                    ORDER BY CASE WHEN p.Codigo=@q THEN 0 WHEN p.Equivalencia=@q THEN 1 WHEN p.Nombre=@q THEN 2 ELSE 3 END,
                        p.Nombre, p.IdProducto OFFSET @offset ROWS FETCH NEXT @take ROWS ONLY;", connection))
                {
                    command.Parameters.Add("@q", SqlDbType.VarChar, 500).Value = q;
                    command.Parameters.Add("@pattern", SqlDbType.VarChar, 1002).Value = pattern;
                    command.Parameters.Add("@offset", SqlDbType.BigInt).Value = ((long)pagina - 1L) * tamano;
                    command.Parameters.Add("@take", SqlDbType.Int).Value = tamano;
                    await using var reader = await command.ExecuteReaderAsync();
                    while (await reader.ReadAsync())
                    {
                        items.Add(new ProductListItem(reader.GetInt32(0), reader.IsDBNull(1) ? string.Empty : reader.GetString(1),
                            reader.IsDBNull(2) ? string.Empty : reader.GetString(2), reader.IsDBNull(3) ? string.Empty : reader.GetString(3),
                            reader.IsDBNull(4) ? string.Empty : reader.GetString(4), reader.IsDBNull(5) ? 0 : reader.GetInt32(5),
                            reader.IsDBNull(6) ? 0m : reader.GetDecimal(6), !reader.IsDBNull(7) && reader.GetBoolean(7),
                            reader.IsDBNull(8) ? null : reader.GetString(8)));
                    }
                }
                return Ok(new ProductListResponse(items, total, pagina, tamano));
            }
            catch (SqlException ex) when (ex.Number == 229)
            {
                return StatusCode(403, new { mensaje = "La conexión SQL no tiene permiso para consultar el catálogo de productos." });
            }
            catch (SqlException ex) when (ex.Number == 207 || ex.Number == 208)
            {
                _logger.LogError(ex, "No se pudo consultar el catálogo web de productos.");
                return StatusCode(503, new { mensaje = "La tabla o las columnas del catálogo no coinciden con el esquema de productos." });
            }
        }

        [HttpGet("{id:int}")]
        public Task<IActionResult> GetProduct(int id) => ReadProduct(id, null);

        [HttpGet("por-codigo")]
        public Task<IActionResult> GetProductByCode([FromQuery] string? codigo) =>
            ReadProduct(null, codigo?.Trim().ToUpperInvariant() ?? string.Empty);

        private async Task<IActionResult> ReadProduct(int? id, string? codigo)
        {
            if (!IsSignedIn) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            if (codigo != null && (codigo.Length == 0 || codigo.Length > 50))
                return BadRequest(new { mensaje = "El código debe tener entre 1 y 50 caracteres." });
            await using var command = new SqlCommand(@"SELECT p.IdProducto, p.Codigo, p.Nombre, p.Descripcion, p.Equivalencia,
                    p.IdCategoria, p.IdGrupoReposicion, p.CantidadMinima, p.CantidadMaxima, p.IdGrupoProveedor,
                    p.PrecioCompra, p.PrecioVenta, ISNULL(p.Porcentaje,0)*100, p.Estado, p.ImagenRuta,
                    ISNULL(c.Descripcion,''), ISNULL(gr.Nombre,''), ISNULL(gp.Nombre,'')
                FROM dbo.PRODUCTO p
                LEFT JOIN dbo.CATEGORIA c ON c.IdCategoria=p.IdCategoria
                LEFT JOIN dbo.GRUPO_REPOSICION gr ON gr.IdGrupoReposicion=p.IdGrupoReposicion
                LEFT JOIN dbo.GRUPO_PROVEEDOR gp ON gp.IdGrupoProveedor=p.IdGrupoProveedor
                WHERE " + (codigo == null ? "p.IdProducto=@id" : "p.Codigo=@codigo"), connection);
            if (codigo == null) command.Parameters.Add("@id", SqlDbType.Int).Value = id;
            else command.Parameters.Add("@codigo", SqlDbType.VarChar, 50).Value = codigo;
            await using var reader = await command.ExecuteReaderAsync();
            if (!await reader.ReadAsync())
            {
                if (codigo != null) return NoContent();
                return NotFound(new { mensaje = "No se encontró el producto." });
            }
            return Ok(new ProductDetailItem(reader.GetInt32(0), reader.GetString(1), reader.GetString(2),
                reader.IsDBNull(3) ? string.Empty : reader.GetString(3), reader.IsDBNull(4) ? string.Empty : reader.GetString(4),
                reader.GetInt32(5), reader.IsDBNull(6) ? (int?)null : reader.GetInt32(6),
                reader.IsDBNull(7) ? (int?)null : reader.GetInt32(7), reader.IsDBNull(8) ? (int?)null : reader.GetInt32(8),
                reader.IsDBNull(9) ? (int?)null : reader.GetInt32(9), reader.IsDBNull(10) ? 0m : reader.GetDecimal(10),
                reader.IsDBNull(11) ? 0m : reader.GetDecimal(11), reader.IsDBNull(12) ? 0m : reader.GetDecimal(12),
                !reader.IsDBNull(13) && reader.GetBoolean(13), reader.IsDBNull(14) ? null : reader.GetString(14),
                reader.IsDBNull(15) ? string.Empty : reader.GetString(15), reader.IsDBNull(16) ? string.Empty : reader.GetString(16),
                reader.IsDBNull(17) ? string.Empty : reader.GetString(17)));
        }

        [HttpPut("{id:int}")]
        [RequestSizeLimit(8L * 1024 * 1024)]
        public async Task<IActionResult> UpdateProduct(int id, [FromBody] ProductRequest request)
        {
            if (!IsSignedIn) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            var codigo = request.Codigo?.Trim().ToUpperInvariant() ?? string.Empty;
            var nombre = request.Nombre?.Trim().ToUpperInvariant() ?? string.Empty;
            var descripcion = string.IsNullOrWhiteSpace(request.Descripcion) ? null : request.Descripcion.Trim().ToUpperInvariant();
            var equivalencia = string.IsNullOrWhiteSpace(request.Equivalencia) ? null : request.Equivalencia.Trim().ToUpperInvariant();
            if (string.IsNullOrWhiteSpace(codigo) || codigo.Length > 50 || string.IsNullOrWhiteSpace(nombre) || nombre.Length > 500 ||
                (descripcion?.Length ?? 0) > 500 || (equivalencia?.Length ?? 0) > 500)
                return BadRequest(new { mensaje = "El código admite hasta 50 caracteres; nombre, descripción y equivalencia admiten hasta 500." });
            if (request.PrecioCompra < 0 || request.Porcentaje < 0 || request.Porcentaje > 100000)
                return BadRequest(new { mensaje = "El costo y el porcentaje deben ser valores válidos y no negativos." });
            var purchasePrice = request.PrecioCompra;
            var salePrice = request.PrecioVenta;
            if (!request.Estado && purchasePrice == 0 && salePrice == 0)
            {
                // Permite actualizar datos de productos inactivos antiguos sin precios registrados.
            }
            else if (request.CalcularCosto || purchasePrice == 0)
            {
                if (request.Porcentaje <= 0 || salePrice <= 0 || Math.Abs(salePrice * 4 - Math.Round(salePrice * 4)) > 0.0001m)
                    return BadRequest(new { mensaje = "Para calcular el costo, indica precio de venta válido en intervalos de Q0.25 y un porcentaje mayor que cero." });
                purchasePrice = decimal.Round(salePrice / (1m + request.Porcentaje / 100m), 2, MidpointRounding.AwayFromZero);
                if (purchasePrice <= 0) return BadRequest(new { mensaje = "Con esos datos, el costo calculado es menor a Q0.01." });
            }
            else
            {
                var target = purchasePrice * (1m + request.Porcentaje / 100m);
                salePrice = decimal.Ceiling(target * 4m) / 4m;
            }
            if (purchasePrice > 99999999.99m || salePrice < 0 || salePrice > 99999999.99m || (request.Estado && salePrice <= 0) ||
                (salePrice > 0 && Math.Abs(salePrice * 4 - Math.Round(salePrice * 4)) > 0.0001m))
                return BadRequest(new { mensaje = "El costo o el precio de venta excede los límites o no respeta los intervalos de Q0.25." });
            if (!request.IdGrupoReposicion.HasValue && (!request.CantidadMinima.HasValue || !request.CantidadMaxima.HasValue ||
                request.CantidadMinima.Value < 0 || request.CantidadMaxima.Value < request.CantidadMinima.Value))
                return BadRequest(new { mensaje = "Sin grupo de productos, indica cantidades mínimas y máximas válidas." });

            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            string? oldImagePath;
            await using (var lookup = new SqlCommand("SELECT ImagenRuta FROM dbo.PRODUCTO WHERE IdProducto=@id", connection))
            {
                lookup.Parameters.Add("@id", SqlDbType.Int).Value = id;
                var value = await lookup.ExecuteScalarAsync();
                if (value == null) return NotFound(new { mensaje = "No se encontró el producto." });
                oldImagePath = value == DBNull.Value ? null : Convert.ToString(value);
            }

            string? newImageRelativePath = request.QuitarImagen ? null : oldImagePath;
            string? newImageAbsolutePath = null;
            try
            {
                if (!string.IsNullOrWhiteSpace(request.ImagenBase64))
                {
                    var bytes = Convert.FromBase64String(request.ImagenBase64);
                    if (bytes.Length == 0 || bytes.Length > 5L * 1024 * 1024)
                        return BadRequest(new { mensaje = "La foto debe pesar como máximo 5 MB." });
                    var extension = request.ImagenTipo?.ToLowerInvariant() switch { "image/jpeg" => ".jpg", "image/png" => ".png", _ => null };
                    if (extension == null || !IsValidImage(bytes, extension))
                        return BadRequest(new { mensaje = "La foto debe ser una imagen JPG o PNG válida." });
                    var folder = ProductImageStorage.ProductsFolder(_configuration, _environment);
                    Directory.CreateDirectory(folder);
                    var fileName = Guid.NewGuid().ToString("N") + extension;
                    newImageAbsolutePath = Path.Combine(folder, fileName);
                    newImageRelativePath = "productos/" + fileName;
                    await System.IO.File.WriteAllBytesAsync(newImageAbsolutePath, bytes);
                }
            }
            catch (FormatException) { return BadRequest(new { mensaje = "No se pudo leer la fotografía seleccionada." }); }
            catch (IOException ex)
            {
                DeleteNewImage(newImageAbsolutePath);
                _logger.LogError(ex, "No se pudo guardar la foto al actualizar el producto {ProductId}.", id);
                return StatusCode(503, new { mensaje = "No se pudo guardar la foto en la carpeta de imágenes del servidor." });
            }
            catch (UnauthorizedAccessException ex)
            {
                DeleteNewImage(newImageAbsolutePath);
                _logger.LogError(ex, "No hay permiso para guardar la foto del producto {ProductId}.", id);
                return StatusCode(503, new { mensaje = "El servicio web no tiene permiso para guardar la foto." });
            }

            try
            {
                await using var command = new SqlCommand("dbo.sp_ModificarProducto", connection) { CommandType = CommandType.StoredProcedure };
                command.Parameters.Add("@IdProducto", SqlDbType.Int).Value = id;
                command.Parameters.Add("@Codigo", SqlDbType.VarChar, 50).Value = codigo;
                command.Parameters.Add("@Nombre", SqlDbType.VarChar, 500).Value = nombre;
                command.Parameters.Add("@Descripcion", SqlDbType.VarChar, 500).Value = (object?)descripcion ?? DBNull.Value;
                command.Parameters.Add("@IdCategoria", SqlDbType.Int).Value = request.IdCategoria;
                var margin = command.Parameters.Add("@Porcentaje", SqlDbType.Decimal); margin.Precision = 9; margin.Scale = 4; margin.Value = request.Porcentaje / 100m;
                var cost = command.Parameters.Add("@PrecioCompra", SqlDbType.Decimal); cost.Precision = 10; cost.Scale = 2; cost.Value = purchasePrice;
                var sale = command.Parameters.Add("@PrecioVenta", SqlDbType.Decimal); sale.Precision = 10; sale.Scale = 2; sale.Value = salePrice;
                command.Parameters.Add("@Estado", SqlDbType.Bit).Value = request.Estado;
                var result = command.Parameters.Add("@Resultado", SqlDbType.Bit); result.Direction = ParameterDirection.Output;
                var message = command.Parameters.Add("@Mensaje", SqlDbType.VarChar, 500); message.Direction = ParameterDirection.Output;
                command.Parameters.Add("@IdGrupoReposicion", SqlDbType.Int).Value = (object?)request.IdGrupoReposicion ?? DBNull.Value;
                command.Parameters.Add("@CantidadMinima", SqlDbType.Int).Value = request.IdGrupoReposicion.HasValue ? DBNull.Value : (object?)request.CantidadMinima ?? DBNull.Value;
                command.Parameters.Add("@CantidadMaxima", SqlDbType.Int).Value = request.IdGrupoReposicion.HasValue ? DBNull.Value : (object?)request.CantidadMaxima ?? DBNull.Value;
                command.Parameters.Add("@IdGrupoProveedor", SqlDbType.Int).Value = (object?)request.IdGrupoProveedor ?? DBNull.Value;
                command.Parameters.Add("@ImagenRuta", SqlDbType.NVarChar, 260).Value = (object?)newImageRelativePath ?? DBNull.Value;
                command.Parameters.Add("@Equivalencia", SqlDbType.VarChar, 500).Value = (object?)equivalencia ?? DBNull.Value;
                await command.ExecuteNonQueryAsync();
                if (!Convert.ToBoolean(result.Value))
                {
                    DeleteNewImage(newImageAbsolutePath);
                    return Conflict(new { mensaje = Convert.ToString(message.Value) ?? "No se pudo actualizar el producto." });
                }
            }
            catch (SqlException ex)
            {
                DeleteNewImage(newImageAbsolutePath);
                _logger.LogError(ex, "Error SQL al actualizar producto {ProductId}. Código SQL {SqlErrorNumber}.", id, ex.Number);
                if (ex.Number == 8144 || ex.Number == 201 || ex.Number == 2812)
                    return StatusCode(503, new { mensaje = "El procedimiento dbo.sp_ModificarProducto no coincide con la versión web. Actualiza los scripts de base de datos." });
                if (ex.Number == 229) return StatusCode(403, new { mensaje = "La conexión SQL no tiene permiso para ejecutar dbo.sp_ModificarProducto." });
                if (ex.Number == 2627 || ex.Number == 2601) return Conflict(new { mensaje = "Ya existe un producto con ese código." });
                if (ex.Number == 547) return Conflict(new { mensaje = "La categoría o el grupo seleccionado ya no existe o no es válido. Actualiza los catálogos." });
                return StatusCode(500, new { mensaje = $"SQL Server no pudo actualizar el producto (error {ex.Number})." });
            }
            catch
            {
                DeleteNewImage(newImageAbsolutePath);
                throw;
            }

            if (!string.Equals(oldImagePath, newImageRelativePath, StringComparison.OrdinalIgnoreCase) && !string.IsNullOrWhiteSpace(oldImagePath))
            {
                await using var imageUseCheck = new SqlCommand("SELECT COUNT_BIG(*) FROM dbo.PRODUCTO WHERE ImagenRuta=@ruta", connection);
                imageUseCheck.Parameters.Add("@ruta", SqlDbType.NVarChar, 260).Value = oldImagePath;
                if (Convert.ToInt64(await imageUseCheck.ExecuteScalarAsync()) == 0) DeleteStoredProductImage(oldImagePath);
            }
            return Ok(new { idProducto = id, imagenRuta = newImageRelativePath, mensaje = "Producto actualizado. La existencia se conservó sin cambios." });
        }

        private void DeleteNewImage(string? path)
        {
            if (!string.IsNullOrWhiteSpace(path) && System.IO.File.Exists(path))
            {
                try { System.IO.File.Delete(path); }
                catch (IOException ex) { _logger.LogWarning(ex, "No se pudo limpiar una foto temporal de producto."); }
                catch (UnauthorizedAccessException ex) { _logger.LogWarning(ex, "No se pudo limpiar una foto de producto por falta de permisos."); }
            }
        }

        private void DeleteStoredProductImage(string? relativePath)
        {
            var name = Path.GetFileName(relativePath ?? string.Empty);
            if (string.IsNullOrWhiteSpace(name) ||
                (!name.EndsWith(".jpg", StringComparison.OrdinalIgnoreCase) && !name.EndsWith(".png", StringComparison.OrdinalIgnoreCase)) ||
                !string.Equals((relativePath ?? string.Empty).Replace('\\', '/'), "productos/" + name, StringComparison.OrdinalIgnoreCase)) return;
            DeleteNewImage(Path.Combine(ProductImagesFolder(), name));
        }

        private async Task<List<T>> ReadRowsAsync<T>(SqlConnection connection, string sql, Func<SqlDataReader, T> create, string label, List<string> warnings)
        {
            var rows = new List<T>();
            try
            {
                await using var command = new SqlCommand(sql, connection);
                await using var reader = await command.ExecuteReaderAsync();
                while (await reader.ReadAsync()) rows.Add(create(reader));
            }
            catch (SqlException ex) when (ex.Number == 208 || ex.Number == 207 || ex.Number == 229)
            {
                warnings.Add(ex.Number == 229
                    ? $"La conexión no tiene permiso para leer {label}. Revisa los permisos de SQL Server."
                    : $"No se pudieron cargar {label}. Revisa que estén aplicadas las migraciones correspondientes.");
            }
            return rows;
        }

        [HttpPut("categorias/{id:int}")]
        public async Task<IActionResult> UpdateCategory(int id, [FromBody] NameRequest request) => await UpdateName(id, request.Nombre, "UPDATE dbo.CATEGORIA SET Descripcion=@nombre, Estado=1 WHERE IdCategoria=@id");

        [HttpPut("grupos-reposicion/{id:int}")]
        public async Task<IActionResult> UpdateProductGroup(int id, [FromBody] ReplenishmentRequest request)
        {
            if (!IsSignedIn) return Unauthorized();
            var name = request.Nombre?.Trim();
            if (string.IsNullOrWhiteSpace(name) || name.Length > 100 || request.CantidadMinima < 0 || request.CantidadMaxima < request.CantidadMinima)
                return BadRequest(new { mensaje = "Revisa el nombre y las cantidades: el máximo debe ser igual o mayor al mínimo." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            await using var connection = new SqlConnection(ConnectionString); await connection.OpenAsync();
            await using var command = new SqlCommand("UPDATE dbo.GRUPO_REPOSICION SET Nombre=@nombre, CantidadMinima=@minimo, CantidadMaxima=@maximo, Activo=1 WHERE IdGrupoReposicion=@id", connection);
            command.Parameters.Add("@nombre", SqlDbType.VarChar, 100).Value = name;
            command.Parameters.Add("@minimo", SqlDbType.Int).Value = request.CantidadMinima;
            command.Parameters.Add("@maximo", SqlDbType.Int).Value = request.CantidadMaxima;
            command.Parameters.Add("@id", SqlDbType.Int).Value = id;
            try { return await command.ExecuteNonQueryAsync() == 1 ? Ok(new { mensaje = "Grupo actualizado." }) : NotFound(new { mensaje = "No se encontró el grupo." }); }
            catch (SqlException ex) when (ex.Number == 2627 || ex.Number == 2601) { return Conflict(new { mensaje = "Ya existe un grupo con ese nombre." }); }
        }

        [HttpPut("grupos-proveedor/{id:int}")]
        public async Task<IActionResult> UpdateSupplierGroup(int id, [FromBody] SupplierGroupRequest request)
        {
            if (!IsSignedIn) return Unauthorized();
            var name = request.Nombre?.Trim(); var ids = request.Proveedores ?? new List<int>();
            if (string.IsNullOrWhiteSpace(name) || name.Length > 100 || ids.Count == 0) return BadRequest(new { mensaje = "Escribe el nombre y selecciona al menos un proveedor." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            await using var connection = new SqlConnection(ConnectionString); await connection.OpenAsync();
            await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync();
            try
            {
                await using (var update = new SqlCommand("UPDATE dbo.GRUPO_PROVEEDOR SET Nombre=@nombre, Activo=1 WHERE IdGrupoProveedor=@id", connection, transaction))
                {
                    update.Parameters.Add("@nombre", SqlDbType.VarChar, 100).Value = name; update.Parameters.Add("@id", SqlDbType.Int).Value = id;
                    if (await update.ExecuteNonQueryAsync() != 1) { await transaction.RollbackAsync(); return NotFound(new { mensaje = "No se encontró el grupo." }); }
                }
                await using (var remove = new SqlCommand("DELETE dbo.GRUPO_PROVEEDOR_DETALLE WHERE IdGrupoProveedor=@id", connection, transaction)) { remove.Parameters.Add("@id", SqlDbType.Int).Value = id; await remove.ExecuteNonQueryAsync(); }
                foreach (var supplierId in ids)
                {
                    await using var detail = new SqlCommand("INSERT dbo.GRUPO_PROVEEDOR_DETALLE(IdGrupoProveedor, IdProveedor) SELECT @grupo, IdProveedor FROM dbo.PROVEEDOR WHERE IdProveedor=@proveedor AND Estado=1", connection, transaction);
                    detail.Parameters.Add("@grupo", SqlDbType.Int).Value = id; detail.Parameters.Add("@proveedor", SqlDbType.Int).Value = supplierId;
                    if (await detail.ExecuteNonQueryAsync() != 1) throw new InvalidOperationException();
                }
                await transaction.CommitAsync(); return Ok(new { mensaje = "Grupo actualizado." });
            }
            catch (SqlException ex) when (ex.Number == 2627 || ex.Number == 2601) { await transaction.RollbackAsync(); return Conflict(new { mensaje = "Ya existe un grupo con ese nombre." }); }
            catch { await transaction.RollbackAsync(); return BadRequest(new { mensaje = "No se pudo guardar el grupo o sus proveedores." }); }
        }
        private async Task<IActionResult> UpdateName(int id, string? rawName, string sql)
        {
            if (!IsSignedIn) return Unauthorized();
            var name = rawName?.Trim(); if (string.IsNullOrWhiteSpace(name) || name.Length > 100) return BadRequest(new { mensaje = "Escribe un nombre de hasta 100 caracteres." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            await using var connection = new SqlConnection(ConnectionString); await connection.OpenAsync();
            await using var command = new SqlCommand(sql, connection); command.Parameters.Add("@nombre", SqlDbType.VarChar, 100).Value = name; command.Parameters.Add("@id", SqlDbType.Int).Value = id;
            try { return await command.ExecuteNonQueryAsync() == 1 ? Ok(new { mensaje = "Registro actualizado." }) : NotFound(new { mensaje = "No se encontró el registro." }); }
            catch (SqlException ex) when (ex.Number == 2627 || ex.Number == 2601) { return Conflict(new { mensaje = "Ya existe un registro con ese nombre." }); }
        }

        [HttpPost("categorias")]
        public async Task<IActionResult> CreateCategory([FromBody] CategoryCreateRequest request)
        {
            if (!IsSignedIn) return Unauthorized();
            var name = request.Nombre?.Trim();
            if (string.IsNullOrWhiteSpace(name) || name.Length > 100) return BadRequest(new { mensaje = "La categoría debe tener entre 1 y 100 caracteres." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            await using var command = new SqlCommand("INSERT dbo.CATEGORIA(Descripcion, Estado) OUTPUT INSERTED.IdCategoria VALUES(@nombre, @estado)", connection);
            command.Parameters.Add("@nombre", SqlDbType.VarChar, 100).Value = name;
            command.Parameters.Add("@estado", SqlDbType.Bit).Value = request.Estado;
            try { return Ok(new { id = Convert.ToInt32(await command.ExecuteScalarAsync()), nombre = name, activo = request.Estado }); }
            catch (SqlException ex) when (ex.Number == 2627 || ex.Number == 2601) { return Conflict(new { mensaje = "Ya existe una categoría con ese nombre." }); }
            catch (SqlException ex) when (ex.Number == 229) { return StatusCode(403, new { mensaje = "La conexión SQL no tiene permiso para crear categorías." }); }
            catch (SqlException ex) when (ex.Number == 207 || ex.Number == 208) { return StatusCode(503, new { mensaje = "No se encontró la tabla o columna de categorías esperada en la base de datos." }); }
        }

        [HttpPost("grupos-reposicion")]
        public async Task<IActionResult> CreateReplenishmentGroup([FromBody] ReplenishmentRequest request)
        {
            if (!IsSignedIn) return Unauthorized();
            var name = request.Nombre?.Trim();
            if (string.IsNullOrWhiteSpace(name) || name.Length > 100 || request.CantidadMinima < 0 || request.CantidadMaxima < request.CantidadMinima)
                return BadRequest(new { mensaje = "Revisa el nombre y las cantidades: el máximo debe ser igual o mayor al mínimo." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            await using var command = new SqlCommand("INSERT dbo.GRUPO_REPOSICION(Nombre, CantidadMinima, CantidadMaxima) OUTPUT INSERTED.IdGrupoReposicion VALUES(@nombre, @minimo, @maximo)", connection);
            command.Parameters.Add("@nombre", SqlDbType.VarChar, 100).Value = name;
            command.Parameters.Add("@minimo", SqlDbType.Int).Value = request.CantidadMinima;
            command.Parameters.Add("@maximo", SqlDbType.Int).Value = request.CantidadMaxima;
            try { return Ok(new ReplenishmentItem(Convert.ToInt32(await command.ExecuteScalarAsync()), name, request.CantidadMinima, request.CantidadMaxima)); }
            catch (SqlException ex) when (ex.Number == 2627 || ex.Number == 2601) { return Conflict(new { mensaje = "Ya existe un grupo con ese nombre." }); }
        }

        [HttpPost("grupos-proveedor")]
        public async Task<IActionResult> CreateSupplierGroup([FromBody] SupplierGroupRequest request)
        {
            if (!IsSignedIn) return Unauthorized();
            var name = request.Nombre?.Trim();
            var supplierIds = request.Proveedores ?? new List<int>();
            if (string.IsNullOrWhiteSpace(name) || name.Length > 100 || supplierIds.Count == 0) return BadRequest(new { mensaje = "Escribe el nombre del grupo y selecciona al menos un proveedor." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            await using var transaction = (SqlTransaction)await connection.BeginTransactionAsync();
            try
            {
                await using var create = new SqlCommand("INSERT dbo.GRUPO_PROVEEDOR(Nombre) OUTPUT INSERTED.IdGrupoProveedor VALUES(@nombre)", connection, transaction);
                create.Parameters.Add("@nombre", SqlDbType.VarChar, 100).Value = name;
                var id = Convert.ToInt32(await create.ExecuteScalarAsync());
                foreach (var supplierId in supplierIds)
                {
                    await using var detail = new SqlCommand("INSERT dbo.GRUPO_PROVEEDOR_DETALLE(IdGrupoProveedor, IdProveedor) SELECT @grupo, IdProveedor FROM dbo.PROVEEDOR WHERE IdProveedor = @proveedor AND Estado = 1", connection, transaction);
                    detail.Parameters.Add("@grupo", SqlDbType.Int).Value = id;
                    detail.Parameters.Add("@proveedor", SqlDbType.Int).Value = supplierId;
                    if (await detail.ExecuteNonQueryAsync() != 1) throw new InvalidOperationException("Uno de los proveedores ya no está disponible.");
                }
                await transaction.CommitAsync();
                return Ok(new OptionItem(id, name));
            }
            catch (SqlException ex) when (ex.Number == 2627 || ex.Number == 2601)
            {
                await transaction.RollbackAsync();
                return Conflict(new { mensaje = "Ya existe un grupo con ese nombre o hay proveedores repetidos." });
            }
            catch (Exception)
            {
                await transaction.RollbackAsync();
                return BadRequest(new { mensaje = "No se pudo crear el grupo de proveedores. Revisa los proveedores seleccionados." });
            }
        }

        [HttpPost]
        [RequestSizeLimit(8L * 1024 * 1024)]
        public async Task<IActionResult> CreateProduct([FromBody] ProductRequest request)
        {
            if (!IsSignedIn) return Unauthorized();
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            var codigo = request.Codigo?.Trim().ToUpperInvariant() ?? string.Empty;
            var nombre = request.Nombre?.Trim().ToUpperInvariant() ?? string.Empty;
            var descripcion = string.IsNullOrWhiteSpace(request.Descripcion) ? null : request.Descripcion.Trim().ToUpperInvariant();
            var equivalencia = string.IsNullOrWhiteSpace(request.Equivalencia) ? null : request.Equivalencia.Trim().ToUpperInvariant();
            if (string.IsNullOrWhiteSpace(codigo) || codigo.Length > 50 || string.IsNullOrWhiteSpace(nombre) || nombre.Length > 500 || (descripcion?.Length ?? 0) > 500 || (equivalencia?.Length ?? 0) > 500)
                return BadRequest(new { mensaje = "El código admite hasta 50 caracteres; nombre, descripción y equivalencia admiten hasta 500." });
            if (request.PrecioCompra < 0 || request.Porcentaje < 0 || request.Porcentaje > 100000)
                return BadRequest(new { mensaje = "El costo y el porcentaje deben ser valores válidos y no negativos." });
            var purchasePrice = request.PrecioCompra;
            var salePrice = request.PrecioVenta;
            if (request.CalcularCosto || purchasePrice == 0)
            {
                if (request.Porcentaje <= 0)
                    return BadRequest(new { mensaje = "Con costo desconocido, el porcentaje debe ser mayor que cero para calcular el costo." });
                if (salePrice <= 0 || Math.Abs(salePrice * 4 - Math.Round(salePrice * 4)) > 0.0001m)
                    return BadRequest(new { mensaje = "Indica un precio de venta válido en intervalos de Q0.25." });
                purchasePrice = decimal.Round(salePrice / (1m + request.Porcentaje / 100m), 2, MidpointRounding.AwayFromZero);
                if (purchasePrice <= 0) return BadRequest(new { mensaje = "Con esos datos, el costo calculado es menor a Q0.01." });
            }
            else
            {
                var target = purchasePrice * (1m + request.Porcentaje / 100m);
                salePrice = decimal.Ceiling(target * 4m) / 4m;
            }
            if (purchasePrice > 99999999.99m || salePrice <= 0 || salePrice > 99999999.99m || Math.Abs(salePrice * 4 - Math.Round(salePrice * 4)) > 0.0001m)
                return BadRequest(new { mensaje = "El precio calculado excede los límites admitidos o no respeta los intervalos de Q0.25." });
            var useGroup = request.IdGrupoReposicion.HasValue;
            if (!useGroup)
            {
                if (!request.CantidadMinima.HasValue || !request.CantidadMaxima.HasValue)
                    return BadRequest(new { mensaje = "Sin grupo de productos, indica la cantidad mínima y máxima." });
                if (request.CantidadMinima.Value < 0 || request.CantidadMaxima.Value < 0 ||
                    request.CantidadMaxima.Value < request.CantidadMinima.Value)
                    return BadRequest(new { mensaje = "El mínimo y el máximo deben ser enteros no negativos, y el máximo debe ser igual o mayor que el mínimo." });
            }
            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            string? imageRelativePath = null;
            string? imageAbsolutePath = null;
            try
            {
                if (!string.IsNullOrWhiteSpace(request.ImagenBase64))
                {
                    var imageBytes = Convert.FromBase64String(request.ImagenBase64);
                    if (imageBytes.Length == 0 || imageBytes.Length > 5L * 1024 * 1024)
                        return BadRequest(new { mensaje = "La foto debe pesar como máximo 5 MB." });
                    var extension = request.ImagenTipo?.ToLowerInvariant() switch
                    {
                        "image/jpeg" => ".jpg",
                        "image/png" => ".png",
                        _ => null
                    };
                    if (extension == null || !IsValidImage(imageBytes, extension))
                        return BadRequest(new { mensaje = "La foto debe ser una imagen JPG o PNG válida." });
                    var folder = ProductImageStorage.ProductsFolder(_configuration, _environment);
                    Directory.CreateDirectory(folder);
                    var fileName = Guid.NewGuid().ToString("N") + extension;
                    imageAbsolutePath = Path.Combine(folder, fileName);
                    imageRelativePath = "productos/" + fileName;
                    await System.IO.File.WriteAllBytesAsync(imageAbsolutePath, imageBytes);
                    _logger.LogInformation("Foto de producto guardada en {ImagePath}.", imageAbsolutePath);
                }
            }
            catch (FormatException)
            {
                return BadRequest(new { mensaje = "No se pudo leer la fotografía seleccionada." });
            }
            catch (IOException ex)
            {
                _logger.LogError(ex, "No se pudo guardar la foto del producto en el servidor.");
                return StatusCode(503, new { mensaje = "No se pudo guardar la foto en la carpeta de imágenes del servidor." });
            }
            catch (UnauthorizedAccessException ex)
            {
                _logger.LogError(ex, "El proceso web no tiene permiso para guardar la foto en {ImagePath}.", imageAbsolutePath);
                return StatusCode(503, new { mensaje = "El servicio web no tiene permiso para guardar la foto en la carpeta de imágenes configurada." });
            }

            await using var command = new SqlCommand("dbo.sp_RegistrarProducto", connection) { CommandType = CommandType.StoredProcedure };
            command.Parameters.Add("@Codigo", SqlDbType.VarChar, 50).Value = codigo;
            command.Parameters.Add("@Nombre", SqlDbType.VarChar, 500).Value = nombre;
            command.Parameters.Add("@Descripcion", SqlDbType.VarChar, 500).Value = (object?)descripcion ?? DBNull.Value;
            command.Parameters.Add("@IdCategoria", SqlDbType.Int).Value = request.IdCategoria;
            var margin = command.Parameters.Add("@Porcentaje", SqlDbType.Decimal); margin.Precision = 9; margin.Scale = 4; margin.Value = request.Porcentaje / 100m;
            var cost = command.Parameters.Add("@PrecioCompra", SqlDbType.Decimal); cost.Precision = 10; cost.Scale = 2; cost.Value = purchasePrice;
            var sale = command.Parameters.Add("@PrecioVenta", SqlDbType.Decimal); sale.Precision = 10; sale.Scale = 2; sale.Value = salePrice;
            command.Parameters.Add("@Estado", SqlDbType.Bit).Value = request.Estado;
            var result = command.Parameters.Add("@Resultado", SqlDbType.Int); result.Direction = ParameterDirection.Output;
            var message = command.Parameters.Add("@Mensaje", SqlDbType.VarChar, 500); message.Direction = ParameterDirection.Output;
            command.Parameters.Add("@IdGrupoReposicion", SqlDbType.Int).Value = (object?)request.IdGrupoReposicion ?? DBNull.Value;
            command.Parameters.Add("@CantidadMinima", SqlDbType.Int).Value = useGroup ? DBNull.Value : (object?)request.CantidadMinima ?? DBNull.Value;
            command.Parameters.Add("@CantidadMaxima", SqlDbType.Int).Value = useGroup ? DBNull.Value : (object?)request.CantidadMaxima ?? DBNull.Value;
            command.Parameters.Add("@IdGrupoProveedor", SqlDbType.Int).Value = (object?)request.IdGrupoProveedor ?? DBNull.Value;
            command.Parameters.Add("@ImagenRuta", SqlDbType.NVarChar, 260).Value = (object?)imageRelativePath ?? DBNull.Value;
            command.Parameters.Add("@Equivalencia", SqlDbType.VarChar, 500).Value = (object?)equivalencia ?? DBNull.Value;
            try { await command.ExecuteNonQueryAsync(); }
            catch (SqlException ex)
            {
                if (imageAbsolutePath != null && System.IO.File.Exists(imageAbsolutePath)) System.IO.File.Delete(imageAbsolutePath);
                _logger.LogError(ex, "Error SQL al crear producto. Código SQL {SqlErrorNumber}.", ex.Number);
                if (ex.Number == 8144 || ex.Number == 201 || ex.Number == 2812)
                    return StatusCode(503, new { mensaje = "El procedimiento dbo.sp_RegistrarProducto está desactualizado. Ejecuta migracion_sp_registrar_producto.sql en la base DBSISTEMA_VENTA y vuelve a intentar." });
                if (ex.Number == 229)
                    return StatusCode(403, new { mensaje = "El usuario de SQL no tiene permiso para ejecutar dbo.sp_RegistrarProducto o registrar sus datos." });
                if (ex.Number == 2627 || ex.Number == 2601)
                    return Conflict(new { mensaje = "Ya existe un producto con ese código." });
                if (ex.Number == 547)
                    return Conflict(new { mensaje = "La categoría o el grupo seleccionado ya no existe o no es válido. Actualiza los catálogos e intenta de nuevo." });
                return StatusCode(500, new { mensaje = $"SQL Server no pudo crear el producto (error {ex.Number}). Revisa el registro del servidor." });
            }
            var productId = Convert.ToInt32(result.Value);
            if (productId <= 0)
            {
                if (imageAbsolutePath != null && System.IO.File.Exists(imageAbsolutePath)) System.IO.File.Delete(imageAbsolutePath);
                return Conflict(new { mensaje = Convert.ToString(message.Value) ?? "No se pudo registrar el producto." });
            }
            var photoMessage = imageRelativePath == null
                ? " No se adjuntó foto."
                : $" Foto guardada en /imagenes/{imageRelativePath}.";
            return Ok(new { idProducto = productId, precioCompra = purchasePrice, precioVenta = salePrice, imagenRuta = imageRelativePath, mensaje = $"Producto creado · costo Q{purchasePrice:N2} · venta Q{salePrice:N2}. Existencia inicial: 0.{photoMessage}" });
        }

        private static bool IsValidImage(byte[] bytes, string extension)
        {
            if (extension == ".jpg") return bytes.Length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
            return bytes.Length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 && bytes[4] == 0x0D && bytes[5] == 0x0A && bytes[6] == 0x1A && bytes[7] == 0x0A;
        }

        [HttpPost("imagenes")]
        [RequestSizeLimit(7L * 1024 * 1024)]
        [RequestFormLimits(MultipartBodyLengthLimit = 7L * 1024 * 1024)]
        public async Task<IActionResult> UploadProductImage([FromForm] string clave, [FromForm] IFormFile file)
        {
            if (!EsRedLocal(HttpContext.Connection.RemoteIpAddress))
                return StatusCode(403, new { mensaje = "La carga de fotos de Windows Forms solo se acepta desde la red local del servidor." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            if (string.IsNullOrWhiteSpace(clave) || !await ValidarClaveUsuario(clave))
                return Unauthorized(new { mensaje = "La contraseña no corresponde a un usuario activo único." });
            if (file == null || file.Length == 0 || file.Length > 5L * 1024 * 1024)
                return BadRequest(new { mensaje = "Selecciona una foto de hasta 5 MB." });
            var extension = Path.GetExtension(file.FileName).ToLowerInvariant();
            if (extension != ".jpg" && extension != ".jpeg" && extension != ".png")
                return BadRequest(new { mensaje = "La foto debe ser JPG o PNG." });
            try
            {
                await using var memory = new MemoryStream();
                await file.CopyToAsync(memory);
                var bytes = memory.ToArray();
                extension = extension == ".png" ? ".png" : ".jpg";
                if (!IsValidImage(bytes, extension)) return BadRequest(new { mensaje = "El archivo no contiene una imagen JPG o PNG válida." });
                var folder = ProductImagesFolder();
                Directory.CreateDirectory(folder);
                var name = Guid.NewGuid().ToString("N") + extension;
                var imagePath = Path.Combine(folder, name);
                await System.IO.File.WriteAllBytesAsync(imagePath, bytes);
                _logger.LogInformation("Foto de producto recibida desde Windows Forms y guardada en {ImagePath}.", imagePath);
                return Content("productos/" + name, "text/plain; charset=utf-8");
            }
            catch (IOException ex)
            {
                _logger.LogError(ex, "No se pudo guardar la foto enviada desde Windows Forms.");
                return StatusCode(503, new { mensaje = "El servidor no pudo guardar la foto en su carpeta de imágenes." });
            }
            catch (UnauthorizedAccessException ex)
            {
                _logger.LogError(ex, "El proceso web no tiene permiso para guardar la foto enviada desde Windows Forms.");
                return StatusCode(503, new { mensaje = "El servicio web no tiene permiso para guardar fotos en su carpeta de imágenes." });
            }
        }

        [HttpDelete("imagenes")]
        public async Task<IActionResult> DeleteProductImage([FromQuery] string ruta, [FromQuery] string clave)
        {
            if (!EsRedLocal(HttpContext.Connection.RemoteIpAddress))
                return StatusCode(403, new { mensaje = "La eliminación de fotos de Windows Forms solo se acepta desde la red local del servidor." });
            if (string.IsNullOrWhiteSpace(ConnectionString)) return DatabaseNotConfigured();
            if (string.IsNullOrWhiteSpace(clave) || !await ValidarClaveUsuario(clave))
                return Unauthorized(new { mensaje = "La contraseña no corresponde a un usuario activo único." });
            var name = Path.GetFileName(ruta ?? string.Empty);
            if (string.IsNullOrWhiteSpace(name) || !name.EndsWith(".jpg", StringComparison.OrdinalIgnoreCase) && !name.EndsWith(".png", StringComparison.OrdinalIgnoreCase) ||
                !string.Equals((ruta ?? string.Empty).Replace('\\', '/'), "productos/" + name, StringComparison.OrdinalIgnoreCase))
                return BadRequest(new { mensaje = "La ruta de la foto no es válida." });
            var path = Path.Combine(ProductImagesFolder(), name);
            try { if (System.IO.File.Exists(path)) System.IO.File.Delete(path); return NoContent(); }
            catch (IOException ex) { _logger.LogError(ex, "No se pudo eliminar la foto {ImageName}.", name); return StatusCode(503, new { mensaje = "No se pudo eliminar la foto del servidor." }); }
        }

        private string ProductImagesFolder()
        {
            return ProductImageStorage.ProductsFolder(_configuration, _environment);
        }

        private async Task<bool> ValidarClaveUsuario(string clave)
        {
            await using var connection = new SqlConnection(ConnectionString);
            await connection.OpenAsync();
            await using var command = new SqlCommand("SELECT TOP (2) IdUsuario FROM dbo.USUARIO WHERE Estado=1 AND UPPER(Clave)=UPPER(@clave) ORDER BY IdUsuario", connection);
            command.Parameters.Add("@clave", SqlDbType.VarChar, 50).Value = clave.ToUpperInvariant();
            await using var reader = await command.ExecuteReaderAsync();
            if (!await reader.ReadAsync()) return false;
            return !await reader.ReadAsync();
        }

        private static bool EsRedLocal(System.Net.IPAddress? address)
        {
            if (address == null) return false;
            if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
            if (System.Net.IPAddress.IsLoopback(address)) return true;
            var bytes = address.GetAddressBytes();
            if (bytes.Length != 4) return address.IsIPv6LinkLocal || address.IsIPv6SiteLocal;
            return bytes[0] == 10 || (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
                   (bytes[0] == 192 && bytes[1] == 168) || (bytes[0] == 169 && bytes[1] == 254);
        }

        private IActionResult DatabaseNotConfigured() => StatusCode(503, new { mensaje = "El servidor no tiene configurada la conexión de productos." });
    }

    public sealed class LoginRequest { public string Clave { get; set; } = ""; public string Pagina { get; set; } = ""; }
    public class NameRequest { public string? Nombre { get; set; } }
    public sealed class CategoryCreateRequest : NameRequest { public bool Estado { get; set; } = true; }
    public sealed class ReplenishmentRequest : NameRequest { public int CantidadMinima { get; set; } public int CantidadMaxima { get; set; } }
    public sealed class SupplierGroupRequest : NameRequest { public List<int>? Proveedores { get; set; } }
    public sealed class ProductRequest
    {
        public string Codigo { get; set; } = ""; public string Nombre { get; set; } = ""; public string? Descripcion { get; set; } public string? Equivalencia { get; set; }
        public int IdCategoria { get; set; } public decimal Porcentaje { get; set; } public decimal PrecioCompra { get; set; } public decimal PrecioVenta { get; set; } public bool CalcularCosto { get; set; }
        public bool Estado { get; set; } = true; public int? IdGrupoReposicion { get; set; } public int? CantidadMinima { get; set; }
        public int? CantidadMaxima { get; set; } public int? IdGrupoProveedor { get; set; }
        public string? ImagenBase64 { get; set; } public string? ImagenTipo { get; set; } public bool QuitarImagen { get; set; }
    }
    public sealed class ProductListItem
    {
        public ProductListItem(int id, string codigo, string nombre, string equivalencia, string categoria, int stock,
            decimal precioVenta, bool estado, string? imagenRuta)
        { Id = id; Codigo = codigo; Nombre = nombre; Equivalencia = equivalencia; Categoria = categoria; Stock = stock; PrecioVenta = precioVenta; Estado = estado; ImagenRuta = imagenRuta; }
        public int Id { get; } public string Codigo { get; } public string Nombre { get; } public string Equivalencia { get; }
        public string Categoria { get; } public int Stock { get; } public decimal PrecioVenta { get; } public bool Estado { get; } public string? ImagenRuta { get; }
    }
    public sealed class ProductListResponse
    {
        public ProductListResponse(List<ProductListItem> items, long total, int pagina, int tamano) { Items = items; Total = total; Pagina = pagina; Tamano = tamano; }
        public List<ProductListItem> Items { get; } public long Total { get; } public int Pagina { get; } public int Tamano { get; }
    }
    public sealed class ProductDetailItem
    {
        public ProductDetailItem(int id, string codigo, string nombre, string descripcion, string equivalencia, int idCategoria,
            int? idGrupoReposicion, int? cantidadMinima, int? cantidadMaxima, int? idGrupoProveedor, decimal precioCompra,
            decimal precioVenta, decimal porcentaje, bool estado, string? imagenRuta, string categoria, string grupoProducto, string grupoProveedor)
        {
            Id = id; Codigo = codigo; Nombre = nombre; Descripcion = descripcion; Equivalencia = equivalencia; IdCategoria = idCategoria;
            IdGrupoReposicion = idGrupoReposicion; CantidadMinima = cantidadMinima; CantidadMaxima = cantidadMaxima; IdGrupoProveedor = idGrupoProveedor;
            PrecioCompra = precioCompra; PrecioVenta = precioVenta; Porcentaje = porcentaje; Estado = estado; ImagenRuta = imagenRuta;
            Categoria = categoria; GrupoProducto = grupoProducto; GrupoProveedor = grupoProveedor;
        }
        public int Id { get; } public string Codigo { get; } public string Nombre { get; } public string Descripcion { get; }
        public string Equivalencia { get; } public int IdCategoria { get; } public int? IdGrupoReposicion { get; }
        public int? CantidadMinima { get; } public int? CantidadMaxima { get; } public int? IdGrupoProveedor { get; }
        public decimal PrecioCompra { get; } public decimal PrecioVenta { get; } public decimal Porcentaje { get; }
        public bool Estado { get; } public string? ImagenRuta { get; } public string Categoria { get; }
        public string GrupoProducto { get; } public string GrupoProveedor { get; }
    }
    public class OptionItem { public OptionItem(int id, string nombre) { Id = id; Nombre = nombre; } public int Id { get; } public string Nombre { get; } }
    public sealed class ReplenishmentItem : OptionItem
    {
        public ReplenishmentItem(int id, string nombre, int minimo, int maximo) : base(id, nombre) { CantidadMinima = minimo; CantidadMaxima = maximo; }
        public int CantidadMinima { get; } public int CantidadMaxima { get; }
    }
    public sealed class CatalogResponse
    {
        public List<OptionItem> Categorias { get; } = new List<OptionItem>(); public List<ReplenishmentItem> GruposReposicion { get; } = new List<ReplenishmentItem>();
        public List<OptionItem> GruposProveedor { get; } = new List<OptionItem>(); public List<OptionItem> Proveedores { get; } = new List<OptionItem>();
        public List<string> Avisos { get; } = new List<string>();
    }
    public class ManagedItem : OptionItem
    {
        public ManagedItem(int id, string nombre, bool activo) : base(id, nombre) { Activo = activo; }
        public bool Activo { get; }
    }
    public sealed class SupplierGroupAdminItem : ManagedItem
    {
        public SupplierGroupAdminItem(int id, string nombre, bool activo) : base(id, nombre, activo) { }
        public List<int> Proveedores { get; } = new List<int>();
    }
    public sealed class ProductGroupAdminItem : ManagedItem
    {
        public ProductGroupAdminItem(int id, string nombre, bool activo, int minimo, int maximo) : base(id, nombre, activo) { CantidadMinima = minimo; CantidadMaxima = maximo; }
        public int CantidadMinima { get; } public int CantidadMaxima { get; }
    }
    public sealed class AdministrationResponse
    {
        public List<ManagedItem> Categorias { get; } = new List<ManagedItem>();
        public List<ProductGroupAdminItem> GruposProducto { get; } = new List<ProductGroupAdminItem>();
        public List<SupplierGroupAdminItem> GruposProveedor { get; } = new List<SupplierGroupAdminItem>();
        public List<OptionItem> Proveedores { get; } = new List<OptionItem>();
        public List<string> Avisos { get; } = new List<string>();
    }
}
