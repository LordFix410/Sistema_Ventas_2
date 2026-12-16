/*
    INSTALACIÓN LIMPIA COMPLETA: Windows Forms + ASP.NET Core.
    Ejecuta este único archivo en una instancia nueva de SQL Server.
    Crea DBSISTEMA_VENTA, los objetos de Forms y, al final, agrega el módulo web.
    No ejecutar sobre una base existente ni junto con los otros scripts de instalación.
*/
create database DBSISTEMA_VENTA
go

USE DBSISTEMA_VENTA
go

-- =============================================
-- CREACIÓN DE TABLAS
-- =============================================

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

create table ROL(
IdRol int primary key identity,
Descripcion varchar(50),
FechaRegistro datetime default getdate()
)
go

create table PERMISO(
IdPermiso int primary key identity,
IdRol int references ROL(IdRol),
NombreMenu varchar(100),
FechaRegistro datetime default getdate()
)
go

create table PROVEEDOR(
IdProveedor int primary key identity,
Documento varchar(50),
RazonSocial varchar(50),
Correo varchar(50),
Telefono varchar(50),
Estado bit,
FechaRegistro datetime default getdate()
)
go

create table CLIENTE(
IdCliente int primary key identity,
Documento varchar(50),
NombreCompleto varchar(50),
Correo varchar(50),
Telefono varchar(50),
Estado bit,
FechaRegistro datetime default getdate()
)
go

create table USUARIO(
IdUsuario int primary key identity,
Documento varchar(50),
NombreCompleto varchar(50),
Correo varchar(50),
Clave varchar(50),
IdRol int references ROL(IdRol),
Estado bit,
 EsAdministradorPrincipal bit NOT NULL CONSTRAINT DF_USUARIO_EsAdministradorPrincipal DEFAULT(0),
 EsSuperAdministradorWeb bit NOT NULL CONSTRAINT DF_USUARIO_EsSuperAdministradorWeb DEFAULT(0),
FechaRegistro datetime default getdate()
)
go

CREATE TABLE PAGINA_WEB(
    CodigoPagina varchar(100) NOT NULL PRIMARY KEY,
    Nombre varchar(100) NOT NULL,
    Orden int NOT NULL,
    Activa bit NOT NULL CONSTRAINT DF_PAGINA_WEB_Activa DEFAULT(1)
)
GO

CREATE TABLE PERMISO_PAGINA_WEB(
    IdUsuario int NOT NULL CONSTRAINT FK_PERMISO_PAGINA_WEB_USUARIO REFERENCES USUARIO(IdUsuario),
    CodigoPagina varchar(100) NOT NULL CONSTRAINT FK_PERMISO_PAGINA_WEB_PAGINA REFERENCES PAGINA_WEB(CodigoPagina),
    FechaRegistro datetime NOT NULL CONSTRAINT DF_PERMISO_PAGINA_WEB_Fecha DEFAULT(getdate()),
    CONSTRAINT PK_PERMISO_PAGINA_WEB PRIMARY KEY(IdUsuario,CodigoPagina)
)
GO

CREATE UNIQUE INDEX UX_USUARIO_AdministradorPrincipal ON dbo.USUARIO(EsAdministradorPrincipal) WHERE EsAdministradorPrincipal=1
GO

create table CATEGORIA(
IdCategoria int primary key identity,
Descripcion varchar(100),
Estado bit,
FechaRegistro datetime default getdate()
)
go

create table PRODUCTO(
IdProducto int primary key identity,
Codigo varchar(50),
Nombre varchar(500),
Descripcion varchar(500),
Equivalencia varchar(500) NULL,
IdCategoria int references CATEGORIA(IdCategoria),
IdGrupoReposicion int NULL,
CantidadMinima int NULL,
CantidadMaxima int NULL,
IdGrupoProveedor int NULL,
ImagenRuta nvarchar(260) NULL,
Stock int not null default 0,
PrecioCompra decimal(10,2) default 0,
PrecioVenta decimal(10,2) default 0,
Porcentaje decimal(9,4) NOT NULL CONSTRAINT DF_PRODUCTO_Porcentaje DEFAULT (0),
Estado bit,
FechaRegistro datetime default getdate()
)
go

/* Facilita la búsqueda puntual por código desde ventas y compras. */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.PRODUCTO') AND name = N'IX_PRODUCTO_Codigo_Estado')
    CREATE INDEX IX_PRODUCTO_Codigo_Estado ON dbo.PRODUCTO(Codigo, Estado);
GO

CREATE OR ALTER FUNCTION dbo.fn_NormalizarTextoBusqueda(@Texto varchar(500))
RETURNS varchar(500)
AS
BEGIN
    DECLARE @Resultado varchar(500) = UPPER(ISNULL(@Texto, '')) COLLATE Latin1_General_100_CI_AI;
    DECLARE @Posicion int;
    SET @Posicion = PATINDEX('%[^A-Z0-9]%', @Resultado COLLATE Latin1_General_100_CI_AI);
    WHILE @Posicion > 0
    BEGIN
        SET @Resultado = STUFF(@Resultado, @Posicion, 1, '');
        SET @Posicion = PATINDEX('%[^A-Z0-9]%', @Resultado COLLATE Latin1_General_100_CI_AI);
    END;
    RETURN @Resultado;
END;
GO

-- Grupos de productos sustituibles para reposición. Los límites pertenecen
-- al grupo completo y el stock se suma entre todos sus productos.
CREATE TABLE GRUPO_REPOSICION(
    IdGrupoReposicion int IDENTITY(1,1) PRIMARY KEY,
    Nombre varchar(100) NOT NULL,
    CantidadMinima int NOT NULL,
    CantidadMaxima int NOT NULL,
    Activo bit NOT NULL CONSTRAINT DF_GRUPO_REPOSICION_Activo DEFAULT(1),
    FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_GRUPO_REPOSICION_Fecha DEFAULT(SYSDATETIME()),
    CONSTRAINT UQ_GRUPO_REPOSICION_Nombre UNIQUE(Nombre),
    CONSTRAINT CK_GRUPO_REPOSICION_Cantidades CHECK(CantidadMinima >= 0 AND CantidadMaxima >= CantidadMinima)
)
GO

-- Perfiles reutilizables de proveedores. Un perfil contiene varios proveedores;
-- cada producto se vincula al perfil cuyos proveedores son válidos para cotizarlo.
CREATE TABLE GRUPO_PROVEEDOR(
    IdGrupoProveedor int IDENTITY(1,1) PRIMARY KEY,
    Nombre varchar(100) NOT NULL,
    Activo bit NOT NULL CONSTRAINT DF_GRUPO_PROVEEDOR_Activo DEFAULT(1),
    FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_GRUPO_PROVEEDOR_Fecha DEFAULT(SYSDATETIME()),
    CONSTRAINT UQ_GRUPO_PROVEEDOR_Nombre UNIQUE(Nombre)
)
GO

CREATE TABLE GRUPO_PROVEEDOR_DETALLE(
    IdGrupoProveedor int NOT NULL REFERENCES GRUPO_PROVEEDOR(IdGrupoProveedor),
    IdProveedor int NOT NULL REFERENCES PROVEEDOR(IdProveedor),
    FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_GRUPO_PROVEEDOR_DETALLE_Fecha DEFAULT(SYSDATETIME()),
    CONSTRAINT PK_GRUPO_PROVEEDOR_DETALLE PRIMARY KEY(IdGrupoProveedor, IdProveedor)
)
GO

ALTER TABLE dbo.PRODUCTO ADD CONSTRAINT FK_PRODUCTO_GrupoReposicion
    FOREIGN KEY(IdGrupoReposicion) REFERENCES dbo.GRUPO_REPOSICION(IdGrupoReposicion)
GO
ALTER TABLE dbo.PRODUCTO ADD CONSTRAINT FK_PRODUCTO_GrupoProveedor
    FOREIGN KEY(IdGrupoProveedor) REFERENCES dbo.GRUPO_PROVEEDOR(IdGrupoProveedor)
GO
ALTER TABLE dbo.PRODUCTO ADD CONSTRAINT CK_PRODUCTO_Reposicion
    CHECK (
        (IdGrupoReposicion IS NOT NULL AND CantidadMinima IS NULL AND CantidadMaxima IS NULL)
        OR
        (IdGrupoReposicion IS NULL AND
            ((CantidadMinima IS NULL AND CantidadMaxima IS NULL)
             OR (CantidadMinima IS NOT NULL AND CantidadMaxima IS NOT NULL
                 AND CantidadMinima >= 0 AND CantidadMaxima >= CantidadMinima)))
    )
GO
CREATE INDEX IX_PRODUCTO_GrupoReposicion ON dbo.PRODUCTO(IdGrupoReposicion, Estado, Stock)
GO
CREATE INDEX IX_PRODUCTO_GrupoProveedor ON dbo.PRODUCTO(IdGrupoProveedor, Estado)
GO

create table COMPRA(
IdCompra int primary key identity,
IdUsuario int references USUARIO(IdUsuario),
IdProveedor int references PROVEEDOR(IdProveedor),
TipoDocumento varchar(50),
NumeroDocumento varchar(50),
MontoTotal decimal(10,2),
MontoNoInventariable decimal(10,2) NOT NULL CONSTRAINT DF_COMPRA_MontoNoInventariable DEFAULT (0),
NumeroFacturaProveedor varchar(100) NULL,
Anulada bit NOT NULL CONSTRAINT DF_COMPRA_Anulada DEFAULT (0),
FechaAnulacion datetime NULL,
IdUsuarioAnulacion int NULL references USUARIO(IdUsuario),
MotivoAnulacion varchar(500) NULL,
FechaRegistro datetime default getdate()
)
go

create table DETALLE_COMPRA(
IdDetalleCompra int primary key identity,
IdCompra int references COMPRA(IdCompra),
IdProducto int references PRODUCTO(IdProducto),
PrecioCompra decimal(10,2) default 0,
PrecioVenta decimal(10,2) default 0,
Porcentaje decimal(9,4) NOT NULL CONSTRAINT DF_DETALLE_COMPRA_Porcentaje DEFAULT (0),
Cantidad int,
MontoTotal decimal(10,2),
FechaRegistro datetime default getdate()
)
go

create table VENTA(
IdVenta int primary key identity,
IdUsuario int references USUARIO(IdUsuario),
TipoDocumento varchar(50),
NumeroDocumento varchar(50),
DocumentoCliente varchar(50),
NombreCliente varchar(100),
MontoPago decimal(10,2),
MontoCambio decimal(10,2),
MontoTotal decimal(10,2),
FechaRegistro datetime default getdate()
)
go

create table DETALLE_VENTA(
IdDetalleVenta int primary key identity,
IdVenta int references VENTA(IdVenta),
IdProducto int references PRODUCTO(IdProducto),
PrecioCompra decimal(10,2) NOT NULL CONSTRAINT DF_DETALLE_VENTA_PrecioCompra DEFAULT (0),
PrecioVenta decimal(10,2),
Porcentaje decimal(9,4) NOT NULL CONSTRAINT DF_DETALLE_VENTA_Porcentaje DEFAULT (0),
Cantidad int,
SubTotal decimal(10,2),
FechaRegistro datetime default getdate()
)
go

create table NEGOCIO(
IdNegocio int primary key,
Nombre varchar(60),
NIT varchar(60),
Direccion varchar(60),
Logo varbinary(max) NULL
)
go

-- =============================================
-- OBLIGACIONES Y PAGOS PERSONALES
-- =============================================

-- Catálogo que el administrador llenará con las obligaciones personales
-- mensuales. MontoMensual alimenta la meta mensual de ganancia disponible.
CREATE TABLE GASTO_PERSONAL(
    IdGastoPersonal int primary key identity(1,1),
    Nombre varchar(100) not null,
    MontoMensual decimal(10,2) not null,
    MesInicio date NULL,
    MesFin date NULL,
    DiaVencimiento tinyint null,
    Activo bit not null constraint DF_GASTO_PERSONAL_Activo default (1),
    Observaciones varchar(250) null,
    FechaRegistro datetime2(0) not null constraint DF_GASTO_PERSONAL_FechaRegistro default (sysdatetime()),
    constraint CK_GASTO_PERSONAL_MontoMensual check (MontoMensual >= 0),
    constraint CK_GASTO_PERSONAL_DiaVencimiento check (DiaVencimiento is null or DiaVencimiento between 1 and 31)
)
go

-- Copia mensual del importe y vencimiento. Así, si cambia el monto del
-- catálogo, los períodos anteriores conservan lo que correspondía pagar.
CREATE TABLE GASTO_PERSONAL_PERIODO(
    IdPeriodoGastoPersonal int primary key identity(1,1),
    IdGastoPersonal int not null references GASTO_PERSONAL(IdGastoPersonal),
    Anio smallint not null,
    Mes tinyint not null,
    MontoProgramado decimal(10,2) not null,
    FechaVencimiento date null,
    FechaRegistro datetime2(0) not null constraint DF_GASTO_PERSONAL_PERIODO_FechaRegistro default (sysdatetime()),
    constraint UQ_GASTO_PERSONAL_PERIODO unique (IdGastoPersonal, Anio, Mes),
    constraint CK_GASTO_PERSONAL_PERIODO_Mes check (Mes between 1 and 12),
    constraint CK_GASTO_PERSONAL_PERIODO_Monto check (MontoProgramado >= 0)
)
go

