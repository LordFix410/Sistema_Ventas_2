$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
if (-not $env:ConnectionStrings__ProductDb) {
    $env:ConnectionStrings__ProductDb = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\conexion.txt')).Trim()
}
& .\ImagenPDF.exe --urls http://0.0.0.0:5170
if ($LASTEXITCODE) { Read-Host 'No se pudo iniciar el servidor. Revisa el puerto 5170 y ASP.NET Core 5. Pulsa Enter' }
