$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$key = 'HKCU:\Software\LibreriaDigital'
$default = Join-Path $env:LOCALAPPDATA 'LibreriaDigital\imagenes_dotnet'
$current = (Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).Imagenes
if (!$current) { $current = $env:ProductImages__Path }
if (!$current) { $current = $default }
Write-Host "Carpeta actual: $current"
$dialog = New-Object System.Windows.Forms.FolderBrowserDialog
$dialog.Description = 'Elige una carpeta externa a DOTNET. Se creará productos dentro de ella.'
$dialog.SelectedPath = $current
try {
    if ($dialog.ShowDialog() -ne 'OK') { return }
    $root = [IO.Path]::GetFullPath($dialog.SelectedPath)
} finally { $dialog.Dispose() }
if (($root.TrimEnd('\')+'\').StartsWith(($PSScriptRoot.TrimEnd('\')+'\'), [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Elige una carpeta fuera de DOTNET para conservar las fotos al actualizar.'
}
$target = Join-Path $root 'productos'
[IO.Directory]::CreateDirectory($target) | Out-Null
$count = 0
foreach ($folder in @($current, $default, (Join-Path $PSScriptRoot 'imagenes'), (Join-Path $PSScriptRoot 'publicado\imagenes')) | Select-Object -Unique) {
    $source = Join-Path $folder 'productos'
    if (!(Test-Path -LiteralPath $source -PathType Container)) { continue }
    foreach ($file in Get-ChildItem -LiteralPath $source -File) {
        if ($file.Extension -notin '.jpg','.jpeg','.png') { continue }
        $destination = Join-Path $target $file.Name
        if (![IO.File]::Exists($destination)) {
            [IO.File]::Copy($file.FullName,$destination,$false)
            $count++
        }
    }
}
if (!(Test-Path -LiteralPath $key)) { New-Item -Path $key | Out-Null }
New-ItemProperty -LiteralPath $key -Name Imagenes -PropertyType String -Value $root -Force | Out-Null
Write-Host "Fotos copiadas: $count. Carpeta: $target"
Write-Host 'Reinicia DOTNET y comprueba las fotos antes de reemplazar la versión anterior.'