-- Los pagos pueden ser parciales. El saldo pendiente se calculará como
-- MontoProgramado menos la suma de los pagos asociados al período.
CREATE TABLE PAGO_GASTO_PERSONAL(
    Anulado bit NOT NULL DEFAULT(0),
    IdPagoGastoPersonal int primary key identity(1,1),
    IdPeriodoGastoPersonal int not null references GASTO_PERSONAL_PERIODO(IdPeriodoGastoPersonal),
    IdUsuario int null references USUARIO(IdUsuario),
    Monto decimal(10,2) not null,
    FechaPago datetime2(0) not null constraint DF_PAGO_GASTO_PERSONAL_FechaPago default (sysdatetime()),
    MedioPago varchar(20) not null constraint DF_PAGO_GASTO_PERSONAL_MedioPago default ('Efectivo'),
    CuentaOrigen varchar(15) not null constraint DF_PAGO_GASTO_PERSONAL_CuentaOrigen default ('Personal'),
    PagadoDesdeCaja bit not null constraint DF_PAGO_GASTO_PERSONAL_PagadoDesdeCaja default (0),
    OrigenEfectivo varchar(20) null,
    Referencia varchar(100) null,
    Observaciones varchar(250) null,
    FechaRegistro datetime2(0) not null constraint DF_PAGO_GASTO_PERSONAL_FechaRegistro default (sysdatetime()),
    constraint CK_PAGO_GASTO_PERSONAL_Monto check (Monto > 0),
    constraint CK_PAGO_GASTO_PERSONAL_MedioPago check (MedioPago in ('Efectivo', 'Transferencia', 'Tarjeta', 'Otro')),
    constraint CK_PAGO_GASTO_PERSONAL_CuentaOrigen check (CuentaOrigen in ('Capital','Personal','Caja')),
    constraint CK_PAGO_GASTO_PERSONAL_OrigenEfectivo check (OrigenEfectivo is null or OrigenEfectivo in ('Caja','Capital','Ganancia'))
)
go

CREATE INDEX IX_GASTO_PERSONAL_PERIODO_Vencimiento
    ON GASTO_PERSONAL_PERIODO(FechaVencimiento, IdGastoPersonal)
go

CREATE INDEX IX_PAGO_GASTO_PERSONAL_PeriodoFecha
    ON PAGO_GASTO_PERSONAL(IdPeriodoGastoPersonal, FechaPago)
go

-- Cierres independientes por turno/día y movimientos pagados.
CREATE TABLE FIN_CIERRE_CAJA(
    IdCierre int primary key identity(1,1),
    IdUsuario int null references USUARIO(IdUsuario),
    FechaInicio datetime2(0) not null,
    FechaCierre datetime2(0) not null,
    FondoInicial decimal(12,2) not null,
    Ventas decimal(12,2) not null,
    CostoProductos decimal(12,2) not null,
    GananciaBruta decimal(12,2) not null,
    ReservaCapital decimal(12,2) not null,
    CapitalGenerado decimal(12,2) not null,
    GananciaGenerada decimal(12,2) not null,
    EfectivoEsperado decimal(12,2) not null,
    EfectivoContado decimal(12,2) not null,
    Diferencia decimal(12,2) not null,
    DescuentoGanancia decimal(12,2) not null,
    DescuentoCapital decimal(12,2) not null,
    Sobrante decimal(12,2) not null,
    Observaciones varchar(250) null,
    CONSTRAINT CK_FIN_CIERRE_Rango CHECK(FechaCierre > FechaInicio),
    CONSTRAINT CK_FIN_CIERRE_NoNegativos CHECK(FondoInicial >= 0 AND Ventas >= 0 AND CostoProductos >= 0 AND EfectivoContado >= 0)
)
go

CREATE TABLE FIN_MOVIMIENTO(
    Anulado bit NOT NULL DEFAULT(0),
    IdMovimiento int primary key identity(1,1),
    Tipo varchar(20) not null,
    IdCompra int null references COMPRA(IdCompra),
    IdUsuario int null references USUARIO(IdUsuario),
    Fecha datetime2(0) not null constraint DF_FIN_MOVIMIENTO_Fecha default(sysdatetime()),
    Concepto varchar(150) not null,
    Monto decimal(12,2) not null,
    MedioPago varchar(20) not null constraint DF_FIN_MOVIMIENTO_Medio default('Efectivo'),
    CuentaOrigen varchar(15) not null constraint DF_FIN_MOVIMIENTO_CuentaOrigen default('Capital'),
    PagadoDesdeCaja bit not null constraint DF_FIN_MOVIMIENTO_PagadoDesdeCaja default(0),
    OrigenEfectivo varchar(20) null,
    FechaRegistro datetime2(0) not null constraint DF_FIN_MOVIMIENTO_FechaRegistro default(sysdatetime()),
    Referencia varchar(100) null,
    CONSTRAINT CK_FIN_MOVIMIENTO_Tipo CHECK(Tipo in ('Empresa','Proveedor')),
    CONSTRAINT CK_FIN_MOVIMIENTO_Monto CHECK(Monto > 0),
    CONSTRAINT CK_FIN_MOVIMIENTO_Medio CHECK(MedioPago in ('Efectivo','Transferencia','Tarjeta','Otro')),
    CONSTRAINT CK_FIN_MOVIMIENTO_CuentaOrigen CHECK(CuentaOrigen in ('Capital','Personal','Caja')),
    CONSTRAINT CK_FIN_MOVIMIENTO_OrigenEfectivo CHECK(OrigenEfectivo is null or OrigenEfectivo in ('Caja','Capital','Ganancia'))
)
go

CREATE TABLE FIN_DEPOSITO(
    IdDeposito int primary key identity(1,1),
    IdCierre int not null references FIN_CIERRE_CAJA(IdCierre),
    IdUsuario int null references USUARIO(IdUsuario),
    Fecha datetime2(0) not null constraint DF_FIN_DEPOSITO_Fecha default(sysdatetime()),
    Capital decimal(12,2) not null constraint DF_FIN_DEPOSITO_Capital default(0),
    Ganancia decimal(12,2) not null constraint DF_FIN_DEPOSITO_Ganancia default(0),
    Referencia varchar(100) null,
    CONSTRAINT CK_FIN_DEPOSITO_Montos CHECK(Capital >= 0 AND Ganancia >= 0 AND Capital + Ganancia > 0)
)
go



CREATE INDEX IX_FIN_CIERRE_Fecha ON FIN_CIERRE_CAJA(FechaCierre)
go
CREATE INDEX IX_FIN_MOVIMIENTO_Fecha ON FIN_MOVIMIENTO(Fecha)
go
CREATE INDEX IX_FIN_MOVIMIENTO_Compra ON FIN_MOVIMIENTO(IdCompra)
go

-- =============================================
-- CREACIÓN DE TIPOS DE DATOS PERSONALIZADOS
-- =============================================

CREATE TYPE [dbo].[EDetalle_Venta] AS TABLE(
	[IdProducto] int NULL,
	[PrecioVenta] decimal(18,2) NULL,
	[Cantidad] int NULL,
	[SubTotal] decimal(18,2) NULL
)
GO

-- =============================================
-- CREACIÓN DE PROCEDIMIENTOS ALMACENADOS
-- =============================================

create PROC SP_REGISTRARUSUARIO(
@IdUsuarioActor int,
@Documento varchar(50),
@NombreCompleto varchar(100),
@Correo varchar(100),
@Clave varchar(100),
@IdRol int,
@Estado bit,
@IdUsuarioResultado int output,
@Mensaje varchar(500) output
)
as
begin
	set @IdUsuarioResultado = 0
	set @Mensaje = ''
	declare @EsPrincipal bit = 0, @PuedeGestionar bit = 0
	select @EsPrincipal = EsAdministradorPrincipal,
	       @PuedeGestionar = case when Estado = 1 and (EsAdministradorPrincipal = 1 or EsSuperAdministradorWeb = 1) then 1 else 0 end
	from USUARIO where IdUsuario = @IdUsuarioActor
	if isnull(@PuedeGestionar, 0) = 0
	begin
		set @Mensaje = 'No tienes permiso para administrar usuarios.'
		return
	end
	if @EsPrincipal = 0 and not exists(select 1 from ROL where IdRol=@IdRol and upper(Descripcion)='EMPLEADO')
	begin
		set @Mensaje = 'Solo el administrador principal puede asignar el rol Administrador.'
		return
	end

	if not exists(select * from USUARIO where Documento = @Documento)
	begin
		insert into usuario(Documento,NombreCompleto,Correo,Clave,IdRol,Estado) values
		(@Documento,@NombreCompleto,@Correo,@Clave,@IdRol,@Estado)

		set @IdUsuarioResultado = SCOPE_IDENTITY()
	end
	else
		set @Mensaje = 'No se puede repetir el documento para más de un usuario'
end
go

create PROC SP_EDITARUSUARIO(
@IdUsuarioActor int,
@IdUsuario int,
@Documento varchar(50),
@NombreCompleto varchar(100),
@Correo varchar(100),
@Clave varchar(100),
@IdRol int,
@Estado bit,
@Respuesta bit output,
@Mensaje varchar(500) output
)
as
begin
	set @Respuesta = 0
	set @Mensaje = ''
	declare @EsPrincipal bit = 0, @PuedeGestionar bit = 0, @ObjetivoPrincipal bit = 0,
	        @ObjetivoSuper bit = 0, @RolActual int, @EstadoActual bit
	select @EsPrincipal = EsAdministradorPrincipal,
	       @PuedeGestionar = case when Estado = 1 and (EsAdministradorPrincipal = 1 or EsSuperAdministradorWeb = 1) then 1 else 0 end
	from USUARIO where IdUsuario = @IdUsuarioActor
	if isnull(@PuedeGestionar, 0) = 0
	begin
		set @Mensaje = 'No tienes permiso para administrar usuarios.'
		return
	end
	select @ObjetivoPrincipal=EsAdministradorPrincipal,@ObjetivoSuper=EsSuperAdministradorWeb,@RolActual=IdRol,@EstadoActual=Estado
	from USUARIO where IdUsuario=@IdUsuario
	if @RolActual is null
	begin
		set @Mensaje = 'No se encontró el usuario seleccionado.'
		return
	end
	if @EsPrincipal=0 and @IdUsuario<>@IdUsuarioActor and
	   (@ObjetivoPrincipal=1 or @ObjetivoSuper=1 or exists(select 1 from ROL where IdRol=@RolActual and upper(Descripcion)='ADMINISTRADOR'))
	begin
		set @Mensaje = 'Solo el administrador principal puede modificar otro administrador.'
		return
	end
	if @EsPrincipal=0 and not exists(select 1 from ROL where IdRol=@IdRol and upper(Descripcion)='EMPLEADO')
	begin
		set @Mensaje = 'Solo el administrador principal puede asignar el rol Administrador.'
		return
	end
	if @IdUsuario=@IdUsuarioActor and (@IdRol<>@RolActual or @Estado=0)
	begin
		set @Mensaje = 'No puedes cambiar tu propio rol ni desactivar tu cuenta.'
		return
	end
	if @ObjetivoPrincipal=1 and (@IdRol<>@RolActual or @Estado=0)
	begin
		set @Mensaje = 'La cuenta del administrador principal no se puede cambiar de rol ni desactivar.'
		return
	end

	if not exists(select * from USUARIO where Documento = @Documento and idusuario != @IdUsuario)
	begin
		update USUARIO set
		Documento = @Documento,
		NombreCompleto = @NombreCompleto,
		Correo = @Correo,
		Clave = @Clave,
		IdRol = @IdRol,
		Estado = @Estado
		where IdUsuario = @IdUsuario

		set @Respuesta = 1
	end
	else
		set @Mensaje = 'No se puede repetir el documento para más de un usuario'
end
go

create PROC SP_ELIMINARUSUARIO(
@IdUsuarioActor int,
@IdUsuario int,
@Respuesta bit output,
@Mensaje varchar(500) output
)
as
begin
	set @Respuesta = 0
	set @Mensaje = ''
	declare @pasoreglas bit = 1
	declare @EsPrincipal bit = 0, @PuedeGestionar bit = 0, @ObjetivoPrincipal bit = 0,
	        @ObjetivoSuper bit = 0, @RolActual int
	select @EsPrincipal = EsAdministradorPrincipal,
	       @PuedeGestionar = case when Estado = 1 and (EsAdministradorPrincipal = 1 or EsSuperAdministradorWeb = 1) then 1 else 0 end
	from USUARIO where IdUsuario = @IdUsuarioActor
	select @ObjetivoPrincipal=EsAdministradorPrincipal,@ObjetivoSuper=EsSuperAdministradorWeb,@RolActual=IdRol
	from USUARIO where IdUsuario=@IdUsuario
	if isnull(@PuedeGestionar, 0) = 0 or @IdUsuario=@IdUsuarioActor or @ObjetivoPrincipal=1 or
	   (@EsPrincipal=0 and (@ObjetivoSuper=1 or exists(select 1 from ROL where IdRol=@RolActual and upper(Descripcion)='ADMINISTRADOR')))
	begin
		set @Mensaje = 'No tienes permiso para eliminar este usuario.'
		return
	end

	IF EXISTS (SELECT * FROM COMPRA C 
	INNER JOIN USUARIO U ON U.IdUsuario = C.IdUsuario
	WHERE U.IDUSUARIO = @IdUsuario)
	BEGIN
		set @pasoreglas = 0
		set @Respuesta = 0
		set @Mensaje = @Mensaje + 'No se puede eliminar porque el usuario se encuentra relacionado a una COMPRA\n' 
	END

	IF EXISTS (SELECT * FROM VENTA V
	INNER JOIN USUARIO U ON U.IdUsuario = V.IdUsuario
	WHERE U.IDUSUARIO = @IdUsuario)
	BEGIN
		set @pasoreglas = 0
		set @Respuesta = 0
		set @Mensaje = @Mensaje + 'No se puede eliminar porque el usuario se encuentra relacionado a una VENTA\n' 
	END

	if(@pasoreglas = 1)
	begin
		delete from USUARIO where IdUsuario = @IdUsuario
		set @Respuesta = 1 
	end
end
go

