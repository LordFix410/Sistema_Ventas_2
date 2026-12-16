/*
    COMPLEMENTO WEB: ejecutar DESPUÉS de la base Forms (`query.sql`).
    No crea la base ni el login; agrega cierres web, depósitos, bancos, transferencias,
    salidas bancarias y conciliaciones. Puede aplicarse sobre una base Forms limpia o
    sobre una base que ya tenga parte de estos objetos: las tablas y columnas se verifican.
    Para una instalación limpia con Forms y web en un solo archivo, ejecuta
    `instalacion_completa.sql` y no corras este complemento por separado.
*/
IF DB_ID(N'DBSISTEMA_VENTA') IS NULL
    THROW 51300, 'Primero ejecuta query.sql para crear DBSISTEMA_VENTA.', 1;
GO
USE [DBSISTEMA_VENTA];
GO
IF OBJECT_ID(N'dbo.FIN_CIERRE_CAJA',N'U') IS NULL OR OBJECT_ID(N'dbo.FIN_MOVIMIENTO',N'U') IS NULL OR OBJECT_ID(N'dbo.PAGO_GASTO_PERSONAL',N'U') IS NULL
    THROW 51301, 'La base no tiene el esquema base de Forms requerido. Revisa query.sql antes de habilitar la web.', 1;
GO
IF COL_LENGTH('dbo.GASTO_PERSONAL','MesInicio') IS NULL
    ALTER TABLE dbo.GASTO_PERSONAL ADD MesInicio date NULL;
IF COL_LENGTH('dbo.GASTO_PERSONAL','MesFin') IS NULL
    ALTER TABLE dbo.GASTO_PERSONAL ADD MesFin date NULL;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

-- Ajustes auditables del módulo financiero web; no modifican ventas ni inventario.
IF OBJECT_ID(N'dbo.FIN_AJUSTE_CUENTA_TEMPORAL',N'U') IS NULL
BEGIN
CREATE TABLE FIN_AJUSTE_CUENTA_TEMPORAL(
    IdAjuste bigint primary key identity(1,1),
    Clave varchar(80) not null unique,
    Cuenta varchar(15) not null,
    Monto decimal(12,2) not null,
    Concepto varchar(250) not null,
    Fecha datetime2(0) not null constraint DF_FIN_AJUSTE_CUENTA_TEMPORAL_Fecha default(sysdatetime()),
    IdUsuario int null references USUARIO(IdUsuario),
    constraint CK_FIN_AJUSTE_CUENTA_TEMPORAL_Cuenta check(Cuenta in ('Capital','Personal')),
    constraint CK_FIN_AJUSTE_CUENTA_TEMPORAL_Monto check(Monto <> 0)
)
END
GO

