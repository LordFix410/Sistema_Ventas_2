#ifndef WebDir
  #define WebDir "Instalador\Web"
#endif
#define MyAppName "Sistema de Ventas"
#define MyAppVersion "1.12.15"
#define MyAppExeName "SistemaVentas.exe"

[Setup]
AppId={{B9E568FA-813D-4C75-AAB6-78A886523111}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
DefaultDirName={localappdata}\Programs\SistemaVentas
DefaultGroupName={#MyAppName}
OutputDir=Instalador\Salida
OutputBaseFilename=SistemaDeVentas-Setup-{#MyAppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
UninstallDisplayIcon={app}\{#MyAppExeName}
ArchitecturesAllowed=x86 x64

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "Crear acceso directo en el escritorio"; GroupDescription: "Accesos directos:"; Flags: unchecked

[Files]
Source: "CapaPresentacion\bin\Release\*"; DestDir: "{app}"; Excludes: "servidor-web.txt,conexion.txt,conexion.ejemplo.txt,query.sql,*.pdb"; Flags: ignoreversion recursesubdirs createallsubdirs
; Plantilla de referencia. El asistente crea conexion.txt con los datos ingresados.
Source: "CapaPresentacion\conexion.ejemplo.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "PASOS_USUARIO_SQL_SERVER.txt"; DestDir: "{app}"; DestName: "LEEME_CONFIGURACION_SQL.txt"; Flags: ignoreversion

Source: "{#WebDir}\*.dll"; DestDir: "{app}\Servidor"; Flags: ignoreversion recursesubdirs; Check: InstallWeb
Source: "{#WebDir}\ImagenPDF.exe"; DestDir: "{app}\Servidor"; Flags: ignoreversion; Check: InstallWeb
Source: "{#WebDir}\ImagenPDF.*.json"; DestDir: "{app}\Servidor"; Flags: ignoreversion; Check: InstallWeb
Source: "{#WebDir}\wwwroot\*"; DestDir: "{app}\Servidor\wwwroot"; Flags: ignoreversion recursesubdirs; Check: InstallWeb
Source: "Instalador\ServidorLocal.ps1"; DestDir: "{app}\Servidor"; Flags: ignoreversion; Check: InstallWeb
Source: "DOTNET\ConfigurarImagenes.*"; DestDir: "{app}\Servidor"; Flags: ignoreversion; Check: InstallWeb

[Icons]
Name: "{group}\Iniciar servidor local"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\Servidor\ServidorLocal.ps1"""; WorkingDir: "{app}\Servidor"; Check: InstallWeb
Name: "{group}\Configurar imágenes"; Filename: "{app}\Servidor\ConfigurarImagenes.bat"; Check: InstallWeb
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Abrir {#MyAppName}"; WorkingDir: "{app}"; Flags: postinstall nowait skipifsilent; Check: ShouldLaunchApplication

[Code]
var
  RolePage, ServerPage, KeepPage: TInputOptionWizardPage;
  WebPage: TInputQueryWizardPage;
  ImagesPage: TInputDirWizardPage;
  ConnectionPage: TInputQueryWizardPage;
  ConnectionSaved: Boolean;

function IsServer: Boolean;
begin
  Result := RolePage.SelectedValueIndex = 1;
end;

function InstallWeb: Boolean;
begin
  Result := IsServer and (ServerPage.SelectedValueIndex = 1);
end;

function HasSQL: Boolean;
begin
  Result := FileExists(ExpandConstant('{app}\conexion.txt'));
end;

function KeepSQL: Boolean;
begin
  Result := HasSQL and (KeepPage.SelectedValueIndex = 0);
end;

function ReadConfig(Path: String): String;
var
  Lines: TArrayOfString;
begin
  Result := '';
  if LoadStringsFromFile(Path, Lines) then
    if GetArrayLength(Lines) > 0 then Result := Trim(Lines[0]);
end;

procedure InitializeWizard();
var
  PreviousImages: String;
begin
  RolePage := CreateInputOptionPage(wpSelectDir, 'Tipo de equipo',
    '¿Qué función tiene esta computadora?', 'Solo el servidor guarda las fotos originales.', True, False);
  RolePage.Add('Cliente · caja o equipo que consulta al servidor');
  RolePage.Add('Servidor · equipo que ejecuta DOTNET y guarda las fotos');
  RolePage.SelectedValueIndex := StrToIntDef(GetPreviousData('Role', '0'), 0);
  ServerPage := CreateInputOptionPage(RolePage.ID, 'Servicio web del servidor',
    'Elige cómo ejecutar DOTNET en el puerto 5170.',
    'Si ya usas el ZIP o Cloudflare conserva tu lanzador. Para una instalación nueva necesitas ASP.NET Core 5 y la base de datos preparada.', True, False);
  ServerPage.Add('Conservar DOTNET existente y mi forma de actualizar por ZIP');
  ServerPage.Add('Instalar web local y crear acceso Iniciar servidor local');
  ServerPage.SelectedValueIndex := StrToIntDef(GetPreviousData('Web', '0'), 0);
  KeepPage := CreateInputOptionPage(ServerPage.ID, 'Conexión existente',
    'Se encontró conexion.txt.', 'Puedes actualizar el sistema sin volver a escribir la contraseña.', True, False);
  KeepPage.Add('Conservar la conexión actual');
  KeepPage.Add('Cambiar la conexión SQL');
  KeepPage.SelectedValueIndex := 0;
  ConnectionPage := CreateInputQueryPage(KeepPage.ID,
    'Conexión con la base de datos',
    'Indica dónde está SQL Server y las credenciales de la aplicación.',
    'La contraseña se guardará en conexion.txt junto al programa. No compartas ni subas ese archivo.');
  ConnectionPage.Add('IP o nombre del servidor (sin puerto):', False);
  ConnectionPage.Add('Puerto TCP:', False);
  ConnectionPage.Add('Usuario de SQL Server:', False);
  ConnectionPage.Add('Contraseña de SQL Server:', True);
  ConnectionPage.Values[1] := '1433';
  ConnectionPage.Values[2] := 'ventas_app2';
  WebPage := CreateInputQueryPage(ConnectionPage.ID, 'Servicio de fotos',
    'Dirección del equipo que ejecuta DOTNET.',
    'Ejemplo http://192.168.1.10:5170 o la dirección HTTPS del servidor. No necesitas una carpeta compartida.');
  WebPage.Add('Dirección web del servidor de confianza:', False);
  ImagesPage := CreateInputDirPage(WebPage.ID,
    'Fotos de productos', 'Selecciona una carpeta permanente en el equipo que ejecuta DOTNET.',
    'Se guardarán en la subcarpeta productos. Elige una ubicación fuera del programa y de DOTNET. Reinicia el servidor web después del cambio.',
    False, '');
  ImagesPage.Add('Carpeta de imágenes del servidor web:');
  if not RegQueryStringValue(HKCU, 'Software\LibreriaDigital', 'Imagenes', PreviousImages) then
    PreviousImages := GetEnv('ProductImages__Path');
  if PreviousImages = '' then PreviousImages := ExpandConstant('{localappdata}\LibreriaDigital\imagenes_dotnet');
  ImagesPage.Values[0] := PreviousImages;
  ConnectionSaved := False;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := ((PageID = ServerPage.ID) and not IsServer) or
    ((PageID = KeepPage.ID) and not HasSQL) or
    ((PageID = ConnectionPage.ID) and KeepSQL) or
    ((PageID = WebPage.ID) and IsServer) or
    ((PageID = ImagesPage.ID) and not IsServer);
end;

procedure RegisterPreviousData(PreviousDataKey: Integer);
begin
  SetPreviousData(PreviousDataKey, 'Role', IntToStr(RolePage.SelectedValueIndex));
  SetPreviousData(PreviousDataKey, 'Web', IntToStr(ServerPage.SelectedValueIndex));
end;

procedure CurPageChanged(CurPageID: Integer);
var
  Host: String;
begin
  if (CurPageID = WebPage.ID) and (WebPage.Values[0] = '') then
  begin
    Host := ReadConfig(ExpandConstant('{app}\servidor-web.txt'));
    if (Host <> '') and (Host <> 'http://localhost:5170') then WebPage.Values[0] := Host
    else if not KeepSQL then
      WebPage.Values[0] := 'http://' + Trim(ConnectionPage.Values[0]) + ':5170';
  end;
end;

function WebAddress: String;
begin
  if IsServer then Result := 'http://localhost:5170'
  else Result := Trim(WebPage.Values[0]);
  if (Result <> '') and (Copy(Result, Length(Result), 1) = '/') then Delete(Result, Length(Result), 1);
end;

function ValidAddress: Boolean;
var
  Host, Port: String;
  I, P: Integer;
begin
  Result := False;
  Host := Lowercase(WebAddress);
  if Pos('https://', Host) = 1 then Delete(Host, 1, 8)
  else if Pos('http://', Host) = 1 then Delete(Host, 1, 7)
  else Exit;
  P := Pos(':', Host);
  if P > 0 then
  begin
    Port := Copy(Host, P + 1, Length(Host));
    if (StrToIntDef(Port, 0) < 1) or (StrToIntDef(Port, 0) > 65535) then Exit;
    for I := 1 to Length(Port) do if Pos(Port[I], '0123456789') = 0 then Exit;
    Delete(Host, P, Length(Host));
  end;
  for I := 1 to Length(Host) do
    if Pos(Host[I], 'abcdefghijklmnopqrstuvwxyz0123456789.-') = 0 then Exit;
  Result := (Host <> '') and (Host <> '.') and (Pos('..', Host) = 0);
end;

function QuoteConnectionValue(Value: String): String;
begin
  StringChangeEx(Value, '"', '""', True);
  Result := '"' + Value + '"';
end;

function SQLText: String;
var
  Stream: Variant;
begin
  if KeepSQL then
  begin
    Stream := CreateOleObject('ADODB.Stream');
    Stream.Charset := 'utf-8';
    Stream.Open;
    Stream.LoadFromFile(ExpandConstant('{app}\conexion.txt'));
    Result := Stream.ReadText(-1);
    Result := Trim(Result);
    Stream.Close;
  end
  else
    Result := 'Data Source=' + QuoteConnectionValue(Trim(ConnectionPage.Values[0]) + ',' + Trim(ConnectionPage.Values[1])) +
      ';Initial Catalog=DBSISTEMA_VENTA' +
      ';User ID=' + QuoteConnectionValue(Trim(ConnectionPage.Values[2])) +
      ';Password=' + QuoteConnectionValue(ConnectionPage.Values[3]) +
      ';Encrypt=False;TrustServerCertificate=True;';
end;

function EndsWith(Value, Suffix: String): Boolean;
begin
  Result := Copy(Value, Length(Value) - Length(Suffix) + 1, Length(Suffix)) = Suffix;
end;

function CheckSQL: Boolean;
var
  DB: Variant;
  Value: String;
begin
  Result := False;
  try
    Value := SQLText;
    if EndsWith(Value, 'Encrypt=False;TrustServerCertificate=True;') then
      Delete(Value, Length(Value) - Length('Encrypt=False;TrustServerCertificate=True;') + 1, Length(Value));
    DB := CreateOleObject('ADODB.Connection');
    DB.ConnectionTimeout := 4;
    DB.Open('Provider=SQLOLEDB;' + Value);
    DB.Close;
    Result := True;
  except
    Result := False;
  end;
end;

function CheckWeb: Boolean;
var
  Request: Variant;
  Body: String;
begin
  Result := False;
  try
    Request := CreateOleObject('WinHttp.WinHttpRequest.5.1');
    Request.SetTimeouts(2500, 2500, 2500, 3500);
    Request.Open('GET', WebAddress + '/api/productos/sesion', False);
    Request.Send;
    Body := Request.ResponseText;
    Result := (Request.Status = 200) and (Pos('"autenticado"', Body) > 0);
  except
    Result := False;
  end;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  Puerto: Integer;
  ImageDir: String;
begin
  Result := True;
  if (CurPageID = WebPage.ID) and not ValidAddress then
  begin
    MsgBox('Indica una dirección como http://192.168.1.10:5170 sin rutas adicionales.', mbError, MB_OK);
    Result := False;
    Exit;
  end;
  if CurPageID = wpReady then
  begin
    if not CheckSQL then
      Result := MsgBox('No se pudo comprobar SQL con el proveedor de Windows. Revisa servidor, usuario y base. ¿Instalar de todos modos?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES;
    if Result and not InstallWeb then
      if not CheckWeb then
        Result := MsgBox('El servicio de fotos no responde en ' + WebAddress + '. Las ventas requieren SQL. ¿Continuar sin fotos por ahora?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES;
    Exit;
  end;
  if CurPageID = ImagesPage.ID then
  begin
    ImageDir := AddBackslash(ExpandFileName(Trim(ImagesPage.Values[0])));
    if (Trim(ImagesPage.Values[0]) = '') or
       (Pos(Lowercase(AddBackslash(ExpandConstant('{app}'))), Lowercase(ImageDir)) = 1) or
       (Pos('\dotnet\', Lowercase(ImageDir)) > 0) then
    begin
      MsgBox('Elige una carpeta fuera de DOTNET y de la instalación de Forms.', mbError, MB_OK);
      Result := False;
      Exit;
    end;
    if not ForceDirectories(ImageDir + 'productos') then
    begin
      MsgBox('No se pudo crear la carpeta productos. Elige otra ubicación.', mbError, MB_OK);
      Result := False;
      Exit;
    end;
    ImagesPage.Values[0] := RemoveBackslashUnlessRoot(ImageDir);
  end;
  if CurPageID = ConnectionPage.ID then
  begin
    if Trim(ConnectionPage.Values[0]) = '' then
    begin
      MsgBox('Escribe la IP o el nombre del servidor SQL Server.', mbError, MB_OK);
      Result := False;
      Exit;
    end;

    Puerto := StrToIntDef(Trim(ConnectionPage.Values[1]), 0);
    if (Puerto < 1) or (Puerto > 65535) then
    begin
      MsgBox('El puerto debe ser un número entre 1 y 65535.', mbError, MB_OK);
      Result := False;
      Exit;
    end;

    if Trim(ConnectionPage.Values[2]) = '' then
    begin
      MsgBox('Escribe el usuario de SQL Server.', mbError, MB_OK);
      Result := False;
      Exit;
    end;

    if ConnectionPage.Values[3] = '' then
    begin
      MsgBox('Escribe la contraseña de SQL Server.', mbError, MB_OK);
      Result := False;
      Exit;
    end;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ConnectionLines: TArrayOfString;
begin
  if CurStep = ssPostInstall then
  begin
    if IsServer then
      if not RegWriteStringValue(HKCU, 'Software\LibreriaDigital', 'Imagenes', ImagesPage.Values[0]) then
      MsgBox('No se pudo guardar la ruta de las fotos. Usa ConfigurarImagenes.bat en el servidor.', mbError, MB_OK);
    SetArrayLength(ConnectionLines, 1);
    ConnectionSaved := KeepSQL;
    if not ConnectionSaved then
    begin
      ConnectionLines[0] := SQLText;
      ConnectionSaved := SaveStringsToUTF8FileWithoutBOM(
        ExpandConstant('{app}\conexion.txt'), ConnectionLines, False);
    end;
    ConnectionLines[0] := WebAddress;
    if not SaveStringsToUTF8FileWithoutBOM(ExpandConstant('{app}\servidor-web.txt'), ConnectionLines, False) then
    begin
      ConnectionSaved := False;
      MsgBox('No se pudo guardar servidor-web.txt.', mbError, MB_OK);
      Exit;
    end;
    if not ConnectionSaved then
      MsgBox('No se pudo guardar conexion.txt. Ejecuta el instalador en una carpeta donde tu usuario pueda escribir.', mbError, MB_OK);
  end;
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo, MemoTypeInfo,
  MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
begin
  if InstallWeb then Result := 'Servidor con web local incluida'
  else if IsServer then Result := 'Servidor con DOTNET existente (ZIP)'
  else Result := 'Equipo cliente';
  Result := Result + NewLine + 'Servicio de fotos: ' + WebAddress;
  if IsServer then Result := Result + NewLine + 'Fotos: ' + AddBackslash(ImagesPage.Values[0]) + 'productos';
  if KeepSQL then Result := Result + NewLine + 'Se conserva conexion.txt'
  else Result := Result + NewLine + 'SQL: ' + ConnectionPage.Values[0] + ',' + ConnectionPage.Values[1];
  Result := Result + NewLine + NewLine + MemoDirInfo + NewLine + MemoTasksInfo;
end;

function ShouldLaunchApplication(): Boolean;
begin
  Result := ConnectionSaved;
end;