-- PROCEDIMIENTOS PARA CATEGORIA
create PROC SP_RegistrarCategoria(
@Descripcion varchar(50),
@Estado bit,
@Resultado int output,
@Mensaje varchar(500) output
)as
begin
	SET @Resultado = 0
	IF NOT EXISTS (SELECT * FROM CATEGORIA WHERE Descripcion = @Descripcion)
	begin
		insert into CATEGORIA(Descripcion,Estado) values (@Descripcion,@Estado)
		set @Resultado = SCOPE_IDENTITY()
	end
	ELSE
		set @Mensaje = 'No se puede repetir la descripcion de una categoria'
end
go

create procedure sp_EditarCategoria(
@IdCategoria int,
@Descripcion varchar(50),
@Estado bit,
@Resultado bit output,
@Mensaje varchar(500) output
)
as
begin
	SET @Resultado = 1
	IF NOT EXISTS (SELECT * FROM CATEGORIA WHERE Descripcion = @Descripcion and IdCategoria != @IdCategoria)
		update CATEGORIA set
		Descripcion = @Descripcion,
		Estado = @Estado
		where IdCategoria = @IdCategoria
	ELSE
	begin
		SET @Resultado = 0
		set @Mensaje = 'No se puede repetir la descripcion de una categoria'
	end
end
go

create procedure sp_EliminarCategoria(
@IdCategoria int,
@Resultado bit output,
@Mensaje varchar(500) output
)
as
begin
	SET @Resultado = 1
	IF NOT EXISTS (
	 select * from CATEGORIA c
	 inner join PRODUCTO p on p.IdCategoria = c.IdCategoria
	 where c.IdCategoria = @IdCategoria
	)
	begin
	 delete top(1) from CATEGORIA where IdCategoria = @IdCategoria
	end
	ELSE
	begin
		SET @Resultado = 0
		set @Mensaje = 'La categoria se encuentra relacionada a un producto'
	end
end
GO

-- PROCEDIMIENTOS PARA PRODUCTO
create PROC sp_RegistrarProducto(
@Codigo varchar(50),
@Nombre varchar(500),
@Descripcion varchar(500),
@IdCategoria int,
@Estado bit,
@Resultado int output,
@Mensaje varchar(500) output,
@Equivalencia varchar(500) = NULL
)as
begin
	SET @Resultado = 0
	IF NOT EXISTS (SELECT * FROM producto WHERE Codigo = @Codigo)
	begin
		insert into producto(Codigo,Nombre,Descripcion,Equivalencia,IdCategoria,Estado) values (@Codigo,@Nombre,@Descripcion,@Equivalencia,@IdCategoria,@Estado)
		set @Resultado = SCOPE_IDENTITY()
	end
	ELSE
	 SET @Mensaje = 'Ya existe un producto con el mismo codigo' 
end
GO

create procedure sp_ModificarProducto(
@IdProducto int,
@Codigo varchar(50),
@Nombre varchar(500),
@Descripcion varchar(500),
@IdCategoria int,
@Estado bit,
@Resultado bit output,
@Mensaje varchar(500) output,
@Equivalencia varchar(500) = NULL
)
as
begin
	SET @Resultado = 1
	IF NOT EXISTS (SELECT * FROM PRODUCTO WHERE codigo = @Codigo and IdProducto != @IdProducto)
		update PRODUCTO set
		codigo = @Codigo,
		Nombre = @Nombre,
		Descripcion = @Descripcion,
		Equivalencia = @Equivalencia,
		IdCategoria = @IdCategoria,
		Estado = @Estado
		where IdProducto = @IdProducto
	ELSE
	begin
		SET @Resultado = 0
		SET @Mensaje = 'Ya existe un producto con el mismo codigo' 
	end
end
go

create PROC SP_EliminarProducto(
@IdProducto int,
@Respuesta bit output,
@Mensaje varchar(500) output
)
as
begin
	set @Respuesta = 0
	set @Mensaje = ''
	declare @pasoreglas bit = 1

	IF EXISTS (SELECT * FROM DETALLE_COMPRA dc 
	INNER JOIN PRODUCTO p ON p.IdProducto = dc.IdProducto
	WHERE p.IdProducto = @IdProducto)
	BEGIN
		set @pasoreglas = 0
		set @Respuesta = 0
		set @Mensaje = @Mensaje + 'No se puede eliminar porque se encuentra relacionado a una COMPRA\n' 
	END

	IF EXISTS (SELECT * FROM DETALLE_VENTA dv
	INNER JOIN PRODUCTO p ON p.IdProducto = dv.IdProducto
	WHERE p.IdProducto = @IdProducto)
	BEGIN
		set @pasoreglas = 0
		set @Respuesta = 0
		set @Mensaje = @Mensaje + 'No se puede eliminar porque se encuentra relacionado a una VENTA\n' 
	END

	if(@pasoreglas = 1)
	begin
		delete from PRODUCTO where IdProducto = @IdProducto
		set @Respuesta = 1 
	end
end
go

-- PROCEDIMIENTOS PARA CLIENTE
create PROC sp_RegistrarCliente(
@Documento varchar(50),
@NombreCompleto varchar(50),
@Correo varchar(50),
@Telefono varchar(50),
@Estado bit,
@Resultado int output,
@Mensaje varchar(500) output
)as
begin
	SET @Resultado = 0
	IF NOT EXISTS (SELECT * FROM CLIENTE WHERE Documento = @Documento)
	begin
		insert into CLIENTE(Documento,NombreCompleto,Correo,Telefono,Estado) values (
		@Documento,@NombreCompleto,@Correo,@Telefono,@Estado)

		set @Resultado = SCOPE_IDENTITY()
	end
	else
		set @Mensaje = 'El numero de documento ya existe'
end
go

create PROC sp_ModificarCliente(
@IdCliente int,
@Documento varchar(50),
@NombreCompleto varchar(50),
@Correo varchar(50),
@Telefono varchar(50),
@Estado bit,
@Resultado bit output,
@Mensaje varchar(500) output
)as
begin
	SET @Resultado = 1
	IF NOT EXISTS (SELECT * FROM CLIENTE WHERE Documento = @Documento and IdCliente != @IdCliente)
	begin
		update CLIENTE set
		Documento = @Documento,
		NombreCompleto = @NombreCompleto,
		Correo = @Correo,
		Telefono = @Telefono,
		Estado = @Estado
		where IdCliente = @IdCliente
	end
	else
	begin
		SET @Resultado = 0
		set @Mensaje = 'El numero de documento ya existe'
	end
end
GO

-- PROCEDIMIENTOS PARA PROVEEDOR
create PROC sp_RegistrarProveedor(
@Documento varchar(50),
@RazonSocial varchar(50),
@Correo varchar(50),
@Telefono varchar(50),
@Estado bit,
@Resultado int output,
@Mensaje varchar(500) output
)as
begin
	SET @Resultado = 0
	IF NOT EXISTS (SELECT * FROM PROVEEDOR WHERE Documento = @Documento)
	begin
		insert into PROVEEDOR(Documento,RazonSocial,Correo,Telefono,Estado) values (
		@Documento,@RazonSocial,@Correo,@Telefono,@Estado)

		set @Resultado = SCOPE_IDENTITY()
	end
	else
		set @Mensaje = 'El numero de documento ya existe'
end
GO

create PROC sp_ModificarProveedor(
@IdProveedor int,
@Documento varchar(50),
@RazonSocial varchar(50),
@Correo varchar(50),
@Telefono varchar(50),
@Estado bit,
@Resultado bit output,
@Mensaje varchar(500) output
)as
begin
	SET @Resultado = 1
	IF NOT EXISTS (SELECT * FROM PROVEEDOR WHERE Documento = @Documento and IdProveedor != @IdProveedor)
	begin
		update PROVEEDOR set
		Documento = @Documento,
		RazonSocial = @RazonSocial,
		Correo = @Correo,
		Telefono = @Telefono,
		Estado = @Estado
		where IdProveedor = @IdProveedor
	end
	else
	begin
		SET @Resultado = 0
		set @Mensaje = 'El numero de documento ya existe'
	end
end
go

create procedure sp_EliminarProveedor(
@IdProveedor int,
@Resultado bit output,
@Mensaje varchar(500) output
)
as
begin
	SET @Resultado = 1
	IF NOT EXISTS (
	 select * from PROVEEDOR p
	 inner join COMPRA c on p.IdProveedor = c.IdProveedor
	 where p.IdProveedor = @IdProveedor
	)
	begin
	 delete top(1) from PROVEEDOR where IdProveedor = @IdProveedor
	end
	ELSE
	begin
		SET @Resultado = 0
		set @Mensaje = 'El proveedor se encuentra relacionado a una compra'
	end
end
go

-- PROCEDIMIENTO PARA REGISTRAR VENTA
CREATE PROCEDURE usp_RegistrarVenta(
@IdUsuario int,
@TipoDocumento varchar(500),
@NumeroDocumento varchar(500) OUTPUT,
@DocumentoCliente varchar(500),
@NombreCliente varchar(500),
@MontoPago decimal(18,2),
@MontoCambio decimal(18,2),
@MontoTotal decimal(18,2),
@DetalleVenta [EDetalle_Venta] READONLY,               
@Resultado bit output,
@Mensaje varchar(500) output
)
as
begin
	begin try
		declare @idventa int = 0
		set @Resultado = 1
		set @Mensaje = ''

		begin transaction registro

		DECLARE @SiguienteVenta bigint;
		SELECT @SiguienteVenta = ISNULL(MAX(TRY_CONVERT(bigint, NumeroDocumento)), 0) + 1
		FROM VENTA WITH (TABLOCKX, HOLDLOCK);
		SET @NumeroDocumento = CASE WHEN @SiguienteVenta < 100000
			THEN RIGHT('00000' + CONVERT(varchar(20), @SiguienteVenta), 5)
			ELSE CONVERT(varchar(20), @SiguienteVenta) END;

		IF NOT EXISTS (SELECT 1 FROM @DetalleVenta)
			THROW 50011, 'La venta debe incluir al menos un producto', 1;

		IF EXISTS (SELECT 1 FROM @DetalleVenta WHERE IdProducto IS NULL OR Cantidad IS NULL OR Cantidad <= 0 OR PrecioVenta IS NULL OR SubTotal IS NULL OR PrecioVenta < 0 OR SubTotal < 0 OR ABS(SubTotal - ROUND(PrecioVenta * Cantidad, 2)) > 0.01)
			THROW 50012, 'El detalle de venta contiene cantidades o precios inválidos', 1;

		IF EXISTS (SELECT IdProducto FROM @DetalleVenta GROUP BY IdProducto HAVING COUNT(*) > 1)
			THROW 50013, 'No se puede repetir un producto en el detalle de venta', 1;

		IF ABS(@MontoTotal - (SELECT SUM(SubTotal) FROM @DetalleVenta)) > 0.01 OR @MontoPago < @MontoTotal OR ABS(@MontoCambio - (@MontoPago - @MontoTotal)) > 0.01
			THROW 50014, 'Los montos de la venta no coinciden con el detalle o el pago', 1;

		DECLARE @ProductosSolicitados int = (SELECT COUNT(DISTINCT IdProducto) FROM @DetalleVenta);
		DECLARE @ProductosActualizados int;

		UPDATE p
		SET p.Stock = p.Stock - dv.Cantidad
		FROM PRODUCTO p
		INNER JOIN @DetalleVenta dv ON dv.IdProducto = p.IdProducto;

		SET @ProductosActualizados = @@ROWCOUNT;
		IF @ProductosActualizados <> @ProductosSolicitados
			THROW 50015, 'Uno o más productos ya no existen', 1;

		insert into VENTA(IdUsuario,TipoDocumento,NumeroDocumento,DocumentoCliente,NombreCliente,MontoPago,MontoCambio,MontoTotal)
		values(@IdUsuario,@TipoDocumento,@NumeroDocumento,@DocumentoCliente,@NombreCliente,@MontoPago,@MontoCambio,@MontoTotal)

		set @idventa = SCOPE_IDENTITY()

		insert into DETALLE_VENTA(IdVenta,IdProducto,PrecioVenta,Cantidad,SubTotal)
		select @idventa,IdProducto,PrecioVenta,Cantidad,SubTotal from @DetalleVenta

		commit transaction registro
	end try
	begin catch
		set @Resultado = 0
		set @Mensaje = ERROR_MESSAGE()
		IF XACT_STATE() <> 0 ROLLBACK TRANSACTION registro
	end catch
end
go

-- REPORTES
create PROC sp_ReporteCompras(
 @fechainicio varchar(10),
 @fechafin varchar(10),
 @idproveedor int
 )
 as
begin
 SET DATEFORMAT dmy;
 select 
 convert(char(10),c.FechaRegistro,103)[FechaRegistro],c.TipoDocumento,c.NumeroDocumento,c.MontoTotal,
 u.NombreCompleto[UsuarioRegistro],
 pr.Documento[DocumentoProveedor],pr.RazonSocial,
 p.Codigo[CodigoProducto],p.Nombre[NombreProducto],ca.Descripcion[Categoria],dc.PrecioCompra,dc.PrecioVenta,dc.Cantidad,dc.MontoTotal[SubTotal]
 from COMPRA c
 inner join USUARIO u on u.IdUsuario = c.IdUsuario
 inner join PROVEEDOR pr on pr.IdProveedor = c.IdProveedor
 inner join DETALLE_COMPRA dc on dc.IdCompra = c.IdCompra
 inner join PRODUCTO p on p.IdProducto = dc.IdProducto
 inner join CATEGORIA ca on ca.IdCategoria = p.IdCategoria
 where CONVERT(date,c.FechaRegistro) between @fechainicio and @fechafin
 and pr.IdProveedor = iif(@idproveedor=0,pr.IdProveedor,@idproveedor)
end
go