-- Cierres web temporales mientras termina de cargarse el inventario.
-- La distribución 61% Capital y 39% Ganancia se calcula en la aplicación.
-- Aquí se conservan los montos asignados, sin crear ventas ni productos.
IF OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL',N'U') IS NULL
BEGIN
CREATE TABLE FIN_CIERRE_TEMPORAL(
    IdCierreTemporal int primary key identity(1,1),
    FechaCierre datetime2(0) not null,
    Ventas decimal(12,2) not null,
    CapitalAsignado decimal(12,2) not null,
    PersonalAsignado decimal(12,2) not null,
    EfectivoInicial decimal(12,2) null,
    EfectivoContado decimal(12,2) null,
    SalidasCaja decimal(12,2) null,
    SalidasCapitalCaja decimal(12,2) NOT NULL CONSTRAINT DF_FIN_CIERRE_TEMPORAL_SalidasCapitalCaja DEFAULT(0),
    SalidasGananciaCaja decimal(12,2) NOT NULL CONSTRAINT DF_FIN_CIERRE_TEMPORAL_SalidasGananciaCaja DEFAULT(0),
    VentasTransferencia decimal(12,2) NOT NULL CONSTRAINT DF_FIN_CIERRE_TEMPORAL_VentasTransferencia DEFAULT(0),
    MontoCierresPendientes decimal(12,2) NOT NULL CONSTRAINT DF_FIN_CIERRE_TEMPORAL_MontoCierresPendientes DEFAULT(0),
    Conciliado bit NOT NULL CONSTRAINT DF_FIN_CIERRE_TEMPORAL_Conciliado DEFAULT(0),
    IdUsuario int null references USUARIO(IdUsuario),
    FechaRegistro datetime2(0) not null constraint DF_FIN_CIERRE_TEMPORAL_FechaRegistro default(sysdatetime()),
    constraint CK_FIN_CIERRE_TEMPORAL_Montos check(Ventas >= 0 AND CapitalAsignado >= 0 AND PersonalAsignado >= 0 AND CapitalAsignado + PersonalAsignado = Ventas),
    constraint CK_FIN_CIERRE_TEMPORAL_Caja check((EfectivoInicial is null AND EfectivoContado is null AND SalidasCaja is null) OR (EfectivoInicial is not null AND EfectivoContado is not null AND SalidasCaja is not null AND EfectivoInicial >= 0 AND EfectivoContado >= 0 AND SalidasCaja >= 0 AND VentasTransferencia>=0 AND MontoCierresPendientes>=0 AND Ventas = EfectivoContado + SalidasCaja - MontoCierresPendientes - EfectivoInicial + VentasTransferencia))
)
END
GO
-- Depósitos reales con comprobante y usuario de la sesión web autenticada.
IF OBJECT_ID(N'dbo.FIN_DEPOSITO_TEMPORAL',N'U') IS NULL
BEGIN
CREATE TABLE FIN_DEPOSITO_TEMPORAL(
    IdDepositoTemporal int primary key identity(1,1),
    Cuenta varchar(15) not null,
    Monto decimal(12,2) not null,
    Fecha date not null,
    Comprobante varchar(100) not null,
    IdUsuario int null references USUARIO(IdUsuario),
    FechaRegistro datetime2(0) not null constraint DF_FIN_DEPOSITO_TEMPORAL_FechaRegistro default(sysdatetime()),
    Anulado bit not null constraint DF_FIN_DEPOSITO_TEMPORAL_Anulado default(0),
    constraint CK_FIN_DEPOSITO_TEMPORAL_Cuenta check(Cuenta in ('Capital','Personal')),
    constraint CK_FIN_DEPOSITO_TEMPORAL_Monto check(Monto > 0)
)
END
GO
IF OBJECT_ID(N'dbo.FIN_DEPOSITO_TEMPORAL_AUDITORIA',N'U') IS NULL
BEGIN
CREATE TABLE FIN_DEPOSITO_TEMPORAL_AUDITORIA(
    IdAuditoria int primary key identity(1,1),
    IdDepositoTemporal int not null references FIN_DEPOSITO_TEMPORAL(IdDepositoTemporal),
    Accion varchar(15) not null,
    CuentaAnterior varchar(15) not null,
    MontoAnterior decimal(12,2) not null,
    FechaAnterior date not null,
    ComprobanteAnterior varchar(100) not null,
    CuentaNueva varchar(15) not null,
    MontoNuevo decimal(12,2) not null,
    FechaNueva date not null,
    ComprobanteNuevo varchar(100) not null,
    Motivo varchar(250) not null,
    IdUsuario int null references USUARIO(IdUsuario),
    FechaRegistro datetime2(0) not null constraint DF_FIN_DEPOSITO_TEMPORAL_AUDITORIA_FechaRegistro default(sysdatetime()),
    constraint CK_FIN_DEPOSITO_TEMPORAL_AUDITORIA_Accion check(Accion in ('Correccion','Anulacion')),
    constraint CK_FIN_DEPOSITO_TEMPORAL_AUDITORIA_Montos check(MontoAnterior > 0 AND MontoNuevo > 0),
    constraint CK_FIN_DEPOSITO_TEMPORAL_AUDITORIA_Cuentas check(CuentaAnterior in ('Capital','Personal') AND CuentaNueva in ('Capital','Personal'))
)
END
GO

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'IX_FIN_CIERRE_TEMPORAL_Fecha')
    CREATE INDEX IX_FIN_CIERRE_TEMPORAL_Fecha ON dbo.FIN_CIERRE_TEMPORAL(FechaCierre);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_DEPOSITO_TEMPORAL_AUDITORIA') AND name=N'IX_FIN_DEPOSITO_TEMPORAL_AUDITORIA_Deposito')
    CREATE INDEX IX_FIN_DEPOSITO_TEMPORAL_AUDITORIA_Deposito ON dbo.FIN_DEPOSITO_TEMPORAL_AUDITORIA(IdDepositoTemporal,FechaRegistro);
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_DEPOSITO_TEMPORAL') AND name=N'IX_FIN_DEPOSITO_TEMPORAL_CuentaFecha')
    CREATE INDEX IX_FIN_DEPOSITO_TEMPORAL_CuentaFecha ON dbo.FIN_DEPOSITO_TEMPORAL(Cuenta,Fecha);
