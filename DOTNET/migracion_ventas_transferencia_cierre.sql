/*
  Agrega ventas recibidas por transferencia al cierre web.
  Ejecutar una vez en una base existente, después de respaldarla.
  Conserva los cierres y saldos ya registrados; los cierres anteriores quedan
  con VentasTransferencia=0.
*/
USE [DBSISTEMA_VENTA];
GO

IF OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL',N'U') IS NULL
   OR OBJECT_ID(N'dbo.FIN_BANCO_TEMPORAL',N'U') IS NULL
   OR OBJECT_ID(N'dbo.USUARIO',N'U') IS NULL
BEGIN
    THROW 51360, 'Aplica primero la estructura financiera de DOTNET/query.sql.', 1;
END;
GO

IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL',N'MontoCierresPendientes') IS NULL
BEGIN
    THROW 51361, 'Falta MontoCierresPendientes. Aplica primero la migración de cierres y depósitos pendientes.', 1;
END;
GO

SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;

    IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL',N'VentasTransferencia') IS NULL
        EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD VentasTransferencia decimal(12,2) NULL;');
    EXEC(N'UPDATE dbo.FIN_CIERRE_TEMPORAL SET VentasTransferencia=0 WHERE VentasTransferencia IS NULL;');
    IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'VentasTransferencia' AND is_nullable=1)
        EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ALTER COLUMN VentasTransferencia decimal(12,2) NOT NULL;');
    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'VentasTransferencia')
        EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_VentasTransferencia DEFAULT(0) FOR VentasTransferencia;');

    IF EXISTS(SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'CK_FIN_CIERRE_TEMPORAL_Caja')
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL DROP CONSTRAINT CK_FIN_CIERRE_TEMPORAL_Caja;
    EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT CK_FIN_CIERRE_TEMPORAL_Caja CHECK(
       (EfectivoInicial IS NULL AND EfectivoContado IS NULL AND SalidasCaja IS NULL)
       OR (EfectivoInicial IS NOT NULL AND EfectivoContado IS NOT NULL AND SalidasCaja IS NOT NULL
           AND EfectivoInicial>=0 AND EfectivoContado>=0 AND SalidasCaja>=0 AND VentasTransferencia>=0 AND MontoCierresPendientes>=0
           AND Ventas=EfectivoContado+SalidasCaja-MontoCierresPendientes-EfectivoInicial+VentasTransferencia));');

    IF OBJECT_ID(N'dbo.FIN_CIERRE_VENTA_BANCO',N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.FIN_CIERRE_VENTA_BANCO(
            IdRegistro int IDENTITY(1,1) NOT NULL CONSTRAINT PK_FIN_CIERRE_VENTA_BANCO PRIMARY KEY,
            IdCierreTemporal int NOT NULL CONSTRAINT FK_FIN_CIERRE_VENTA_BANCO_Cierre REFERENCES dbo.FIN_CIERRE_TEMPORAL(IdCierreTemporal),
            IdBanco int NOT NULL CONSTRAINT FK_FIN_CIERRE_VENTA_BANCO_Banco REFERENCES dbo.FIN_BANCO_TEMPORAL(IdBanco),
            Monto decimal(12,2) NOT NULL,
            CapitalAcreditado decimal(12,2) NOT NULL,
            GananciaAcreditada decimal(12,2) NOT NULL,
            AfectaSaldo bit NOT NULL CONSTRAINT DF_FIN_CIERRE_VENTA_BANCO_AfectaSaldo DEFAULT(1),
            IdUsuario int NULL CONSTRAINT FK_FIN_CIERRE_VENTA_BANCO_Usuario REFERENCES dbo.USUARIO(IdUsuario),
            FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_FIN_CIERRE_VENTA_BANCO_FechaRegistro DEFAULT(SYSDATETIME()),
            CONSTRAINT UQ_FIN_CIERRE_VENTA_BANCO_Cierre UNIQUE(IdCierreTemporal),
            CONSTRAINT CK_FIN_CIERRE_VENTA_BANCO_Montos CHECK(Monto>0 AND CapitalAcreditado>=0 AND GananciaAcreditada>=0 AND CapitalAcreditado+GananciaAcreditada=Monto)
        );
    END;
    IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_VENTA_BANCO') AND name=N'IX_FIN_CIERRE_VENTA_BANCO_BancoFecha')
        CREATE INDEX IX_FIN_CIERRE_VENTA_BANCO_BancoFecha ON dbo.FIN_CIERRE_VENTA_BANCO(IdBanco,FechaRegistro,AfectaSaldo);

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