CREATE PROC sp_ReporteVentas(
 @fechainicio varchar(10),
 @fechafin varchar(10)
 )
as
begin
 SET DATEFORMAT dmy;  
 select 
 convert(char(10),v.FechaRegistro,103)[FechaRegistro],v.TipoDocumento,v.NumeroDocumento,v.MontoTotal,
 u.NombreCompleto[UsuarioRegistro],
 v.DocumentoCliente,v.NombreCliente,
 p.Codigo[CodigoProducto],p.Nombre[NombreProducto],ca.Descripcion[Categoria],dv.PrecioVenta,dv.Cantidad,dv.SubTotal
 from VENTA v
 inner join USUARIO u on u.IdUsuario = v.IdUsuario
 inner join DETALLE_VENTA dv on dv.IdVenta = v.IdVenta
 inner join PRODUCTO p on p.IdProducto = dv.IdProducto
 inner join CATEGORIA ca on ca.IdCategoria = p.IdCategoria
 where CONVERT(date,v.FechaRegistro) between @fechainicio and @fechafin
end
GO


-- =============================================
-- INSERTS DE DATOS DE PRUEBA (CONFIGURACIÓN INICIAL)
-- =============================================

-- 1. Roles
insert into ROL (Descripcion) values ('ADMINISTRADOR')
GO
insert into ROL (Descripcion) values ('EMPLEADO')
GO

-- 2. Permisos para Administrador (IdRol = 1)
INSERT INTO PERMISO(IdRol, NombreMenu) VALUES
(1, 'menuUsuarios'),
(1, 'menuMantenedor'),
(1, 'menuVentas'),
(1, 'menuCompras'),
(1, 'menuClientes'),
(1, 'menuProveedores'),
(1, 'menuReportes'),
(1, 'menuFinanzas'),
(1, 'menuAcercaDe')
GO

-- 3. Permisos para Empleado (IdRol = 2)
INSERT INTO PERMISO(IdRol, NombreMenu) values
(2, 'menuVentas'),
(2, 'menuClientes')
GO

-- 4. Usuarios (Admin con clave '123' como se solicitó)
insert into USUARIO(Documento, NombreCompleto, Correo, Clave, IdRol, Estado)
values ('admin', 'Administrador General', 'admin@sistema.com', '123', 1, 1)
GO

insert into USUARIO(Documento, NombreCompleto, Correo, Clave, IdRol, Estado)
values ('empleado1', 'Juan Pérez', 'empleado@sistema.com', '1234', 2, 1)
GO

INSERT dbo.PAGINA_WEB(CodigoPagina,Nombre,Orden) VALUES
('dashboard.html','Dashboard',1),
('finanzas.html','Cierres',2),
('depositos.html','Depósitos y transferencias',3),
('salidas.html','Salidas',4),
('conciliacion.html','Conciliación',5),
('productos.html','Productos',6),
('venta.html','Ventas web',7),
('corregir-cierres.html','Corrección de cierres',8)
GO

UPDATE dbo.USUARIO SET EsAdministradorPrincipal=1,EsSuperAdministradorWeb=1 WHERE Documento='admin'
GO

INSERT dbo.PERMISO_PAGINA_WEB(IdUsuario,CodigoPagina)
SELECT u.IdUsuario,p.CodigoPagina FROM dbo.USUARIO u CROSS JOIN dbo.PAGINA_WEB p
WHERE u.Documento='admin'
GO

INSERT dbo.PERMISO_PAGINA_WEB(IdUsuario,CodigoPagina)
SELECT u.IdUsuario,'venta.html' FROM dbo.USUARIO u WHERE u.Documento='empleado1'
GO

-- 5. Datos del Negocio
INSERT INTO NEGOCIO(IdNegocio, Nombre, NIT, Direccion, Logo) 
values (1, 'Sistema de Ventas GT', '123456789-1', 'Ciudad de Guatemala', null)
GO

-- 6. Categorías de Prueba
INSERT INTO CATEGORIA(Descripcion, Estado) values ('Bebidas', 1)
GO
INSERT INTO CATEGORIA(Descripcion, Estado) values ('Abarrotes', 1)
GO
INSERT INTO CATEGORIA(Descripcion, Estado) values ('Cuidado Personal', 1)
GO

-- 7. Proveedores de Prueba
INSERT INTO PROVEEDOR(Documento, RazonSocial, Correo, Telefono, Estado) VALUES
('10101010', 'Distribuidora del Sur S.A.', 'ventas@distsur.com', '22334455', 1)
GO
INSERT INTO PROVEEDOR(Documento, RazonSocial, Correo, Telefono, Estado) VALUES
('20202020', 'Comercializadora Global', 'contacto@global.com', '24556677', 1)
GO

-- 8. Clientes de Prueba
IF NOT EXISTS (SELECT 1 FROM CLIENTE WHERE UPPER(LTRIM(RTRIM(Documento))) = 'CF')
BEGIN
    INSERT INTO CLIENTE(Documento, NombreCompleto, Correo, Telefono, Estado) VALUES
    ('CF', 'Consumidor Final', 'cf@gmail.com', '00000000', 1)
END
GO
INSERT INTO CLIENTE(Documento, NombreCompleto, Correo, Telefono, Estado) VALUES
('30303030', 'María López', 'maria.lopez@gmail.com', '55443322', 1)
GO

-- 9. Productos de Prueba (Asociados a Categorías)
INSERT INTO PRODUCTO(Codigo, Nombre, Descripcion, IdCategoria, Stock, PrecioCompra, PrecioVenta, Estado) VALUES
('P001', 'Coca Cola 2L', 'Gaseosa retornable 2 Litros', 1, 25, 12.00, 15.00, 1)
GO
INSERT INTO PRODUCTO(Codigo, Nombre, Descripcion, IdCategoria, Stock, PrecioCompra, PrecioVenta, Estado) VALUES
('P002', 'Agua Pura 1L', 'Botella de agua pura', 1, 40, 4.00, 6.00, 1)
GO
INSERT INTO PRODUCTO(Codigo, Nombre, Descripcion, IdCategoria, Stock, PrecioCompra, PrecioVenta, Estado) VALUES
('P003', 'Arroz 1kg', 'Arroz blanco selecto', 2, 30, 8.50, 11.00, 1)
GO
INSERT INTO PRODUCTO(Codigo, Nombre, Descripcion, IdCategoria, Stock, PrecioCompra, PrecioVenta, Estado) VALUES
('P004', 'Aceite 800ml', 'Aceite vegetal puro', 2, 20, 14.00, 18.00, 1)
GO
INSERT INTO PRODUCTO(Codigo, Nombre, Descripcion, IdCategoria, Stock, PrecioCompra, PrecioVenta, Estado) VALUES
('P005', 'Jabón de Baño', 'Jabón antibacterial', 3, 50, 5.00, 7.50, 1)
GO

-- =============================================
-- PORCENTAJES, COSTO HISTÓRICO Y REPORTES ACTUALIZADOS
-- =============================================

/* Inicializa el porcentaje deducible en productos y compras de la instalación. */
UPDATE dbo.PRODUCTO
SET Porcentaje = CEILING(((PrecioVenta - PrecioCompra) / NULLIF(PrecioCompra, 0)) * 10000) / 10000
WHERE PrecioCompra > 0 AND PrecioVenta >= PrecioCompra;

UPDATE dbo.DETALLE_COMPRA
SET Porcentaje = CEILING(((PrecioVenta - PrecioCompra) / NULLIF(PrecioCompra, 0)) * 10000) / 10000
WHERE PrecioCompra > 0 AND PrecioVenta >= PrecioCompra;

/* Conserva el costo histórico en ventas, tomando la compra más reciente a esa fecha. */
UPDATE dv
SET dv.PrecioCompra = compra.PrecioCompra,
    dv.Porcentaje = compra.Porcentaje
FROM dbo.DETALLE_VENTA dv
INNER JOIN dbo.VENTA v ON v.IdVenta = dv.IdVenta
OUTER APPLY
(
    SELECT TOP (1) dc.PrecioCompra, dc.Porcentaje
    FROM dbo.DETALLE_COMPRA dc
    INNER JOIN dbo.COMPRA c ON c.IdCompra = dc.IdCompra
    WHERE dc.IdProducto = dv.IdProducto
      AND c.FechaRegistro <= v.FechaRegistro
      AND c.Anulada = 0
    ORDER BY c.FechaRegistro DESC, dc.IdDetalleCompra DESC
) compra
WHERE dv.PrecioCompra = 0 AND compra.PrecioCompra IS NOT NULL;
GO