GO

-- Módulos separados de cierre, depósitos bancarios y salidas
/*
  Registra depósitos de varios cierres en un banco, transferencias entre bancos
  y la ubicación bancaria de salidas. Ejecutar una vez en DBSISTEMA_VENTA.
  No migra movimientos históricos porque no guardan el banco físico ni la
  relación con un cierre; captura el saldo inicial al crear cada banco.
*/
SET XACT_ABORT ON;
BEGIN TRANSACTION;

IF OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL', N'U') IS NULL
    THROW 51301, 'No se preparó dbo.FIN_CIERRE_TEMPORAL. Revisa que DOTNET/query.sql se haya ejecutado completo.', 1;
IF OBJECT_ID(N'dbo.FIN_MOVIMIENTO', N'U') IS NULL OR OBJECT_ID(N'dbo.PAGO_GASTO_PERSONAL', N'U') IS NULL
    THROW 51302, 'Faltan las tablas de salidas de Finanzas.', 1;

IF OBJECT_ID(N'dbo.FIN_BANCO_TEMPORAL', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.FIN_BANCO_TEMPORAL(
        IdBanco int IDENTITY(1,1) NOT NULL CONSTRAINT PK_FIN_BANCO_TEMPORAL PRIMARY KEY,
        Nombre varchar(80) NOT NULL,
        SaldoInicial decimal(12,2) NOT NULL CONSTRAINT DF_FIN_BANCO_TEMPORAL_SaldoInicial DEFAULT(0),
        SaldoCapitalInicial decimal(12,2) NOT NULL CONSTRAINT DF_FIN_BANCO_TEMPORAL_SaldoCapitalInicial DEFAULT(0),
        SaldoGananciaInicial decimal(12,2) NOT NULL CONSTRAINT DF_FIN_BANCO_TEMPORAL_SaldoGananciaInicial DEFAULT(0),
        Activo bit NOT NULL CONSTRAINT DF_FIN_BANCO_TEMPORAL_Activo DEFAULT(1),
        IdUsuario int NULL CONSTRAINT FK_FIN_BANCO_TEMPORAL_USUARIO REFERENCES dbo.USUARIO(IdUsuario),
        FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_FIN_BANCO_TEMPORAL_FechaRegistro DEFAULT(sysdatetime()),
        CONSTRAINT UQ_FIN_BANCO_TEMPORAL_Nombre UNIQUE(Nombre),
        CONSTRAINT CK_FIN_BANCO_TEMPORAL_Saldo CHECK(SaldoInicial>=0 AND SaldoCapitalInicial>=0 AND SaldoGananciaInicial>=0 AND SaldoInicial=SaldoCapitalInicial+SaldoGananciaInicial)
    );
END;

IF COL_LENGTH(N'dbo.FIN_BANCO_TEMPORAL', N'SaldoCapitalInicial') IS NULL
    ALTER TABLE dbo.FIN_BANCO_TEMPORAL ADD SaldoCapitalInicial decimal(12,2) NOT NULL CONSTRAINT DF_FIN_BANCO_TEMPORAL_SaldoCapitalInicial DEFAULT(0) WITH VALUES;
IF COL_LENGTH(N'dbo.FIN_BANCO_TEMPORAL', N'SaldoGananciaInicial') IS NULL
    ALTER TABLE dbo.FIN_BANCO_TEMPORAL ADD SaldoGananciaInicial decimal(12,2) NOT NULL CONSTRAINT DF_FIN_BANCO_TEMPORAL_SaldoGananciaInicial DEFAULT(0) WITH VALUES;

IF OBJECT_ID(N'dbo.FIN_CIERRE_VENTA_BANCO', N'U') IS NULL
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
    CREATE INDEX IX_FIN_CIERRE_VENTA_BANCO_BancoFecha ON dbo.FIN_CIERRE_VENTA_BANCO(IdBanco,FechaRegistro,AfectaSaldo);
END;

IF OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.FIN_DEPOSITO_LOTE(
        IdLote int IDENTITY(1,1) NOT NULL CONSTRAINT PK_FIN_DEPOSITO_LOTE PRIMARY KEY,
        IdBanco int NOT NULL CONSTRAINT FK_FIN_DEPOSITO_LOTE_BANCO REFERENCES dbo.FIN_BANCO_TEMPORAL(IdBanco),
        MontoTotal decimal(12,2) NOT NULL,
        Fecha date NOT NULL,
        Comprobante varchar(100) NOT NULL,
        IdUsuario int NULL CONSTRAINT FK_FIN_DEPOSITO_LOTE_USUARIO REFERENCES dbo.USUARIO(IdUsuario),
        FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_FIN_DEPOSITO_LOTE_FechaRegistro DEFAULT(sysdatetime()),
        Anulado bit NOT NULL CONSTRAINT DF_FIN_DEPOSITO_LOTE_Anulado DEFAULT(0),
        MotivoAnulacion varchar(250) NULL,
        UsuarioAnulacion int NULL CONSTRAINT FK_FIN_DEPOSITO_LOTE_UsuarioAnulacion REFERENCES dbo.USUARIO(IdUsuario),
        FechaAnulacion datetime2(0) NULL,
        CONSTRAINT CK_FIN_DEPOSITO_LOTE_Monto CHECK(MontoTotal>0)
    );
END;
GO
IF OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE', N'U') IS NULL
    THROW 51520, 'Selecciona la base de ventas con el módulo de depósitos instalado.', 1;
IF COL_LENGTH(N'dbo.FIN_DEPOSITO_LOTE', N'CapitalDirecto') IS NULL
    ALTER TABLE dbo.FIN_DEPOSITO_LOTE ADD CapitalDirecto bit NOT NULL
        CONSTRAINT DF_FIN_DEPOSITO_LOTE_CapitalDirecto DEFAULT(0) WITH VALUES;
GO


IF OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE_CIERRE', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.FIN_DEPOSITO_LOTE_CIERRE(
        IdLote int NOT NULL CONSTRAINT FK_FIN_DEPOSITO_LOTE_CIERRE_LOTE REFERENCES dbo.FIN_DEPOSITO_LOTE(IdLote),
        IdCierreTemporal int NOT NULL CONSTRAINT FK_FIN_DEPOSITO_LOTE_CIERRE_CIERRE REFERENCES dbo.FIN_CIERRE_TEMPORAL(IdCierreTemporal),
        Ventas decimal(12,2) NOT NULL,
        Capital decimal(12,2) NOT NULL,
        Ganancia decimal(12,2) NOT NULL,
        CapitalDepositado decimal(12,2) NOT NULL CONSTRAINT DF_FIN_DEPOSITO_LOTE_CIERRE_CapitalDepositado DEFAULT(0),
        GananciaDepositada decimal(12,2) NOT NULL CONSTRAINT DF_FIN_DEPOSITO_LOTE_CIERRE_GananciaDepositada DEFAULT(0),
        CONSTRAINT PK_FIN_DEPOSITO_LOTE_CIERRE PRIMARY KEY(IdLote,IdCierreTemporal),
        CONSTRAINT CK_FIN_DEPOSITO_LOTE_CIERRE_Montos CHECK(Ventas>=0 AND Capital>=0 AND Ganancia>=0 AND Capital+Ganancia=Ventas)
    );
    CREATE INDEX IX_FIN_DEPOSITO_LOTE_CIERRE_Cierre ON dbo.FIN_DEPOSITO_LOTE_CIERRE(IdCierreTemporal,IdLote);
