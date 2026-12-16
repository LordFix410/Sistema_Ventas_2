$ErrorActionPreference = 'Stop'
Write-Host '=== Diagnostico web | No muestra claves ni cambia datos ==='
$key = 'ConnectionStrings__ProductDb'
foreach ($scope in 'Process','User','Machine') {
    $value = [Environment]::GetEnvironmentVariable($key, $scope)
    $state = if ([string]::IsNullOrWhiteSpace($value)) { 'ausente' } else { 'presente' }
    Write-Host "Variable $scope - $state"
}
if ($env:ConnectionStrings__ProductDb -and [Environment]::GetEnvironmentVariable($key,'Machine') -and
    $env:ConnectionStrings__ProductDb -cne [Environment]::GetEnvironmentVariable($key,'Machine')) {
    Write-Host 'Aviso: la cadena de esta ventana difiere de la del sistema.'
}
Add-Type -AssemblyName System.Net.Http
foreach ($line in (netstat.exe -ano -p TCP)) {
    if ($line -match '^\s*TCP\s+\S+:5170\s+\S+:0\s+\S+\s+(\d+)\s*$') {
        $owner = Get-Process -Id ([int]$Matches[1]) -ErrorAction SilentlyContinue
        if ($owner) { Write-Host "Puerto 5170 - $($owner.ProcessName) (PID $($owner.Id))" }
    }
}
$handler = New-Object System.Net.Http.HttpClientHandler
$handler.UseProxy = $false
$handler.AllowAutoRedirect = $false
$http = New-Object System.Net.Http.HttpClient($handler)
$http.Timeout = [TimeSpan]::FromSeconds(6)
$url = 'http://127.0.0.1:5170/api/productos/sesion'
try {
    $get = $http.GetAsync($url).GetAwaiter().GetResult()
    $text = $get.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    if ($get.IsSuccessStatusCode -and $text -match '"autenticado"') {
        Write-Host 'API local GET - OK'
        # El controlador rechaza el cuerpo vacio antes de consultar SQL.
        $body = New-Object System.Net.Http.StringContent('{}',[Text.Encoding]::UTF8,'application/json')
        $post = $http.PostAsync($url,$body).GetAwaiter().GetResult()
        if ([int]$post.StatusCode -eq 400) { Write-Host 'API local POST - OK (400 esperado)' }
        else { Write-Host "API local POST - HTTP $([int]$post.StatusCode)" }
    } else { Write-Host "API local GET - respuesta inesperada HTTP $([int]$get.StatusCode)" }
} catch { Write-Host 'API local - sin respuesta en 127.0.0.1 puerto 5170. Revisa el inicio de DOTNET.' }
finally { $http.Dispose() }

if ($env:ConnectionStrings__ProductDb) {
    $db = $null
    try {
        Add-Type -AssemblyName System.Data
        $builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
        $raw = New-Object System.Data.Common.DbConnectionStringBuilder
        $raw.set_ConnectionString($env:ConnectionStrings__ProductDb)
        # El proveedor de Windows configura este tiempo en el comando.
        [void]$raw.Remove('Command Timeout')
        $builder.set_ConnectionString($raw.get_ConnectionString())
        $builder['Connect Timeout'] = 5
        $db = New-Object System.Data.SqlClient.SqlConnection
        $db.ConnectionString = $builder.get_ConnectionString()
        $db.Open()
        Write-Host 'SQL - conexion OK desde esta cuenta de Windows'
        $cmd = $db.CreateCommand()
        $cmd.CommandTimeout = 5
        $cmd.CommandText = 'SELECT TOP (0) IdUsuario,NombreCompleto,EsAdministradorPrincipal,Estado,Clave FROM dbo.USUARIO; SELECT TOP (0) IdUsuario,CodigoPagina FROM dbo.PERMISO_PAGINA_WEB; SELECT TOP (0) CodigoPagina,Activa FROM dbo.PAGINA_WEB;'
        [void]$cmd.ExecuteNonQuery()
        Write-Host 'SQL - tablas y columnas de acceso OK'
    } catch {
        $cause = $_.Exception
        while ($cause.InnerException -and $cause -isnot [System.Data.SqlClient.SqlException]) { $cause = $cause.InnerException }
        if ($cause -is [System.Data.SqlClient.SqlException]) { Write-Host "SQL - error $($cause.Number)" }
        else { Write-Host "SQL - revisar formato o proveedor ($($cause.GetType().Name))" }
    } finally { if ($db) { $db.Dispose() } }
} else { Write-Host 'SQL - prueba omitida. Sin variable en este proceso. El servidor integrado puede usar conexion.txt.' }

$logs = Join-Path $PSScriptRoot 'logs'
if (Test-Path -LiteralPath $logs) {
    $log = Get-ChildItem -LiteralPath $logs -Filter 'ventas-servidor-*-out.log' -File | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($log) {
        Write-Host "Ultimo registro del lanzador - $($log.LastWriteTime)"
        $tail = Get-Content -LiteralPath $log.FullName -Tail 300 -ErrorAction SilentlyContinue
        foreach ($kind in 'SqlException','CryptographicException','UnauthorizedAccessException','ArgumentException','IOException') {
            if ($tail -match $kind) { Write-Host "Registro - $kind" }
        }
    }
}
Write-Host '=== Fin ==='