IF OBJECT_ID('dbo.sp_RegistrarProducto', 'P') IS NOT NULL DROP PROCEDURE dbo.sp_RegistrarProducto;
GO
CREATE PROCEDURE dbo.sp_RegistrarProducto
    @Codigo varchar(50),
    @Nombre varchar(500),
    @Descripcion varchar(500),
    @IdCategoria int,
    @Porcentaje decimal(9,4),
    @PrecioCompra decimal(10,2),
    @PrecioVenta decimal(10,2),
    @Estado bit,
    @Resultado int OUTPUT,
    @Mensaje varchar(500) OUTPUT,
    @IdGrupoReposicion int = NULL,
    @CantidadMinima int = NULL,
    @CantidadMaxima int = NULL,
    @IdGrupoProveedor int = NULL,
    @ImagenRuta nvarchar(260) = NULL,
    @Equivalencia varchar(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @Resultado = 0;
    SET @Mensaje = '';
    IF @Porcentaje < 0
    BEGIN
        SET @Mensaje = 'El porcentaje no puede ser negativo';
        RETURN;
    END;
    SET @Porcentaje = ISNULL(@Porcentaje, 0);
    IF @Estado = 1 AND @PrecioCompra = 0 AND @PrecioVenta = 0
    BEGIN
        SET @Mensaje = 'Ingresa costo o precio de venta para calcular el otro valor.';
        RETURN;
    END;
    IF @Estado = 1 AND @PrecioCompra = 0 AND @PrecioVenta > 0 AND @Porcentaje = 0
    BEGIN
        SET @Mensaje = 'Ingresa un margen mayor que cero para calcular el costo.';
        RETURN;
    END;
    IF @PrecioCompra = 0 AND @PrecioVenta > 0 AND @Porcentaje > 0
        SET @PrecioCompra = ROUND(@PrecioVenta / (1 + @Porcentaje / 100.0), 2);
    IF @PrecioCompra > 0 AND @PrecioVenta = 0
        SET @PrecioVenta = CONVERT(decimal(10,2), CEILING(@PrecioCompra * (1 + @Porcentaje / 100.0) * 4.0) / 4.0);
    IF @PrecioCompra < 0 OR @PrecioVenta < 0
       OR (@PrecioCompra > 0 AND @PrecioVenta < @PrecioCompra)
       OR ABS(@PrecioVenta * 4 - ROUND(@PrecioVenta * 4, 0)) > 0.0001
    BEGIN
        SET @Mensaje = 'El costo y el precio de venta no son válidos';
        RETURN;
    END;
    IF NOT EXISTS (SELECT 1 FROM dbo.PRODUCTO WHERE Codigo = @Codigo)
    BEGIN
        INSERT INTO dbo.PRODUCTO(Codigo, Nombre, Descripcion, Equivalencia, IdCategoria, PrecioCompra, PrecioVenta, Porcentaje, Estado,
            IdGrupoReposicion, CantidadMinima, CantidadMaxima, IdGrupoProveedor, ImagenRuta)
        VALUES(@Codigo, @Nombre, @Descripcion, @Equivalencia, @IdCategoria, @PrecioCompra, @PrecioVenta,
            CASE WHEN @PrecioCompra = 0 THEN @Porcentaje
                 ELSE CEILING(((@PrecioVenta - @PrecioCompra) / @PrecioCompra) * 10000) / 10000 END, @Estado,
            @IdGrupoReposicion, @CantidadMinima, @CantidadMaxima, @IdGrupoProveedor, @ImagenRuta);
        SET @Resultado = SCOPE_IDENTITY();
    END
    ELSE
        SET @Mensaje = 'Ya existe un producto con el mismo código';
END;
GO

IF OBJECT_ID('dbo.sp_ModificarProducto', 'P') IS NOT NULL DROP PROCEDURE dbo.sp_ModificarProducto;
GO
CREATE PROCEDURE dbo.sp_ModificarProducto
    @IdProducto int,
    @Codigo varchar(50),
    @Nombre varchar(500),
    @Descripcion varchar(500),
    @IdCategoria int,
    @Porcentaje decimal(9,4),
    @PrecioCompra decimal(10,2),
    @PrecioVenta decimal(10,2),
    @Estado bit,
    @Resultado bit OUTPUT,
    @Mensaje varchar(500) OUTPUT,
    @IdGrupoReposicion int = NULL,
    @CantidadMinima int = NULL,
    @CantidadMaxima int = NULL,
    @IdGrupoProveedor int = NULL,
    @ImagenRuta nvarchar(260) = NULL,
    @Equivalencia varchar(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @Resultado = 0;
    SET @Mensaje = '';
    IF @Porcentaje < 0
    BEGIN
        SET @Mensaje = 'El porcentaje no puede ser negativo';
        RETURN;
    END;
    SET @Porcentaje = ISNULL(@Porcentaje, 0);
    IF @Estado = 1 AND @PrecioCompra = 0 AND @PrecioVenta = 0
    BEGIN
        SET @Mensaje = 'Ingresa costo o precio de venta para calcular el otro valor.';
        RETURN;
    END;
    IF @Estado = 1 AND @PrecioCompra = 0 AND @PrecioVenta > 0 AND @Porcentaje = 0
    BEGIN
        SET @Mensaje = 'Ingresa un margen mayor que cero para calcular el costo.';
        RETURN;
    END;
    IF @PrecioCompra = 0 AND @PrecioVenta > 0 AND @Porcentaje > 0
        SET @PrecioCompra = ROUND(@PrecioVenta / (1 + @Porcentaje / 100.0), 2);
    IF @PrecioCompra > 0 AND @PrecioVenta = 0
        SET @PrecioVenta = CONVERT(decimal(10,2), CEILING(@PrecioCompra * (1 + @Porcentaje / 100.0) * 4.0) / 4.0);
    IF @PrecioCompra < 0 OR @PrecioVenta < 0
       OR (@PrecioCompra > 0 AND @PrecioVenta < @PrecioCompra)
       OR ABS(@PrecioVenta * 4 - ROUND(@PrecioVenta * 4, 0)) > 0.0001
    BEGIN
        SET @Mensaje = 'El costo y el precio de venta no son válidos';
        RETURN;
    END;
    IF EXISTS (SELECT 1 FROM dbo.PRODUCTO WHERE Codigo = @Codigo AND IdProducto <> @IdProducto)
    BEGIN
        SET @Mensaje = 'Ya existe un producto con el mismo código';
        RETURN;
    END;

    UPDATE dbo.PRODUCTO
    SET Codigo = @Codigo,
        Nombre = @Nombre,
        Descripcion = @Descripcion,
        Equivalencia = @Equivalencia,
        IdCategoria = @IdCategoria,
        PrecioCompra = @PrecioCompra,
        PrecioVenta = @PrecioVenta,
        IdGrupoReposicion = @IdGrupoReposicion,
        CantidadMinima = @CantidadMinima,
        CantidadMaxima = @CantidadMaxima,
        IdGrupoProveedor = @IdGrupoProveedor,
        ImagenRuta = @ImagenRuta,
        Porcentaje = CASE WHEN @PrecioCompra = 0 THEN @Porcentaje
            ELSE CEILING(((@PrecioVenta - @PrecioCompra) / @PrecioCompra) * 10000) / 10000 END,
        Estado = @Estado
    WHERE IdProducto = @IdProducto;
    SET @Resultado = CASE WHEN @@ROWCOUNT = 1 THEN 1 ELSE 0 END;
    IF @Resultado = 0 SET @Mensaje = 'No se encontró el producto para modificar';
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_BuscarProductoPorCodigo
    @Codigo varchar(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET @Codigo = LTRIM(RTRIM(@Codigo));
    IF @Codigo IS NULL OR @Codigo = '' RETURN;

    SELECT TOP (2) p.IdProducto, p.Codigo, p.Nombre, p.Descripcion, p.Equivalencia,
           c.IdCategoria, c.Descripcion AS DescripcionCategoria, p.Stock,
           p.PrecioCompra, p.PrecioVenta, p.Porcentaje, p.Estado,
           p.IdGrupoReposicion,
           COALESCE(p.CantidadMinima, gr.CantidadMinima) AS CantidadMinima,
           COALESCE(p.CantidadMaxima, gr.CantidadMaxima) AS CantidadMaxima,
           p.IdGrupoProveedor, ISNULL(gr.Nombre, '') AS GrupoReposicion,
           ISNULL(gp.Nombre, '') AS GrupoProveedores, p.ImagenRuta
    FROM dbo.PRODUCTO p
    INNER JOIN dbo.CATEGORIA c ON c.IdCategoria = p.IdCategoria
    LEFT JOIN dbo.GRUPO_REPOSICION gr ON gr.IdGrupoReposicion = p.IdGrupoReposicion
    LEFT JOIN dbo.GRUPO_PROVEEDOR gp ON gp.IdGrupoProveedor = p.IdGrupoProveedor
    WHERE p.Codigo = @Codigo AND p.Estado = 1
    ORDER BY p.IdProducto;
END;
GO

IF OBJECT_ID('dbo.usp_RegistrarVenta', 'P') IS NOT NULL DROP PROCEDURE dbo.usp_RegistrarVenta;
GO
CREATE PROCEDURE dbo.usp_RegistrarVenta
    @IdUsuario int,
    @TipoDocumento varchar(500),
    @NumeroDocumento varchar(500) OUTPUT,
    @DocumentoCliente varchar(500),
    @NombreCliente varchar(500),
    @MontoPago decimal(18,2),
    @MontoCambio decimal(18,2),
    @MontoTotal decimal(18,2),
    @DetalleVenta dbo.EDetalle_Venta READONLY,
    @Resultado bit OUTPUT,
    @Mensaje varchar(500) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        DECLARE @idventa int = 0;
        SET @Resultado = 1;
        SET @Mensaje = '';
        BEGIN TRANSACTION registro;

        DECLARE @SiguienteVenta bigint;
        SELECT @SiguienteVenta = ISNULL(MAX(TRY_CONVERT(bigint, NumeroDocumento)), 0) + 1
        FROM dbo.VENTA WITH (TABLOCKX, HOLDLOCK);
        SET @NumeroDocumento = CASE WHEN @SiguienteVenta < 100000
            THEN RIGHT('00000' + CONVERT(varchar(20), @SiguienteVenta), 5)
            ELSE CONVERT(varchar(20), @SiguienteVenta) END;

        IF NOT EXISTS (SELECT 1 FROM @DetalleVenta)
            THROW 50011, 'La venta debe incluir al menos un producto', 1;
        IF EXISTS (SELECT 1 FROM @DetalleVenta WHERE IdProducto IS NULL OR Cantidad IS NULL OR Cantidad <= 0 OR PrecioVenta IS NULL OR SubTotal IS NULL OR PrecioVenta < 0 OR SubTotal < 0 OR ABS(SubTotal - ROUND(PrecioVenta * Cantidad, 2)) > 0.01)
            THROW 50012, 'El detalle de venta contiene cantidades o precios inválidos', 1;
        IF EXISTS (SELECT IdProducto FROM @DetalleVenta GROUP BY IdProducto HAVING COUNT(*) > 1)
            THROW 50013, 'No se puede repetir un producto en el detalle de venta', 1;
        IF ABS(@MontoTotal - (SELECT SUM(SubTotal) FROM @DetalleVenta)) > 0.01 OR @MontoPago < @MontoTotal OR ABS(@MontoCambio - (@MontoPago - @MontoTotal)) > 0.01
            THROW 50014, 'Los montos de la venta no coinciden con el detalle o el pago', 1;

        IF EXISTS
        (
            SELECT 1
            FROM @DetalleVenta dv
            LEFT JOIN dbo.PRODUCTO p WITH (UPDLOCK, HOLDLOCK) ON p.IdProducto = dv.IdProducto
            WHERE p.IdProducto IS NULL
               OR (ISNULL(p.Estado, 0) = 0 AND NOT (ISNULL(p.Codigo, '') LIKE 'T%' AND ISNULL(p.Descripcion, '') = 'ARTICULO TEMPORAL DE VENTA'))
        )
            THROW 50017, 'Uno o más productos ya no existen o están inactivos. Verifica el producto antes de registrar la venta.', 1;

        DECLARE @ProductosSolicitados int = (SELECT COUNT(DISTINCT IdProducto) FROM @DetalleVenta);
        DECLARE @ProductosActualizados int;
        UPDATE p
        SET p.Stock = p.Stock - dv.Cantidad
        FROM dbo.PRODUCTO p
        INNER JOIN @DetalleVenta dv ON dv.IdProducto = p.IdProducto
        WHERE (p.Estado = 1 OR (ISNULL(p.Codigo, '') LIKE 'T%' AND ISNULL(p.Descripcion, '') = 'ARTICULO TEMPORAL DE VENTA'));
        SET @ProductosActualizados = @@ROWCOUNT;
        IF @ProductosActualizados <> @ProductosSolicitados
            THROW 50015, 'Uno o más productos ya no existen', 1;

        INSERT INTO dbo.VENTA(IdUsuario, TipoDocumento, NumeroDocumento, DocumentoCliente, NombreCliente, MontoPago, MontoCambio, MontoTotal)
        VALUES(@IdUsuario, @TipoDocumento, @NumeroDocumento, @DocumentoCliente, @NombreCliente, @MontoPago, @MontoCambio, @MontoTotal);
        SET @idventa = SCOPE_IDENTITY();

        INSERT INTO dbo.DETALLE_VENTA(IdVenta, IdProducto, PrecioCompra, PrecioVenta, Porcentaje, Cantidad, SubTotal)
        SELECT @idventa, dv.IdProducto, p.PrecioCompra, dv.PrecioVenta, p.Porcentaje, dv.Cantidad, dv.SubTotal
        FROM @DetalleVenta dv
        INNER JOIN dbo.PRODUCTO p ON p.IdProducto = dv.IdProducto;

        COMMIT TRANSACTION registro;
    END TRY
    BEGIN CATCH
        SET @Resultado = 0;
        SET @Mensaje = ERROR_MESSAGE();
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION registro;
    END CATCH
END;
GO

/* El procedimiento depende del tipo de tabla, por eso se reemplazan en este orden. */
IF OBJECT_ID('dbo.sp_RegistrarCompra', 'P') IS NOT NULL
    DROP PROCEDURE dbo.sp_RegistrarCompra;
GO

IF TYPE_ID('dbo.EDetalle_Compra') IS NOT NULL
    DROP TYPE dbo.EDetalle_Compra;
GO

CREATE TYPE dbo.EDetalle_Compra AS TABLE
(
    IdProducto int NULL,
    PrecioCompra decimal(18,2) NULL,
    PrecioVenta decimal(18,2) NULL,
    Porcentaje decimal(9,4) NULL, -- margen mínimo solicitado por el usuario
    Cantidad int NULL,
    MontoTotal decimal(18,2) NULL
);
GO

CREATE PROCEDURE dbo.sp_RegistrarCompra
    @IdUsuario int,
    @IdProveedor int,
    @TipoDocumento varchar(500),
    @NumeroDocumento varchar(500) OUTPUT,
    @MontoTotal decimal(18,2),
    @MontoNoInventariable decimal(18,2),
    @DetalleCompra dbo.EDetalle_Compra READONLY,
    @Resultado bit OUTPUT,
    @Mensaje varchar(500) OUTPUT,
    @NumeroFacturaProveedor varchar(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        DECLARE @idcompra int = 0;
        SET @Resultado = 1;
        SET @Mensaje = '';

        BEGIN TRANSACTION registro;

        DECLARE @SiguienteCompra bigint;
        SELECT @SiguienteCompra = ISNULL(MAX(TRY_CONVERT(bigint, NumeroDocumento)), 0) + 1
        FROM dbo.COMPRA WITH (TABLOCKX, HOLDLOCK);
        SET @NumeroDocumento = CASE WHEN @SiguienteCompra < 100000
            THEN RIGHT('00000' + CONVERT(varchar(20), @SiguienteCompra), 5)
            ELSE CONVERT(varchar(20), @SiguienteCompra) END;

        IF NOT EXISTS (SELECT 1 FROM @DetalleCompra)
            THROW 50001, 'La compra debe incluir al menos un producto', 1;

        IF EXISTS
        (
            SELECT 1 FROM @DetalleCompra
            WHERE IdProducto IS NULL OR Cantidad IS NULL OR Cantidad <= 0
               OR PrecioCompra IS NULL OR PrecioVenta IS NULL OR Porcentaje IS NULL
               OR MontoTotal IS NULL OR PrecioCompra < 0 OR PrecioVenta < 0
               OR Porcentaje < 0 OR MontoTotal < 0
               OR ABS(MontoTotal - ROUND(PrecioCompra * Cantidad, 2)) > 0.01
               OR ABS(PrecioVenta * 4 - ROUND(PrecioVenta * 4, 0)) > 0.0001
               OR (PrecioCompra > 0 AND ABS(Porcentaje - ((PrecioVenta - PrecioCompra) / PrecioCompra)) > 0.0001)
        )
            THROW 50002, 'El detalle de compra contiene precios, porcentajes o cantidades inválidos', 1;

        IF EXISTS (SELECT IdProducto FROM @DetalleCompra GROUP BY IdProducto HAVING COUNT(*) > 1)
            THROW 50003, 'No se puede repetir un producto en el detalle de compra', 1;

        IF @MontoNoInventariable IS NULL OR @MontoNoInventariable < 0
            THROW 50004, 'El importe no inventariable no es válido', 1;

        IF NOT EXISTS
        (
            SELECT 1 FROM dbo.PROVEEDOR WITH (UPDLOCK, HOLDLOCK)
            WHERE IdProveedor = @IdProveedor AND Estado = 1
        )
            THROW 50006, 'Selecciona un proveedor activo para registrar la compra', 1;

        IF EXISTS
        (
            SELECT 1
            FROM @DetalleCompra dc
            LEFT JOIN dbo.PRODUCTO p WITH (UPDLOCK, HOLDLOCK) ON p.IdProducto = dc.IdProducto
            WHERE p.IdProducto IS NULL OR p.Estado = 0
        )
            THROW 50007, 'La compra contiene un producto que ya no existe o está inactivo. Reactívalo antes de registrar.', 1;

        IF ABS(@MontoTotal - (SELECT SUM(MontoTotal) FROM @DetalleCompra) - @MontoNoInventariable) > 1.00
            THROW 50004, 'El total de la factura no coincide con los productos y el importe no inventariable', 1;

        INSERT INTO dbo.COMPRA(IdUsuario, IdProveedor, TipoDocumento, NumeroDocumento, MontoTotal,
            MontoNoInventariable, NumeroFacturaProveedor)
        VALUES(@IdUsuario, @IdProveedor, @TipoDocumento, @NumeroDocumento, @MontoTotal,
            @MontoNoInventariable, NULLIF(LTRIM(RTRIM(@NumeroFacturaProveedor)), ''));
        SET @idcompra = SCOPE_IDENTITY();

        INSERT INTO dbo.DETALLE_COMPRA(IdCompra, IdProducto, PrecioCompra, PrecioVenta, Porcentaje, Cantidad, MontoTotal)
        SELECT @idcompra, IdProducto, PrecioCompra, PrecioVenta,
               CASE WHEN PrecioCompra = 0 THEN 0
                    ELSE CEILING(((PrecioVenta - PrecioCompra) / PrecioCompra) * 10000) / 10000 END,
               Cantidad, MontoTotal
        FROM @DetalleCompra;

        UPDATE p
        SET p.Stock = p.Stock + dc.Cantidad,
            p.PrecioCompra = dc.PrecioCompra,
            p.PrecioVenta = dc.PrecioVenta,
            p.Porcentaje = CASE WHEN dc.PrecioCompra = 0 THEN 0
                ELSE CEILING(((dc.PrecioVenta - dc.PrecioCompra) / dc.PrecioCompra) * 10000) / 10000 END
        FROM dbo.PRODUCTO p
        INNER JOIN @DetalleCompra dc ON dc.IdProducto = p.IdProducto
        WHERE p.Estado = 1;

        IF @@ROWCOUNT <> (SELECT COUNT(*) FROM @DetalleCompra)
            THROW 50005, 'Uno o más productos de la compra ya no existen', 1;

        COMMIT TRANSACTION registro;
    END TRY
    BEGIN CATCH
        SET @Resultado = 0;
        SET @Mensaje = ERROR_MESSAGE();
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION registro;
    END CATCH
END;
GO

IF OBJECT_ID('dbo.sp_ReporteCompras', 'P') IS NOT NULL DROP PROCEDURE dbo.sp_ReporteCompras;
GO
CREATE PROCEDURE dbo.sp_ReporteCompras
    @fechainicio varchar(10),
    @fechafin varchar(10),
    @idproveedor int
AS
BEGIN
    SET DATEFORMAT dmy;
    SELECT CONVERT(char(10), c.FechaRegistro, 103) AS FechaRegistro,
           c.TipoDocumento, c.NumeroDocumento, c.MontoTotal,
           u.NombreCompleto AS UsuarioRegistro,
           pr.Documento AS DocumentoProveedor, pr.RazonSocial,
           p.Codigo AS CodigoProducto, p.Nombre AS NombreProducto,
           ca.Descripcion AS Categoria, dc.PrecioCompra, dc.PrecioVenta,
           dc.Porcentaje, dc.Cantidad, dc.MontoTotal AS SubTotal
    FROM dbo.COMPRA c
    INNER JOIN dbo.USUARIO u ON u.IdUsuario = c.IdUsuario
    INNER JOIN dbo.PROVEEDOR pr ON pr.IdProveedor = c.IdProveedor
    INNER JOIN dbo.DETALLE_COMPRA dc ON dc.IdCompra = c.IdCompra
    INNER JOIN dbo.PRODUCTO p ON p.IdProducto = dc.IdProducto
    INNER JOIN dbo.CATEGORIA ca ON ca.IdCategoria = p.IdCategoria
    WHERE c.Anulada = 0
      AND CONVERT(date, c.FechaRegistro) BETWEEN @fechainicio AND @fechafin
      AND pr.IdProveedor = IIF(@idproveedor = 0, pr.IdProveedor, @idproveedor);
END;
GO

IF OBJECT_ID('dbo.sp_ReporteVentas', 'P') IS NOT NULL DROP PROCEDURE dbo.sp_ReporteVentas;
GO
CREATE PROCEDURE dbo.sp_ReporteVentas
    @fechainicio varchar(10),
    @fechafin varchar(10)
AS
BEGIN
    SET DATEFORMAT dmy;
    SELECT CONVERT(char(10), v.FechaRegistro, 103) AS FechaRegistro,
           v.TipoDocumento, v.NumeroDocumento, v.MontoTotal,
           u.NombreCompleto AS UsuarioRegistro,
           v.DocumentoCliente, v.NombreCliente,
           p.Codigo AS CodigoProducto, p.Nombre AS NombreProducto,
           ca.Descripcion AS Categoria, dv.PrecioVenta, dv.PrecioCompra,
           dv.Porcentaje, dv.Cantidad, dv.SubTotal,
           ROUND((dv.PrecioVenta - dv.PrecioCompra) * dv.Cantidad, 2) AS GananciaBruta
    FROM dbo.VENTA v
    INNER JOIN dbo.USUARIO u ON u.IdUsuario = v.IdUsuario
    INNER JOIN dbo.DETALLE_VENTA dv ON dv.IdVenta = v.IdVenta
    INNER JOIN dbo.PRODUCTO p ON p.IdProducto = dv.IdProducto
    INNER JOIN dbo.CATEGORIA ca ON ca.IdCategoria = p.IdCategoria
    WHERE CONVERT(date, v.FechaRegistro) BETWEEN @fechainicio AND @fechafin;
END;
GO

-- Lista preliminar para cotizar. CantidadFaltante y CantidadMaxima son
-- referencias; el usuario decide cuánto pedir y no se crea ninguna compra.
IF OBJECT_ID('dbo.sp_ReporteReposicionPorProveedor', 'P') IS NOT NULL
    DROP PROCEDURE dbo.sp_ReporteReposicionPorProveedor;
GO
CREATE PROCEDURE dbo.sp_ReporteReposicionPorProveedor
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH StockGrupo AS
    (
        SELECT gr.IdGrupoReposicion, gr.Nombre AS GrupoReposicion,
               gr.CantidadMinima, gr.CantidadMaxima,
               SUM(p.Stock) AS StockActual
        FROM dbo.GRUPO_REPOSICION gr
        INNER JOIN dbo.PRODUCTO p ON p.IdGrupoReposicion = gr.IdGrupoReposicion
        WHERE gr.Activo = 1 AND p.Estado = 1
        GROUP BY gr.IdGrupoReposicion, gr.Nombre, gr.CantidadMinima, gr.CantidadMaxima
    ),
    ProductosPendientes AS
    (
        SELECT p.IdProducto, p.Codigo, p.Equivalencia, p.Nombre,
               sg.IdGrupoReposicion, sg.GrupoReposicion,
               sg.StockActual, sg.CantidadMinima, sg.CantidadMaxima,
               sg.CantidadMinima - sg.StockActual AS CantidadFaltante,
               p.IdGrupoProveedor
        FROM StockGrupo sg
        INNER JOIN dbo.PRODUCTO p ON p.IdGrupoReposicion = sg.IdGrupoReposicion
        WHERE sg.StockActual < sg.CantidadMinima AND p.Estado = 1

        UNION ALL

        SELECT p.IdProducto, p.Codigo, p.Equivalencia, p.Nombre,
               CAST(NULL AS int), CAST(NULL AS varchar(100)),
               p.Stock, p.CantidadMinima, p.CantidadMaxima,
               p.CantidadMinima - p.Stock, p.IdGrupoProveedor
        FROM dbo.PRODUCTO p
        WHERE p.Estado = 1 AND p.IdGrupoReposicion IS NULL
          AND p.CantidadMinima IS NOT NULL AND p.CantidadMaxima IS NOT NULL
          AND p.Stock < p.CantidadMinima
    )
    SELECT pp.IdGrupoReposicion, pp.GrupoReposicion,
           gp.IdGrupoProveedor, gp.Nombre AS GrupoProveedores,
           pr.IdProveedor, pr.RazonSocial AS Proveedor,
           pp.IdProducto, pp.Codigo, pp.Equivalencia, pp.Nombre AS Producto,
           pp.StockActual, pp.CantidadMinima, pp.CantidadMaxima,
           pp.CantidadFaltante AS FaltanteReferencia,
           ultimo.PrecioCompra AS UltimoPrecioConEsteProveedor,
           ultimo.FechaCompra AS FechaUltimaCompraConEsteProveedor,
           historico.PrecioCompra AS UltimoPrecioHistorico,
           historico.RazonSocial AS UltimoProveedorHistorico,
           historico.FechaCompra AS FechaUltimoPrecioHistorico
    FROM ProductosPendientes pp
    INNER JOIN dbo.GRUPO_PROVEEDOR gp ON gp.IdGrupoProveedor = pp.IdGrupoProveedor AND gp.Activo = 1
    INNER JOIN dbo.GRUPO_PROVEEDOR_DETALLE gpd ON gpd.IdGrupoProveedor = gp.IdGrupoProveedor
    INNER JOIN dbo.PROVEEDOR pr ON pr.IdProveedor = gpd.IdProveedor AND pr.Estado = 1
    OUTER APPLY
    (
        SELECT TOP (1) dc.PrecioCompra, c.FechaRegistro AS FechaCompra
        FROM dbo.DETALLE_COMPRA dc
        INNER JOIN dbo.COMPRA c ON c.IdCompra = dc.IdCompra
        WHERE dc.IdProducto = pp.IdProducto AND c.IdProveedor = pr.IdProveedor AND c.Anulada=0
        ORDER BY c.FechaRegistro DESC, dc.IdDetalleCompra DESC
    ) ultimo
    OUTER APPLY
    (
        SELECT TOP (1) dc.PrecioCompra, prh.RazonSocial, c.FechaRegistro AS FechaCompra
        FROM dbo.DETALLE_COMPRA dc
        INNER JOIN dbo.COMPRA c ON c.IdCompra = dc.IdCompra
        INNER JOIN dbo.PROVEEDOR prh ON prh.IdProveedor = c.IdProveedor
        WHERE dc.IdProducto = pp.IdProducto AND c.Anulada=0
        ORDER BY c.FechaRegistro DESC, dc.IdDetalleCompra DESC
    ) historico
    ORDER BY gp.Nombre, pr.RazonSocial, pp.GrupoReposicion, pp.Nombre;
END;
GO

-- =============================================
-- LOGIN DE APLICACIÓN PARA CONEXIÓN EN RED
-- =============================================
-- Ejecuta este archivo conectado al servidor con una cuenta administradora.
-- Este login solo tendrá permisos de trabajo dentro de DBSISTEMA_VENTA;
-- no es administrador del servidor.
USE master;
GO

IF SUSER_ID(N'ventas_app2') IS NULL
BEGIN
    CREATE LOGIN [ventas_app2]
    WITH PASSWORD = N'Temporal#Ventas2026!',
         DEFAULT_DATABASE = [DBSISTEMA_VENTA],
         CHECK_POLICY = ON,
         CHECK_EXPIRATION = OFF;
END
ELSE
BEGIN
    ALTER LOGIN [ventas_app2]
    WITH PASSWORD = N'Temporal#Ventas2026!',
         DEFAULT_DATABASE = [DBSISTEMA_VENTA],
         CHECK_POLICY = ON,
         CHECK_EXPIRATION = OFF;
    ALTER LOGIN [ventas_app2] ENABLE;
END;
GO

USE [DBSISTEMA_VENTA];
GO

IF USER_ID(N'ventas_app2') IS NULL
    CREATE USER [ventas_app2] FOR LOGIN [ventas_app2];
ELSE
    ALTER USER [ventas_app2] WITH LOGIN = [ventas_app2];
GO

GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA::[dbo] TO [ventas_app2];
GRANT EXECUTE ON SCHEMA::[dbo] TO [ventas_app2];
GO


-- Devoluciones/anulaciones Forms incluidas también en instalación limpia.
/* Ejecutar una sola vez en DBSISTEMA_VENTA antes de usar Devoluciones en Forms.
   Registra devoluciones/anulaciones, audita el usuario y repone stock en una transacción.
   El reembolso queda como referencia para el cierre manual; no modifica Finanzas web. */
USE DBSISTEMA_VENTA;
GO

IF OBJECT_ID(N'dbo.DEVOLUCION_VENTA', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.DEVOLUCION_VENTA
    (
        IdDevolucion int IDENTITY(1,1) NOT NULL CONSTRAINT PK_DEVOLUCION_VENTA PRIMARY KEY,
        IdVenta int NOT NULL CONSTRAINT FK_DEVOLUCION_VENTA_VENTA REFERENCES dbo.VENTA(IdVenta),
        IdUsuario int NOT NULL CONSTRAINT FK_DEVOLUCION_VENTA_USUARIO REFERENCES dbo.USUARIO(IdUsuario),
        Tipo varchar(15) NOT NULL,
        Motivo varchar(250) NOT NULL,
        MontoDevuelto decimal(18,2) NOT NULL,
        FechaRegistro datetime2(0) NOT NULL CONSTRAINT DF_DEVOLUCION_VENTA_Fecha DEFAULT(SYSDATETIME()),
        CONSTRAINT CK_DEVOLUCION_VENTA_Tipo CHECK(Tipo IN ('PARCIAL','ANULACION')),
        CONSTRAINT CK_DEVOLUCION_VENTA_Monto CHECK(MontoDevuelto >= 0),
        CONSTRAINT CK_DEVOLUCION_VENTA_Motivo CHECK(LEN(LTRIM(RTRIM(Motivo))) > 0)
    );
    CREATE INDEX IX_DEVOLUCION_VENTA_VentaFecha ON dbo.DEVOLUCION_VENTA(IdVenta, FechaRegistro);
END;
GO

IF OBJECT_ID(N'dbo.DETALLE_DEVOLUCION_VENTA', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.DETALLE_DEVOLUCION_VENTA
    (
        IdDetalleDevolucion int IDENTITY(1,1) NOT NULL CONSTRAINT PK_DETALLE_DEVOLUCION_VENTA PRIMARY KEY,
        IdDevolucion int NOT NULL CONSTRAINT FK_DETALLE_DEVOLUCION_CABECERA REFERENCES dbo.DEVOLUCION_VENTA(IdDevolucion),
        IdDetalleVenta int NOT NULL CONSTRAINT FK_DETALLE_DEVOLUCION_VENTA REFERENCES dbo.DETALLE_VENTA(IdDetalleVenta),
        Cantidad int NOT NULL,
        PrecioVenta decimal(18,2) NOT NULL,
        SubTotal decimal(18,2) NOT NULL,
        CONSTRAINT CK_DETALLE_DEVOLUCION_CANTIDAD CHECK(Cantidad > 0),
        CONSTRAINT CK_DETALLE_DEVOLUCION_PRECIOS CHECK(PrecioVenta >= 0 AND SubTotal >= 0)
    );
    CREATE INDEX IX_DETALLE_DEVOLUCION_VENTA_Detalle ON dbo.DETALLE_DEVOLUCION_VENTA(IdDetalleVenta);
END;
GO

IF TYPE_ID(N'dbo.EDetalle_DevolucionVenta') IS NULL
    EXEC(N'CREATE TYPE dbo.EDetalle_DevolucionVenta AS TABLE
    (
        IdDetalleVenta int NOT NULL PRIMARY KEY,
        Cantidad int NOT NULL
    );');
GO

GRANT EXECUTE, REFERENCES ON TYPE::dbo.EDetalle_DevolucionVenta TO [ventas_app2];
GO

CREATE OR ALTER PROCEDURE dbo.usp_RegistrarDevolucionVenta
    @IdVenta int,
    @IdUsuario int,
    @Tipo varchar(15),
    @Motivo varchar(250),
    @MontoReembolsado decimal(18,2),
    @Detalle dbo.EDetalle_DevolucionVenta READONLY,
    @Resultado bit OUTPUT,
    @Mensaje varchar(500) OUTPUT,
    @MontoDevuelto decimal(18,2) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Resultado = 0;
    SET @Mensaje = '';
    SET @MontoDevuelto = 0;
    DECLARE @ValorProductos decimal(18,2)=0;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF @Tipo NOT IN ('PARCIAL','ANULACION')
            THROW 50101, 'Tipo de devolución no válido.', 1;
        IF NULLIF(LTRIM(RTRIM(@Motivo)), '') IS NULL
            THROW 50102, 'Escribe el motivo de la devolución o anulación.', 1;
        IF NOT EXISTS (SELECT 1 FROM @Detalle)
            THROW 50103, 'Selecciona al menos un producto y una cantidad.', 1;
        IF EXISTS (SELECT 1 FROM @Detalle WHERE Cantidad <= 0)
            THROW 50104, 'Las cantidades devueltas deben ser mayores que cero.', 1;

        IF NOT EXISTS
        (
            SELECT 1 FROM dbo.VENTA WITH (UPDLOCK, HOLDLOCK)
            WHERE IdVenta=@IdVenta
        )
            THROW 50105, 'No se encontró la venta seleccionada.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO WHERE IdUsuario=@IdUsuario AND Estado=1)
            THROW 50106, 'El usuario que registra la devolución no está activo.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM @Detalle d
            LEFT JOIN dbo.DETALLE_VENTA dv WITH (UPDLOCK, HOLDLOCK)
                ON dv.IdDetalleVenta=d.IdDetalleVenta AND dv.IdVenta=@IdVenta
            OUTER APPLY
            (
                SELECT SUM(dd.Cantidad) AS CantidadDevuelta
                FROM dbo.DETALLE_DEVOLUCION_VENTA dd WITH (UPDLOCK, HOLDLOCK)
                WHERE dd.IdDetalleVenta=d.IdDetalleVenta
            ) prev
            WHERE dv.IdDetalleVenta IS NULL
               OR d.Cantidad > dv.Cantidad-ISNULL(prev.CantidadDevuelta,0)
        )
            THROW 50107, 'La cantidad supera lo que aún queda disponible para devolver en esta venta.', 1;

        IF @Tipo='ANULACION' AND EXISTS
        (
            SELECT 1
            FROM dbo.DETALLE_VENTA dv WITH (UPDLOCK, HOLDLOCK)
            OUTER APPLY
            (
                SELECT SUM(dd.Cantidad) AS CantidadDevuelta
                FROM dbo.DETALLE_DEVOLUCION_VENTA dd WITH (UPDLOCK, HOLDLOCK)
                WHERE dd.IdDetalleVenta=dv.IdDetalleVenta
            ) prev
            LEFT JOIN @Detalle d ON d.IdDetalleVenta=dv.IdDetalleVenta
            WHERE dv.IdVenta=@IdVenta
              AND ISNULL(d.Cantidad,0) <> dv.Cantidad-ISNULL(prev.CantidadDevuelta,0)
        )
            THROW 50108, 'Para anular la factura, incluye la cantidad pendiente de todos sus productos.', 1;

        SELECT @ValorProductos=CONVERT(decimal(18,2),SUM(CONVERT(decimal(18,2),d.Cantidad)*dv.PrecioVenta))
        FROM @Detalle d
        INNER JOIN dbo.DETALLE_VENTA dv ON dv.IdDetalleVenta=d.IdDetalleVenta AND dv.IdVenta=@IdVenta;

        IF @MontoReembolsado IS NULL OR @MontoReembolsado<0 OR @MontoReembolsado>@ValorProductos
            THROW 50109, 'El reembolso debe estar entre cero y el valor de los productos devueltos.', 1;
        SET @MontoDevuelto=@MontoReembolsado;

        INSERT dbo.DEVOLUCION_VENTA(IdVenta,IdUsuario,Tipo,Motivo,MontoDevuelto)
        VALUES(@IdVenta,@IdUsuario,@Tipo,LEFT(LTRIM(RTRIM(@Motivo)),250),@MontoDevuelto);

        DECLARE @IdDevolucion int=CONVERT(int,SCOPE_IDENTITY());
        INSERT dbo.DETALLE_DEVOLUCION_VENTA(IdDevolucion,IdDetalleVenta,Cantidad,PrecioVenta,SubTotal)
        SELECT @IdDevolucion,d.IdDetalleVenta,d.Cantidad,dv.PrecioVenta,
               CONVERT(decimal(18,2),d.Cantidad*dv.PrecioVenta)
        FROM @Detalle d
        INNER JOIN dbo.DETALLE_VENTA dv ON dv.IdDetalleVenta=d.IdDetalleVenta AND dv.IdVenta=@IdVenta;

        /* Los artículos F2 son renglones de venta sin inventario real. */
        UPDATE p
        SET p.Stock=p.Stock+d.Cantidad
        FROM dbo.PRODUCTO p
        INNER JOIN dbo.DETALLE_VENTA dv ON dv.IdProducto=p.IdProducto
        INNER JOIN @Detalle d ON d.IdDetalleVenta=dv.IdDetalleVenta
        WHERE dv.IdVenta=@IdVenta
          AND NOT (ISNULL(p.Codigo,'') LIKE 'T%' AND UPPER(ISNULL(p.Descripcion,''))='ARTICULO TEMPORAL DE VENTA');

        SET @Resultado=1;
        SET @Mensaje='Devolución registrada; revisa el monto para el cierre manual.';
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        SET @Resultado=0;
        SET @Mensaje=ERROR_MESSAGE();
        SET @MontoDevuelto=0;
    END CATCH
END;
GO

GRANT EXECUTE ON OBJECT::dbo.usp_RegistrarDevolucionVenta TO [ventas_app2];
GO

/* Corrección auditada de compras guardadas. */
CREATE TYPE dbo.ECompra_Correccion AS TABLE
(
    IdDetalleCompra int NOT NULL,
    IdProductoActual int NOT NULL,
    IdProductoNuevo int NOT NULL,
    CantidadActual int NOT NULL,
    CantidadNueva int NOT NULL,
    PrecioCompraActual decimal(18,2) NOT NULL,
    PrecioCompraNuevo decimal(18,2) NOT NULL
);
GO

CREATE TABLE dbo.COMPRA_CORRECCION
(
    IdCorreccion int IDENTITY(1,1) PRIMARY KEY,
    IdCompra int NOT NULL REFERENCES dbo.COMPRA(IdCompra),
    IdUsuario int NOT NULL REFERENCES dbo.USUARIO(IdUsuario),
    Tipo varchar(12) NOT NULL,
    Motivo varchar(500) NOT NULL,
    IdProveedorAnterior int NULL,
    IdProveedorNuevo int NULL,
    NumeroFacturaAnterior varchar(100) NULL,
    NumeroFacturaNuevo varchar(100) NULL,
    MontoTotalAnterior decimal(18,2) NOT NULL,
    MontoTotalNuevo decimal(18,2) NOT NULL,
    FechaRegistro datetime NOT NULL CONSTRAINT DF_COMPRA_CORRECCION_Fecha DEFAULT (GETDATE())
);
GO

CREATE TABLE dbo.COMPRA_CORRECCION_DETALLE
(
    IdAuditoriaDetalle int IDENTITY(1,1) PRIMARY KEY,
    IdCorreccion int NOT NULL REFERENCES dbo.COMPRA_CORRECCION(IdCorreccion),
    IdDetalleCompra int NOT NULL,
    IdProductoAnterior int NOT NULL,
    IdProductoNuevo int NOT NULL,
    CantidadAnterior int NOT NULL,
    CantidadNueva int NOT NULL,
    PrecioCompraAnterior decimal(18,2) NOT NULL,
    PrecioCompraNuevo decimal(18,2) NOT NULL,
    MontoAnterior decimal(18,2) NOT NULL,
    MontoNuevo decimal(18,2) NOT NULL
);
GO

CREATE OR ALTER PROCEDURE dbo.sp_CorregirCompra
    @IdCompra int,
    @IdUsuario int,
    @IdProveedorNuevo int,
    @NumeroFacturaProveedorNuevo varchar(100),
    @Motivo varchar(500),
    @Detalle dbo.ECompra_Correccion READONLY,
    @Resultado bit OUTPUT,
    @Mensaje varchar(500) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Resultado=0;
    SET @Mensaje='';
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @ProveedorAnterior int, @FacturaAnterior varchar(100),
                @MontoTotal decimal(18,2), @NoInventariable decimal(18,2), @IdCorreccion int;

        IF NULLIF(LTRIM(RTRIM(@Motivo)),'') IS NULL
            THROW 50201, 'Escribe el motivo de la corrección.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO WHERE IdUsuario=@IdUsuario AND Estado=1)
            THROW 50202, 'El usuario que corrige la compra no está activo.', 1;
        SELECT @ProveedorAnterior=c.IdProveedor,@FacturaAnterior=c.NumeroFacturaProveedor,
               @MontoTotal=c.MontoTotal,@NoInventariable=c.MontoNoInventariable
        FROM dbo.COMPRA c WITH (UPDLOCK,HOLDLOCK) WHERE c.IdCompra=@IdCompra AND c.Anulada=0;
        IF @ProveedorAnterior IS NULL THROW 50203, 'No se encontró una compra activa para corregir.', 1;
        IF @IdProveedorNuevo<>@ProveedorAnterior AND NOT EXISTS
            (SELECT 1 FROM dbo.PROVEEDOR WHERE IdProveedor=@IdProveedorNuevo AND Estado=1)
            THROW 50204, 'Selecciona un proveedor activo.', 1;
        IF @IdProveedorNuevo<>@ProveedorAnterior AND EXISTS
            (SELECT 1 FROM dbo.FIN_MOVIMIENTO WHERE IdCompra=@IdCompra AND Tipo='Proveedor')
            THROW 50205, 'No se puede cambiar el proveedor porque ya hay pagos relacionados con esta compra.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.DETALLE_COMPRA WHERE IdCompra=@IdCompra)
            THROW 50206, 'La compra no tiene renglones para corregir.', 1;
        IF (SELECT COUNT(*) FROM @Detalle)<>(SELECT COUNT(*) FROM dbo.DETALLE_COMPRA WHERE IdCompra=@IdCompra)
            THROW 50207, 'Conserva todos los renglones de la compra.', 1;
        IF EXISTS (SELECT IdDetalleCompra FROM @Detalle GROUP BY IdDetalleCompra HAVING COUNT(*)>1)
            THROW 50208, 'Hay renglones duplicados en la corrección.', 1;
        IF EXISTS
        (
            SELECT 1 FROM dbo.DETALLE_COMPRA a WITH (UPDLOCK,HOLDLOCK)
            LEFT JOIN @Detalle d ON d.IdDetalleCompra=a.IdDetalleCompra
            WHERE a.IdCompra=@IdCompra AND
                (d.IdDetalleCompra IS NULL OR d.IdProductoActual<>a.IdProducto
                 OR d.CantidadActual<>a.Cantidad OR d.PrecioCompraActual<>a.PrecioCompra)
        ) THROW 50209, 'La compra cambió desde que la abriste. Búscala de nuevo y revisa los valores actuales.', 1;
        IF EXISTS
        (
            SELECT 1 FROM @Detalle d
            LEFT JOIN dbo.DETALLE_COMPRA a ON a.IdDetalleCompra=d.IdDetalleCompra AND a.IdCompra=@IdCompra
            LEFT JOIN dbo.PRODUCTO p ON p.IdProducto=d.IdProductoNuevo
            WHERE a.IdDetalleCompra IS NULL OR d.CantidadNueva<=0 OR d.PrecioCompraNuevo<0
                OR p.IdProducto IS NULL OR (d.IdProductoNuevo<>d.IdProductoActual AND p.Estado=0)
        ) THROW 50210, 'Revisa que los productos, cantidades y costos nuevos sean válidos.', 1;
        IF EXISTS (SELECT IdProductoNuevo FROM @Detalle GROUP BY IdProductoNuevo HAVING COUNT(*)>1)
            THROW 50211, 'No se puede repetir un producto en la misma compra.', 1;
        IF ABS(@MontoTotal-
            (SELECT SUM(CONVERT(decimal(18,2),ROUND(PrecioCompraNuevo*CantidadNueva,2))) FROM @Detalle)
            -@NoInventariable)>1.00
            THROW 50212, 'El total corregido difiere más de Q1.00 del total de factura.', 1;

        INSERT dbo.COMPRA_CORRECCION(IdCompra,IdUsuario,Tipo,Motivo,IdProveedorAnterior,IdProveedorNuevo,
            NumeroFacturaAnterior,NumeroFacturaNuevo,MontoTotalAnterior,MontoTotalNuevo)
        VALUES(@IdCompra,@IdUsuario,'CORRECCION',LEFT(LTRIM(RTRIM(@Motivo)),500),@ProveedorAnterior,@IdProveedorNuevo,
            @FacturaAnterior,NULLIF(LTRIM(RTRIM(@NumeroFacturaProveedorNuevo)),''),@MontoTotal,@MontoTotal);
        SET @IdCorreccion=CONVERT(int,SCOPE_IDENTITY());
        INSERT dbo.COMPRA_CORRECCION_DETALLE(IdCorreccion,IdDetalleCompra,IdProductoAnterior,IdProductoNuevo,
            CantidadAnterior,CantidadNueva,PrecioCompraAnterior,PrecioCompraNuevo,MontoAnterior,MontoNuevo)
        SELECT @IdCorreccion,a.IdDetalleCompra,a.IdProducto,d.IdProductoNuevo,a.Cantidad,d.CantidadNueva,
            a.PrecioCompra,d.PrecioCompraNuevo,a.MontoTotal,
            CONVERT(decimal(18,2),ROUND(d.PrecioCompraNuevo*d.CantidadNueva,2))
        FROM dbo.DETALLE_COMPRA a INNER JOIN @Detalle d ON d.IdDetalleCompra=a.IdDetalleCompra
        WHERE a.IdCompra=@IdCompra;

        DECLARE @Afectados TABLE(IdProducto int PRIMARY KEY);
        INSERT @Afectados SELECT IdProductoActual FROM @Detalle UNION SELECT IdProductoNuevo FROM @Detalle;
        ;WITH M AS
        (
            SELECT IdProductoActual IdProducto,-CantidadActual Cambio FROM @Detalle
            UNION ALL SELECT IdProductoNuevo,CantidadNueva FROM @Detalle
        ), A AS (SELECT IdProducto,SUM(Cambio) Cambio FROM M GROUP BY IdProducto)
        UPDATE p SET p.Stock=p.Stock+A.Cambio FROM dbo.PRODUCTO p INNER JOIN A ON A.IdProducto=p.IdProducto;

        UPDATE a
        SET a.IdProducto=d.IdProductoNuevo,a.Cantidad=d.CantidadNueva,a.PrecioCompra=d.PrecioCompraNuevo,
            a.MontoTotal=CONVERT(decimal(18,2),ROUND(d.PrecioCompraNuevo*d.CantidadNueva,2)),
            a.PrecioVenta=CASE WHEN d.IdProductoNuevo=d.IdProductoActual THEN a.PrecioVenta ELSE p.PrecioVenta END,
            a.Porcentaje=CASE WHEN d.IdProductoNuevo<>d.IdProductoActual THEN p.Porcentaje
                WHEN d.PrecioCompraNuevo<=0 THEN 0
                ELSE CEILING(((a.PrecioVenta-d.PrecioCompraNuevo)/d.PrecioCompraNuevo)*10000)/10000 END
        FROM dbo.DETALLE_COMPRA a INNER JOIN @Detalle d ON d.IdDetalleCompra=a.IdDetalleCompra
        INNER JOIN dbo.PRODUCTO p ON p.IdProducto=d.IdProductoNuevo WHERE a.IdCompra=@IdCompra;
        UPDATE dbo.COMPRA SET IdProveedor=@IdProveedorNuevo,
            NumeroFacturaProveedor=NULLIF(LTRIM(RTRIM(@NumeroFacturaProveedorNuevo)),'') WHERE IdCompra=@IdCompra;

        UPDATE p SET p.PrecioCompra=ISNULL(u.PrecioCompra,0),
            p.Porcentaje=CASE WHEN ISNULL(u.PrecioCompra,0)<=0 THEN 0
                ELSE CEILING(((p.PrecioVenta-u.PrecioCompra)/u.PrecioCompra)*10000)/10000 END
        FROM dbo.PRODUCTO p INNER JOIN @Afectados x ON x.IdProducto=p.IdProducto
        OUTER APPLY
        (
            SELECT TOP (1) dc.PrecioCompra FROM dbo.DETALLE_COMPRA dc
            INNER JOIN dbo.COMPRA c ON c.IdCompra=dc.IdCompra
            WHERE dc.IdProducto=p.IdProducto AND c.Anulada=0
            ORDER BY c.FechaRegistro DESC,dc.IdDetalleCompra DESC
        ) u;
        SET @Resultado=1;
        SET @Mensaje='Compra corregida y auditada. El inventario y costo vigente se actualizaron; se conservó el precio de venta.';
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        SET @Resultado=0; SET @Mensaje=ERROR_MESSAGE();
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_AnularCompra
    @IdCompra int,
    @IdUsuario int,
    @Motivo varchar(500),
    @Resultado bit OUTPUT,
    @Mensaje varchar(500) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Resultado=0; SET @Mensaje='';
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Proveedor int,@Factura varchar(100),@Monto decimal(18,2),@IdCorreccion int;
        IF NULLIF(LTRIM(RTRIM(@Motivo)),'') IS NULL THROW 50301, 'Escribe el motivo de la anulación.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO WHERE IdUsuario=@IdUsuario AND Estado=1)
            THROW 50302, 'El usuario que anula la compra no está activo.', 1;
        SELECT @Proveedor=IdProveedor,@Factura=NumeroFacturaProveedor,@Monto=MontoTotal
        FROM dbo.COMPRA WITH (UPDLOCK,HOLDLOCK) WHERE IdCompra=@IdCompra AND Anulada=0;
        IF @Proveedor IS NULL THROW 50303, 'No se encontró una compra activa para anular.', 1;
        IF EXISTS (SELECT 1 FROM dbo.FIN_MOVIMIENTO WHERE IdCompra=@IdCompra AND Tipo='Proveedor')
            THROW 50304, 'No se puede anular: hay pagos asociados a esta compra. Revisa esos pagos primero.', 1;
        INSERT dbo.COMPRA_CORRECCION(IdCompra,IdUsuario,Tipo,Motivo,IdProveedorAnterior,IdProveedorNuevo,
            NumeroFacturaAnterior,NumeroFacturaNuevo,MontoTotalAnterior,MontoTotalNuevo)
        VALUES(@IdCompra,@IdUsuario,'ANULACION',LEFT(LTRIM(RTRIM(@Motivo)),500),@Proveedor,@Proveedor,@Factura,@Factura,@Monto,@Monto);
        SET @IdCorreccion=CONVERT(int,SCOPE_IDENTITY());
        INSERT dbo.COMPRA_CORRECCION_DETALLE(IdCorreccion,IdDetalleCompra,IdProductoAnterior,IdProductoNuevo,
            CantidadAnterior,CantidadNueva,PrecioCompraAnterior,PrecioCompraNuevo,MontoAnterior,MontoNuevo)
        SELECT @IdCorreccion,IdDetalleCompra,IdProducto,IdProducto,Cantidad,0,PrecioCompra,PrecioCompra,MontoTotal,0
        FROM dbo.DETALLE_COMPRA WHERE IdCompra=@IdCompra;
        DECLARE @Afectados TABLE(IdProducto int PRIMARY KEY);
        INSERT @Afectados SELECT DISTINCT IdProducto FROM dbo.DETALLE_COMPRA WHERE IdCompra=@IdCompra;
        UPDATE p SET p.Stock=p.Stock-x.Cantidad
        FROM dbo.PRODUCTO p INNER JOIN
            (SELECT IdProducto,SUM(Cantidad) Cantidad FROM dbo.DETALLE_COMPRA WHERE IdCompra=@IdCompra GROUP BY IdProducto) x
            ON x.IdProducto=p.IdProducto;
        UPDATE dbo.COMPRA SET Anulada=1,FechaAnulacion=GETDATE(),IdUsuarioAnulacion=@IdUsuario,
            MotivoAnulacion=LEFT(LTRIM(RTRIM(@Motivo)),500) WHERE IdCompra=@IdCompra;
        UPDATE p SET p.PrecioCompra=ISNULL(u.PrecioCompra,0),
            p.Porcentaje=CASE WHEN ISNULL(u.PrecioCompra,0)<=0 THEN 0
                ELSE CEILING(((p.PrecioVenta-u.PrecioCompra)/u.PrecioCompra)*10000)/10000 END
        FROM dbo.PRODUCTO p INNER JOIN @Afectados x ON x.IdProducto=p.IdProducto
        OUTER APPLY
        (
            SELECT TOP (1) dc.PrecioCompra FROM dbo.DETALLE_COMPRA dc
            INNER JOIN dbo.COMPRA c ON c.IdCompra=dc.IdCompra
            WHERE dc.IdProducto=p.IdProducto AND c.Anulada=0
            ORDER BY c.FechaRegistro DESC,dc.IdDetalleCompra DESC
        ) u;
        SET @Resultado=1; SET @Mensaje='Compra anulada y auditada. El inventario se ajustó sin borrar el historial.';
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        SET @Resultado=0; SET @Mensaje=ERROR_MESSAGE();
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_ReactivarCompra
    @IdCompra int,
    @IdUsuario int,
    @Motivo varchar(500),
    @Resultado bit OUTPUT,
    @Mensaje varchar(500) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Resultado=0; SET @Mensaje='';
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Proveedor int,@Factura varchar(100),@Monto decimal(18,2),@IdCorreccion int;
        IF NULLIF(LTRIM(RTRIM(@Motivo)),'') IS NULL THROW 50401, 'Escribe el motivo de la restauración.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO WHERE IdUsuario=@IdUsuario AND Estado=1)
            THROW 50402, 'El usuario que restaura la compra no está activo.', 1;
        SELECT @Proveedor=IdProveedor,@Factura=NumeroFacturaProveedor,@Monto=MontoTotal
        FROM dbo.COMPRA WITH (UPDLOCK,HOLDLOCK) WHERE IdCompra=@IdCompra AND Anulada=1;
        IF @Proveedor IS NULL THROW 50403, 'No se encontró una compra anulada para restaurar.', 1;
        IF EXISTS (SELECT 1 FROM dbo.FIN_MOVIMIENTO WHERE IdCompra=@IdCompra AND Tipo='Proveedor')
            THROW 50404, 'La compra tiene pagos relacionados. Revisa esos movimientos antes de restaurarla.', 1;
        INSERT dbo.COMPRA_CORRECCION(IdCompra,IdUsuario,Tipo,Motivo,IdProveedorAnterior,IdProveedorNuevo,
            NumeroFacturaAnterior,NumeroFacturaNuevo,MontoTotalAnterior,MontoTotalNuevo)
        VALUES(@IdCompra,@IdUsuario,'REACTIVACION',LEFT(LTRIM(RTRIM(@Motivo)),500),@Proveedor,@Proveedor,@Factura,@Factura,@Monto,@Monto);
        SET @IdCorreccion=CONVERT(int,SCOPE_IDENTITY());
        INSERT dbo.COMPRA_CORRECCION_DETALLE(IdCorreccion,IdDetalleCompra,IdProductoAnterior,IdProductoNuevo,
            CantidadAnterior,CantidadNueva,PrecioCompraAnterior,PrecioCompraNuevo,MontoAnterior,MontoNuevo)
        SELECT @IdCorreccion,IdDetalleCompra,IdProducto,IdProducto,0,Cantidad,PrecioCompra,PrecioCompra,0,MontoTotal
        FROM dbo.DETALLE_COMPRA WHERE IdCompra=@IdCompra;
        DECLARE @Afectados TABLE(IdProducto int PRIMARY KEY);
        INSERT @Afectados SELECT DISTINCT IdProducto FROM dbo.DETALLE_COMPRA WHERE IdCompra=@IdCompra;
        UPDATE p SET p.Stock=p.Stock+x.Cantidad
        FROM dbo.PRODUCTO p INNER JOIN
            (SELECT IdProducto,SUM(Cantidad) Cantidad FROM dbo.DETALLE_COMPRA WHERE IdCompra=@IdCompra GROUP BY IdProducto) x
            ON x.IdProducto=p.IdProducto;
        UPDATE dbo.COMPRA SET Anulada=0,FechaAnulacion=NULL,IdUsuarioAnulacion=NULL,MotivoAnulacion=NULL
        WHERE IdCompra=@IdCompra;
        UPDATE p SET p.PrecioCompra=ISNULL(u.PrecioCompra,0),
            p.Porcentaje=CASE WHEN ISNULL(u.PrecioCompra,0)<=0 THEN 0
                ELSE CEILING(((p.PrecioVenta-u.PrecioCompra)/u.PrecioCompra)*10000)/10000 END
        FROM dbo.PRODUCTO p INNER JOIN @Afectados x ON x.IdProducto=p.IdProducto
        OUTER APPLY
        (
            SELECT TOP (1) dc.PrecioCompra FROM dbo.DETALLE_COMPRA dc
            INNER JOIN dbo.COMPRA c ON c.IdCompra=dc.IdCompra
            WHERE dc.IdProducto=p.IdProducto AND c.Anulada=0
            ORDER BY c.FechaRegistro DESC,dc.IdDetalleCompra DESC
        ) u;
        SET @Resultado=1; SET @Mensaje='Compra restaurada y auditada. Sus unidades volvieron al inventario.';
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        SET @Resultado=0; SET @Mensaje=ERROR_MESSAGE();
    END CATCH
END;
GO

GRANT EXECUTE, REFERENCES ON TYPE::dbo.ECompra_Correccion TO [ventas_app2];
GO


/*
    MÓDULO WEB
    Se aplica a la base Forms creada en el bloque anterior.
*/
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
SELECT N'Instalación limpia de Forms y módulo web completada.' AS Resultado;