END;

IF OBJECT_ID(N'dbo.FIN_TRANSFERENCIA_BANCARIA', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.FIN_TRANSFERENCIA_BANCARIA(
        IdTransferencia int IDENTITY(1,1) NOT NULL CONSTRAINT PK_FIN_TRANSFERENCIA_BANCARIA PRIMARY KEY,
        IdBancoOrigen int NOT NULL CONSTRAINT FK_FIN_TRANSFERENCIA_BANCARIA_Origen REFERENCES dbo.FIN_BANCO_TEMPORAL(IdBanco),
        IdBancoDestino int NOT NULL CONSTRAINT FK_FIN_TRANSFERENCIA_BANCARIA_Destino REFERENCES dbo.FIN_BANCO_TEMPORAL(IdBanco),
        Fondo varchar(15) NOT NULL,
        Monto decimal(12,2) NOT NULL,
        Fecha date NOT NULL,
        Comprobante varchar(100) NOT NULL,
        IdUsuario int NULL CONSTRAINT FK_FIN_TRANSFERENCIA_BANCARIA_USUARIO REFERENCES dbo.USUARIO(IdUsuario),
        FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_FIN_TRANSFERENCIA_BANCARIA_FechaRegistro DEFAULT(sysdatetime()),
        AfectaSaldo bit NOT NULL CONSTRAINT DF_FIN_TRANSFERENCIA_BANCARIA_AfectaSaldo DEFAULT(1),
        CONSTRAINT CK_FIN_TRANSFERENCIA_BANCARIA_Fondo CHECK(Fondo IN ('Capital','Personal')),
        CONSTRAINT CK_FIN_TRANSFERENCIA_BANCARIA_Monto CHECK(Monto>0),
        CONSTRAINT CK_FIN_TRANSFERENCIA_BANCARIA_Bancos CHECK(IdBancoOrigen<>IdBancoDestino)
    );
    CREATE INDEX IX_FIN_TRANSFERENCIA_BANCARIA_OrigenFecha ON dbo.FIN_TRANSFERENCIA_BANCARIA(IdBancoOrigen,Fecha);
    CREATE INDEX IX_FIN_TRANSFERENCIA_BANCARIA_DestinoFecha ON dbo.FIN_TRANSFERENCIA_BANCARIA(IdBancoDestino,Fecha);
END;

IF COL_LENGTH(N'dbo.FIN_TRANSFERENCIA_BANCARIA', N'AfectaSaldo') IS NULL
    ALTER TABLE dbo.FIN_TRANSFERENCIA_BANCARIA ADD AfectaSaldo bit NOT NULL CONSTRAINT DF_FIN_TRANSFERENCIA_BANCARIA_AfectaSaldo DEFAULT(1) WITH VALUES;

IF COL_LENGTH(N'dbo.FIN_MOVIMIENTO', N'IdBanco') IS NULL
    ALTER TABLE dbo.FIN_MOVIMIENTO ADD IdBanco int NULL CONSTRAINT FK_FIN_MOVIMIENTO_BANCO_TEMPORAL REFERENCES dbo.FIN_BANCO_TEMPORAL(IdBanco);
IF COL_LENGTH(N'dbo.FIN_MOVIMIENTO', N'Anulado') IS NULL
    ALTER TABLE dbo.FIN_MOVIMIENTO ADD Anulado bit NOT NULL CONSTRAINT DF_FIN_MOVIMIENTO_Anulado DEFAULT(0) WITH VALUES;
IF COL_LENGTH(N'dbo.PAGO_GASTO_PERSONAL', N'IdBanco') IS NULL
    ALTER TABLE dbo.PAGO_GASTO_PERSONAL ADD IdBanco int NULL CONSTRAINT FK_PAGO_GASTO_PERSONAL_BANCO_TEMPORAL REFERENCES dbo.FIN_BANCO_TEMPORAL(IdBanco);
IF COL_LENGTH(N'dbo.PAGO_GASTO_PERSONAL', N'Anulado') IS NULL
    ALTER TABLE dbo.PAGO_GASTO_PERSONAL ADD Anulado bit NOT NULL CONSTRAINT DF_PAGO_GASTO_PERSONAL_Anulado DEFAULT(0) WITH VALUES;

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.FIN_MOVIMIENTO') AND name=N'IX_FIN_MOVIMIENTO_Banco')
    CREATE INDEX IX_FIN_MOVIMIENTO_Banco ON dbo.FIN_MOVIMIENTO(IdBanco,Anulado,Fecha);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.PAGO_GASTO_PERSONAL') AND name=N'IX_PAGO_GASTO_PERSONAL_Banco')
    CREATE INDEX IX_PAGO_GASTO_PERSONAL_Banco ON dbo.PAGO_GASTO_PERSONAL(IdBanco,Anulado,FechaPago);

COMMIT TRANSACTION;

IF OBJECT_ID(N'dbo.FIN_CONCILIACION',N'U') IS NULL
BEGIN
    CREATE TABLE dbo.FIN_CONCILIACION(
        IdConciliacion int IDENTITY(1,1) NOT NULL CONSTRAINT PK_FIN_CONCILIACION PRIMARY KEY,
        Fecha date NOT NULL,
        Motivo varchar(250) NOT NULL,
        IdUsuario int NULL CONSTRAINT FK_FIN_CONCILIACION_USUARIO REFERENCES dbo.USUARIO(IdUsuario),
        FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_FIN_CONCILIACION_FechaRegistro DEFAULT(sysdatetime())
    );
END;
IF OBJECT_ID(N'dbo.FIN_CONCILIACION_DETALLE',N'U') IS NULL
BEGIN
    CREATE TABLE dbo.FIN_CONCILIACION_DETALLE(
        IdDetalle int IDENTITY(1,1) NOT NULL CONSTRAINT PK_FIN_CONCILIACION_DETALLE PRIMARY KEY,
        IdConciliacion int NOT NULL CONSTRAINT FK_FIN_CONCILIACION_DETALLE_CAB REFERENCES dbo.FIN_CONCILIACION(IdConciliacion),
        IdBanco int NULL CONSTRAINT FK_FIN_CONCILIACION_DETALLE_BANCO REFERENCES dbo.FIN_BANCO_TEMPORAL(IdBanco),
        Fondo varchar(12) NOT NULL,
        SaldoEsperado decimal(12,2) NOT NULL,
        SaldoReal decimal(12,2) NOT NULL,
        Ajuste decimal(12,2) NOT NULL,
        CONSTRAINT CK_FIN_CONCILIACION_DETALLE_Fondo CHECK(Fondo IN ('Capital','Ganancia')),
        CONSTRAINT CK_FIN_CONCILIACION_DETALLE_Ajuste CHECK(Ajuste=SaldoReal-SaldoEsperado)
    );
    CREATE UNIQUE INDEX UX_FIN_CONCILIACION_DETALLE_Banco ON dbo.FIN_CONCILIACION_DETALLE(IdConciliacion,IdBanco,Fondo) WHERE IdBanco IS NOT NULL;
    CREATE UNIQUE INDEX UX_FIN_CONCILIACION_DETALLE_Caja ON dbo.FIN_CONCILIACION_DETALLE(IdConciliacion,Fondo) WHERE IdBanco IS NULL;
END;
GO

-- Completa los campos usados por cierres, conciliaciones y depósitos también
-- cuando este complemento se aplica sobre una base Forms ya existente.
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @AgregoCapitalDepositado bit = 0, @AgregoGananciaDepositada bit = 0;

    IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL', N'SalidasCapitalCaja') IS NULL
    BEGIN
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD SalidasCapitalCaja decimal(12,2) NULL;
    END;
    IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL', N'SalidasGananciaCaja') IS NULL
    BEGIN
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD SalidasGananciaCaja decimal(12,2) NULL;
    END;
    IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL', N'Conciliado') IS NULL
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD Conciliado bit NULL;

    IF EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_TEMPORAL WHERE ISNULL(SalidasCaja,0)>0 AND (SalidasCapitalCaja IS NULL OR SalidasGananciaCaja IS NULL))
    BEGIN
        THROW 51311, 'Hay cierres con salidas en efectivo sin desglose por fondo. No se puede inferir si fueron Capital o Ganancia; la migración se canceló sin conservar cambios.', 1;
    END;
    UPDATE dbo.FIN_CIERRE_TEMPORAL SET SalidasCapitalCaja=0 WHERE SalidasCapitalCaja IS NULL;
    UPDATE dbo.FIN_CIERRE_TEMPORAL SET SalidasGananciaCaja=0 WHERE SalidasGananciaCaja IS NULL;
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

    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'SalidasCapitalCaja')
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_SalidasCapitalCaja DEFAULT(0) FOR SalidasCapitalCaja;
    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'SalidasGananciaCaja')
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_SalidasGananciaCaja DEFAULT(0) FOR SalidasGananciaCaja;
    IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'Conciliado')
        ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_Conciliado DEFAULT(0) FOR Conciliado;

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

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

