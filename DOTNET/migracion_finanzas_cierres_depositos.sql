/*
  Migración segura para una base DBSISTEMA_VENTA que ya tiene Forms y el módulo web.
  No borra tablas, cierres, depósitos, conciliaciones ni movimientos.
  Ejecutar una sola vez desde SSMS después de respaldar la base.
  Si ya existen las columnas, conserva sus valores.
*/
USE [DBSISTEMA_VENTA];
GO

IF OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL',N'U') IS NULL
   OR OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE_CIERRE',N'U') IS NULL
   OR OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE',N'U') IS NULL
   OR OBJECT_ID(N'dbo.FIN_CONCILIACION',N'U') IS NULL
   OR OBJECT_ID(N'dbo.FIN_MOVIMIENTO',N'U') IS NULL
   OR OBJECT_ID(N'dbo.PAGO_GASTO_PERSONAL',N'U') IS NULL
   OR OBJECT_ID(N'dbo.USUARIO',N'U') IS NULL
BEGIN
    THROW 51300, 'Primero aplica DOTNET/query.sql. Esta migración requiere cierres, depósitos por lote y conciliaciones.', 1;
END;
GO

SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @AgregoCapitalDepositado bit = 0, @AgregoGananciaDepositada bit = 0;

    IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL', N'SalidasCapitalCaja') IS NULL
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD SalidasCapitalCaja decimal(12,2) NULL;
    IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL', N'SalidasGananciaCaja') IS NULL
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD SalidasGananciaCaja decimal(12,2) NULL;
    IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL', N'Conciliado') IS NULL
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD Conciliado bit NULL;
    IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL', N'MontoCierresPendientes') IS NULL
        EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD MontoCierresPendientes decimal(12,2) NULL;');

    IF EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_TEMPORAL WHERE ISNULL(SalidasCaja,0)>0 AND (SalidasCapitalCaja IS NULL OR SalidasGananciaCaja IS NULL))
    BEGIN
        THROW 51311, 'Hay cierres con salidas en efectivo sin desglose por fondo. No se puede inferir si fueron Capital o Ganancia; la migración se canceló sin conservar cambios.', 1;
    END;
    UPDATE dbo.FIN_CIERRE_TEMPORAL SET SalidasCapitalCaja=0 WHERE SalidasCapitalCaja IS NULL;
    UPDATE dbo.FIN_CIERRE_TEMPORAL SET SalidasGananciaCaja=0 WHERE SalidasGananciaCaja IS NULL;
    -- La columna puede haberse creado unas líneas arriba. Ejecutar dinámicamente
    -- evita que SQL Server compile esta referencia contra el esquema anterior.
    EXEC(N'UPDATE dbo.FIN_CIERRE_TEMPORAL SET MontoCierresPendientes=0 WHERE MontoCierresPendientes IS NULL;');
    UPDATE c
       SET Conciliado=CASE WHEN EXISTS
       (SELECT 1 FROM dbo.FIN_CONCILIACION f WHERE f.FechaRegistro>=c.FechaRegistro) THEN 1 ELSE 0 END
    FROM dbo.FIN_CIERRE_TEMPORAL c WHERE c.Conciliado IS NULL;

    IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'SalidasCapitalCaja' AND is_nullable=1)
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ALTER COLUMN SalidasCapitalCaja decimal(12,2) NOT NULL;
    IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'SalidasGananciaCaja' AND is_nullable=1)
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ALTER COLUMN SalidasGananciaCaja decimal(12,2) NOT NULL;
    IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'Conciliado' AND is_nullable=1)
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ALTER COLUMN Conciliado bit NOT NULL;
    IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'MontoCierresPendientes' AND is_nullable=1)
        EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ALTER COLUMN MontoCierresPendientes decimal(12,2) NOT NULL;');

    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'SalidasCapitalCaja')
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_SalidasCapitalCaja DEFAULT(0) FOR SalidasCapitalCaja;
    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'SalidasGananciaCaja')
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_SalidasGananciaCaja DEFAULT(0) FOR SalidasGananciaCaja;
    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'Conciliado')
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_Conciliado DEFAULT(0) FOR Conciliado;
    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'MontoCierresPendientes')
        EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_MontoCierresPendientes DEFAULT(0) FOR MontoCierresPendientes;');

    IF EXISTS(SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'CK_FIN_CIERRE_TEMPORAL_Caja')
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL DROP CONSTRAINT CK_FIN_CIERRE_TEMPORAL_Caja;
    EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT CK_FIN_CIERRE_TEMPORAL_Caja CHECK(
       (EfectivoInicial IS NULL AND EfectivoContado IS NULL AND SalidasCaja IS NULL)
       OR (EfectivoInicial IS NOT NULL AND EfectivoContado IS NOT NULL AND SalidasCaja IS NOT NULL
           AND EfectivoInicial>=0 AND EfectivoContado>=0 AND SalidasCaja>=0 AND MontoCierresPendientes>=0
           AND Ventas=EfectivoContado+SalidasCaja-MontoCierresPendientes-EfectivoInicial));');

    IF COL_LENGTH(N'dbo.FIN_DEPOSITO_LOTE_CIERRE', N'CapitalDepositado') IS NULL
    BEGIN
        ALTER TABLE dbo.FIN_DEPOSITO_LOTE_CIERRE ADD CapitalDepositado decimal(12,2) NULL;
        SET @AgregoCapitalDepositado=1;
    END;
    IF COL_LENGTH(N'dbo.FIN_DEPOSITO_LOTE_CIERRE', N'GananciaDepositada') IS NULL
    BEGIN
        ALTER TABLE dbo.FIN_DEPOSITO_LOTE_CIERRE ADD GananciaDepositada decimal(12,2) NULL;
        SET @AgregoGananciaDepositada=1;
    END;

    UPDATE x SET CapitalDepositado=x.Capital-ISNULL(c.SalidasCapitalCaja,0)
    FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_CIERRE_TEMPORAL c ON c.IdCierreTemporal=x.IdCierreTemporal
    WHERE x.CapitalDepositado IS NULL;
    IF @@ROWCOUNT>0 SET @AgregoCapitalDepositado=1;
    UPDATE x SET GananciaDepositada=x.Ganancia-ISNULL(c.SalidasGananciaCaja,0)
    FROM dbo.FIN_DEPOSITO_LOTE_CIERRE x JOIN dbo.FIN_CIERRE_TEMPORAL c ON c.IdCierreTemporal=x.IdCierreTemporal
    WHERE x.GananciaDepositada IS NULL;
    IF @@ROWCOUNT>0 SET @AgregoGananciaDepositada=1;

    IF (@AgregoCapitalDepositado=1 OR @AgregoGananciaDepositada=1) AND EXISTS
    (
        SELECT 1 FROM dbo.FIN_DEPOSITO_LOTE l
        JOIN dbo.FIN_DEPOSITO_LOTE_CIERRE x ON x.IdLote=l.IdLote
        GROUP BY l.IdLote,l.MontoTotal
        HAVING ABS(SUM(x.CapitalDepositado+x.GananciaDepositada)-l.MontoTotal)>0.01
    )
    BEGIN
        THROW 51310, 'La distribución histórica de algún depósito no coincide con su boleta. La migración se canceló sin conservar cambios; revisa esos lotes antes de migrar.', 1;
    END;

    IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE_CIERRE') AND name=N'CapitalDepositado' AND is_nullable=1)
        ALTER TABLE dbo.FIN_DEPOSITO_LOTE_CIERRE ALTER COLUMN CapitalDepositado decimal(12,2) NOT NULL;
    IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE_CIERRE') AND name=N'GananciaDepositada' AND is_nullable=1)
        ALTER TABLE dbo.FIN_DEPOSITO_LOTE_CIERRE ALTER COLUMN GananciaDepositada decimal(12,2) NOT NULL;
    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE_CIERRE') AND c.name=N'CapitalDepositado')
        ALTER TABLE dbo.FIN_DEPOSITO_LOTE_CIERRE ADD CONSTRAINT DF_FIN_DEPOSITO_LOTE_CIERRE_CapitalDepositado DEFAULT(0) FOR CapitalDepositado;
    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE_CIERRE') AND c.name=N'GananciaDepositada')
        ALTER TABLE dbo.FIN_DEPOSITO_LOTE_CIERRE ADD CONSTRAINT DF_FIN_DEPOSITO_LOTE_CIERRE_GananciaDepositada DEFAULT(0) FOR GananciaDepositada;

    IF OBJECT_ID(N'dbo.FIN_CIERRE_CORRECCION',N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.FIN_CIERRE_CORRECCION(
            IdCorreccion int IDENTITY(1,1) NOT NULL CONSTRAINT PK_FIN_CIERRE_CORRECCION PRIMARY KEY,
            IdCierreOriginal int NOT NULL CONSTRAINT FK_FIN_CIERRE_CORRECCION_Original REFERENCES dbo.FIN_CIERRE_TEMPORAL(IdCierreTemporal),
            IdCierreReemplazo int NULL CONSTRAINT FK_FIN_CIERRE_CORRECCION_Reemplazo REFERENCES dbo.FIN_CIERRE_TEMPORAL(IdCierreTemporal),
            Motivo varchar(500) NOT NULL,
            IdUsuario int NOT NULL CONSTRAINT FK_FIN_CIERRE_CORRECCION_USUARIO REFERENCES dbo.USUARIO(IdUsuario),
            FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_FIN_CIERRE_CORRECCION_Fecha DEFAULT(sysdatetime()),
            FechaCorteAnterior datetime2(0) NOT NULL,
            VentasOriginal decimal(12,2) NOT NULL,
            CapitalOriginal decimal(12,2) NOT NULL,
            GananciaOriginal decimal(12,2) NOT NULL,
            SalidasCajaOriginal decimal(12,2) NOT NULL,
            SalidasCapitalOriginal decimal(12,2) NOT NULL,
            SalidasGananciaOriginal decimal(12,2) NOT NULL,
            EfectivoInicialOriginal decimal(12,2) NULL,
            EfectivoContadoOriginal decimal(12,2) NULL,
            MontoCierresPendientesOriginal decimal(12,2) NOT NULL,
            CONSTRAINT CK_FIN_CIERRE_CORRECCION_Reemplazo CHECK(IdCierreReemplazo IS NULL OR IdCierreReemplazo<>IdCierreOriginal)
        );
    END;
    IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_CORRECCION') AND name=N'UX_FIN_CIERRE_CORRECCION_Original')
        CREATE UNIQUE INDEX UX_FIN_CIERRE_CORRECCION_Original ON dbo.FIN_CIERRE_CORRECCION(IdCierreOriginal);
    IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_CORRECCION') AND name=N'UX_FIN_CIERRE_CORRECCION_Reemplazo')
        CREATE UNIQUE INDEX UX_FIN_CIERRE_CORRECCION_Reemplazo ON dbo.FIN_CIERRE_CORRECCION(IdCierreReemplazo) WHERE IdCierreReemplazo IS NOT NULL;
    IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_CORRECCION') AND name=N'UX_FIN_CIERRE_CORRECCION_Pendiente')
        CREATE UNIQUE INDEX UX_FIN_CIERRE_CORRECCION_Pendiente ON dbo.FIN_CIERRE_CORRECCION(IdCierreReemplazo) WHERE IdCierreReemplazo IS NULL;

    IF OBJECT_ID(N'dbo.FIN_CIERRE_ARRASTRE',N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.FIN_CIERRE_ARRASTRE(
            IdCierreNuevo int NOT NULL CONSTRAINT FK_FIN_CIERRE_ARRASTRE_Nuevo REFERENCES dbo.FIN_CIERRE_TEMPORAL(IdCierreTemporal),
            IdCierrePendiente int NOT NULL CONSTRAINT FK_FIN_CIERRE_ARRASTRE_Pendiente REFERENCES dbo.FIN_CIERRE_TEMPORAL(IdCierreTemporal),
            CapitalNeto decimal(12,2) NOT NULL,
            GananciaNeta decimal(12,2) NOT NULL,
            CONSTRAINT PK_FIN_CIERRE_ARRASTRE PRIMARY KEY(IdCierreNuevo,IdCierrePendiente),
            CONSTRAINT CK_FIN_CIERRE_ARRASTRE_Montos CHECK(IdCierreNuevo<>IdCierrePendiente AND CapitalNeto>=0 AND GananciaNeta>=0)
        );
    END;
    IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_ARRASTRE') AND name=N'IX_FIN_CIERRE_ARRASTRE_Pendiente')
        CREATE INDEX IX_FIN_CIERRE_ARRASTRE_Pendiente ON dbo.FIN_CIERRE_ARRASTRE(IdCierrePendiente,IdCierreNuevo);

    IF OBJECT_ID(N'dbo.FIN_CIERRE_SALIDA',N'U') IS NULL
    BEGIN
        CREATE TABLE dbo.FIN_CIERRE_SALIDA(
            IdCierreSalida int IDENTITY(1,1) NOT NULL CONSTRAINT PK_FIN_CIERRE_SALIDA PRIMARY KEY,
            IdCierreTemporal int NOT NULL CONSTRAINT FK_FIN_CIERRE_SALIDA_Cierre REFERENCES dbo.FIN_CIERRE_TEMPORAL(IdCierreTemporal),
            IdMovimiento int NULL CONSTRAINT FK_FIN_CIERRE_SALIDA_Movimiento REFERENCES dbo.FIN_MOVIMIENTO(IdMovimiento),
            IdPagoGastoPersonal int NULL CONSTRAINT FK_FIN_CIERRE_SALIDA_Pago REFERENCES dbo.PAGO_GASTO_PERSONAL(IdPagoGastoPersonal),
            Concepto varchar(150) NOT NULL,
            Monto decimal(12,2) NOT NULL,
            Fondo varchar(12) NOT NULL,
            OrigenEfectivo varchar(20) NOT NULL,
            Ajustada bit NOT NULL,
            CONSTRAINT CK_FIN_CIERRE_SALIDA_Origen CHECK((IdMovimiento IS NULL AND IdPagoGastoPersonal IS NOT NULL) OR (IdMovimiento IS NOT NULL AND IdPagoGastoPersonal IS NULL)),
            CONSTRAINT CK_FIN_CIERRE_SALIDA_Montos CHECK(Monto>0 AND Fondo IN ('Capital','Ganancia') AND OrigenEfectivo IN ('Caja','Capital','Ganancia'))
        );
    END;
    IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_SALIDA') AND name=N'UX_FIN_CIERRE_SALIDA_Movimiento')
        CREATE UNIQUE INDEX UX_FIN_CIERRE_SALIDA_Movimiento ON dbo.FIN_CIERRE_SALIDA(IdCierreTemporal,IdMovimiento) WHERE IdMovimiento IS NOT NULL;
    IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_SALIDA') AND name=N'UX_FIN_CIERRE_SALIDA_Pago')
        CREATE UNIQUE INDEX UX_FIN_CIERRE_SALIDA_Pago ON dbo.FIN_CIERRE_SALIDA(IdCierreTemporal,IdPagoGastoPersonal) WHERE IdPagoGastoPersonal IS NOT NULL;

    EXEC(N'CREATE OR ALTER VIEW dbo.VW_FIN_CIERRE_ACTIVO AS
SELECT c.* FROM dbo.FIN_CIERRE_TEMPORAL c
WHERE NOT EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_CORRECCION r WHERE r.IdCierreOriginal=c.IdCierreTemporal);');

    IF OBJECT_ID(N'dbo.PAGINA_WEB',N'U') IS NOT NULL
       AND NOT EXISTS(SELECT 1 FROM dbo.PAGINA_WEB WHERE CodigoPagina='corregir-cierres.html')
        INSERT dbo.PAGINA_WEB(CodigoPagina,Nombre,Orden) VALUES('corregir-cierres.html','Corrección de cierres',8);

    COMMIT TRANSACTION;
    SELECT N'Migración completada. Cierres conciliados se conservaron y depósitos históricos se validaron contra sus boletas.' AS Resultado;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
