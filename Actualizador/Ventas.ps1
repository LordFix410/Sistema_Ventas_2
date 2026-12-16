[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('Generar','Aplicar','Restaurar')][string]$Modo,
    [string]$Paquete, [switch]$Completo
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem,System.IO.Compression,System.Security,System.Data
$raiz = Split-Path $PSScriptRoot -Parent
$app = Join-Path $raiz 'DOTNET'
$estado = Join-Path $PSScriptRoot 'Estado'
$salida = Join-Path $raiz 'Actualizaciones'
$publica = Join-Path $PSScriptRoot 'firma-publica.xml'
$instalado = Join-Path $estado 'instalado.json'
$pendiente = Join-Path $estado 'pendiente.json'
$marca = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$utf8 = New-Object Text.UTF8Encoding($false)
$algoritmo = [Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')
$patron = '^(?:ImagenPDF\.csproj|global\.json|(?:Startup|Program)\.cs|(?:Controllers|Infrastructure)/(?:[\w-]+/)*[\w.-]+\.cs|wwwroot/(?:[\w-]+/)*[\w.-]+\.(?:css|html|js|png|webmanifest|ico|svg|woff2?)|migracion_[\w-]+\.sql)$'

function CrearCarpeta($ruta) { [void][IO.Directory]::CreateDirectory($ruta) }
function LeerJson($ruta) { [IO.File]::ReadAllText($ruta) | ConvertFrom-Json }
function GuardarJson($ruta,$valor) {
    $tmp = "$ruta.$marca.tmp"
    [IO.File]::WriteAllText($tmp,($valor | ConvertTo-Json -Depth 10),$utf8)
    if ([IO.File]::Exists($ruta)) { [IO.File]::Replace($tmp,$ruta,"$ruta.prev") }
    else { [IO.File]::Move($tmp,$ruta) }
}
function Huella($ruta) { (Get-FileHash -LiteralPath $ruta -Algorithm SHA256).Hash }
function RutaSegura($base,$rel) {
    if ($rel -notmatch $patron -or $rel.Contains('..') -or $rel -match '(^|/)(con|prn|aux|nul|com\d|lpt\d)\.') { throw "Ruta no admitida: $rel" }
    $ruta = $base
    foreach($parte in $rel.Split('/')){
        $ruta = Join-Path $ruta $parte
        if ((Test-Path -LiteralPath $ruta) -and ((Get-Item -Force -LiteralPath $ruta).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Enlace no admitido: $rel" }
    }
    return $ruta
}
function CopiarArchivo($origen,$destino){
    CrearCarpeta (Split-Path $destino -Parent)
    $tmp = "$destino.$([guid]::NewGuid()).tmp"
    [IO.File]::Copy($origen,$tmp,$false)
    if ([IO.File]::Exists($destino)) { [IO.File]::Replace($tmp,$destino,[System.Management.Automation.Language.NullString]::Value) }
    else { [IO.File]::Move($tmp,$destino) }
}
function NuevaClave {
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider(2048)
    $rsa.PersistKeyInCsp = $false
    return $rsa
}
function ClaveDesarrollo {
    $rsa = NuevaClave
    $privada = Join-Path $estado 'firma.dpapi'
    $ambito = [Security.Cryptography.DataProtectionScope]::CurrentUser
    if (Test-Path -LiteralPath $privada) {
        $bytes = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($privada),$null,$ambito)
        $rsa.FromXmlString($utf8.GetString($bytes))
    } else {
        if (Test-Path -LiteralPath $publica) { throw 'Falta la clave privada de desarrollo. Usa el equipo y perfil originales.' }
        $bytes = [Security.Cryptography.ProtectedData]::Protect($utf8.GetBytes($rsa.ToXmlString($true)),$null,$ambito)
        [IO.File]::WriteAllBytes($privada,$bytes)
    }
    [IO.File]::WriteAllText($publica,$rsa.ToXmlString($false),$utf8)
    return $rsa
}
function Inventario {
    $archivos = @(Get-ChildItem -LiteralPath $app -File)
    foreach($dir in 'Controllers','Infrastructure','wwwroot'){
        $archivos += @(Get-ChildItem -LiteralPath (Join-Path $app $dir) -File -Recurse)
    }
    foreach($f in $archivos | Sort-Object FullName){
        $rel = $f.FullName.Substring($app.Length+1).Replace('\','/')
        if ($rel -notmatch $patron) { continue }
        $ruta = RutaSegura $app $rel
        [pscustomobject]@{ruta=$rel;hash=(Huella $ruta)}
    }
}
function MapaArchivos($lista){
    $mapa=@{}
    foreach($item in $lista){
        if (!$item.ruta -or $mapa.ContainsKey($item.ruta) -or $item.hash -notmatch '^[A-F0-9]{64}$'){throw 'Inventario inválido.'}
        $mapa[$item.ruta]=$item.hash
    }
    return $mapa
}
function Empaquetar($ruta,$partes){
    $z=[IO.Compression.ZipFile]::Open($ruta,'Create')
    try {
        foreach($nombre in $partes.Keys){
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z,$partes[$nombre],$nombre)
        }
    } finally { $z.Dispose() }
}
function GenerarPaquete {
    CrearCarpeta $salida
    $rsa=ClaveDesarrollo
    $ultimo=Join-Path $estado 'generado.json'
    $anterior=$null
    if ((Test-Path $ultimo) -and !$Completo) { $anterior=LeerJson $ultimo }
    $antes=MapaArchivos $anterior.archivos
    $lista=@(Inventario)
    # Ajustar enlaces en la copia del ZIP, sin editar el HTML de desarrollo.
    $fuentes=@{}
    $assets=MapaArchivos $lista
    foreach($item in $lista){
        $original=RutaSegura $app $item.ruta
        $fuentes[$item.ruta]=$original
        if($item.ruta -notmatch '^wwwroot/[^/]+\.html$'){continue}
        $html=[IO.File]::ReadAllText($original)
        $versionado=[regex]::Replace($html,'(?i)((?:href|src)=")(/?(?:css|js)/[\w./-]+\.(?:css|js))(?:\?v=[\w.-]+)?(?=")',{
            param($enlace)
            $nombre='wwwroot/'+$enlace.Groups[2].Value.TrimStart('/')
            if(!$assets[$nombre]){return $enlace.Value}
            if($antes[$nombre] -eq $assets[$nombre] -and $nombre -notin $anterior.versionados){return $enlace.Value}
            return $enlace.Groups[1].Value+$enlace.Groups[2].Value+'?v='+$assets[$nombre].Substring(0,12)
        })
        if($versionado -cne $html){
            $copia=RutaSegura $trabajo $item.ruta
            CrearCarpeta (Split-Path $copia -Parent)
            [IO.File]::WriteAllText($copia,$versionado,$utf8)
            $fuentes[$item.ruta]=$copia
            $item.hash=Huella $copia
        }
    }
    $actual=MapaArchivos $lista
    $bajas=@($antes.Keys | Where-Object { !$actual.ContainsKey($_) })
    if ($bajas.Count) { throw "Archivos retirados: $($bajas -join ', '). Revisa el cambio. No se eliminan archivos del servidor automáticamente." }
    $cambios=@($lista | Where-Object { $antes[$_.ruta] -ne $_.hash } | ForEach-Object { $_.ruta })
    $checks=@((LeerJson (Join-Path $PSScriptRoot 'Requisitos.json')).controles)
    foreach($rel in $actual.Keys){
        if ($rel -like '*.sql' -and $rel -notin $checks.migracion){ throw "Define el control para $rel en Actualizador\Requisitos.json." }
    }
    if (!$cambios.Count -and (($checks | ConvertTo-Json -Depth 6) -eq ($anterior.controles | ConvertTo-Json -Depth 6))){
        Write-Host "Sin cambios. Último ZIP: DOTNET-$($anterior.version).zip"
        return
    }
    $full = !$anterior
    $base = if ($full) { '' } else { $anterior.version }
    $versionados=@($assets.Keys | Where-Object { $_ -match '\.(css|js)$' -and ($_ -in $anterior.versionados -or $assets[$_] -ne $antes[$_]) })
    $m=[ordered]@{versionados=$versionados;producto='Ventas-DOTNET-1';version=$marca;base=$base;archivos=$lista;cambios=$cambios;controles=$checks}
    $datos=Join-Path $estado 'manifiesto.json'
    $firma=Join-Path $estado 'firma.bin'
    GuardarJson $datos $m
    [IO.File]::WriteAllBytes($firma,$rsa.SignData([IO.File]::ReadAllBytes($datos),$algoritmo))
    $rsa.Dispose()
    if($full){
    $kit=Join-Path $salida "Herramientas-$marca.zip"
    Empaquetar $kit @{
        'AplicarActualizacion.bat'=(Join-Path $raiz 'AplicarActualizacion.bat')
        'RestaurarVersionAnterior.bat'=(Join-Path $raiz 'RestaurarVersionAnterior.bat')
        'Actualizador/Ventas.ps1'=$PSCommandPath
        'Actualizador/firma-publica.xml'=$publica
        'Actualizador/LEEME.md'=(Join-Path $PSScriptRoot 'LEEME.md')
    }
    }
    $partes=@{'manifiesto.json'=$datos;'firma.bin'=$firma}
    foreach($rel in $cambios){
        $partes[$rel]=$fuentes[$rel]
        if ($rel -like '*.sql') {
            $sql=Join-Path $salida "SQL-$marca"
            CrearCarpeta $sql
            [IO.File]::Copy($partes[$rel],(Join-Path $sql $rel))
            Write-Host "SQL manual antes de aplicar: $sql\$rel" -ForegroundColor Yellow
        }
    }
    $zip=Join-Path $salida "DOTNET-$marca.zip"
    Empaquetar $zip $partes
    $prueba=LeerPaquete $zip (Join-Path $trabajo 'verificar')
    GuardarJson $ultimo $m
    Write-Host "Listo: $zip ($($cambios.Count) archivos). Base: $base"
    if($full){Write-Host "Herramientas de servidor: $kit"}
}
function LeerPaquete($ruta,$destino){
    $rsa=NuevaClave
    $rsa.FromXmlString([IO.File]::ReadAllText($publica))
    $zip=[IO.Compression.ZipFile]::OpenRead($ruta)
    try {
        $entradas=@{}
        $total=0
        foreach($e in $zip.Entries){
            $n=$e.FullName
            $total+=$e.Length
            if ($total -gt 100MB -or $entradas.ContainsKey($n) -or $e.Length -gt 20MB){throw 'ZIP demasiado grande o con entradas duplicadas.'}
            $entradas[$n]=$e
        }
        CrearCarpeta $destino
        foreach($n in 'manifiesto.json','firma.bin'){
            if (!$entradas[$n]) { throw 'Selecciona un ZIP DOTNET generado por esta herramienta.' }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entradas[$n],(Join-Path $destino $n))
        }
        $doc=Join-Path $destino 'manifiesto.json'
        if (!$rsa.VerifyData([IO.File]::ReadAllBytes($doc),$algoritmo,[IO.File]::ReadAllBytes((Join-Path $destino 'firma.bin')))){throw 'Firma inválida. No se aplicó el ZIP.'}
        $m=LeerJson $doc
        if ($m.producto -ne 'Ventas-DOTNET-1' -or $m.version -notmatch '^\d{8}-\d{6}-\d{3}$' -or $entradas.Count -ne ($m.cambios.Count+2)){throw 'Contenido del paquete inválido.'}
        $mapa=MapaArchivos $m.archivos
        foreach($rel in $m.cambios){
            $f=RutaSegura $destino $rel
            CrearCarpeta (Split-Path $f -Parent)
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entradas[$rel],$f)
            if ((Huella $f) -ne $mapa[$rel]){throw "Archivo dañado: $rel"}
        }
        return $m
    } finally { $zip.Dispose();$rsa.Dispose() }
}
function ComprobarSQL($m){
    if (!$env:ConnectionStrings__ProductDb){throw 'Falta ConnectionStrings__ProductDb. Abre el BAT bajo la cuenta que inicia DOTNET.'}
    $db=New-Object System.Data.SqlClient.SqlConnection
    try {
        $raw=New-Object System.Data.Common.DbConnectionStringBuilder
        $raw.set_ConnectionString($env:ConnectionStrings__ProductDb)
        [void]$raw.Remove('Command Timeout')
        $db.ConnectionString=$raw.get_ConnectionString()
        $db.Open()
        $cmd=$db.CreateCommand()
        $cmd.CommandTimeout=10
        $cmd.CommandText='SELECT DB_NAME()'
        if ($cmd.ExecuteScalar() -ne 'DBSISTEMA_VENTA'){throw 'Base inesperada'}
        $cmd.CommandText='SELECT COL_LENGTH(@tabla,@columna)'
        [void]$cmd.Parameters.Add('@tabla',[Data.SqlDbType]::NVarChar,260)
        [void]$cmd.Parameters.Add('@columna',[Data.SqlDbType]::NVarChar,128)
        $faltantes=@()
        foreach($control in $m.controles){
            if (!$control.columnas.Count) {throw 'Faltan controles de esquema'}
            foreach($campo in $control.columnas){
                $tabla,$columna=$campo.Split('.')
                $cmd.Parameters['@tabla'].Value="dbo.$tabla"
                $cmd.Parameters['@columna'].Value=$columna
                if ([Convert]::IsDBNull($cmd.ExecuteScalar())) { $faltantes+="$campo ($($control.migracion))" }
            }
        }
    } catch {throw 'No se pudo validar DBSISTEMA_VENTA. Revisa la variable de conexión, el proveedor y los permisos SQL.'}
    finally { $db.Dispose() }
    if ($faltantes.Count){throw "Faltan columnas o permisos. Revisa antes de instalar: $($faltantes -join ', ')"}
    Write-Host 'SQL: columnas requeridas verificadas. No se ejecutó ninguna migración.'
}
function ElegirZip {
    Add-Type -AssemblyName System.Windows.Forms
    $d=New-Object Windows.Forms.OpenFileDialog
    $d.Title='Selecciona la actualización de ventas'
    $d.Filter='Actualización DOTNET (DOTNET-*.zip)|DOTNET-*.zip|ZIP (*.zip)|*.zip'
    $d.InitialDirectory=Join-Path $env:USERPROFILE 'Downloads'
    try { if ($d.ShowDialog() -eq 'OK'){return $d.FileName} } finally {$d.Dispose()}
}
function ApiActiva {
    try {
        $r=Invoke-RestMethod 'http://127.0.0.1:5170/api/productos/sesion' -TimeoutSec 4 -UseBasicParsing
        return ($r.autenticado -is [bool])
    } catch {return $false}
}
function PuertoOcupado {
    $tcp=New-Object Net.Sockets.TcpClient
    try { $tcp.Connect('127.0.0.1',5170); return $true } catch {return $false} finally {$tcp.Dispose()}
}
function Lanzador {
    $script=Join-Path $app 'IniciarVentasCloudflare.ps1'
    $procesos=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" | Where-Object {
        $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.IndexOf($script,[StringComparison]::OrdinalIgnoreCase) -ge 0
    })
    if ($procesos.Count -gt 1){throw 'Hay más de un lanzador de ventas.'}
    if ($procesos.Count){return Get-Process -Id $procesos[0].ProcessId -ErrorAction SilentlyContinue}
}
function DetenerVentas {
    $p=Lanzador
    if (!$p){
        if (PuertoOcupado){throw 'El puerto 5170 no pertenece al lanzador automático. Detén el inicio manual antes de actualizar.'}
        return
    }
    Write-Host 'Deteniendo el lanzador de ventas y su túnel...'
    [IO.File]::WriteAllText((Join-Path $app 'logs\detener-servidor.flag'),'stop')
    if (!$p.WaitForExit(45000) -or (PuertoOcupado)){ throw 'El lanzador no liberó el puerto. Revisa logs\lanzador.log.' }
}
function IniciarVentas {
    if ((PuertoOcupado) -or (Lanzador)){throw 'El servidor ya está en ejecución o el puerto está ocupado.'}
    $log=Join-Path $app 'logs\lanzador.log'
    $inicio=if(Test-Path $log){(Get-Item $log).Length}else{0}
    $script=Join-Path $app 'IniciarVentasCloudflare.ps1'
    $p=Start-Process -FilePath 'powershell.exe' -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "'+$script+'"') -WorkingDirectory $app -WindowStyle Hidden -PassThru
    Write-Host 'Iniciando DOTNET y Cloudflare. Esperando confirmación del lanzador...'
    $fin=(Get-Date).AddMinutes(5)
    while((Get-Date) -lt $fin){
        Start-Sleep -Seconds 2
        if($p.HasExited){throw "Falló el lanzador. Revisa $log"}
        if(!(Test-Path $log)){continue}
        $archivo=[IO.File]::Open($log,'Open','Read','ReadWrite')
        try {
            $archivo.Position=$inicio
            $lector=New-Object IO.StreamReader($archivo)
            $texto=$lector.ReadToEnd()
        } finally {$archivo.Dispose()}
        if($texto -match 'Listo\. La URL.+KV\.' -and (ApiActiva)){
            Write-Host 'API local activa y URL confirmada por Cloudflare KV.'
            return
        }
    }
    throw "No se confirmó el inicio en cinco minutos. Revisa $log"
}
function ProbarCompilacion($m,$carpeta){
    $prueba=Join-Path $trabajo 'preparar'
    foreach($item in $m.archivos){
        if ($item.ruta -like '*.sql'){continue}
        $fuente=if($item.ruta -in $m.cambios){$carpeta}else{$app}
        CopiarArchivo (RutaSegura $fuente $item.ruta) (RutaSegura $prueba $item.ruta)
    }
    Write-Host 'Compilando en una carpeta temporal antes de detener el servicio...'
    Push-Location $prueba
    try {
        $registro=Join-Path $estado "compilar-$marca.log"
        & dotnet publish ImagenPDF.csproj -c Release --nologo -o (Join-Path $trabajo 'salida') *> $registro
        if ($LASTEXITCODE){throw "No compiló el paquete. Revisa $registro"}
    } finally {Pop-Location}
}
function ComprobarLanzador {
    if (!(Test-Path (Join-Path $app 'IniciarVentasCloudflare.ps1'))){throw 'No se encontró el lanzador Cloudflare de DOTNET.'}
    if (!(Test-Path (Join-Path $app 'cloudflare-token.txt')) -and !(Test-Path (Join-Path $app 'cloudflare-token'))){throw 'Falta el token local de Cloudflare.'}
    $x86=[Environment]::GetFolderPath('ProgramFilesX86')
    if (!(Get-Command cloudflared -ErrorAction SilentlyContinue) -and
        !(Test-Path (Join-Path $app 'cloudflared.exe')) -and
        !(Test-Path "$env:ProgramFiles\Cloudflare\cloudflared.exe") -and
        !(Test-Path "$x86\Cloudflare\cloudflared.exe") -and
        !(Test-Path 'C:\ServidorVideos\cloudflared.exe')){throw 'No se encontró cloudflared.'}
}
function CambiosServicio($m) {
    return @($m.cambios | Where-Object { $_ -notlike 'wwwroot/*' -and $_ -notlike '*.sql' }).Count -gt 0
}
function Destino($archivo){
    $base=if($archivo.web){Join-Path $app 'publicado'}else{$app}
    if((Test-Path $base) -and ((Get-Item $base).Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Directorio enlazado no admitido.'}
    RutaSegura $base $archivo.ruta
}
function Respaldar($m,$previo,$frio){
    $dir=Join-Path $estado "Respaldos\$marca"
    CrearCarpeta $dir
    $filas=@()
    foreach($rel in $m.cambios){
        if ($rel -like '*.sql'){continue}
        foreach($web in @($false,$true)){
            if($web -and $rel -notlike 'wwwroot/*'){continue}
            $fila=[pscustomobject]@{ruta=$rel;web=$web;hash='';numero=$filas.Count}
            $ruta=Destino $fila
            if([IO.File]::Exists($ruta)){
                $copia=Join-Path $dir "$($fila.numero).bak"
                [IO.File]::Copy($ruta,$copia)
                $fila.hash=Huella $copia
            }
            $filas+=$fila
        }
    }
    $plan=[pscustomobject]@{id=$marca;version=$m.version;anterior=$previo;frio=$frio;filas=$filas}
    GuardarJson (Join-Path $dir 'respaldo.json') $plan
    Write-Host "Respaldo listo: $dir"
    return $plan
}
function AlmacenarVersion($version,$id){
    GuardarJson $instalado ([ordered]@{version=$version;respaldo=$id})
    if (Test-Path $pendiente){ Remove-Item -LiteralPath $pendiente }
}
function RestaurarArchivos($plan){
    if($plan.id -notmatch '^\d{8}-\d{6}-\d{3}$'){throw 'Respaldo inválido.'}
    $dir=Join-Path $estado "Respaldos\$($plan.id)"
    foreach($fila in $plan.filas){
        if ($fila.hash -and (Huella (Join-Path $dir "$([int]$fila.numero).bak")) -ne $fila.hash){throw 'Respaldo dañado.'}
    }
    if($plan.frio){DetenerVentas}
    GuardarJson $pendiente $plan
    foreach($fila in $plan.filas){
        $ruta=Destino $fila
        if($fila.hash){CopiarArchivo (Join-Path $dir "$([int]$fila.numero).bak") $ruta}
        elseif([IO.File]::Exists($ruta)){
            Move-Item -LiteralPath $ruta -Destination (Join-Path $dir "$([int]$fila.numero)-$marca.nuevo")
        }
    }
    if($plan.frio){IniciarVentas}
    AlmacenarVersion $plan.anterior.version $plan.anterior.respaldo
    Write-Host 'Código anterior restaurado. SQL permanece intacto.' -ForegroundColor Yellow
}
function AplicarPaquete($ruta,$previo){
    $dir=Join-Path $trabajo 'paquete'
    $m=LeerPaquete $ruta $dir
    if($m.version -eq $previo.version){Write-Host 'Esta versión ya está instalada.';return}
    if($m.base -and $m.base -ne $previo.version){throw "Falta la versión base $($m.base). Instala los ZIP anteriores en orden o genera uno completo."}
    if($previo.version -and $m.version -lt $previo.version){throw 'Versión antigua. Usa RestaurarVersionAnterior.bat.'}
    $archivos=MapaArchivos $m.archivos
    foreach($item in $m.archivos){
        if ($item.ruta -like '*.sql'){continue}
        $f=RutaSegura $app $item.ruta
        if($item.ruta -notin $m.cambios -and (!(Test-Path -LiteralPath $f) -or (Huella $f) -ne $item.hash)){
            throw "Diferencia en $($item.ruta). Se requiere un paquete completo."
        }
    }
    Write-Host "Firma verificada. Versión $($m.version), $($m.cambios.Count) archivos."
    ComprobarSQL $m
    $frio=CambiosServicio $m
    if (!$frio -and (!(ApiActiva) -or !(Lanzador))){$frio=$true}
    if($frio){
        ComprobarLanzador
        if((PuertoOcupado) -and !(Lanzador)){ throw 'Puerto 5170 ocupado por otro proceso. No se detuvo nada.' }
        ProbarCompilacion $m $dir
    }

    $plan=Respaldar $m $previo $frio
    GuardarJson $pendiente $plan
    try {
        if($frio){DetenerVentas}
        foreach($fila in $plan.filas){
            $dest=Destino $fila
            CopiarArchivo (RutaSegura $dir $fila.ruta) $dest
            if((Huella $dest) -ne $archivos[$fila.ruta]){throw "No se pudo verificar $dest"}
        }
        if($frio){IniciarVentas}
        elseif(!(ApiActiva)){throw 'La API local dejó de responder.'}
        else { Write-Host 'Interfaz actualizada sin reiniciar. API local activa.' }
        AlmacenarVersion $m.version $marca
        Write-Host "Actualización correcta: $($m.version)" -ForegroundColor Green
    } catch {
        $motivo=$_.Exception.Message
        Write-Host "Error: $motivo. Restaurando..." -ForegroundColor Red
        RestaurarArchivos $plan
        throw $motivo
    }
}
$codigo=0
$trabajo=Join-Path ([IO.Path]::GetTempPath()) ('Ventas-'+[guid]::NewGuid().ToString('N'))
try {
    if (!(Test-Path (Join-Path $app 'ImagenPDF.csproj'))){throw 'Coloca el BAT y Actualizador junto a la carpeta DOTNET.'}
    CrearCarpeta $estado
    $bloqueo=[IO.File]::Open((Join-Path $estado 'actualizador.lock'),'OpenOrCreate','ReadWrite','None')
    CrearCarpeta $trabajo
    $previo=if(Test-Path $instalado){LeerJson $instalado}else{[pscustomobject]@{version='';respaldo=''}}
    if($Modo -eq 'Generar'){GenerarPaquete}
    elseif($Modo -eq 'Restaurar'){
        if(Test-Path $pendiente){$plan=LeerJson $pendiente}
        elseif($previo.respaldo -match '^\d{8}-\d{6}-\d{3}$'){$plan=LeerJson (Join-Path $estado "Respaldos\$($previo.respaldo)\respaldo.json")}
        else{throw 'No hay una versión anterior guardada.'}
        if((Read-Host "¿Restaurar código anterior a $($plan.version)? SQL no se revierte. Escribe SI") -eq 'SI'){RestaurarArchivos $plan}
    } else {
        if(Test-Path $pendiente){throw 'Hay una operación incompleta. Ejecuta RestaurarVersionAnterior.bat antes de continuar.'}
        if(!$Paquete){$Paquete=ElegirZip}
        if($Paquete){AplicarPaquete $Paquete $previo}else{Write-Host 'Cancelado sin cambios.'}
    }
} catch {
    $codigo=1
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Línea $($_.InvocationInfo.ScriptLineNumber). Revisa Actualizador\Estado y DOTNET\logs."
} finally {
    if ($bloqueo){$bloqueo.Dispose()}
    if((Test-Path -LiteralPath $trabajo) -and (Split-Path $trabajo -Leaf) -match '^Ventas-[a-f0-9]{32}$' -and
        (Resolve-Path -LiteralPath $trabajo).Path -eq [IO.Path]::GetFullPath($trabajo)){
        Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue
    }
}
exit $codigo