-- Origen exacto del efectivo usado en una salida.
IF COL_LENGTH(N'dbo.FIN_MOVIMIENTO', N'OrigenEfectivo') IS NULL EXEC(N'ALTER TABLE dbo.FIN_MOVIMIENTO ADD OrigenEfectivo varchar(20) NULL;');
IF COL_LENGTH(N'dbo.PAGO_GASTO_PERSONAL', N'OrigenEfectivo') IS NULL EXEC(N'ALTER TABLE dbo.PAGO_GASTO_PERSONAL ADD OrigenEfectivo varchar(20) NULL;');
IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.FIN_MOVIMIENTO') AND name=N'CK_FIN_MOVIMIENTO_CuentaOrigen') EXEC(N'ALTER TABLE dbo.FIN_MOVIMIENTO DROP CONSTRAINT CK_FIN_MOVIMIENTO_CuentaOrigen;');
EXEC(N'ALTER TABLE dbo.FIN_MOVIMIENTO ADD CONSTRAINT CK_FIN_MOVIMIENTO_CuentaOrigen CHECK(CuentaOrigen IN (''Capital'',''Personal'',''Caja''));');
IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.PAGO_GASTO_PERSONAL') AND name=N'CK_PAGO_GASTO_PERSONAL_CuentaOrigen') EXEC(N'ALTER TABLE dbo.PAGO_GASTO_PERSONAL DROP CONSTRAINT CK_PAGO_GASTO_PERSONAL_CuentaOrigen;');
EXEC(N'ALTER TABLE dbo.PAGO_GASTO_PERSONAL ADD CONSTRAINT CK_PAGO_GASTO_PERSONAL_CuentaOrigen CHECK(CuentaOrigen IN (''Capital'',''Personal'',''Caja''));');
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.FIN_MOVIMIENTO') AND name=N'CK_FIN_MOVIMIENTO_OrigenEfectivo') EXEC(N'ALTER TABLE dbo.FIN_MOVIMIENTO ADD CONSTRAINT CK_FIN_MOVIMIENTO_OrigenEfectivo CHECK(OrigenEfectivo IS NULL OR OrigenEfectivo IN (''Caja'',''Capital'',''Ganancia''));');
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.PAGO_GASTO_PERSONAL') AND name=N'CK_PAGO_GASTO_PERSONAL_OrigenEfectivo') EXEC(N'ALTER TABLE dbo.PAGO_GASTO_PERSONAL ADD CONSTRAINT CK_PAGO_GASTO_PERSONAL_OrigenEfectivo CHECK(OrigenEfectivo IS NULL OR OrigenEfectivo IN (''Caja'',''Capital'',''Ganancia''));');
EXEC(N'UPDATE dbo.FIN_MOVIMIENTO SET OrigenEfectivo=''Caja'' WHERE PagadoDesdeCaja=1 AND OrigenEfectivo IS NULL;');
EXEC(N'UPDATE dbo.PAGO_GASTO_PERSONAL SET OrigenEfectivo=''Caja'' WHERE PagadoDesdeCaja=1 AND OrigenEfectivo IS NULL;');
IF OBJECT_ID(N'dbo.PAGINA_WEB',N'U') IS NOT NULL
   AND NOT EXISTS(SELECT 1 FROM dbo.PAGINA_WEB WHERE CodigoPagina='corregir-cierres.html')
    INSERT dbo.PAGINA_WEB(CodigoPagina,Nombre,Orden) VALUES('corregir-cierres.html','Corrección de cierres',8);

