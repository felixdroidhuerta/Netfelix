#define AppName "Netfelix"
#define AppVersion "0.1.0"
#define AppExe "netfelix.exe"

[Setup]
AppId={{6BE9545E-73B3-4E24-B2E9-6EE17895A64B}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName=Netfelix {#AppVersion}
AppPublisher=Netfelix
DefaultDirName={localappdata}\Programs\Netfelix
DefaultGroupName=Netfelix
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=Netfelix-Setup-{#AppVersion}-win64
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
WizardImageFile=wizard-large.bmp
WizardSmallImageFile=wizard-small.bmp
DisableWelcomePage=no
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "Crear acceso directo en el escritorio"; GroupDescription: "Accesos directos:"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "netsy-card.bmp"; Flags: dontcopy

[Icons]
Name: "{group}\Netfelix"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\Netfelix"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "Iniciar Netfelix"; Flags: nowait postinstall skipifsilent

[Code]
var
  NetsyPage: TWizardPage;
  NetsyImage: TBitmapImage;
  NetsyTitle: TNewStaticText;
  NetsyMessage: TNewStaticText;

procedure InitializeWizard;
begin
  WizardForm.WelcomeLabel1.Caption := '¡Hola! Soy Netsy';
  WizardForm.WelcomeLabel2.Caption :=
    'Te acompaño para instalar Netfelix. En unos pasos podrás añadir y sincronizar tus listas M3U y W3U.' + #13#10#13#10 +
    'Pulsa Siguiente y lo preparamos juntos.';

  NetsyPage := CreateCustomPage(wpWelcome, 'Netsy te acompaña', 'Tu guía durante la instalación');

  ExtractTemporaryFile('netsy-card.bmp');
  NetsyImage := TBitmapImage.Create(NetsyPage.Surface);
  NetsyImage.Parent := NetsyPage.Surface;
  NetsyImage.Left := 0;
  NetsyImage.Top := 8;
  NetsyImage.Width := 164;
  NetsyImage.Height := 214;
  NetsyImage.Stretch := True;
  NetsyImage.Bitmap.LoadFromFile(ExpandConstant('{tmp}\netsy-card.bmp'));

  NetsyTitle := TNewStaticText.Create(NetsyPage.Surface);
  NetsyTitle.Parent := NetsyPage.Surface;
  NetsyTitle.Left := 178;
  NetsyTitle.Top := 16;
  NetsyTitle.Width := NetsyPage.SurfaceWidth - 180;
  NetsyTitle.Height := 52;
  NetsyTitle.AutoSize := False;
  NetsyTitle.WordWrap := True;
  NetsyTitle.Font.Style := [fsBold];
  NetsyTitle.Font.Size := 12;
  NetsyTitle.Caption := '¡Vamos a preparar Netfelix!';

  NetsyMessage := TNewStaticText.Create(NetsyPage.Surface);
  NetsyMessage.Parent := NetsyPage.Surface;
  NetsyMessage.Left := 178;
  NetsyMessage.Top := 76;
  NetsyMessage.Width := NetsyPage.SurfaceWidth - 180;
  NetsyMessage.Height := 172;
  NetsyMessage.AutoSize := False;
  NetsyMessage.WordWrap := True;
  NetsyMessage.Caption :=
    '1. Elige la carpeta donde vivirá la aplicación.' + #13#10#13#10 +
    '2. Decide si quieres un acceso directo en el escritorio.' + #13#10#13#10 +
    '3. Instala y abre Netfelix.' + #13#10#13#10 +
    'Tus listas guardadas se conservarán al actualizar.';
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpSelectDir then
    WizardForm.PageDescriptionLabel.Caption := 'Netsy: te propongo una carpeta de tu usuario. Puedes cambiarla.'
  else if CurPageID = wpSelectTasks then
    WizardForm.PageDescriptionLabel.Caption := 'Netsy: marca el acceso directo si quieres abrir Netfelix desde el escritorio.'
  else if CurPageID = wpReady then
    WizardForm.PageDescriptionLabel.Caption := 'Netsy: ya está todo listo. Pulsa Instalar para continuar.'
  else if CurPageID = wpInstalling then
    WizardForm.PageDescriptionLabel.Caption := 'Netsy: estoy copiando la aplicación. Tardaré un momento.'
  else if CurPageID = wpFinished then
    WizardForm.PageDescriptionLabel.Caption := 'Netsy: ¡listo! Abre Netfelix y sincroniza tu primera lista.';
end;
