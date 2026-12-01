# Sistema de Ventas

Aplicación de escritorio para administrar ventas, compras e inventario. Está desarrollada en C# con Windows Forms sobre .NET Framework 4.8 y usa SQL Server como base de datos central.

## Funciones

- Registro de ventas y compras con actualización de existencias.
- Catálogo de productos, categorías, clientes y proveedores.
- Artículos temporales para ventas desde la pantalla de venta con `F2`.
- Margen porcentual y precio de venta calculado con redondeo a múltiplos de 0.25.
- Reportes de ventas y compras con exportación.
- Usuarios y permisos por rol. Al confirmar una venta se valida la contraseña del vendedor activo que quedará asociado a esa venta.
- Conexión de varias computadoras cliente a una base SQL Server en la red local.

## Componentes

- `CapaPresentacion`: formularios Windows Forms y recursos visuales.
- `CapaNegocio`: validaciones y lógica del sistema.
- `CapaDatos`: acceso a SQL Server.
- `CapaEntidad`: modelos de datos.
- `query.sql`: instalación limpia de Forms y sus tablas financieras base. También crea la lista de páginas web que Forms administra desde Usuarios, pero no instala los módulos web.
- `DOTNET/query.sql`: complemento de cierres web, depósitos por lote, bancos, transferencias, salidas bancarias y conciliación; se ejecuta después de `query.sql`.
- `instalacion_completa.sql`: instalación limpia de Forms y web en un solo archivo.
- `PASOS_USUARIO_SQL_SERVER.txt`: configuración del usuario de SQL Server para la aplicación.
- `Instalador.iss`: fuente del instalador de Windows.

## Requisitos

- Windows con .NET Framework 4.8.
- SQL Server instalado en la computadora que alojará la base de datos.
- SQL Server Management Studio (SSMS) para ejecutar el script inicial.
- Visual Studio con soporte para .NET Framework 4.8, si se compila desde el código.
- Inno Setup 6.3 o posterior para generar el instalador desde `Instalador.iss`.

> SQL Server Developer se puede usar para desarrollo y pruebas internas, pero su licencia no permite usarlo como servidor de producción. Consulta la [documentación oficial de las ediciones de SQL Server](https://learn.microsoft.com/en-us/sql/sql-server/editions-and-components-of-sql-server-latest?view=sql-server-ver15).

## Instalación de la base de datos

Estos pasos se ejecutan **una sola vez en la computadora servidor**:

1. Abre SSMS y conéctate a la instancia de SQL Server que alojará la base.
2. Elige **un solo camino** para crear la base:
   - Solo Forms: ejecuta `query.sql`.
   - Forms y módulos web desde cero: ejecuta únicamente `instalacion_completa.sql`.
3. Si ya instalaste Forms y ahora habilitarás la parte web, ejecuta `DOTNET/query.sql` una vez sobre esa misma base.
4. Sigue `PASOS_USUARIO_SQL_SERVER.txt` y configura la conexión de SQL Server para los equipos cliente.

`query.sql` contiene lo necesario para Forms, incluidas las tablas de permisos web que se administran desde Usuarios y las finanzas base de Forms. No crea los bancos, depósitos por lote ni conciliaciones del módulo ASP.NET Core. La columna opcional `ImagenRuta` se conserva porque Forms la consulta; subir y servir fotografías desde la web requiere el servicio ASP.NET Core.

**Importante:** los dos scripts de instalación limpia (`query.sql` e `instalacion_completa.sql`) crean `DBSISTEMA_VENTA`; no los ejecutes sobre una base que ya existe. No ejecutes `DOTNET/query.sql` además de `instalacion_completa.sql`. Antes de actualizar una base existente, crea una copia de seguridad y usa un script de migración preparado para la versión exacta de esa base; un script de instalación limpia no sirve como migración.

Si la base ya tiene Forms y el módulo web, actualiza estos campos financieros con `DOTNET/migracion_finanzas_cierres_depositos.sql`, después de respaldar la base. La migración conserva los registros, reconstruye la marca de cierres conciliados usando el historial de conciliaciones y valida que el detalle reconstruido de cada depósito coincida con su boleta. Si encuentra salidas históricas sin desglose por fondo o una diferencia en un depósito, revierte todos sus cambios y se detiene para revisión.

Los archivos `CapaPresentacion/query.sql` y `CapaPresentacion/querys.sql` son copias antiguas y no forman parte de este flujo; no los uses para instalaciones nuevas.

El script incluye datos de ejemplo, entre ellos usuarios de prueba:

| Documento de inicio | Contraseña inicial | Rol |
| --- | --- | --- |
| `admin` | `123` | Administrador |
| `empleado1` | `1234` | Empleado |

**Cambia o desactiva estas cuentas antes de usar datos reales.** No reutilices la contraseña del login SQL como contraseña de un usuario del sistema.

## Compilar la aplicación

1. Abre `Sistema_Ventas.sln` en Visual Studio.
2. Restaura los paquetes NuGet del proyecto.
3. Selecciona la configuración **Release** y compila la solución.

La aplicación compilada queda en `CapaPresentacion/bin/Release/`.

Para ejecutar desde Visual Studio, copia `CapaPresentacion/conexion.ejemplo.txt` como `CapaPresentacion/conexion.txt` y configura la cadena con los datos de tu servidor. El archivo `conexion.txt` está excluido de Git porque contiene credenciales.

## Generar e instalar el instalador

1. Compila primero la solución en configuración **Release**.
2. Abre `Instalador.iss` con Inno Setup Compiler y compílalo.
3. El instalador se genera en `Instalador/Salida/`.
4. Durante la instalación, ingresa el nombre o IP del servidor, puerto, usuario SQL y contraseña. La contraseña se oculta al escribir.
5. El instalador crea `conexion.txt` junto al programa. No instala SQL Server ni crea la base de datos; la base debe estar preparada previamente en el servidor.

La cadena de conexión queda guardada como texto en `conexion.txt`. Protege el acceso a ese archivo y no lo compartas ni lo subas a GitHub. Para cambiar el servidor o la contraseña, vuelve a ejecutar el instalador e ingresa los datos nuevos, o edita el archivo junto al ejecutable.

## Conexión desde varias computadoras

Instala el cliente en cada computadora y durante cada instalación usa la IP o nombre de la computadora servidor y el puerto SQL correspondiente. Todas las instalaciones deben apuntar a la misma base `DBSISTEMA_VENTA`.

La cantidad práctica de equipos dependerá del servidor, la red y el uso simultáneo. No expongas el puerto de SQL Server directamente a Internet; limita el acceso a la red local.

## Archivos que no deben subirse

- `CapaPresentacion/conexion.txt` y cualquier archivo con cadenas o contraseñas reales.
- Copias de seguridad y archivos de datos de SQL Server (`.bak`, `.mdf`, `.ldf`, etc.).
- Archivos generados de compilación o el instalador generado; el código fuente del instalador sí es `Instalador.iss`.

El `.gitignore` del repositorio excluye la configuración local y los archivos de datos indicados.
