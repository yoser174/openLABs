unit MainModule;

interface

uses
  uniGUIMainModule, SysUtils, Classes, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Error, FireDAC.UI.Intf, FireDAC.Phys.Intf, FireDAC.Stan.Def,
  FireDAC.Stan.Pool, FireDAC.Stan.Async, FireDAC.Phys, FireDAC.Phys.PG,
  FireDAC.Phys.PGDef, FireDAC.ConsoleUI.Wait, FireDAC.Comp.UI, Data.DB,
  FireDAC.Comp.Client, FireDAC.VCLUI.Wait, Main, uniGUIBaseClasses,
  uniGUIClasses, uniImageList, uniGUITypes, Winapi.Windows;

type
  TUniMainModule = class(TUniGUIMainModule)
    FDConnection1: TFDConnection;
    FDGUIxWaitCursor1: TFDGUIxWaitCursor;
    FDPhysPGDriverLink1: TFDPhysPGDriverLink;
    NativeIcons: TUniNativeImageList;
    procedure UniGUIMainModuleCreate(Sender: TObject);
  private
    { Private declarations }
    FUserId: string;
    FUserName: string;
    FUserProfileId: string;
    FOrganisasiId: string;
    FOrganisasiNama: string;
    FLokasiId: string;
    FLokasiNama: string;
    procedure InitNativeIcons;
    function ReadSessionValue(var ACache: string; const ACookieName: string): string;
    function GetUserId: string;
    function GetUserName: string;
    function GetUserProfileId: string;
    function GetOrganisasiId: string;
    function GetOrganisasiNama: string;
    function GetLokasiId: string;
    function GetLokasiNama: string;
  public
    { Public declarations }
    Main: TMainForm;
    procedure AfterConstruction; override;
    procedure SetSessionContext(const AUserId, AUserName, AUserProfileId,
      AOrganisasiId, AOrganisasiNama, ALokasiId, ALokasiNama: string);
    function UserProfileIdInt: Integer;
    function UserIdInt: Integer;
    property UserId: string read GetUserId;
    property UserName: string read GetUserName;
    property UserProfileId: string read GetUserProfileId;
    property OrganisasiId: string read GetOrganisasiId;
    property OrganisasiNama: string read GetOrganisasiNama;
    property LokasiId: string read GetLokasiId;
    property LokasiNama: string read GetLokasiNama;
  end;

function UniMainModule: TUniMainModule;

implementation

{$R *.dfm}

uses
  UniGUIVars, ServerModule, uniGUIApplication, UnitDbConfig;

function UniMainModule: TUniMainModule;
begin
  Result := TUniMainModule(UniApplication.UniMainModule)
end;

procedure TUniMainModule.AfterConstruction;
begin
  inherited;
  if UniServerModule <> nil then
    ServerMessages.Assign(UniServerModule.ServerMessages);
end;

function TUniMainModule.ReadSessionValue(var ACache: string;
  const ACookieName: string): string;
begin
  if ACache = '' then
    ACache := uniGUIApplication.UniApplication.Cookies.GetCookie(ACookieName);
  Result := ACache;
end;

function TUniMainModule.GetUserId: string;
begin
  Result := ReadSessionValue(FUserId, 'UserId');
end;

function TUniMainModule.GetUserName: string;
begin
  Result := ReadSessionValue(FUserName, 'UserName');
end;

function TUniMainModule.GetUserProfileId: string;
begin
  Result := ReadSessionValue(FUserProfileId, 'user_profile_id');
end;

function TUniMainModule.GetOrganisasiId: string;
begin
  Result := ReadSessionValue(FOrganisasiId, 'OrganisasiId');
end;

function TUniMainModule.GetOrganisasiNama: string;
begin
  Result := ReadSessionValue(FOrganisasiNama, 'OrganisasiNama');
end;

function TUniMainModule.GetLokasiId: string;
begin
  Result := ReadSessionValue(FLokasiId, 'LokasiId');
end;

function TUniMainModule.GetLokasiNama: string;
begin
  Result := ReadSessionValue(FLokasiNama, 'LokasiNama');
end;

procedure TUniMainModule.SetSessionContext(const AUserId, AUserName,
  AUserProfileId, AOrganisasiId, AOrganisasiNama, ALokasiId,
  ALokasiNama: string);
