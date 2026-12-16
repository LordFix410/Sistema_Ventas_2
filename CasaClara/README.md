# Casa Clara

Primera prueba local del modelo de compromisos familiares. No contiene datos reales, interfaz ni credenciales. Es independiente de DOTNET y de la base de la librería.

- [Reglas y diagramas](docs/modelo.md)
- [Esquema experimental](migrations/0001_familia.sql)
- [Pruebas](tests/familia.test.mjs)

Con Node.js 24, desde esta carpeta ejecuta `node --test tests/familia.test.mjs`. Cada prueba usa SQLite en memoria. El SQL no está destinado a SQL Server. No se ha publicado en Cloudflare.
