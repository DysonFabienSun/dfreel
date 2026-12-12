[Setup]
AppId={{0F1865C6-F1C5-414F-9917-393721C9A78E}
AppName=DFReel
AppVersion={#AppVersion}
AppPublisher=DFReel
AppPublisherURL=https://github.com/DysonFabienSun/dfreel
DefaultDirName={localappdata}\Programs\DFReel
PrivilegesRequired=lowest
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
MinVersion=10.0.22000
UninstallDisplayIcon={app}\DFReel.exe
SetupIconFile={#PayloadDir}\assets\dfreel.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "explorer"; Description: "Add DFReel to Open with and Windows Default apps"; Flags: unchecked

[Files]
Source: "{#PayloadDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\DFSuite\DFReel"; Filename: "{app}\DFReel.exe"; WorkingDir: "{app}"

[Run]
Filename: "{app}\DFReel.exe"; Description: "Launch DFReel"; Flags: nowait postinstall skipifsilent

[Code]
procedure UpdateExplorerRegistration(RegisterPlayer: Boolean);
var
  Script, Arguments: String;
  Status: Integer;
begin
  if RegisterPlayer then
  begin
    Script := 'register-file-assoc.ps1';
    Arguments := '-UsePrebuiltLauncher';
  end
  else
  begin
    Script := 'unregister-file-assoc.ps1';
    Arguments := '-OnlyIfOwned';
  end;

  Arguments := '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' +
    ExpandConstant('{app}\setup\') + Script + '" ' + Arguments;
  if not Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'), Arguments,
    '', SW_HIDE, ewWaitUntilTerminated, Status) or (Status <> 0) then
  begin
    Log('DFReel Explorer registration script failed: ' + Script);
    SuppressibleMsgBox('Could not update DFReel''s Explorer registration.', mbError, MB_OK, IDOK);
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    UpdateExplorerRegistration(WizardIsTaskSelected('explorer'));
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
    UpdateExplorerRegistration(False);
end;
