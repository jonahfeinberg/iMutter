; The installer. It only installs for the person running it, so Windows never asks for an administrator.
#ifndef Version
  #define Version "1.6.1"
#endif
[Setup]
AppId={{6C1C7C1B-5E0E-4C2E-9B63-3B1E5C0B7A11}
AppName=iMutter
AppVersion={#Version}
AppVerName=iMutter
AppPublisher=Jonah Feinberg
AppPublisherURL=https://imutter.jonahfeinberg.com
DefaultDirName={localappdata}\Programs\iMutter
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19041
OutputDir=..\out
OutputBaseFilename=iMutter-Setup
SetupIconFile=..\App\Assets\icon.ico
UninstallDisplayIcon={app}\iMutter.exe
UninstallDisplayName=iMutter
Compression=lzma2/max
SolidCompression=yes
LZMANumBlockThreads=4
WizardStyle=modern
CloseApplications=force
RestartApplications=no
[Files]
Source: "..\out\app\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[InstallDelete]
Type: filesandordirs; Name: "{app}\engine"
[Icons]
Name: "{userprograms}\iMutter"; Filename: "{app}\iMutter.exe"
[Run]
Filename: "{app}\iMutter.exe"; Description: "Open iMutter"; Flags: nowait postinstall skipifsilent
Filename: "{app}\iMutter.exe"; Flags: nowait; Check: Reopens
[UninstallDelete]
Type: filesandordirs; Name: "{localappdata}\iMutter\Models"
[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "iMutter"; ValueType: none; Flags: uninsdeletevalue
[Code]
function Reopens: Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:REOPEN|0}') = '1');
end;
{ Asks the one that's running to close, and waits for it. }
procedure CloseIt;
var Code, I: Integer;
begin
  if not FileExists(ExpandConstant('{app}\iMutter.exe')) then Exit;
  if CheckForMutexes('iMutter-9F1C2A') then Exec(ExpandConstant('{app}\iMutter.exe'), '--quit', '', SW_HIDE, ewNoWait, Code);
  for I := 1 to 80 do begin
    if not CheckForMutexes('iMutter-9F1C2A') then Break;
    Sleep(100);
  end;
  Sleep(700);
end;
function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  CloseIt;
  Result := '';
end;
function InitializeUninstall: Boolean;
begin
  CloseIt;
  Result := True;
end;
procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
  if (Step = usPostUninstall) and not UninstallSilent then
    if MsgBox('Also remove my settings, history and plugins?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      DelTree(ExpandConstant('{localappdata}\iMutter'), True, True, True);
end;
