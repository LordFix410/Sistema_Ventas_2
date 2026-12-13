using System;
using System.Data;
using System.Data.SqlClient;

namespace CapaDatos
{
    public class CD_Reposicion
    {
        public DataTable AnalisisInventario()
        {
            return Consultar(@"DECLARE @hoy date=CONVERT(date,GETDATE());
DECLARE @desde date=DATEADD(day,-89,@hoy);
WITH Dev AS (SELECT IdDetalleVenta,SUM(Cantidad) Unidades,SUM(SubTotal) Importe
 FROM dbo.DETALLE_DEVOLUCION_VENTA GROUP BY IdDetalleVenta),
Ventas AS (
 SELECT d.IdProducto,SUM(d.Cantidad-ISNULL(r.Unidades,0)) Unidades,
 CASE WHEN SUM(CASE WHEN ISNULL(d.PrecioCompra,0)<=0 AND d.Cantidad>ISNULL(r.Unidades,0) THEN 1 ELSE 0 END)=0
 THEN SUM(d.SubTotal-ISNULL(r.Importe,0)-(d.Cantidad-ISNULL(r.Unidades,0))*d.PrecioCompra) END Utilidad
 FROM dbo.DETALLE_VENTA d JOIN dbo.VENTA v ON v.IdVenta=d.IdVenta LEFT JOIN Dev r ON r.IdDetalleVenta=d.IdDetalleVenta
 WHERE v.FechaRegistro>=@desde AND v.FechaRegistro<DATEADD(day,1,@hoy) GROUP BY d.IdProducto)
, Actividad AS (
 SELECT IdProducto FROM dbo.DETALLE_VENTA WHERE FechaRegistro>=@desde
 UNION SELECT d.IdProducto FROM dbo.DETALLE_COMPRA d JOIN dbo.COMPRA c ON c.IdCompra=d.IdCompra WHERE c.Anulada=0 AND c.FechaRegistro>=@desde
 UNION SELECT v.IdProducto FROM dbo.DETALLE_DEVOLUCION_VENTA d JOIN dbo.DETALLE_VENTA v ON v.IdDetalleVenta=d.IdDetalleVenta
 JOIN dbo.DEVOLUCION_VENTA r ON r.IdDevolucion=d.IdDevolucion WHERE r.FechaRegistro>=@desde)
SELECT p.Codigo,p.Nombre,p.Stock,ISNULL(v.Unidades,0) AS Vendidas,
 CAST(CASE WHEN p.Stock>0 THEN p.Stock*ISNULL(p.PrecioCompra,0) ELSE 0 END AS decimal(18,2)) Inversion,
 CAST(v.Utilidad AS decimal(18,2)) Utilidad,
 CASE WHEN a.IdProducto IS NULL AND p.FechaRegistro<@desde THEN 'Sí' ELSE 'No' END Inmovil,
 CASE WHEN v.Unidades>0 THEN CEILING(90.0*(CASE WHEN p.Stock<0 THEN 0 ELSE p.Stock END)/NULLIF(v.Unidades,0)) END Dias,
 CASE WHEN v.Unidades>0 AND CEILING(v.Unidades/3.0)>p.Stock THEN CEILING(v.Unidades/3.0)-p.Stock ELSE 0 END Reponer
FROM dbo.PRODUCTO p LEFT JOIN Ventas v ON v.IdProducto=p.IdProducto LEFT JOIN Actividad a ON a.IdProducto=p.IdProducto
WHERE p.Estado=1 OR p.Stock>0 OR v.Unidades>0 ORDER BY Vendidas DESC,p.Nombre;");
        }

        public DataTable ListarGrupos()
        {
            return Consultar(@"SELECT IdGrupoReposicion, Nombre, CantidadMinima, CantidadMaxima, Activo
FROM dbo.GRUPO_REPOSICION ORDER BY Nombre;");
        }

        public void CambiarEstadoGrupo(int id, bool activo) { ActualizarEstado("GRUPO_REPOSICION", "IdGrupoReposicion", id, activo); }

        public DataTable ListarPerfiles()
        {
            return Consultar(@"SELECT gp.IdGrupoProveedor, gp.Nombre, gp.Activo,
    ISNULL(STUFF((SELECT ', ' + pr.RazonSocial
                  FROM dbo.GRUPO_PROVEEDOR_DETALLE gpd
                  INNER JOIN dbo.PROVEEDOR pr ON pr.IdProveedor=gpd.IdProveedor
                  WHERE gpd.IdGrupoProveedor=gp.IdGrupoProveedor
                  ORDER BY pr.RazonSocial
                  FOR XML PATH(''), TYPE).value('.', 'nvarchar(max)'), 1, 2, ''), '') AS Proveedores
FROM dbo.GRUPO_PROVEEDOR gp ORDER BY gp.Nombre;");
        }

        public void CambiarEstadoPerfil(int id, bool activo) { ActualizarEstado("GRUPO_PROVEEDOR", "IdGrupoProveedor", id, activo); }

        public DataTable ListarProveedores()
        {
            return Consultar(@"SELECT IdProveedor, RazonSocial FROM dbo.PROVEEDOR
WHERE Estado = 1 ORDER BY RazonSocial;");
        }

        public DataTable ProveedoresDePerfil(int idPerfil)
        {
            using (SqlConnection cn = new SqlConnection(Conexion.cadena))
            using (SqlCommand cmd = new SqlCommand(@"SELECT IdProveedor FROM dbo.GRUPO_PROVEEDOR_DETALLE
WHERE IdGrupoProveedor = @id;", cn))
            {
                cmd.Parameters.Add("@id", SqlDbType.Int).Value = idPerfil;
                using (SqlDataAdapter da = new SqlDataAdapter(cmd))
                {
                    DataTable tabla = new DataTable();
                    da.Fill(tabla);
                    return tabla;
                }
            }
        }

        public DataTable ListarProductos()
        {
            return Consultar(@"SELECT p.IdProducto, p.Codigo, p.Equivalencia, p.Nombre, p.Stock,
       p.IdGrupoReposicion, p.CantidadMinima, p.CantidadMaxima,
       p.IdGrupoProveedor, ISNULL(gr.Nombre, '') AS GrupoReposicion,
       ISNULL(gp.Nombre, '') AS GrupoProveedores,
       ISNULL(c.Descripcion, '') AS Categoria
FROM dbo.PRODUCTO p
LEFT JOIN dbo.GRUPO_REPOSICION gr ON gr.IdGrupoReposicion = p.IdGrupoReposicion
LEFT JOIN dbo.GRUPO_PROVEEDOR gp ON gp.IdGrupoProveedor = p.IdGrupoProveedor
LEFT JOIN dbo.CATEGORIA c ON c.IdCategoria = p.IdCategoria
WHERE p.Estado = 1 ORDER BY p.Nombre;");
        }

        public DataTable Reporte()
        {
            using (SqlConnection cn = new SqlConnection(Conexion.cadena))
            using (SqlCommand cmd = new SqlCommand("dbo.sp_ReporteReposicionPorProveedor", cn))
            {
                cmd.CommandType = CommandType.StoredProcedure;
                using (SqlDataAdapter da = new SqlDataAdapter(cmd))
                {
                    DataTable tabla = new DataTable();
                    da.Fill(tabla);
                    return tabla;
                }
            }
        }

        public int GuardarGrupo(int? id, string nombre, int minimo, int maximo)
        {
            using (SqlConnection cn = new SqlConnection(Conexion.cadena))
            using (SqlCommand cmd = new SqlCommand())
            {
                cmd.Connection = cn;
                cmd.CommandText = id.HasValue
                    ? @"UPDATE dbo.GRUPO_REPOSICION SET Nombre=@nombre, CantidadMinima=@minimo,
CantidadMaxima=@maximo WHERE IdGrupoReposicion=@id; SELECT @id;"
                    : @"INSERT dbo.GRUPO_REPOSICION(Nombre,CantidadMinima,CantidadMaxima)
VALUES(@nombre,@minimo,@maximo); SELECT CONVERT(int,SCOPE_IDENTITY());";
                cmd.Parameters.Add("@id", SqlDbType.Int).Value = (object)id ?? DBNull.Value;
                cmd.Parameters.Add("@nombre", SqlDbType.VarChar, 100).Value = nombre.Trim();
                cmd.Parameters.Add("@minimo", SqlDbType.Int).Value = minimo;
                cmd.Parameters.Add("@maximo", SqlDbType.Int).Value = maximo;
                cn.Open();
                object resultado = cmd.ExecuteScalar();
                if (resultado == null || resultado == DBNull.Value)
                    throw new InvalidOperationException("No se encontró el grupo que se desea actualizar.");
                return Convert.ToInt32(resultado);
            }
        }

        public int GuardarPerfil(int? id, string nombre, int[] proveedores)
        {
            if (proveedores == null || proveedores.Length == 0)
                throw new InvalidOperationException("Selecciona al menos un proveedor para el perfil.");

            using (SqlConnection cn = new SqlConnection(Conexion.cadena))
            {
                cn.Open();
                using (SqlTransaction tx = cn.BeginTransaction())
                {
                    try
                    {
                        int idPerfil;
                        using (SqlCommand cmd = new SqlCommand())
                        {
                            cmd.Connection = cn;
                            cmd.Transaction = tx;
                            cmd.CommandText = id.HasValue
                                ? @"UPDATE dbo.GRUPO_PROVEEDOR SET Nombre=@nombre WHERE IdGrupoProveedor=@id;
IF @@ROWCOUNT=0 THROW 50010, 'No se encontró el perfil de proveedores.', 1;
SELECT @id;"
                                : @"INSERT dbo.GRUPO_PROVEEDOR(Nombre) VALUES(@nombre);
SELECT CONVERT(int,SCOPE_IDENTITY());";
                            cmd.Parameters.Add("@id", SqlDbType.Int).Value = (object)id ?? DBNull.Value;
                            cmd.Parameters.Add("@nombre", SqlDbType.VarChar, 100).Value = nombre.Trim();
                            idPerfil = Convert.ToInt32(cmd.ExecuteScalar());
                        }

                        using (SqlCommand borrar = new SqlCommand(
                            "DELETE dbo.GRUPO_PROVEEDOR_DETALLE WHERE IdGrupoProveedor=@id;", cn, tx))
                        {
                            borrar.Parameters.Add("@id", SqlDbType.Int).Value = idPerfil;
                            borrar.ExecuteNonQuery();
                        }

                        foreach (int idProveedor in proveedores)
                        {
                            using (SqlCommand agregar = new SqlCommand(@"INSERT dbo.GRUPO_PROVEEDOR_DETALLE(IdGrupoProveedor,IdProveedor)
VALUES(@grupo,@proveedor);", cn, tx))
                            {
                                agregar.Parameters.Add("@grupo", SqlDbType.Int).Value = idPerfil;
                                agregar.Parameters.Add("@proveedor", SqlDbType.Int).Value = idProveedor;
                                agregar.ExecuteNonQuery();
                            }
                        }

                        tx.Commit();
                        return idPerfil;
                    }
                    catch
                    {
                        tx.Rollback();
                        throw;
                    }
                }
            }
        }

        public void GuardarConfiguracionProducto(int idProducto, int? idGrupoReposicion,
            int? minimo, int? maximo, int? idGrupoProveedor)
        {
            using (SqlConnection cn = new SqlConnection(Conexion.cadena))
            using (SqlCommand cmd = new SqlCommand(@"UPDATE dbo.PRODUCTO
SET IdGrupoReposicion=@grupoReposicion,
    CantidadMinima=@minimo,
    CantidadMaxima=@maximo,
    IdGrupoProveedor=@grupoProveedor
WHERE IdProducto=@producto AND Estado=1;", cn))
            {
                cmd.Parameters.Add("@grupoReposicion", SqlDbType.Int).Value = (object)idGrupoReposicion ?? DBNull.Value;
                cmd.Parameters.Add("@minimo", SqlDbType.Int).Value = (object)minimo ?? DBNull.Value;
                cmd.Parameters.Add("@maximo", SqlDbType.Int).Value = (object)maximo ?? DBNull.Value;
                cmd.Parameters.Add("@grupoProveedor", SqlDbType.Int).Value = (object)idGrupoProveedor ?? DBNull.Value;
                cmd.Parameters.Add("@producto", SqlDbType.Int).Value = idProducto;
                cn.Open();
                if (cmd.ExecuteNonQuery() != 1)
                    throw new InvalidOperationException("No se encontró el producto que deseas configurar.");
            }
        }

        private DataTable Consultar(string sql)
        {
            using (SqlConnection cn = new SqlConnection(Conexion.cadena))
            using (SqlDataAdapter da = new SqlDataAdapter(sql, cn))
            {
                DataTable tabla = new DataTable();
                da.Fill(tabla);
                return tabla;
            }
        }

        private void ActualizarEstado(string tabla, string columnaId, int id, bool activo)
        {
            using (SqlConnection cn = new SqlConnection(Conexion.cadena))
            using (SqlCommand cmd = new SqlCommand("UPDATE dbo." + tabla + " SET Activo=@activo WHERE " + columnaId + "=@id;", cn))
            {
                cmd.Parameters.Add("@id", SqlDbType.Int).Value = id;
                cmd.Parameters.Add("@activo", SqlDbType.Bit).Value = activo;
                cn.Open();
                if (cmd.ExecuteNonQuery() != 1) throw new InvalidOperationException("No se encontró el registro seleccionado.");
            }
        }
    }
}