-- Ajustes auditables de cierres y trazabilidad de selecciones del cierre.
IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL',N'MontoCierresPendientes') IS NULL
    ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD MontoCierresPendientes decimal(12,2) NULL;
IF COL_LENGTH(N'dbo.FIN_CIERRE_TEMPORAL',N'VentasTransferencia') IS NULL
    EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD VentasTransferencia decimal(12,2) NULL;');
UPDATE dbo.FIN_CIERRE_TEMPORAL SET MontoCierresPendientes=0 WHERE MontoCierresPendientes IS NULL;
EXEC(N'UPDATE dbo.FIN_CIERRE_TEMPORAL SET VentasTransferencia=0 WHERE VentasTransferencia IS NULL;');
IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'MontoCierresPendientes' AND is_nullable=1)
    ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ALTER COLUMN MontoCierresPendientes decimal(12,2) NOT NULL;
IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'VentasTransferencia' AND is_nullable=1)
    EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ALTER COLUMN VentasTransferencia decimal(12,2) NOT NULL;');
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'MontoCierresPendientes')
    ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_MontoCierresPendientes DEFAULT(0) FOR MontoCierresPendientes;
IF NOT EXISTS(SELECT 1 FROM sys.default_constraints d JOIN sys.columns c ON c.object_id=d.parent_object_id AND c.column_id=d.parent_column_id WHERE d.parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND c.name=N'VentasTransferencia')
    EXEC(N'ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT DF_FIN_CIERRE_TEMPORAL_VentasTransferencia DEFAULT(0) FOR VentasTransferencia;');
