# Sistema de Ventas · Instalador único

## Servidor existente con ZIP

Elige **Servidor** y **Conservar DOTNET existente**. El instalador actualiza Forms y configura las fotos. Sigue actualizando la web y Cloudflare por separado. Usa la versión de DOTNET compatible con el selector de imágenes. Elige una carpeta exclusiva como C:\prom\FotosVentas. Se creará productos dentro de ella. Reinicia DOTNET con la misma cuenta de Windows que ejecutó el instalador. Verifica las fotos antes de reemplazar la versión anterior y conserva un respaldo.

## Cliente

Conserva o configura SQL e indica la dirección del servidor, por ejemplo http://192.168.1.10:5170 en una red local de confianza. Prefiere HTTPS cuando esté disponible. Evita localhost en otro equipo. La dirección se guarda en servidor-web.txt junto a Forms. La caché de miniaturas dura una sesión. Si falla el servicio de fotos, Forms vuelve a intentarlo después de 20 segundos al consultar una imagen nueva. Las ventas requieren SQL.

## Servidor nuevo

Prepara la base SQL y el entorno de ejecución ASP.NET Core 5 para Windows. Elige **Servidor** e **Instalar web local**. Abre **Iniciar servidor local** en el menú Inicio y mantén la ventana abierta. Usa ConnectionStrings__ProductDb si existe o la conexión de Forms en su ausencia. Evita iniciar dos servidores en el puerto 5170. Configura aparte el firewall y HTTPS para las sesiones web. El instalador no configura Cloudflare ni instala SQL Server.

## Compilación

Con las dependencias de Forms y DOTNET restauradas, ejecuta Compilar.ps1. Admite los parámetros MSBuild e ISCC para personalizar las rutas. Genera el instalador en Salida. La comprobación SQL usa el proveedor OLE DB de Windows y puede diferir de la conexión de Forms. La prueba web consulta la ruta de sesión sin enviar credenciales y solo aplica a servidores ya instalados.
