-- Actualización incremental de Forms y web. Seleccionar la base de ventas existente.
-- No reinstala tablas, no crea usuarios y no cambia los importes existentes.
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF OBJECT_ID(N'dbo.GASTO_PERSONAL',N'U') IS NULL OR OBJECT_ID(N'dbo.GASTO_PERSONAL_PERIODO',N'U') IS NULL
 OR OBJECT_ID(N'dbo.FIN_MOVIMIENTO',N'U') IS NULL OR OBJECT_ID(N'dbo.PAGO_GASTO_PERSONAL',N'U') IS NULL
 THROW 51500, 'No se encontró el esquema de ventas. Verifica la base seleccionada.',1;

BEGIN TRY
 BEGIN TRANSACTION;
 IF COL_LENGTH('dbo.GASTO_PERSONAL','MesInicio') IS NULL
    ALTER TABLE dbo.GASTO_PERSONAL ADD MesInicio date NULL;
 IF COL_LENGTH('dbo.GASTO_PERSONAL','MesFin') IS NULL
    ALTER TABLE dbo.GASTO_PERSONAL ADD MesFin date NULL;
 IF COL_LENGTH('dbo.FIN_MOVIMIENTO','Anulado') IS NULL
    ALTER TABLE dbo.FIN_MOVIMIENTO ADD Anulado bit NOT NULL CONSTRAINT DF_FIN_MOVIMIENTO_Anulado DEFAULT(0) WITH VALUES;
 IF COL_LENGTH('dbo.PAGO_GASTO_PERSONAL','Anulado') IS NULL
    ALTER TABLE dbo.PAGO_GASTO_PERSONAL ADD Anulado bit NOT NULL CONSTRAINT DF_PAGO_GASTO_PERSONAL_Anulado DEFAULT(0) WITH VALUES;
 COMMIT TRANSACTION;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
 THROW;
END CATCH;
PRINT 'Actualización de gastos aplicada correctamente.';

-- Comprobar dependencias de versiones anteriores sin modificar inventario ni cierres.
DECLARE @faltantes TABLE (Objeto varchar(100),Campo varchar(80));
INSERT @faltantes
SELECT t,c FROM (VALUES
 ('PRODUCTO','Equivalencia'),('PRODUCTO','ImagenRuta'),('PRODUCTO','IdGrupoProveedor'),
 ('DETALLE_VENTA','PrecioCompra'),('DETALLE_DEVOLUCION_VENTA','SubTotal'),('DEVOLUCION_VENTA','FechaRegistro'),
 ('FIN_MOVIMIENTO','OrigenEfectivo'),('PAGO_GASTO_PERSONAL','OrigenEfectivo'),
 ('FIN_MOVIMIENTO','IdBanco'),('PAGO_GASTO_PERSONAL','IdBanco'),
 ('FIN_CIERRE_TEMPORAL','MontoCierresPendientes'),('FIN_CIERRE_SALIDA','Ajustada'),
 ('FIN_CIERRE_CORRECCION','FechaCorteAnterior'),('FIN_CIERRE_ARRASTRE','GananciaNeta'),
 ('FIN_CIERRE_VENTA_BANCO','AfectaSaldo'),('FIN_DEPOSITO_LOTE_CIERRE','CapitalDepositado'),
 ('FIN_CONCILIACION_DETALLE','SaldoReal'),('FIN_TRANSFERENCIA_BANCARIA','AfectaSaldo'),
 ('FIN_BANCO_TEMPORAL','SaldoGananciaInicial'),('VW_FIN_CIERRE_ACTIVO','IdCierreTemporal')
) v(t,c) WHERE COL_LENGTH('dbo.'+t,c) IS NULL;
IF OBJECT_ID('dbo.fn_NormalizarTextoBusqueda') IS NULL INSERT @faltantes VALUES('fn_NormalizarTextoBusqueda','Función');
IF OBJECT_ID('dbo.sp_BuscarProductoPorCodigo') IS NULL INSERT @faltantes VALUES('sp_BuscarProductoPorCodigo','Procedimiento');
IF EXISTS(SELECT 1 FROM @faltantes)
BEGIN
 SELECT * FROM @faltantes;
 PRINT 'Atención: faltan dependencias anteriores. Revisar antes de publicar.';
END
ELSE PRINT 'Dependencias verificadas.';