IF EXISTS(SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.FIN_CIERRE_TEMPORAL') AND name=N'CK_FIN_CIERRE_TEMPORAL_Caja')
    ALTER TABLE dbo.FIN_CIERRE_TEMPORAL DROP CONSTRAINT CK_FIN_CIERRE_TEMPORAL_Caja;
ALTER TABLE dbo.FIN_CIERRE_TEMPORAL ADD CONSTRAINT CK_FIN_CIERRE_TEMPORAL_Caja CHECK(
    (EfectivoInicial IS NULL AND EfectivoContado IS NULL AND SalidasCaja IS NULL)
    OR (EfectivoInicial IS NOT NULL AND EfectivoContado IS NOT NULL AND SalidasCaja IS NOT NULL AND EfectivoInicial>=0 AND EfectivoContado>=0 AND SalidasCaja>=0 AND VentasTransferencia>=0 AND MontoCierresPendientes>=0
        AND Ventas=EfectivoContado+SalidasCaja-MontoCierresPendientes-EfectivoInicial+VentasTransferencia));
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
EXEC(N'CREATE OR ALTER VIEW dbo.VW_FIN_CIERRE_ACTIVO AS SELECT c.* FROM dbo.FIN_CIERRE_TEMPORAL c WHERE NOT EXISTS(SELECT 1 FROM dbo.FIN_CIERRE_CORRECCION r WHERE r.IdCierreOriginal=c.IdCierreTemporal);');
IF OBJECT_ID(N'dbo.PAGINA_WEB',N'U') IS NOT NULL AND NOT EXISTS(SELECT 1 FROM dbo.PAGINA_WEB WHERE CodigoPagina='corregir-cierres.html')
    INSERT dbo.PAGINA_WEB(CodigoPagina,Nombre,Orden) VALUES('corregir-cierres.html','Corrección de cierres',8);
SELECT N'Complemento financiero web aplicado correctamente.' AS Resultado;
