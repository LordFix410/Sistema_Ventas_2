# Actualizaciones de Ventas

## Preparación del servidor por única vez
Para la instalación de código fuente que se inicia con IniciarVentasAutomatico.bat y Cloudflare. Extrae el ZIP Herramientas en C:\prom. Los BAT y Actualizador quedan al lado de DOTNET. Crea un acceso directo a AplicarActualizacion.bat. Usa siempre el perfil que inicia el servidor. La opción de web local del instalador de Forms usa otro método de publicación y queda fuera de este flujo.

## Aplicación
1. Respalda SQL y aplica en SSMS las migraciones pendientes de la entrega, antes de abrir el BAT. La herramienta verifica las columnas declaradas y no modifica SQL. No hace falta repetir las ya aplicadas.
2. Descarga el ZIP DOTNET firmado y déjalo comprimido. Usa el primer paquete completo para establecer la versión base. Los ZIP manuales anteriores no son compatibles.
3. Abre AplicarActualizacion.bat y selecciona el ZIP. Espera al mensaje final. El código se compila en una copia antes de parar el lanzador. Las actualizaciones de interfaz se copian en fuente y publicado sin reiniciar si el servicio automático está activo. Recarga el navegador al terminar.
4. Si el proceso se interrumpió o necesitas deshacer el último cambio, usa RestaurarVersionAnterior.bat. Se restaura el código, no la base, fotos ni configuraciones. Los respaldos y versiones permanecen en Actualizador\Estado. No borres esta carpeta.
5. Si no inicia, revisa DOTNET\logs\lanzador.log y los archivos de compilación en Actualizador\Estado. El éxito del lanzador acredita la API local y el registro de KV, no comprueba el acceso desde Internet.

## Desarrollo
GenerarActualizacion.bat genera los archivos en Actualizaciones, conserva la última versión generada y firma con una clave protegida por el usuario de Windows. Instala los ZIP en orden. No compartas Estado ni la clave privada. Si se pierde un paquete, ejecuta GenerarActualizacion.bat -Completo y usa el nuevo ZIP completo. Evita intercambiar Herramientas con terceros, contiene la clave pública de confianza.

Se incluyen los archivos de proyecto, C# de Controllers e Infrastructure, Program y Startup, global.json, recursos de wwwroot y migracion_*.sql. Configuración, lanzadores, Cloudflare, fotos, logs y compilaciones quedan fuera. Las bajas requieren revisión manual. Para nuevas migraciones agrega una entrada con nombre y columnas esperadas en Requisitos.json. Los controles no validan los datos ni el contenido de procedimientos SQL. La carpeta SQL de cada entrega permite abrir la migración sin descomprimir el paquete.
