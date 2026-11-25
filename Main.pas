unit Main;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIRegClasses, uniGUIForm, Vcl.Menus, uniMainMenu,
  uniPageControl, uniGUIBaseClasses, uniPanel, uniTreeView, uniSplitter,
  uniImageList, uniImage, uniMultiItem, uniComboBox, uniStatusBar, uniLabel,
  UniGUIFrame, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf,
  FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt, Data.DB,
  FireDAC.Comp.DataSet, FireDAC.Comp.Client, uniButton, uniTimer,
  UnitKDayList, UnitKMedVal;

type
  TMainForm = class(TUniForm)
    mmMain: TUniMainMenu;
    menuApplication: TUniMenuItem;
    miChangePassword: TUniMenuItem;
    miSepApp: TUniMenuItem;
    miCloseApp: TUniMenuItem;
    menuModules: TUniMenuItem;
    menuLocations: TUniMenuItem;
    menuWindow: TUniMenuItem;
    menuView: TUniMenuItem;
    miShowTree: TUniMenuItem;
    miShowInfoWindow: TUniMenuItem;
    miShowTopBar: TUniMenuItem;
    menuHelp: TUniMenuItem;
    miReleaseNotes: TUniMenuItem;
    miSepHelp: TUniMenuItem;
    miAbout: TUniMenuItem;
    pnlTopBar: TUniPanel;
    lblTitle: TUniLabel;
    lblUser: TUniLabel;
    pnlSidebar: TUniPanel;
    pnlTreeHead: TUniPanel;
    lblTreeHead: TUniLabel;
    pnlSearchWrap: TUniContainerPanel;
    SearchEdit: TUniComboBox;
    NavTree: TUniTreeView;
    splInfo: TUniSplitter;
    pnlInfo: TUniPanel;
    pnlInfoHead: TUniPanel;
    lblInfoHead: TUniLabel;
    lblInfoHtml: TUniLabel;
    UniSplitter1: TUniSplitter;
    UniContainerPanel2: TUniContainerPanel;
    UniPageControl1: TUniPageControl;
    UniTabSheet1: TUniTabSheet;
    pnlHomeBody: TUniContainerPanel;
    lblHomeHtml: TUniLabel;
    UniStatusBar1: TUniStatusBar;
    tmClock: TUniTimer;
    tmCek: TUniTimer;
    QMenu: TFDQuery;
    QMenuClass: TFDQuery;
    QLokasi: TFDQuery;
    QNotif: TFDQuery;
    QNotifList: TFDQuery;
    QNotifAct: TFDQuery;
    DataSource1: TDataSource;
    cmdUpd: TFDCommand;
    QTimeout: TFDQuery;
    DataSource2: TDataSource;
    DataSource3: TDataSource;
    QParameter: TFDQuery;
    procedure Pendaftara1Click(Sender: TObject);
    procedure StatushasilPembayaran1Click(Sender: TObject);
    procedure UniFormKeyUp(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure Rilisnote1Click(Sender: TObject);
    procedure miAboutClick(Sender: TObject);
    procedure SearchEditChange(Sender: TObject);
    procedure SearchTree(const AText: string);
    procedure UniToolButton1Click(Sender: TObject);
    procedure UniToolButton2Click(Sender: TObject);
    procedure UniToolButton4Click(Sender: TObject);
    procedure NavTreeClick(Sender: TObject);
    procedure UniTabSheet1Close(Sender: TObject; var AllowClose: Boolean);
    procedure UniFormCreate(Sender: TObject);
    procedure TabSheetClose(Sender: TObject; var AllowClose: Boolean);
    procedure UniFormBeforeShow(Sender: TObject);
    procedure UniFormAfterShow(Sender: TObject);
    procedure Logout1Click(Sender: TObject);
    procedure Gantipassword2Click(Sender: TObject);
    procedure tmCekTimer(Sender: TObject);
    procedure UniTimer1Timer(Sender: TObject);
    procedure miShowTreeClick(Sender: TObject);
    procedure miShowInfoWindowClick(Sender: TObject);
    procedure miShowTopBarClick(Sender: TObject);
    procedure splSidebarMoved(Sender: TObject);
    procedure splInfoMoved(Sender: TObject);
    procedure pnlInfoAjaxEvent(Sender: TComponent; EventName: string;
      Params: TUniStrings);
    procedure pnlHomeBodyAjaxEvent(Sender: TComponent; EventName: string;
      Params: TUniStrings);
    procedure UniPageControl1Change(Sender: TObject);
    procedure NavTreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure NavTreeCellContextClick(ANode: TUniTreeNode; X, Y: Integer);
    procedure NavCtxOpenClick(Sender: TObject);
    procedure NavCtxRefreshClick(Sender: TObject);
    procedure InfoCtxOpenClick(Sender: TObject);
    procedure InfoCtxSettingClick(Sender: TObject);
    procedure InfoCtxRefreshClick(Sender: TObject);
    procedure LocationMenuItemClick(Sender: TObject);
    procedure ModuleMenuItemClick(Sender: TObject);
    procedure WindowHomeMenuClick(Sender: TObject);
    procedure WindowTabMenuClick(Sender: TObject);
  private
    PSString: string;
    FTreeImages: TUniNativeImageList;
    FNavPopupMenu: TUniPopupMenu;
    FInfoPopupMenu: TUniPopupMenu;
    FMenuIds: TStringList;
    FMenuGroups: TStringList;
    FMenuNames: TStringList;
    FLocIds: TStringList;
    FLocNames: TStringList;
    FLocOrgIds: TStringList;
    FLocOrgNames: TStringList;
    FSelectedInfoIdx: Integer;
    FTaskNotifEnabled: Boolean;
    FChromeInitialized: Boolean;
    FTopLogo: TUniImage;
    procedure EnsureLists;
    procedure ApplyThemeChromeJS;
    procedure UpdateSessionBanner;
    procedure PopulateLocationsMenu;
    procedure LoadNavigationTree;
    procedure RebuildModulesMenu;
    procedure RebuildWindowMenu(AClosingSheet: TUniTabSheet = nil);
    procedure OpenMenuNode(Nd: TUniTreeNode);
    procedure OpenMenuById(AMenuId: Integer);
    procedure RenderHomeOverviewHtml;
    procedure LoadInfoWindowConfig;
    procedure RenderInfoWindowHtml;
    procedure ExecuteInfoAction(AIdx: Integer);
    procedure ToggleNotifMonitoring;
    procedure UpdateSidebarLayoutState;
  public
    { Public declarations }
    frmDayList: TUniKDayList;
    frmMedVal: TUniKMedVal;
    destructor Destroy; override;
  end;

function MainForm: TMainForm;

implementation

{$R *.dfm}

uses
  uniGUIVars, MainModule, uniGUIApplication, UnitPendaftaran,
  UnitStatusHasilPembayaran, UnitLaporanHarian, UnitGantiPassword,
  UnitReleaseNotes, UnitHomeService, UnitSyslog, UnitUser, UnitPermDarah,
  UnitLapPenjualan, UnitRegisterMCU, UnitElektronikHasil, UnitAdmTest,
  ServerModule, UniGUIJSUtils, uniStrUtils, IniFiles, UnitSetting,
  UnitSetingNotif, UnitOpenLabsBrand;

function MainForm: TMainForm;
begin
  Result := TMainForm(UniMainModule.GetFormInstance(TMainForm));
end;

function HtmlEscape(const S: string): string;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
  Result := StringReplace(Result, '''', '&#39;', [rfReplaceAll]);
end;

destructor TMainForm.Destroy;
begin
  FMenuIds.Free;
  FMenuGroups.Free;
  FMenuNames.Free;
  FLocIds.Free;
  FLocNames.Free;
  FLocOrgIds.Free;
  FLocOrgNames.Free;
  inherited;
end;

procedure TMainForm.EnsureLists;
begin
  if FMenuIds = nil then
    FMenuIds := TStringList.Create;
  if FMenuGroups = nil then
    FMenuGroups := TStringList.Create;
  if FMenuNames = nil then
    FMenuNames := TStringList.Create;
  if FLocIds = nil then
    FLocIds := TStringList.Create;
  if FLocNames = nil then
    FLocNames := TStringList.Create;
  if FLocOrgIds = nil then
    FLocOrgIds := TStringList.Create;
  if FLocOrgNames = nil then
    FLocOrgNames := TStringList.Create;
end;

procedure TMainForm.ApplyThemeChromeJS;
begin
  UniSession.AddJS(
    'try {' +
    '  var apply = function() {' +
    '    var tb = document.getElementById("' + pnlTopBar.JSName + '_id");' +
    '    if (tb) {' +
    '      tb.style.background = "' + OL_TOPBAR_BG_CSS + '";' +
    '      tb.style.borderBottom = "2px solid ' + OL_PRIMARY_HEX + '";' +
    '      tb.style.borderImage = "' + OL_TOPBAR_BORDER_CSS + '";' +
    '    }' +
    '    var th = document.getElementById("' + pnlTreeHead.JSName + '_id");' +
    '    if (th) {' +
    '      th.style.background = "' + OL_PANEL_HEADER_CSS + '";' +
    '      th.style.borderLeft = "3px solid ' + OL_ACCENT_HEX + '";' +
    '    }' +
    '    var ih = document.getElementById("' + pnlInfoHead.JSName + '_id");' +
    '    if (ih) {' +
    '      ih.style.background = "' + OL_PANEL_HEADER_CSS + '";' +
    '      ih.style.borderLeft = "3px solid ' + OL_ACCENT_HEX + '";' +
    '    }' +
    '  };' +
    '  apply(); setTimeout(apply, 60);' +
    '} catch(e) {}'
  );
end;

procedure TMainForm.UpdateSessionBanner;
var
  OrgLabel, LokLabel, ViewLabel: string;
  I, OpenViews: Integer;
begin
  OrgLabel := Trim(UniMainModule.OrganisasiNama);
  if OrgLabel = '' then
    OrgLabel := 'OpenLABs';
  LokLabel := Trim(UniMainModule.LokasiNama);
  if LokLabel = '' then
    LokLabel := 'Default Location';

  ViewLabel := 'Home Overview';
  if (UniPageControl1.ActivePage <> nil) and
    (UniPageControl1.ActivePage <> UniTabSheet1) then
    ViewLabel := UniPageControl1.ActivePage.Caption;

  Caption := 'OpenLABs - [' + ViewLabel + ']';
  lblTitle.Caption := OrgLabel + ' - ' + ViewLabel;
  lblUser.Caption := UniMainModule.UserName + ' / ' + LokLabel;

  OpenViews := 0;
  for I := 0 to UniPageControl1.PageCount - 1 do
    if UniPageControl1.Pages[I] <> UniTabSheet1 then
      Inc(OpenViews);

  UniStatusBar1.Panels[0].Text := FormatDateTime('dd/mm/yyyy hh:nn', Now);
  if OpenViews > 0 then
    UniStatusBar1.Panels[1].Text := IntToStr(OpenViews) + ' Open View(s)'
  else
    UniStatusBar1.Panels[1].Text := 'Home Overview';
  UniStatusBar1.Panels[2].Text := OrgLabel + '  |  ' + LokLabel + ' (' +
    UniMainModule.UserName + ')';
end;

procedure TMainForm.PopulateLocationsMenu;
var
  Mi: TUniMenuItem;
  LocId, LocName, OrgId, OrgName: string;
begin
  EnsureLists;
  FLocIds.Clear;
  FLocNames.Clear;
  FLocOrgIds.Clear;
  FLocOrgNames.Clear;
  menuLocations.Clear;

  try
    if QLokasi.Active then
      QLokasi.Close;
    QLokasi.SQL.Text :=
      'SELECT DISTINCT l.id AS lokasi_id, l.nama AS lokasi, ' +
      'o.id AS organisasi_id, o.nama AS organisasi, al.is_default ' +
      'FROM aguser_lokasi al ' +
      'INNER JOIN lokasi l ON al.lokasi_id = l.id ' +
      'LEFT JOIN organisasi o ON l.organisasi_id = o.id ' +
      'WHERE al.user_id = :user_id ' +
      'ORDER BY al.is_default DESC, l.nama';
    QLokasi.ParamByName('user_id').AsInteger := UniMainModule.UserIdInt;
    QLokasi.Open;
    while not QLokasi.Eof do
    begin
      LocId := Trim(QLokasi.FieldByName('lokasi_id').AsString);
      LocName := Trim(QLokasi.FieldByName('lokasi').AsString);
      OrgId := Trim(QLokasi.FieldByName('organisasi_id').AsString);
      OrgName := Trim(QLokasi.FieldByName('organisasi').AsString);
      if LocName = '' then
        LocName := 'Lokasi #' + LocId;

      FLocIds.Add(LocId);
      FLocNames.Add(LocName);
      FLocOrgIds.Add(OrgId);
      FLocOrgNames.Add(OrgName);

      Mi := TUniMenuItem.Create(Self);
      Mi.Caption := LocName;
      Mi.Tag := FLocIds.Count - 1;
      Mi.CheckItem := True;
      Mi.AutoCheck := False;
      Mi.Checked := SameText(LocId, UniMainModule.LokasiId);
      Mi.OnClick := LocationMenuItemClick;
      menuLocations.Add(Mi);

      QLokasi.Next;
    end;
    QLokasi.Close;
  except
    QLokasi.Close;
  end;

  if menuLocations.Count = 0 then
  begin
    Mi := TUniMenuItem.Create(Self);
    if Trim(UniMainModule.LokasiNama) <> '' then
      Mi.Caption := UniMainModule.LokasiNama
    else
      Mi.Caption := 'Default Location';
    Mi.CheckItem := True;
    Mi.Checked := True;
    menuLocations.Add(Mi);
  end;
end;

procedure TMainForm.LocationMenuItemClick(Sender: TObject);
var
  Mi: TUniMenuItem;
  Idx, I: Integer;
begin
  if not (Sender is TUniMenuItem) then
    Exit;
  Mi := TUniMenuItem(Sender);
  Idx := Mi.Tag;
  if (FLocIds = nil) or (Idx < 0) or (Idx >= FLocIds.Count) then
    Exit;

  UniMainModule.SetSessionContext(
    UniMainModule.UserId,
    UniMainModule.UserName,
    UniMainModule.UserProfileId,
    FLocOrgIds[Idx],
    FLocOrgNames[Idx],
    FLocIds[Idx],
    FLocNames[Idx]
  );

  for I := 0 to menuLocations.Count - 1 do
    menuLocations.Items[I].Checked := (menuLocations.Items[I].Tag = Idx);

  UpdateSessionBanner;
  RenderInfoWindowHtml;
  RenderHomeOverviewHtml;
end;

procedure TMainForm.RebuildModulesMenu;
var
  I: Integer;
  CurGrp, Grp: string;
  GrpMi, SubMi, SepMi: TUniMenuItem;
begin
  menuModules.Clear;

  SubMi := TUniMenuItem.Create(Self);
  SubMi.Caption := 'Pendaftaran Pasien (Ctrl+A)';
  SubMi.OnClick := Pendaftara1Click;
  menuModules.Add(SubMi);

  SubMi := TUniMenuItem.Create(Self);
  SubMi.Caption := 'Status & Pembayaran (Ctrl+B)';
  SubMi.OnClick := StatushasilPembayaran1Click;
  menuModules.Add(SubMi);

  if (FMenuIds = nil) or (FMenuIds.Count = 0) then
    Exit;

  SepMi := TUniMenuItem.Create(Self);
  SepMi.Caption := '-';
  menuModules.Add(SepMi);

  CurGrp := '';
  GrpMi := nil;
  for I := 0 to FMenuIds.Count - 1 do
  begin
    Grp := FMenuGroups[I];
    if (GrpMi = nil) or (not SameText(Grp, CurGrp)) then
    begin
      CurGrp := Grp;
      GrpMi := TUniMenuItem.Create(Self);
      if CurGrp <> '' then
        GrpMi.Caption := CurGrp
      else
        GrpMi.Caption := 'Lainnya';
      menuModules.Add(GrpMi);
    end;
    SubMi := TUniMenuItem.Create(Self);
    SubMi.Caption := FMenuNames[I];
    SubMi.Tag := StrToIntDef(FMenuIds[I], 0);
    SubMi.OnClick := ModuleMenuItemClick;
    GrpMi.Add(SubMi);
  end;
end;

procedure TMainForm.ModuleMenuItemClick(Sender: TObject);
begin
  if Sender is TUniMenuItem then
    OpenMenuById(TUniMenuItem(Sender).Tag);
end;

procedure TMainForm.RebuildWindowMenu(AClosingSheet: TUniTabSheet = nil);
var
  I, Num: Integer;
  Ts: TUniTabSheet;
  Mi, SepMi: TUniMenuItem;
begin
  menuWindow.Clear;

  Mi := TUniMenuItem.Create(Self);
  Mi.Caption := 'Home Overview';
  Mi.OnClick := WindowHomeMenuClick;
  menuWindow.Add(Mi);

  Mi := TUniMenuItem.Create(Self);
  Mi.Caption := 'Refresh Navigation (F5)';
  Mi.OnClick := NavCtxRefreshClick;
  menuWindow.Add(Mi);

  Mi := TUniMenuItem.Create(Self);
  Mi.Caption := 'Close All Tabs';
  Mi.OnClick := UniToolButton4Click;
  menuWindow.Add(Mi);

  Num := 0;
  for I := 0 to UniPageControl1.PageCount - 1 do
  begin
    Ts := UniPageControl1.Pages[I];
    if (Ts <> UniTabSheet1) and (Ts <> AClosingSheet) then
    begin
      if Num = 0 then
      begin
        SepMi := TUniMenuItem.Create(Self);
        SepMi.Caption := '-';
        menuWindow.Add(SepMi);
      end;
      Inc(Num);
      Mi := TUniMenuItem.Create(Self);
      Mi.Caption := IntToStr(Num) + ' ' + Ts.Caption;
      Mi.Tag := NativeInt(Ts);
      Mi.CheckItem := True;
      Mi.AutoCheck := False;
      Mi.Checked := (UniPageControl1.ActivePage = Ts);
      Mi.OnClick := WindowTabMenuClick;
      menuWindow.Add(Mi);
    end;
  end;
end;

procedure TMainForm.WindowHomeMenuClick(Sender: TObject);
begin
  UniPageControl1.ActivePage := UniTabSheet1;
  UpdateSessionBanner;
  RebuildWindowMenu;
end;

procedure TMainForm.WindowTabMenuClick(Sender: TObject);
var
  I: Integer;
  TargetPtr: NativeInt;
begin
  if not (Sender is TUniMenuItem) then
    Exit;
  TargetPtr := TUniMenuItem(Sender).Tag;
  for I := 0 to UniPageControl1.PageCount - 1 do
    if NativeInt(UniPageControl1.Pages[I]) = TargetPtr then
    begin
      UniPageControl1.ActivePage := UniPageControl1.Pages[I];
      UpdateSessionBanner;
      RebuildWindowMenu;
      Break;
    end;
end;

procedure TMainForm.LoadNavigationTree;
var
  CurrentMenuID, RecordMenuID, UserProfInt: Integer;
  Node, MenuNode: TUniTreeNode;
  GrpTitle, ChildDesc, ChildIdStr: string;
begin
  EnsureLists;
  FMenuIds.Clear;
  FMenuGroups.Clear;
  FMenuNames.Clear;

  CurrentMenuID := 0;
  NavTree.Items.Clear;
  MenuNode := nil;

  if QMenu.Active then
    QMenu.Active := False;
  QMenu.ParamByName('user_profile_id').Value := UniMainModule.UserProfileId;
  QMenu.Active := True;
  try
    QMenu.First;
    while not QMenu.Eof do
    begin
      RecordMenuID := QMenu.FieldByName('menu_id').AsInteger;
      GrpTitle := Trim(QMenu.FieldByName('menu').AsString);
      ChildDesc := Trim(QMenu.FieldByName('description').AsString);
      ChildIdStr := Trim(QMenu.FieldByName('id').AsString);

      if (MenuNode = nil) or (RecordMenuID <> CurrentMenuID) then
      begin
        MenuNode := NavTree.Items.Add(nil, GrpTitle);
        MenuNode.ImageIndex := 0;
        MenuNode.SelectedIndex := 0;
        CurrentMenuID := RecordMenuID;
      end;

      Node := NavTree.Items.AddChild(MenuNode, ChildDesc);
      Node.Tag := StrToIntDef(ChildIdStr, 0);
      Node.ImageIndex := 0;
      Node.SelectedIndex := 0;

      FMenuIds.Add(ChildIdStr);
      FMenuGroups.Add(GrpTitle);
      FMenuNames.Add(ChildDesc);

      QMenu.Next;
    end;
  finally
    QMenu.Close;
  end;

  UserProfInt := StrToIntDef(UniMainModule.UserProfileId, 0);
  if UserProfInt <= 0 then
  begin
    try
      if NavTree.Items.Count > 2 then
        NavTree.Items[2].Destroy;
    except
    end;
  end;

  RebuildModulesMenu;
  RenderHomeOverviewHtml;
end;

procedure TMainForm.RenderHomeOverviewHtml;
var
  Sb: TStringBuilder;
  I: Integer;
  CurGrp, Grp, OrgLabel, LokLabel: string;
begin
  EnsureLists;
  OrgLabel := Trim(UniMainModule.OrganisasiNama);
  if OrgLabel = '' then
    OrgLabel := 'OpenLABs';
  LokLabel := Trim(UniMainModule.LokasiNama);
  if LokLabel = '' then
    LokLabel := 'Default Location';

  Sb := TStringBuilder.Create;
  try
    Sb.Append('<div style="width:100%;height:100%;overflow-y:auto;box-sizing:border-box;' +
      'padding:16px 20px;background:' + OL_PAGE_BG_HEX + ';font-family:Tahoma,''Segoe UI'',Arial,sans-serif;' +
      'font-size:12px;color:' + OL_DARK_INK_HEX + ';">');

    // Context Banner Card
    Sb.Append('<div style="background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX + ';border-top:3px solid ' + OL_PRIMARY_HEX + ';' +
      'padding:12px 16px;margin-bottom:14px;display:flex;flex-wrap:wrap;justify-content:space-between;' +
      'align-items:center;gap:10px;box-shadow:0 2px 6px rgba(6,27,44,0.05);">');
    Sb.Append('<div>' +
      '<div style="font-size:14px;font-weight:bold;color:' + OL_DARK_INK_HEX + ';">Components &amp; Workspace Overview</div>' +
      '<div style="font-size:11px;color:#64748B;margin-top:3px;">' +
      'Organisasi: <b style="color:' + OL_DARK_INK_HEX + ';">' + HtmlEscape(OrgLabel) + '</b>' +
      ' &nbsp;|&nbsp; Lokasi: <b style="color:' + OL_PRIMARY_HEX + ';">' + HtmlEscape(LokLabel) + '</b>' +
      ' &nbsp;|&nbsp; Pengguna: <b style="color:' + OL_DARK_INK_HEX + ';">' + HtmlEscape(UniMainModule.UserName) + '</b>' +
      '</div></div>');
    Sb.Append('<div style="display:flex;gap:8px;align-items:center;">' +
      '<button type="button" onclick="ajaxRequest(MainForm.pnlHomeBody,''quick_daftar'',[]);" ' +
      'style="background:' + OL_PRIMARY_HEX + ';color:#FFFFFF;border:1px solid ' + OL_PRIMARY_BORDER_HEX + ';border-radius:3px;' +
      'padding:6px 12px;font-family:Tahoma,Arial,sans-serif;font-size:11px;font-weight:bold;cursor:pointer;">' +
      'Pendaftaran (Ctrl+A)</button>' +
      '<button type="button" onclick="ajaxRequest(MainForm.pnlHomeBody,''quick_status'',[]);" ' +
      'style="background:' + OL_BTN_BG_HEX + ';color:' + OL_DARK_INK_HEX + ';border:1px solid ' + OL_BTN_BORDER_HEX + ';border-radius:3px;' +
      'padding:6px 12px;font-family:Tahoma,Arial,sans-serif;font-size:11px;font-weight:bold;cursor:pointer;">' +
      'Status &amp; Bayar (Ctrl+B)</button>' +
      '</div>');
    Sb.Append('</div>');

    // Directory of Modules grouped by category
    if FMenuIds.Count = 0 then
    begin
      Sb.Append('<div style="background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX + ';padding:18px;color:#64748B;font-size:12px;">' +
        'Tidak ada modul aktif untuk profil pengguna ini. Pilih fitur melalui menu <b>Modules</b> atau hubungi administrator.' +
        '</div>');
    end
    else
    begin
      CurGrp := #1;
      for I := 0 to FMenuIds.Count - 1 do
      begin
        Grp := FMenuGroups[I];
        if Grp = '' then
          Grp := 'Modul Utama';
        if not SameText(Grp, CurGrp) then
        begin
          if CurGrp <> #1 then
            Sb.Append('</div></div>');
          CurGrp := Grp;
          Sb.Append('<div style="background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX + ';margin-bottom:12px;">');
          Sb.Append('<div style="background:' + OL_WINDOW_HDR_CSS + ';' +
            'border-bottom:1px solid ' + OL_TOOLBAR_BORDER_HEX + ';border-left:3px solid ' + OL_PRIMARY_HEX + ';padding:6px 12px;' +
            'font-size:11px;font-weight:bold;color:' + OL_DARK_INK_HEX + ';">' + HtmlEscape(CurGrp) + '</div>');
          Sb.Append('<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(240px,1fr));">');
        end;

        Sb.Append('<div onclick="ajaxRequest(MainForm.pnlHomeBody,''open_menu'',[''id=' +
          HtmlEscape(FMenuIds[I]) + ''']);" ' +
          'onmouseover="this.style.background=''' + OL_TOOLBAR_BG_HEX + ''';" ' +
          'onmouseout="this.style.background=''#FFFFFF'';" ' +
          'style="display:flex;align-items:center;padding:8px 12px;cursor:pointer;' +
          'border-bottom:1px solid ' + OL_HOME_TILE_BORDER + ';border-right:1px solid ' + OL_HOME_TILE_BORDER + ';background:#FFFFFF;">' +
          '<span style="display:inline-flex;align-items:center;margin-right:8px;flex:0 0 16px;">' +
          BuildOpenLabsTreeCubeSvg + '</span>' +
          '<span style="font-size:12px;color:' + OL_DARK_INK_HEX + ';font-weight:normal;">' +
          HtmlEscape(FMenuNames[I]) + '</span></div>');
      end;
      if CurGrp <> #1 then
        Sb.Append('</div></div>');
    end;

    Sb.Append('<div style="font-size:11px;color:#64748B;padding:2px 2px 8px 2px;">' +
      'Pintasan keyboard: <b>Ctrl+A</b> Pendaftaran &nbsp;&middot;&nbsp; ' +
      '<b>Ctrl+B</b> Status &amp; Pembayaran &nbsp;&middot;&nbsp; ' +
      '<b>F5</b> Refresh Navigasi &nbsp;&middot;&nbsp; ' +
      '<b>Alt+A/M/L/W/V/H</b> Menu Bar' +
      '</div>');
    Sb.Append('</div>');

    lblHomeHtml.Caption := Sb.ToString;
  finally
    Sb.Free;
  end;
end;

procedure TMainForm.LoadInfoWindowConfig;
begin
  FTaskNotifEnabled := False;
  try
    if QParameter.Active then
      QParameter.Active := False;
    QParameter.ParamByName('name').Value := 'ENABLE_TASK_MAIN';
    QParameter.Active := True;
    if not QParameter.Eof then
      FTaskNotifEnabled := SameText(Trim(QParameter.FieldByName('value_char').AsString), 'Y');
    QParameter.Close;
  except
    QParameter.Close;
  end;
end;

procedure TMainForm.RenderInfoWindowHtml;
var
  Sb: TStringBuilder;
  LokLabel: string;

  procedure AddRow(AIdx: Integer; const AIcon, ATitle, ASub: string);
  var
    Bg, Fg, SubFg: string;
  begin
    if AIdx = FSelectedInfoIdx then
    begin
      Bg := OL_PRIMARY_HEX;
      Fg := '#FFFFFF';
      SubFg := OL_SPINNER_TRACK_HEX;
    end
    else
    begin
      Bg := '#FFFFFF';
      Fg := OL_DARK_INK_HEX;
      SubFg := '#64748B';
    end;
    Sb.Append('<div onclick="ajaxRequest(MainForm.pnlInfo,''sysmsg'',[''idx=' +
      IntToStr(AIdx) + ''']);" ' +
      'oncontextmenu="ajaxRequest(MainForm.pnlInfo,''sysmsg_ctx'',[''idx=' +
      IntToStr(AIdx) + ''',''x=''+event.clientX,''y=''+event.clientY]);return false;" ' +
      'style="display:flex;align-items:center;padding:4px 6px;border-bottom:1px solid #D8E5E5;' +
      'cursor:pointer;min-height:38px;background:' + Bg + ';color:' + Fg + ';">');
    Sb.Append('<img src="' + AIcon + '" width="28" height="28" style="flex:0 0 28px;margin-right:7px;"/>');
    Sb.Append('<div style="flex:1;line-height:1.2;word-wrap:break-word;">' +
      '<div style="font-weight:bold;font-size:11px;color:' + Fg + ';">' + HtmlEscape(ATitle) + '</div>' +
      '<div style="font-size:10px;color:' + SubFg + ';margin-top:1px;">' + HtmlEscape(ASub) + '</div>' +
      '</div></div>');
  end;

begin
  LokLabel := Trim(UniMainModule.LokasiNama);
  if LokLabel = '' then
    LokLabel := 'Default Location';

  Sb := TStringBuilder.Create;
  try
    Sb.Append('<div style="width:100%;height:100%;overflow-y:auto;overflow-x:hidden;' +
      'font-family:Tahoma,Arial,sans-serif;font-size:11px;background:#FFFFFF;">');

    AddRow(0, 'files/img/sysmsg_green.png?v=1',
      UniMainModule.UserName + ' - ' + LokLabel,
      'Sesi aktif (Klik: Ganti Password)');

    AddRow(1, 'files/img/sysmsg_yellow.png?v=1',
      'Pendaftaran Pasien',
      'Pintasan cepat Ctrl+A');

    AddRow(2, 'files/img/sysmsg_yellow.png?v=1',
      'Status Hasil & Pembayaran',
      'Pintasan cepat Ctrl+B');

    if FTaskNotifEnabled then
    begin
      if tmCek.Enabled then
        AddRow(3, 'files/img/sysmsg_green.png?v=1',
          'Notifikasi Hasil: Aktif',
          'Klik untuk nonaktifkan / klik kanan setting')
      else
        AddRow(3, 'files/img/sysmsg_red.png?v=1',
          'Notifikasi Hasil: Non Aktif',
          'Klik untuk aktifkan / klik kanan setting');
    end;

    Sb.Append('</div>');
    lblInfoHtml.Caption := Sb.ToString;
  finally
    Sb.Free;
  end;
end;

procedure TMainForm.ToggleNotifMonitoring;
begin
  if not FTaskNotifEnabled then
    Exit;
  tmCek.Enabled := not tmCek.Enabled;
  RenderInfoWindowHtml;
end;

procedure TMainForm.ExecuteInfoAction(AIdx: Integer);
begin
  case AIdx of
    0: Gantipassword2Click(Self);
    1: Pendaftara1Click(Self);
    2: StatushasilPembayaran1Click(Self);
    3: ToggleNotifMonitoring;
  end;
end;

procedure TMainForm.pnlInfoAjaxEvent(Sender: TComponent; EventName: string;
  Params: TUniStrings);
var
  Idx, X, Y: Integer;
begin
  if SameText(EventName, 'sysmsg_ctx') then
  begin
    Idx := StrToIntDef(Params.Values['idx'], -1);
    X := StrToIntDef(Params.Values['x'], 60);
    Y := StrToIntDef(Params.Values['y'], 300);
    if Idx >= 0 then
    begin
      FSelectedInfoIdx := Idx;
      RenderInfoWindowHtml;
    end;
    if FInfoPopupMenu <> nil then
    begin
      if FInfoPopupMenu.Items.Count > 1 then
        FInfoPopupMenu.Items[1].Enabled := FTaskNotifEnabled;
      FInfoPopupMenu.Popup(X, Y);
    end;
    Exit;
  end;

  if SameText(EventName, 'sysmsg') then
  begin
    Idx := StrToIntDef(Params.Values['idx'], -1);
    if Idx < 0 then
      Exit;
    FSelectedInfoIdx := Idx;
    RenderInfoWindowHtml;
    ExecuteInfoAction(Idx);
  end;
end;

procedure TMainForm.pnlHomeBodyAjaxEvent(Sender: TComponent; EventName: string;
  Params: TUniStrings);
var
  MenuId: Integer;
begin
  if SameText(EventName, 'quick_daftar') then
  begin
    Pendaftara1Click(Self);
    Exit;
  end;
  if SameText(EventName, 'quick_status') then
  begin
    StatushasilPembayaran1Click(Self);
    Exit;
  end;
  if SameText(EventName, 'open_menu') then
  begin
    MenuId := StrToIntDef(Params.Values['id'], 0);
    if MenuId > 0 then
      OpenMenuById(MenuId);
  end;
end;

procedure TMainForm.InfoCtxOpenClick(Sender: TObject);
begin
  ExecuteInfoAction(FSelectedInfoIdx);
end;

procedure TMainForm.InfoCtxSettingClick(Sender: TObject);
begin
  frmSetingNotif.ShowModal;
end;

procedure TMainForm.InfoCtxRefreshClick(Sender: TObject);
begin
  LoadInfoWindowConfig;
  RenderInfoWindowHtml;
end;

procedure TMainForm.OpenMenuNode(Nd: TUniTreeNode);
var
  Ts: TUniTabSheet;
  FrC: TUniFrameClass;
  Fr: TUniFrame;
  FClassName: string;
  FMissingClass: Boolean;
begin
  if (Nd = nil) or (Nd.Count > 0) then
    Exit;

  FMissingClass := False;
  ShowMask('Memuat modul...');
  UniSession.Synchronize();
  try
    Ts := TUniTabSheet(Nd.Data);
    if not Assigned(Ts) then
    begin
      Ts := TUniTabSheet.Create(Self);
      Ts.PageControl := UniPageControl1;
      Ts.Closable := True;
      Ts.OnClose := TabSheetClose;
      Ts.Tag := NativeInt(Nd);
      Ts.Caption := Nd.Text;
      Ts.ImageIndex := Nd.ImageIndex;

      if QMenuClass.Active then
        QMenuClass.Active := False;
      QMenuClass.ParamByName('id').Value := Nd.Tag;
      QMenuClass.Active := True;
      try
        FClassName := Trim(QMenuClass.FieldByName('name').AsString);
      finally
        QMenuClass.Close;
      end;

      if FClassName = '' then
      begin
        Ts.Free;
        FMissingClass := True;
      end
      else
      begin
        FrC := TUniFrameClass(FindClass(FClassName));
        Fr := FrC.Create(Ts);
        if FClassName = 'TUniKDayList' then
          frmDayList := Fr as TUniKDayList
        else if FClassName = 'TUniKMedVal' then
          frmMedVal := Fr as TUniKMedVal;

        Fr.Align := alClient;
        Fr.Parent := Ts;
        Nd.Data := Ts;
      end;
    end;
    if not FMissingClass then
    begin
      UniPageControl1.ActivePage := Ts;
      UpdateSessionBanner;
      RebuildWindowMenu;
    end;
  finally
    HideMask;
  end;

  if FMissingClass then
    ShowMessage('Kelas modul tidak ditemukan di konfigurasi menu.');
end;

procedure TMainForm.OpenMenuById(AMenuId: Integer);
var
  I: Integer;
  Nd: TUniTreeNode;
begin
  if AMenuId <= 0 then
    Exit;
  for I := 0 to NavTree.Items.Count - 1 do
  begin
    Nd := NavTree.Items[I];
    if (Nd.Count = 0) and (Nd.Tag = AMenuId) then
    begin
      NavTree.Selected := Nd;
      OpenMenuNode(Nd);
      Break;
    end;
  end;
end;

procedure TMainForm.NavTreeClick(Sender: TObject);
begin
  OpenMenuNode(NavTree.Selected);
end;

procedure TMainForm.NavTreeKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  case Key of
    VK_RETURN:
      NavCtxOpenClick(NavTree);
    VK_F5:
      NavCtxRefreshClick(NavTree);
    VK_APPS:
      if FNavPopupMenu <> nil then
        FNavPopupMenu.Popup(40, 40, NavTree);
    VK_F10:
      if (ssShift in Shift) and (FNavPopupMenu <> nil) then
        FNavPopupMenu.Popup(40, 40, NavTree);
  end;
end;

procedure TMainForm.NavTreeCellContextClick(ANode: TUniTreeNode; X, Y: Integer);
begin
  if ANode <> nil then
    NavTree.Selected := ANode;
  if FNavPopupMenu <> nil then
    FNavPopupMenu.Popup(X, Y, NavTree);
end;

procedure TMainForm.NavCtxOpenClick(Sender: TObject);
var
  Nd: TUniTreeNode;
begin
  Nd := NavTree.Selected;
  if Nd = nil then
    Exit;
  if Nd.Count > 0 then
  begin
    if Nd.Expanded then
      Nd.Collapse(False)
    else
      Nd.Expand(False);
  end
  else
    OpenMenuNode(Nd);
end;

procedure TMainForm.NavCtxRefreshClick(Sender: TObject);
begin
  LoadNavigationTree;
  UpdateSessionBanner;
end;

procedure TMainForm.TabSheetClose(Sender: TObject; var AllowClose: Boolean);
var
  Ts: TUniTabSheet;
  Nd: TUniTreeNode;
begin
  AllowClose := True;
  Ts := Sender as TUniTabSheet;
  Nd := Pointer(Ts.Tag);
  if Assigned(Nd) then
  begin
    Nd.Data := nil;
    if NavTree.Selected = Nd then
      NavTree.Selected := nil;
  end;
  RebuildWindowMenu(Ts);
end;

procedure TMainForm.UniTabSheet1Close(Sender: TObject; var AllowClose: Boolean);
begin
  AllowClose := False;
end;

procedure TMainForm.UniPageControl1Change(Sender: TObject);
begin
  UpdateSessionBanner;
  RebuildWindowMenu;
end;

procedure TMainForm.Pendaftara1Click(Sender: TObject);
begin
  frmPendaftaran.call_form := 'main';
  frmPendaftaran.ShowModal();
end;

procedure TMainForm.StatushasilPembayaran1Click(Sender: TObject);
begin
  frmStatusHasilPembayaran.ShowModal();
end;

procedure TMainForm.Gantipassword2Click(Sender: TObject);
begin
  frmGantiPassword.ShowModal();
end;

procedure TMainForm.Logout1Click(Sender: TObject);
begin
  Close;
end;

procedure TMainForm.Rilisnote1Click(Sender: TObject);
begin
  frmReleaseNote.ShowAbout(False);
end;

procedure TMainForm.miAboutClick(Sender: TObject);
begin
  frmReleaseNote.ShowAbout(True);
end;

procedure TMainForm.UpdateSidebarLayoutState;
var
  ShowTreePart, ShowInfoPart: Boolean;
begin
  ShowTreePart := miShowTree.Checked;
  ShowInfoPart := miShowInfoWindow.Checked;

  pnlTreeHead.Visible := ShowTreePart;
  pnlSearchWrap.Visible := ShowTreePart;
  NavTree.Visible := ShowTreePart;

  pnlInfo.Visible := ShowInfoPart;
  pnlInfoHead.Visible := ShowInfoPart;

  splInfo.Visible := ShowTreePart and ShowInfoPart;
  if splInfo.Visible then
    splInfo.Top := pnlInfo.Top - splInfo.Height;

  pnlSidebar.Visible := ShowTreePart or ShowInfoPart;
  UniSplitter1.Visible := pnlSidebar.Visible;
  if UniSplitter1.Visible then
    UniSplitter1.Left := pnlSidebar.Left + pnlSidebar.Width;
end;

procedure TMainForm.miShowTreeClick(Sender: TObject);
begin
  miShowTree.Checked := not miShowTree.Checked;
  UpdateSidebarLayoutState;
end;

procedure TMainForm.miShowInfoWindowClick(Sender: TObject);
begin
  miShowInfoWindow.Checked := not miShowInfoWindow.Checked;
  UpdateSidebarLayoutState;
end;

procedure TMainForm.miShowTopBarClick(Sender: TObject);
begin
  pnlTopBar.Visible := not pnlTopBar.Visible;
  miShowTopBar.Checked := pnlTopBar.Visible;
end;

procedure TMainForm.splSidebarMoved(Sender: TObject);
begin
  if pnlSidebar.Width >= 140 then
    uniGUIApplication.UniApplication.Cookies.SetCookie(
      'OpenLabsSidebarW', IntToStr(pnlSidebar.Width));
end;

procedure TMainForm.splInfoMoved(Sender: TObject);
begin
  if pnlInfo.Height >= 60 then
    uniGUIApplication.UniApplication.Cookies.SetCookie(
      'OpenLabsInfoH', IntToStr(pnlInfo.Height));
end;

procedure TMainForm.SearchEditChange(Sender: TObject);
begin
  SearchTree(SearchEdit.Text);
end;

procedure TMainForm.SearchTree(const AText: string);
var
  S, SString: string;
  I, J: Integer;
  AnyChildMatch, ParentMatch: Boolean;
  ParentNode, ChildNode: TUniTreeNode;
begin
  SString := Trim(AText);
  if SString = PSString then
    Exit;

  PSString := LowerCase(SString);
  if (Length(PSString) > 1) or (PSString = '') then
  begin
    NavTree.BeginUpdate;
    try
      NavTree.ResetData;
      for I := 0 to NavTree.Items.Count - 1 do
      begin
        ParentNode := NavTree.Items[I];
        if ParentNode.Level <> 0 then
          Continue;

        if PSString = '' then
        begin
          ParentNode.Visible := True;
          for J := 0 to ParentNode.Count - 1 do
            ParentNode.Item[J].Visible := True;
          ParentNode.Expanded := True;
        end
        else
        begin
          ParentMatch := Pos(PSString, LowerCase(ParentNode.Text)) > 0;
          AnyChildMatch := False;
          for J := 0 to ParentNode.Count - 1 do
          begin
            ChildNode := ParentNode.Item[J];
            S := LowerCase(ChildNode.Text);
            ChildNode.Visible := ParentMatch or (Pos(PSString, S) > 0);
            if ChildNode.Visible then
              AnyChildMatch := True;
          end;
          ParentNode.Visible := ParentMatch or AnyChildMatch;
          ParentNode.Expanded := ParentNode.Visible;
        end;
      end;
    finally
      NavTree.EndUpdate;
    end;
  end;
end;

procedure TMainForm.UniToolButton1Click(Sender: TObject);
begin
  NavTree.FullExpand;
end;

procedure TMainForm.UniToolButton2Click(Sender: TObject);
begin
  NavTree.FullCollapse;
end;

procedure TMainForm.UniToolButton4Click(Sender: TObject);
var
  I: Integer;
  Ts: TUniTabSheet;
begin
  for I := UniPageControl1.PageCount - 1 downto 0 do
  begin
    Ts := UniPageControl1.Pages[I];
    if Ts.Closable then
      Ts.Close;
  end;
  UniPageControl1.ActivePage := UniTabSheet1;
  UpdateSessionBanner;
  RebuildWindowMenu;
end;

procedure TMainForm.UniFormCreate(Sender: TObject);
begin
  EnsureLists;
  UniMainModule.Main := Self;
  SearchEdit.Text := '';
  FSelectedInfoIdx := 0;
  FChromeInitialized := False;
end;

procedure TMainForm.UniFormBeforeShow(Sender: TObject);
var
  LblClose1, LblClose2: TUniLabel;
  BulletPath, BulletOpenPath: string;
  Mi: TUniMenuItem;
  SavedSideW, SavedInfoH: Integer;
begin
  EnsureLists;

  if not FChromeInitialized then
  begin
    FChromeInitialized := True;

    if UniApplication.ScreenWidth > 600 then
      Self.ClientWidth := UniApplication.ScreenWidth;
    if UniApplication.ScreenHeight > 400 then
      Self.ClientHeight := UniApplication.ScreenHeight;

    SavedSideW := StrToIntDef(
      Trim(uniGUIApplication.UniApplication.Cookies.GetCookie('OpenLabsSidebarW')), 0);
    if (SavedSideW >= 140) and (SavedSideW <= 420) then
      pnlSidebar.Width := SavedSideW;
    UniSplitter1.Left := pnlSidebar.Left + pnlSidebar.Width;

    SavedInfoH := StrToIntDef(
      Trim(uniGUIApplication.UniApplication.Cookies.GetCookie('OpenLabsInfoH')), 0);
    if (SavedInfoH >= 60) and (SavedInfoH <= Self.ClientHeight - 180) then
      pnlInfo.Height := SavedInfoH;
    pnlInfo.Top := pnlSidebar.Height - pnlInfo.Height;
    splInfo.Top := pnlInfo.Top - splInfo.Height;

    NavTree.OnKeyDown := NavTreeKeyDown;
    NavTree.OnCellContextClick := NavTreeCellContextClick;
    NavTree.ClientEvents.ExtEvents.Values['cellcontextmenu'] :=
      'function cellcontextmenu(sender, td, cellIndex, record, tr, rowIndex, e, eOpts) { e.stopEvent(); }';
    NavTree.ClientEvents.ExtEvents.Values['itemcontextmenu'] :=
      'function itemcontextmenu(sender, record, item, index, e, eOpts) { e.stopEvent(); }';
    NavTree.ClientEvents.ExtEvents.Values['containercontextmenu'] :=
      'function containercontextmenu(sender, e, eOpts) { e.stopEvent(); }';

    if FNavPopupMenu = nil then
    begin
      FNavPopupMenu := TUniPopupMenu.Create(Self);
      Mi := TUniMenuItem.Create(FNavPopupMenu);
      Mi.Caption := 'Buka Modul (Enter)';
      Mi.OnClick := NavCtxOpenClick;
      FNavPopupMenu.Items.Add(Mi);

      Mi := TUniMenuItem.Create(FNavPopupMenu);
      Mi.Caption := 'Expand All';
      Mi.OnClick := UniToolButton1Click;
      FNavPopupMenu.Items.Add(Mi);

      Mi := TUniMenuItem.Create(FNavPopupMenu);
      Mi.Caption := 'Collapse All';
      Mi.OnClick := UniToolButton2Click;
      FNavPopupMenu.Items.Add(Mi);

      Mi := TUniMenuItem.Create(FNavPopupMenu);
      Mi.Caption := '-';
      FNavPopupMenu.Items.Add(Mi);

      Mi := TUniMenuItem.Create(FNavPopupMenu);
      Mi.Caption := 'Tutup Semua Tab';
      Mi.OnClick := UniToolButton4Click;
      FNavPopupMenu.Items.Add(Mi);

      Mi := TUniMenuItem.Create(FNavPopupMenu);
      Mi.Caption := 'Refresh Navigasi (F5)';
      Mi.OnClick := NavCtxRefreshClick;
      FNavPopupMenu.Items.Add(Mi);
    end;

    if FInfoPopupMenu = nil then
    begin
      FInfoPopupMenu := TUniPopupMenu.Create(Self);
      Mi := TUniMenuItem.Create(FInfoPopupMenu);
      Mi.Caption := 'Jalankan Aksi';
      Mi.OnClick := InfoCtxOpenClick;
      FInfoPopupMenu.Items.Add(Mi);

      Mi := TUniMenuItem.Create(FInfoPopupMenu);
      Mi.Caption := 'Pengaturan Timeout Notifikasi...';
      Mi.OnClick := InfoCtxSettingClick;
      FInfoPopupMenu.Items.Add(Mi);

      Mi := TUniMenuItem.Create(FInfoPopupMenu);
      Mi.Caption := '-';
      FInfoPopupMenu.Items.Add(Mi);

      Mi := TUniMenuItem.Create(FInfoPopupMenu);
      Mi.Caption := 'Refresh Information window';
      Mi.OnClick := InfoCtxRefreshClick;
      FInfoPopupMenu.Items.Add(Mi);
    end;

    if FTreeImages = nil then
    begin
      FTreeImages := TUniNativeImageList.Create(Self);
      BulletPath := ExtractFilePath(Application.ExeName) + 'files\img\tree_bullet.png';
      BulletOpenPath := ExtractFilePath(Application.ExeName) + 'files\img\tree_bullet_open.png';
      if FileExists(BulletPath) then
        FTreeImages.AddImageFile(BulletPath);
      if FileExists(BulletOpenPath) then
        FTreeImages.AddImageFile(BulletOpenPath);
      NavTree.Images := FTreeImages;
    end;

    LblClose1 := TUniLabel.Create(Self);
    LblClose1.Parent := pnlTreeHead;
    LblClose1.SetBounds(pnlTreeHead.Width - 15, 1, 12, 14);
    LblClose1.Anchors := [akTop, akRight];
    LblClose1.Caption := #215;
    LblClose1.ParentFont := False;
    LblClose1.Font.Color := clWhite;
    LblClose1.Font.Height := -12;
    LblClose1.Font.Style := [fsBold];
    LblClose1.Cursor := crHandPoint;
    LblClose1.OnClick := miShowTreeClick;

    LblClose2 := TUniLabel.Create(Self);
    LblClose2.Parent := pnlInfoHead;
    LblClose2.SetBounds(pnlInfoHead.Width - 15, 1, 12, 14);
    LblClose2.Anchors := [akTop, akRight];
    LblClose2.Caption := #215;
    LblClose2.ParentFont := False;
    LblClose2.Font.Color := clWhite;
    LblClose2.Font.Height := -12;
    LblClose2.Font.Style := [fsBold];
    LblClose2.Cursor := crHandPoint;
    LblClose2.OnClick := miShowInfoWindowClick;

    lblUser.Font.Color := OL_PRIMARY_COLOR;
    pnlTreeHead.Color := OL_PRIMARY_COLOR;
    pnlInfoHead.Color := OL_PRIMARY_COLOR;

    FTopLogo := TUniImage.Create(Self);
    FTopLogo.Parent := pnlTopBar;
    FTopLogo.SetBounds(pnlTopBar.Width - 150, 5, 140, 36);
    FTopLogo.Anchors := [akTop, akRight];
    FTopLogo.AutoSize := False;
    FTopLogo.ClientEvents.UniEvents.Values['beforeInit'] :=
      BuildBeforeInitHtmlJs(BuildOpenLabsTopLogoSvg('olMainTopLogo', 140, 36));
  end;

  PopulateLocationsMenu;
  LoadInfoWindowConfig;
  RenderInfoWindowHtml;
  LoadNavigationTree;
  RebuildWindowMenu;
  UpdateSessionBanner;
end;

procedure TMainForm.UniFormAfterShow(Sender: TObject);
begin
  ApplyThemeChromeJS;
end;

procedure TMainForm.UniFormKeyUp(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if (Key = 65) and (Shift = [ssCtrl]) then
    Pendaftara1Click(Self)
  else if (Key = 66) and (Shift = [ssCtrl]) then
    StatushasilPembayaran1Click(Self);
end;

procedure TMainForm.UniTimer1Timer(Sender: TObject);
begin
  UniStatusBar1.Panels[0].Text := FormatDateTime('dd/mm/yyyy hh:nn', Now);
end;

procedure TMainForm.tmCekTimer(Sender: TObject);
var
  ValidateOn: string;
  Timeout: Integer;
begin
  try
    Timeout := 2;
    if QTimeout.Active then
      QTimeout.Active := False;
    QTimeout.ParamByName('user_id').Value := UniMainModule.UserId;
    QTimeout.Active := True;
    if QTimeout.RecordCount > 0 then
      Timeout := QTimeout.FieldByName('value').AsInteger;

    UniSession.Synchronize();

    if QNotifList.Active then
      QNotifList.Active := False;
    QNotifList.ParamByName('user_id').Value := UniMainModule.UserId;
    QNotifList.Active := True;

    if QNotifList.RecordCount > 0 then
    begin
      QNotifList.First;
      while not QNotifList.Eof do
      begin
        ValidateOn := '';
        if QNotif.Active then
          QNotif.Active := False;
        QNotif.ParamByName('user_id').Value := UniMainModule.UserId;
        QNotif.ParamByName('noreg').Value :=
          QNotifList.FieldByName('noreg').AsString;
        QNotif.Active := True;

        if QNotif.RecordCount > 0 then
        begin
          QNotif.First;
          while not QNotif.Eof do
          begin
            if QNotifAct.Active then
              QNotifAct.Active := False;
            QNotifAct.ParamByName('ID').Value :=
              QNotif.FieldByName('ID').AsString;
            QNotifAct.ParamByName('VALIDATE_ON').Value :=
              QNotif.FieldByName('VALIDATE_ON').AsString;
            QNotifAct.Active := True;

            if QNotifAct.RecordCount > 0 then
            begin
              QNotifAct.First;
              if QNotifAct.FieldByName('flag').AsString = '' then
                UniSession.AddJS('Ext.toast({html: "Hasil pasien <strong>' +
                  QNotifAct.FieldByName('NAMA').AsString + '</strong><div style=' +
                  QuotedStr('color:' + OL_PRIMARY_HEX) + '> ' + QNotifAct.FieldByName('test_nm').AsString +
                  ' <strong>' + QNotifAct.FieldByName('result_value').AsString + '</strong> ' +
                  QNotifAct.FieldByName('unit').AsString + ' ref:' +
                  QNotifAct.FieldByName('ref_range').AsString +
                  '</div>", header: false, autoCloseDelay: ' +
                  IntToStr(Timeout * 1000) + '})')
              else
                UniSession.AddJS('Ext.toast({html: "Hasil pasien <strong>' +
                  QNotifAct.FieldByName('NAMA').AsString + '</strong><div style=' +
                  QuotedStr('color:' + OL_ACCENT_HEX) + '> ' + QNotifAct.FieldByName('test_nm').AsString +
                  ' <strong>' + QNotifAct.FieldByName('result_value').AsString + '</strong> ' +
                  QNotifAct.FieldByName('unit').AsString + ' ref:' +
                  QNotifAct.FieldByName('ref_range').AsString +
                  '</div>", header: false, autoCloseDelay: ' +
                  IntToStr(Timeout * 1000) + '})');

              UniSession.Synchronize();
              ValidateOn := QNotifAct.FieldByName('validate_on').AsString;
              QNotifAct.Next;
              Sleep(2000);
            end;
            QNotif.Next;
          end;
        end;

        if ValidateOn <> '' then
        begin
          if cmdUpd.Active then
            cmdUpd.Active := False;
          cmdUpd.CommandText.Text :=
            'UPDATE notifikasi SET last_result_detail_id = ' +
            QuotedStr(ValidateOn) + ' WHERE user_id = ' +
            QuotedStr(UniMainModule.UserId) +
            ' AND noreg = ' + QuotedStr(QNotifList.FieldByName('noreg').AsString) + ' ;';
          cmdUpd.Execute();
        end;

        QNotifList.Next;
      end;
    end;
  except
  end;
end;

initialization

RegisterClass(TUniSplitter);
RegisterAppFormClass(TMainForm);

end.
