param(
    [string]$MSBuild = 'C:\Program Files\Microsoft Visual Studio\18\Community\MSBuild\Current\Bin\MSBuild.exe',
    [string]$ISCC = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$web = Join-Path $env:TEMP ('VentasWeb-' + [guid]::NewGuid())
Push-Location (Join-Path $root 'DOTNET')
try {
    & $MSBuild (Join-Path $root 'CapaPresentacion\CapaPresentacion.csproj') /t:Build /p:Configuration=Release /v:q /nologo
    if ($LASTEXITCODE) { throw 'Error al compilar Forms' }
    dotnet publish ImagenPDF.csproj -c Release --no-restore -o $web -v:q
    if ($LASTEXITCODE) { throw 'Error al publicar la web. Comprueba dotnet restore en DOTNET.' }
    & $ISCC /Q "/DWebDir=$web" (Join-Path $root 'Instalador.iss')
    if ($LASTEXITCODE) { throw 'Error al crear el instalador' }
} finally { Pop-Location }