begin
  FUserId := AUserId;
  FUserName := AUserName;
  FUserProfileId := AUserProfileId;
  FOrganisasiId := AOrganisasiId;
  FOrganisasiNama := AOrganisasiNama;
  FLokasiId := ALokasiId;
  FLokasiNama := ALokasiNama;

  uniGUIApplication.UniApplication.Cookies.SetCookie('UserId', AUserId);
  uniGUIApplication.UniApplication.Cookies.SetCookie('UserName', AUserName);
  uniGUIApplication.UniApplication.Cookies.SetCookie('user_profile_id', AUserProfileId);
  uniGUIApplication.UniApplication.Cookies.SetCookie('OrganisasiId', AOrganisasiId);
  uniGUIApplication.UniApplication.Cookies.SetCookie('OrganisasiNama', AOrganisasiNama);
  uniGUIApplication.UniApplication.Cookies.SetCookie('LokasiId', ALokasiId);
  uniGUIApplication.UniApplication.Cookies.SetCookie('LokasiNama', ALokasiNama);
end;

function TUniMainModule.UserProfileIdInt: Integer;
begin
  Result := StrToIntDef(UserProfileId, 0);
end;

function TUniMainModule.UserIdInt: Integer;
begin
  Result := StrToIntDef(UserId, 0);
end;

procedure TUniMainModule.InitNativeIcons;
begin
  NativeIcons.Clear;
  NativeIcons.AddIconCls('save', uicoFontAwesomeSolid);         // 0: Simpan / Save
  NativeIcons.AddIconCls('plus', uicoFontAwesomeSolid);         // 1: Tambah / Baru / Add
  NativeIcons.AddIconCls('edit', uicoFontAwesomeSolid);         // 2: Edit / Ubah
  NativeIcons.AddIconCls('trash-alt', uicoFontAwesomeSolid);    // 3: Hapus / Delete
  NativeIcons.AddIconCls('times', uicoFontAwesomeSolid);        // 4: Batal / Clear / Tutup / Close
  NativeIcons.AddIconCls('search', uicoFontAwesomeSolid);       // 5: Cari / Lookup
  NativeIcons.AddIconCls('print', uicoFontAwesomeSolid);        // 6: Print / Cetak
  NativeIcons.AddIconCls('barcode', uicoFontAwesomeSolid);      // 7: Print Label / Barcode
  NativeIcons.AddIconCls('download', uicoFontAwesomeSolid);     // 8: Download / Download Report / Download Hasil
  NativeIcons.AddIconCls('file-export', uicoFontAwesomeSolid);  // 9: Export
  NativeIcons.AddIconCls('envelope', uicoFontAwesomeSolid);     // 10: Kirim Email
  NativeIcons.AddIconCls('play', uicoFontAwesomeSolid);         // 11: Start
  NativeIcons.AddIconCls('stop', uicoFontAwesomeSolid);         // 12: Stop
  NativeIcons.AddIconCls('sync-alt', uicoFontAwesomeSolid);     // 13: Kirim ulang ke LIS / Refresh
  NativeIcons.AddIconCls('filter', uicoFontAwesomeSolid);       // 14: Filter
  NativeIcons.AddIconCls('eye', uicoFontAwesomeSolid);          // 15: View / Preview / Tampilkan
  NativeIcons.AddIconCls('bullhorn', uicoFontAwesomeSolid);     // 16: Laporkan
  NativeIcons.AddIconCls('minus', uicoFontAwesomeSolid);        // 17: Remove item (-)
  NativeIcons.AddIconCls('tags', uicoFontAwesomeSolid);         // 18: Harga
  NativeIcons.AddIconCls('chart-line', uicoFontAwesomeSolid);   // 19: Evol. chart
end;

procedure TUniMainModule.UniGUIMainModuleCreate(Sender: TObject);
var
  DbConfig: TDbConfig;
begin
  // Session threads inherit the Windows regional settings, but the app code
  // assumes '.' as decimal separator (hard-coded '0.00' defaults, BCD output).
  // Align both the RTL and the uniGUI session format settings.
  SysUtils.FormatSettings := TFormatSettings.Create('en-US');
  PFmtSettings^ := SysUtils.FormatSettings;
  DbConfig := ReadDbConfig;
  if DbConfig.VendorLib <> '' then
  begin
    // libpq butuh libssl/libcrypto/libintl/libiconv di folder yang sama.
    SetDllDirectory(PChar(ExtractFileDir(DbConfig.VendorLib)));
    FDPhysPGDriverLink1.VendorLib := DbConfig.VendorLib;
  end;
  ApplyDbConfig(DbConfig, FDConnection1);
  try
    FDConnection1.Open;
    DbLog('main module connect OK');
  except
    on E: Exception do
      DbLog('main module connect FAIL: ' + E.Message);
  end;
  InitNativeIcons;
end;

initialization

RegisterMainModuleClass(TUniMainModule);

end.
