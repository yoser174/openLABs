unit UnitMapTindakanInfinity;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,
  System.Classes, Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls,
  Data.DB, FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Stan.Async, FireDAC.DApt, FireDAC.Comp.DataSet, FireDAC.Comp.Client,
  uniGUITypes, uniGUIAbstractClasses, uniGUIClasses, uniGUIFrame,
  uniGUIBaseClasses, uniPanel, uniSplitter, uniPageControl, uniButton,
  uniLabel, uniEdit, uniCheckBox, uniMultiItem, uniComboBox,
  uniBasicGrid, uniDBGrid;

type
  TUniMapTindakanInfinity = class(TUniFrame)
    pnlTop: TUniContainerPanel;
    btnSyncMaster: TUniButton;
    btnAutoSuggest: TUniButton;
    btnRefresh: TUniButton;
    pcMain: TUniPageControl;
    tsMap: TUniTabSheet;
    pnlLeft: TUniContainerPanel;
    pnlLeftFilter: TUniContainerPanel;
    lblCariTindakan: TUniLabel;
    edCariTindakan: TUniEdit;
    btnCariTindakan: TUniButton;
    lblFilterTindakan: TUniLabel;
    cbFilterTindakan: TUniComboBox;
    grdTindakan: TUniDBGrid;
    splMain: TUniSplitter;
    pnlRight: TUniContainerPanel;
    pnlRightHeader: TUniContainerPanel;
    lblSelectedTindakan: TUniLabel;
    pnlAddMap: TUniContainerPanel;
    lblMapRTests: TUniLabel;
    edMapRTests: TUniEdit;
    lblMapTestName: TUniLabel;
    edMapTestName: TUniEdit;
    btnSimpanMap: TUniButton;
    lblAddHint: TUniLabel;
    pnlMapped: TUniContainerPanel;
    pnlMappedHdr: TUniContainerPanel;
    lblMappedTitle: TUniLabel;
    pnlMapActions: TUniContainerPanel;
    btnApproveOne: TUniButton;
    btnApproveAll: TUniButton;
    btnDeleteMap: TUniButton;
    grdMapping: TUniDBGrid;
    splRight: TUniSplitter;
    pnlPicker: TUniContainerPanel;
    pnlPickerTop: TUniContainerPanel;
    lblPickerTitle: TUniLabel;
    edCariPicker: TUniEdit;
    btnCariPicker: TUniButton;
    btnAddPicked: TUniButton;
    grdInfPicker: TUniDBGrid;
    tsInfMaster: TUniTabSheet;
    pnlInfTop: TUniContainerPanel;
    lblCariInf: TUniLabel;
    edCariInf: TUniEdit;
    btnCariInf: TUniButton;
    pnlInfEditor: TUniContainerPanel;
    lblInfRTests: TUniLabel;
    edInfRTests: TUniEdit;
    lblInfTestName: TUniLabel;
    edInfTestName: TUniEdit;
    cbInfActive: TUniCheckBox;
    lblInfReagentCode: TUniLabel;
    edInfReagentCode: TUniEdit;
    lblInfReagentName: TUniLabel;
    edInfReagentName: TUniEdit;
    lblInfReagentPerTest: TUniLabel;
    edInfReagentPerTest: TUniEdit;
    lblInfUnitCost: TUniLabel;
    edInfUnitCost: TUniEdit;
    cbInfCalculated: TUniCheckBox;
    cbInfBillable: TUniCheckBox;
    lblInfPanelMode: TUniLabel;
    cbInfPanelMode: TUniComboBox;
    lblInfPanelGroup: TUniLabel;
    edInfPanelGroup: TUniEdit;
    lblInfTestsPerBottle: TUniLabel;
    edInfTestsPerBottle: TUniEdit;
    cbInfManualKit: TUniCheckBox;
    btnInfNew: TUniButton;
    btnInfSave: TUniButton;
    btnInfDelete: TUniButton;
    grdInfMaster: TUniDBGrid;
    QTindakan: TFDQuery;
    dsTindakan: TDataSource;
    QMapping: TFDQuery;
    dsMapping: TDataSource;
    QInfPicker: TFDQuery;
    dsInfPicker: TDataSource;
    QInfMaster: TFDQuery;
    dsInfMaster: TDataSource;
    QExec: TFDQuery;
    procedure UniFrameCreate(Sender: TObject);
    procedure UniFrameReady(Sender: TObject);
    procedure btnSyncMasterClick(Sender: TObject);
    procedure btnAutoSuggestClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnCariTindakanClick(Sender: TObject);
    procedure edCariTindakanKeyPress(Sender: TObject; var Key: Char);
    procedure cbFilterTindakanChange(Sender: TObject);
    procedure edMapInputKeyPress(Sender: TObject; var Key: Char);
    procedure btnSimpanMapClick(Sender: TObject);
    procedure grdMappingCellClick(Column: TUniDBGridColumn);
    procedure btnApproveOneClick(Sender: TObject);
    procedure btnApproveAllClick(Sender: TObject);
    procedure btnDeleteMapClick(Sender: TObject);
    procedure edCariPickerKeyPress(Sender: TObject; var Key: Char);
    procedure btnCariPickerClick(Sender: TObject);
    procedure btnAddPickedClick(Sender: TObject);
    procedure grdInfPickerDblClick(Sender: TObject);
    procedure btnCariInfClick(Sender: TObject);
    procedure edCariInfKeyPress(Sender: TObject; var Key: Char);
    procedure btnInfNewClick(Sender: TObject);
    procedure btnInfSaveClick(Sender: TObject);
    procedure btnInfDeleteClick(Sender: TObject);
    procedure cbInfCalculatedClick(Sender: TObject);
    procedure pcMainChange(Sender: TObject);
  private
    FIsLoading: Boolean;
    FSelectedTestId: string;
    FSelectedKode: string;
    FSelectedNama: string;

    function CurrentActor: string;
    procedure ShowToast(const AMsg: string);
    procedure UpdateSelectedHeader;

    procedure LoadTindakan;
    procedure LoadMappingsForSelected;
    procedure LoadInfPicker;
    procedure LoadInfMaster;
    procedure ClearMapInputs(AFocusRTests: Boolean = True);
    procedure ClearInfEditor;
    procedure UpsertManualMapping(const ARTests, ATestName: string);

    procedure DeleteMapCallback(Sender: TComponent; Res: Integer);
    procedure DeleteInfCallback(Sender: TComponent; Res: Integer);
    procedure QTindakanAfterScroll(DataSet: TDataSet);
    procedure QInfMasterAfterScroll(DataSet: TDataSet);
    procedure OnNumericDataSetAfterOpen(DataSet: TDataSet);
  public
    { Public declarations }
  end;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitUtils;

function JsStrEscape(const S: string): string;
begin
  Result := StringReplace(S, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
  Result := StringReplace(Result, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
end;

procedure TUniMapTindakanInfinity.ShowToast(const AMsg: string);
begin
  UniSession.AddJS(
    'Ext.toast({html: "' + JsStrEscape(AMsg) + '", header: false, autoCloseDelay: 3500});'
  );
end;

function TUniMapTindakanInfinity.CurrentActor: string;
begin
  Result := Trim(UniMainModule.UserName);
  if Result = '' then
    Result := 'openlab';
end;

procedure TUniMapTindakanInfinity.UniFrameCreate(Sender: TObject);
begin
  QTindakan.Connection := UniMainModule.FDConnection1;
  QTindakan.AfterScroll := QTindakanAfterScroll;
  QMapping.Connection := UniMainModule.FDConnection1;
  QMapping.AfterOpen := OnNumericDataSetAfterOpen;
  QInfPicker.Connection := UniMainModule.FDConnection1;
  QInfMaster.Connection := UniMainModule.FDConnection1;
  QInfMaster.AfterScroll := QInfMasterAfterScroll;
  QInfMaster.AfterOpen := OnNumericDataSetAfterOpen;
  QExec.Connection := UniMainModule.FDConnection1;
end;

procedure TUniMapTindakanInfinity.OnNumericDataSetAfterOpen(DataSet: TDataSet);
begin
  ApplyThousandSeparators(DataSet);
end;

procedure TUniMapTindakanInfinity.UniFrameReady(Sender: TObject);
begin
  LoadTindakan;
  LoadInfMaster;
end;

procedure TUniMapTindakanInfinity.ClearMapInputs(AFocusRTests: Boolean);
begin
  edMapRTests.Text := '';
  edMapTestName.Text := '';
  if AFocusRTests and edMapRTests.CanFocus then
    edMapRTests.SetFocus;
end;

procedure TUniMapTindakanInfinity.ClearInfEditor;
begin
  edInfRTests.Text := '';
  edInfTestName.Text := '';
  edInfReagentCode.Text := '';
  edInfReagentName.Text := '';
  edInfReagentPerTest.Text := '1';
  edInfUnitCost.Text := '0';
  cbInfCalculated.Checked := False;
  cbInfBillable.Checked := True;
  cbInfActive.Checked := True;
  cbInfPanelMode.ItemIndex := 0;
  edInfPanelGroup.Text := '';
  edInfTestsPerBottle.Text := '0';
  cbInfManualKit.Checked := False;
  if edInfRTests.CanFocus then
    edInfRTests.SetFocus;
end;

procedure TUniMapTindakanInfinity.UpdateSelectedHeader;
var
  ActiveCnt, DraftCnt: Integer;
  CodeLabel: string;
begin
  if FSelectedTestId = '' then
  begin
    lblSelectedTindakan.Caption :=
      'Pilih pemeriksaan (lis.test) di panel kiri untuk memulai mapping';
    Exit;
  end;

  ActiveCnt := 0;
  DraftCnt := 0;
  if QTindakan.Active and (not QTindakan.IsEmpty) then
  begin
    ActiveCnt := StrToIntDef(Trim(QTindakan.FieldByName('active_map_cnt').AsString), 0);
    DraftCnt := StrToIntDef(Trim(QTindakan.FieldByName('draft_map_cnt').AsString), 0);
  end;

  CodeLabel := FSelectedKode;
  if CodeLabel = '' then
    CodeLabel := FSelectedTestId;

  lblSelectedTindakan.Caption := Format(
    'Test SIMRS (lis.test): [%s] %s   |   Ter-map: %d aktif, %d draft',
    [CodeLabel, FSelectedNama, ActiveCnt, DraftCnt]
  );
end;

procedure TUniMapTindakanInfinity.LoadTindakan;
var
  PrevId, Q, WhereSql: string;
begin
  PrevId := FSelectedTestId;
  Q := Trim(edCariTindakan.Text);

  WhereSql :=
    'WHERE t.aktif = ''Y'' ' +
    'AND (:q = '''' OR COALESCE(t.kode, '''') ILIKE :pat OR COALESCE(t.nama, '''') ILIKE :pat OR t.id ILIKE :pat) ';

  case cbFilterTindakan.ItemIndex of
    1: WhereSql := WhereSql +
      'AND NOT EXISTS (SELECT 1 FROM lis.test_infinity_map x ' +
      'WHERE x.test_id = t.id AND x.status = ''ACTIVE'') ';
    2: WhereSql := WhereSql +
      'AND EXISTS (SELECT 1 FROM lis.test_infinity_map x ' +
      'WHERE x.test_id = t.id AND x.status = ''ACTIVE'') ';
    3: WhereSql := WhereSql +
      'AND EXISTS (SELECT 1 FROM lis.test_infinity_map x ' +
      'WHERE x.test_id = t.id AND x.status = ''DRAFT'') ';
  end;

  FIsLoading := True;
  try
    QTindakan.Close;
    QTindakan.SQL.Text :=
      'SELECT t.id::varchar(100) AS test_id, ' +
      'COALESCE(NULLIF(BTRIM(t.kode), ''''), t.id)::varchar(20) AS kode, ' +
      'COALESCE(NULLIF(BTRIM(t.nama), ''''), t.id)::varchar(255) AS nama, ' +
      'COALESCE(agg.active_cnt, 0)::int AS active_map_cnt, ' +
      'COALESCE(agg.draft_cnt, 0)::int AS draft_map_cnt ' +
      'FROM lis.test t ' +
      'LEFT JOIN (' +
      '  SELECT test_id, ' +
      '    COUNT(*) FILTER (WHERE status = ''ACTIVE'') AS active_cnt, ' +
      '    COUNT(*) FILTER (WHERE status = ''DRAFT'') AS draft_cnt ' +
      '  FROM lis.test_infinity_map ' +
      '  GROUP BY test_id' +
      ') agg ON agg.test_id = t.id ' +
      WhereSql +
      'ORDER BY COALESCE(agg.active_cnt, 0) DESC, COALESCE(agg.draft_cnt, 0) DESC, ' +
      'COALESCE(t.nama, t.kode, t.id) ASC ' +
      'LIMIT 1500';
    QTindakan.ParamByName('q').AsString := Q;
    QTindakan.ParamByName('pat').AsString := '%' + Q + '%';
    QTindakan.Open;

    if (PrevId <> '') and (not QTindakan.IsEmpty) then
      QTindakan.Locate('test_id', PrevId, []);
  finally
    FIsLoading := False;
  end;

  if QTindakan.IsEmpty then
  begin
    FSelectedTestId := '';
    FSelectedKode := '';
    FSelectedNama := '';
    UpdateSelectedHeader;
    QMapping.Close;
    LoadInfPicker;
  end
  else
  begin
    FSelectedTestId := QTindakan.FieldByName('test_id').AsString;
    FSelectedKode := QTindakan.FieldByName('kode').AsString;
    FSelectedNama := QTindakan.FieldByName('nama').AsString;
    UpdateSelectedHeader;
    LoadMappingsForSelected;
    LoadInfPicker;
  end;
end;

procedure TUniMapTindakanInfinity.LoadMappingsForSelected;
begin
  FIsLoading := True;
  try
    QMapping.Close;
    if FSelectedTestId = '' then
      Exit;

    QMapping.SQL.Text :=
      'SELECT mp.id, mp.test_id::varchar(100) AS test_id, ' +
      'mp.r_tests::varchar(100) AS r_tests, ' +
      'im.test_name::varchar(255) AS test_name, ' +
      'mp.status::varchar(20) AS status, ' +
      'mp.mapping_source::varchar(20) AS mapping_source ' +
      'FROM lis.test_infinity_map mp ' +
      'JOIN lis.infinity_test_master im ON im.r_tests = mp.r_tests ' +
      'WHERE mp.test_id = :tid ' +
      'ORDER BY CASE mp.status WHEN ''ACTIVE'' THEN 1 WHEN ''DRAFT'' THEN 2 ELSE 3 END, ' +
      'mp.r_tests ASC';
    QMapping.ParamByName('tid').AsString := FSelectedTestId;
    QMapping.Open;
  finally
    FIsLoading := False;
  end;
end;

procedure TUniMapTindakanInfinity.LoadInfPicker;
var
  Q: string;
begin
  Q := Trim(edCariPicker.Text);
  FIsLoading := True;
  try
    QInfPicker.Close;
    QInfPicker.SQL.Text :=
      'SELECT im.r_tests::varchar(100) AS r_tests, ' +
      'im.test_name::varchar(255) AS test_name ' +
      'FROM lis.infinity_test_master im ' +
      'WHERE im.is_active = true ' +
      '  AND (:tid = '''' OR NOT EXISTS (' +
      '    SELECT 1 FROM lis.test_infinity_map mp ' +
      '    WHERE mp.test_id = :tid AND mp.r_tests = im.r_tests' +
      '  )) ' +
      '  AND (:q = '''' OR im.r_tests ILIKE :pat OR im.test_name ILIKE :pat) ' +
      'ORDER BY im.test_name ASC, im.r_tests ASC ' +
      'LIMIT 500';
    QInfPicker.ParamByName('tid').AsString := FSelectedTestId;
    QInfPicker.ParamByName('q').AsString := Q;
    QInfPicker.ParamByName('pat').AsString := '%' + Q + '%';
    QInfPicker.Open;
  finally
    FIsLoading := False;
  end;
end;

procedure TUniMapTindakanInfinity.LoadInfMaster;
var
  Q: string;
begin
  Q := Trim(edCariInf.Text);
  FIsLoading := True;
  try
    QInfMaster.Close;
    QInfMaster.SQL.Text :=
      'SELECT im.r_tests::varchar(100) AS r_tests, ' +
      'im.test_name::varchar(255) AS test_name, ' +
      'COALESCE(im.reagent_code, '''')::varchar(50) AS reagent_code, ' +
      'COALESCE(im.reagent_name, '''')::varchar(255) AS reagent_name, ' +
      'im.reagent_per_test, COALESCE(im.unit_cost, 0.00)::numeric(14,2) AS unit_cost, ' +
      'im.is_calculated, im.is_billable, im.is_active, ' +
      'COALESCE(im.is_manual_kit, false) AS is_manual_kit, ' +
      'COALESCE(im.panel_billing_mode, ''PER_TEST'')::varchar(24) AS panel_billing_mode, ' +
      'COALESCE(im.panel_group_code, '''')::varchar(40) AS panel_group_code, ' +
      'COALESCE(im.tests_per_bottle, 0)::int AS tests_per_bottle, ' +
      'COUNT(mp.id) FILTER (WHERE mp.status = ''ACTIVE'')::int AS mapped_cnt ' +
      'FROM lis.infinity_test_master im ' +
      'LEFT JOIN lis.test_infinity_map mp ON mp.r_tests = im.r_tests ' +
      'WHERE (:q = '''' OR im.r_tests ILIKE :pat OR im.test_name ILIKE :pat ' +
      '  OR im.reagent_name ILIKE :pat OR im.reagent_code ILIKE :pat) ' +
      'GROUP BY im.r_tests, im.test_name, im.reagent_code, im.reagent_name, ' +
      '  im.reagent_per_test, im.unit_cost, im.is_calculated, im.is_billable, im.is_active, ' +
      '  im.is_manual_kit, im.panel_billing_mode, im.panel_group_code, im.tests_per_bottle ' +
      'ORDER BY im.r_tests ASC ' +
      'LIMIT 1000';
    QInfMaster.ParamByName('q').AsString := Q;
    QInfMaster.ParamByName('pat').AsString := '%' + Q + '%';
    QInfMaster.Open;
  finally
    FIsLoading := False;
  end;
end;

procedure TUniMapTindakanInfinity.QTindakanAfterScroll(DataSet: TDataSet);
begin
  if FIsLoading or (not QTindakan.Active) or QTindakan.IsEmpty then
    Exit;
  FSelectedTestId := QTindakan.FieldByName('test_id').AsString;
  FSelectedKode := QTindakan.FieldByName('kode').AsString;
  FSelectedNama := QTindakan.FieldByName('nama').AsString;
  UpdateSelectedHeader;
  LoadMappingsForSelected;
  LoadInfPicker;
end;

procedure TUniMapTindakanInfinity.grdMappingCellClick(Column: TUniDBGridColumn);
begin
  if FIsLoading or (not QMapping.Active) or QMapping.IsEmpty then
    Exit;
  edMapRTests.Text := QMapping.FieldByName('r_tests').AsString;
  edMapTestName.Text := QMapping.FieldByName('test_name').AsString;
end;

procedure TUniMapTindakanInfinity.QInfMasterAfterScroll(DataSet: TDataSet);
begin
  if FIsLoading or (not QInfMaster.Active) or QInfMaster.IsEmpty then
    Exit;
  edInfRTests.Text := QInfMaster.FieldByName('r_tests').AsString;
  edInfTestName.Text := QInfMaster.FieldByName('test_name').AsString;
  edInfReagentCode.Text := QInfMaster.FieldByName('reagent_code').AsString;
  edInfReagentName.Text := QInfMaster.FieldByName('reagent_name').AsString;
  edInfReagentPerTest.Text := FormatFloat('0.###', QInfMaster.FieldByName('reagent_per_test').AsFloat, TFormatSettings.Invariant);
  edInfUnitCost.Text := FormatFloat('0.##', QInfMaster.FieldByName('unit_cost').AsFloat, TFormatSettings.Invariant);
  cbInfCalculated.Checked := QInfMaster.FieldByName('is_calculated').AsBoolean;
  cbInfBillable.Checked := QInfMaster.FieldByName('is_billable').AsBoolean;
  cbInfActive.Checked := QInfMaster.FieldByName('is_active').AsBoolean;
  if SameText(QInfMaster.FieldByName('panel_billing_mode').AsString, 'PANEL_ANCHOR') then
    cbInfPanelMode.ItemIndex := 1
  else if SameText(QInfMaster.FieldByName('panel_billing_mode').AsString, 'PANEL_MEMBER_INCLUDED') then
    cbInfPanelMode.ItemIndex := 2
  else
    cbInfPanelMode.ItemIndex := 0;
  edInfPanelGroup.Text := QInfMaster.FieldByName('panel_group_code').AsString;
  edInfTestsPerBottle.Text := IntToStr(QInfMaster.FieldByName('tests_per_bottle').AsInteger);
  cbInfManualKit.Checked := QInfMaster.FieldByName('is_manual_kit').AsBoolean;
end;

procedure TUniMapTindakanInfinity.cbInfCalculatedClick(Sender: TObject);
begin
  if cbInfCalculated.Checked then
  begin
    cbInfBillable.Checked := False;
    edInfReagentPerTest.Text := '0';
  end;
end;

procedure TUniMapTindakanInfinity.pcMainChange(Sender: TObject);
begin
  if pcMain.ActivePage = tsInfMaster then
    LoadInfMaster
  else
    LoadInfPicker;
end;

procedure TUniMapTindakanInfinity.btnSyncMasterClick(Sender: TObject);
var
  InfCnt: Integer;
begin
  ShowMask('Menyinkronkan master test Infinity dari recap...');
  UniSession.Synchronize();
  try
    QExec.Close;
    QExec.SQL.Text := 'SELECT lis.fn_sync_infinity_test_master() AS cnt';
    QExec.Open;
    InfCnt := StrToIntDef(Trim(QExec.FieldByName('cnt').AsString), 0);
    QExec.Close;

    LoadTindakan;
    LoadInfMaster;
    ShowToast(Format('Sync selesai: %d test Infinity diproses.', [InfCnt]));
  finally
    HideMask;
  end;
end;

procedure TUniMapTindakanInfinity.btnAutoSuggestClick(Sender: TObject);
var
  Cnt: Integer;
begin
  ShowMask('Menjalankan auto-suggest mapping lis.test <-> Infinity...');
  UniSession.Synchronize();
  try
    QExec.Close;
    QExec.SQL.Text := 'SELECT lis.fn_suggest_tindakan_infinity_map(75.0, 5) AS cnt';
    QExec.Open;
    Cnt := StrToIntDef(Trim(QExec.FieldByName('cnt').AsString), 0);
    QExec.Close;
    LoadTindakan;
    ShowToast(Format('Auto-suggest selesai: %d draft baru ditambahkan.', [Cnt]));
  finally
    HideMask;
  end;
end;

procedure TUniMapTindakanInfinity.btnRefreshClick(Sender: TObject);
begin
  LoadTindakan;
  LoadInfMaster;
end;

procedure TUniMapTindakanInfinity.btnCariTindakanClick(Sender: TObject);
begin
  LoadTindakan;
end;

procedure TUniMapTindakanInfinity.edCariTindakanKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    LoadTindakan;
  end;
end;

procedure TUniMapTindakanInfinity.cbFilterTindakanChange(Sender: TObject);
begin
  LoadTindakan;
end;

procedure TUniMapTindakanInfinity.UpsertManualMapping(const ARTests, ATestName: string);
var
  RTest, TName, Actor: string;
begin
  if FSelectedTestId = '' then
  begin
    ShowMessage('Pilih pemeriksaan (lis.test) di panel kiri terlebih dahulu.');
    Exit;
  end;

  RTest := Trim(ARTests);
  TName := Trim(ATestName);
  if RTest = '' then
  begin
    ShowMessage('Kode internal Infinity (r_tests) wajib diisi.');
    Exit;
  end;
  if TName = '' then
    TName := RTest;

  Actor := CurrentActor;

  QExec.Close;
  QExec.SQL.Text :=
    'INSERT INTO lis.infinity_test_master ' +
    '  (r_tests, test_name, source, is_active, created_by, updated_by, updated_at) ' +
    'VALUES ' +
    '  (:r_tests, :test_name, ''MANUAL'', true, :actor, :actor, CURRENT_TIMESTAMP) ' +
    'ON CONFLICT (r_tests) DO NOTHING';
  QExec.ParamByName('r_tests').AsString := RTest;
  QExec.ParamByName('test_name').AsString := TName;
  QExec.ParamByName('actor').AsString := Actor;
  QExec.ExecSQL;

  QExec.Close;
  QExec.SQL.Text :=
    'INSERT INTO lis.test_infinity_map ' +
    '  (test_id, r_tests, expected_qty, is_primary, status, mapping_source, created_by, updated_by, updated_at) ' +
    'VALUES ' +
    '  (:tid, :r_tests, 1, true, ''ACTIVE'', ''MANUAL'', :actor, :actor, CURRENT_TIMESTAMP) ' +
    'ON CONFLICT (test_id, r_tests) DO UPDATE SET ' +
    '  expected_qty = 1, ' +
    '  is_primary = true, ' +
    '  status = ''ACTIVE'', ' +
    '  mapping_source = ''MANUAL'', ' +
    '  updated_by = EXCLUDED.updated_by, ' +
    '  updated_at = CURRENT_TIMESTAMP';
  QExec.ParamByName('tid').AsString := FSelectedTestId;
  QExec.ParamByName('r_tests').AsString := RTest;
  QExec.ParamByName('actor').AsString := Actor;
  QExec.ExecSQL;

  LoadTindakan;
  LoadInfMaster;
  ShowToast(Format('Mapping %s <-> %s disimpan.', [FSelectedKode, RTest]));
end;

procedure TUniMapTindakanInfinity.edMapInputKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    btnSimpanMapClick(Sender);
  end;
end;

procedure TUniMapTindakanInfinity.btnSimpanMapClick(Sender: TObject);
begin
  UpsertManualMapping(edMapRTests.Text, edMapTestName.Text);
  if FSelectedTestId <> '' then
    ClearMapInputs(True);
end;

procedure TUniMapTindakanInfinity.edCariPickerKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    LoadInfPicker;
  end;
end;

procedure TUniMapTindakanInfinity.btnCariPickerClick(Sender: TObject);
begin
  LoadInfPicker;
end;

procedure TUniMapTindakanInfinity.btnAddPickedClick(Sender: TObject);
begin
  if (not QInfPicker.Active) or QInfPicker.IsEmpty then
  begin
    ShowToast('Pilih baris pada daftar Test Infinity di bawah terlebih dahulu.');
    Exit;
  end;

  UpsertManualMapping(
    QInfPicker.FieldByName('r_tests').AsString,
    QInfPicker.FieldByName('test_name').AsString
  );
end;

procedure TUniMapTindakanInfinity.grdInfPickerDblClick(Sender: TObject);
begin
  btnAddPickedClick(Sender);
end;

procedure TUniMapTindakanInfinity.btnApproveOneClick(Sender: TObject);
var
  MapId: Int64;
begin
  if (not QMapping.Active) or QMapping.IsEmpty then
    Exit;
  MapId := QMapping.FieldByName('id').AsLargeInt;

  QExec.Close;
  QExec.SQL.Text :=
    'UPDATE lis.test_infinity_map ' +
    'SET status = ''ACTIVE'', updated_by = :actor, updated_at = CURRENT_TIMESTAMP ' +
    'WHERE id = :id';
  QExec.ParamByName('actor').AsString := CurrentActor;
  QExec.ParamByName('id').AsLargeInt := MapId;
  QExec.ExecSQL;

  LoadTindakan;
  ShowToast('Draft mapping di-approve menjadi ACTIVE.');
end;

procedure TUniMapTindakanInfinity.btnApproveAllClick(Sender: TObject);
begin
  if FSelectedTestId = '' then
    Exit;

  QExec.Close;
  QExec.SQL.Text :=
    'UPDATE lis.test_infinity_map ' +
    'SET status = ''ACTIVE'', updated_by = :actor, updated_at = CURRENT_TIMESTAMP ' +
    'WHERE test_id = :tid AND status = ''DRAFT''';
  QExec.ParamByName('actor').AsString := CurrentActor;
  QExec.ParamByName('tid').AsString := FSelectedTestId;
  QExec.ExecSQL;

  LoadTindakan;
  ShowToast('Semua draft untuk [' + FSelectedKode + '] telah di-approve.');
end;

procedure TUniMapTindakanInfinity.btnDeleteMapClick(Sender: TObject);
begin
  if (not QMapping.Active) or QMapping.IsEmpty then
    Exit;
  MessageDlg(
    Format('Hapus mapping [%s] <-> [%s]?',
      [FSelectedKode, QMapping.FieldByName('r_tests').AsString]),
    mtConfirmation,
    mbYesNo,
    DeleteMapCallback
  );
end;

procedure TUniMapTindakanInfinity.DeleteMapCallback(Sender: TComponent; Res: Integer);
var
  MapId: Int64;
begin
  if Res <> mrYes then
    Exit;
  if (not QMapping.Active) or QMapping.IsEmpty then
    Exit;
  MapId := QMapping.FieldByName('id').AsLargeInt;

  QExec.Close;
  QExec.SQL.Text := 'DELETE FROM lis.test_infinity_map WHERE id = :id';
  QExec.ParamByName('id').AsLargeInt := MapId;
  QExec.ExecSQL;

  ClearMapInputs(False);
  LoadTindakan;
  LoadInfMaster;
  ShowToast('Mapping dihapus.');
end;

procedure TUniMapTindakanInfinity.btnCariInfClick(Sender: TObject);
begin
  LoadInfMaster;
end;

procedure TUniMapTindakanInfinity.edCariInfKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    LoadInfMaster;
  end;
end;

procedure TUniMapTindakanInfinity.btnInfNewClick(Sender: TObject);
begin
  ClearInfEditor;
end;

procedure TUniMapTindakanInfinity.btnInfSaveClick(Sender: TObject);
var
  RTest, TName, ReagCode, ReagName, Actor, PanelMode, PanelGrp: string;
  PerTest, UnitCost: Double;
  TestsPerBtl: Integer;
  IsCalc, IsBill: Boolean;
begin
  RTest := Trim(edInfRTests.Text);
  TName := Trim(edInfTestName.Text);
  ReagCode := Trim(edInfReagentCode.Text);
  ReagName := Trim(edInfReagentName.Text);
  PanelGrp := UpperCase(Trim(edInfPanelGroup.Text));
  case cbInfPanelMode.ItemIndex of
    1: PanelMode := 'PANEL_ANCHOR';
    2: PanelMode := 'PANEL_MEMBER_INCLUDED';
  else
    PanelMode := 'PER_TEST';
  end;
  TestsPerBtl := StrToIntDef(Trim(edInfTestsPerBottle.Text), 0);
  if TestsPerBtl < 0 then
    TestsPerBtl := 0;
  PerTest := StrToFloatDef(StringReplace(Trim(edInfReagentPerTest.Text), ',', '.', [rfReplaceAll]), 1.0, TFormatSettings.Invariant);
  if PerTest < 0 then
    PerTest := 0.0;
  UnitCost := StrToFloatDef(StringReplace(Trim(edInfUnitCost.Text), ',', '.', [rfReplaceAll]), 0.0, TFormatSettings.Invariant);
  if UnitCost < 0 then
    UnitCost := 0.0;
  IsCalc := cbInfCalculated.Checked;
  IsBill := cbInfBillable.Checked and (not IsCalc);
  if IsCalc then
    PerTest := 0.0;

  if (RTest = '') or (TName = '') then
  begin
    ShowMessage('Kode Infinity (r_tests) dan nama test wajib diisi.');
    Exit;
  end;
  Actor := CurrentActor;

  QExec.Close;
  QExec.SQL.Text :=
    'INSERT INTO lis.infinity_test_master ' +
    '  (r_tests, test_name, reagent_code, reagent_name, reagent_per_test, ' +
    '   unit_cost, is_calculated, is_billable, is_manual_kit, panel_billing_mode, ' +
    '   panel_group_code, tests_per_bottle, source, is_active, created_by, updated_by, updated_at) ' +
    'VALUES ' +
    '  (:r_tests, :test_name, NULLIF(:reag_code, ''''), NULLIF(:reag_name, ''''), ' +
    '   :per_test, :unit_cost, :is_calc, :is_bill, :man_kit, :panel_mode, ' +
    '   NULLIF(:panel_grp, ''''), :tests_btl, ''MANUAL'', :is_active, :actor, :actor, CURRENT_TIMESTAMP) ' +
    'ON CONFLICT (r_tests) DO UPDATE SET ' +
    '  test_name = EXCLUDED.test_name, ' +
    '  reagent_code = EXCLUDED.reagent_code, ' +
    '  reagent_name = EXCLUDED.reagent_name, ' +
    '  reagent_per_test = EXCLUDED.reagent_per_test, ' +
    '  unit_cost = EXCLUDED.unit_cost, ' +
    '  is_calculated = EXCLUDED.is_calculated, ' +
    '  is_billable = EXCLUDED.is_billable, ' +
    '  is_manual_kit = EXCLUDED.is_manual_kit, ' +
    '  panel_billing_mode = EXCLUDED.panel_billing_mode, ' +
    '  panel_group_code = EXCLUDED.panel_group_code, ' +
    '  tests_per_bottle = EXCLUDED.tests_per_bottle, ' +
    '  source = ''MANUAL'', ' +
    '  is_active = EXCLUDED.is_active, ' +
    '  updated_by = EXCLUDED.updated_by, ' +
    '  updated_at = CURRENT_TIMESTAMP';
  QExec.ParamByName('r_tests').AsString := RTest;
  QExec.ParamByName('test_name').AsString := TName;
  QExec.ParamByName('reag_code').AsString := ReagCode;
  QExec.ParamByName('reag_name').AsString := ReagName;
  QExec.ParamByName('per_test').AsFloat := PerTest;
  QExec.ParamByName('unit_cost').AsFloat := UnitCost;
  QExec.ParamByName('is_calc').AsBoolean := IsCalc;
  QExec.ParamByName('is_bill').AsBoolean := IsBill;
  QExec.ParamByName('man_kit').AsBoolean := cbInfManualKit.Checked;
  QExec.ParamByName('panel_mode').AsString := PanelMode;
  QExec.ParamByName('panel_grp').AsString := PanelGrp;
  QExec.ParamByName('tests_btl').AsInteger := TestsPerBtl;
  QExec.ParamByName('is_active').AsBoolean := cbInfActive.Checked;
  QExec.ParamByName('actor').AsString := Actor;
  QExec.ExecSQL;

  LoadInfPicker;
  LoadInfMaster;
  LoadMappingsForSelected;
  ShowToast('Master Infinity [' + RTest + '] disimpan.');
end;

procedure TUniMapTindakanInfinity.btnInfDeleteClick(Sender: TObject);
begin
  if (not QInfMaster.Active) or QInfMaster.IsEmpty then
    Exit;
  MessageDlg(
    Format('Hapus master test Infinity [%s] (%s)? Semua mapping terkait juga ikut terhapus.',
      [QInfMaster.FieldByName('r_tests').AsString, QInfMaster.FieldByName('test_name').AsString]),
    mtConfirmation,
    mbYesNo,
    DeleteInfCallback
  );
end;

procedure TUniMapTindakanInfinity.DeleteInfCallback(Sender: TComponent; Res: Integer);
var
  RTest: string;
begin
  if Res <> mrYes then
    Exit;
  if (not QInfMaster.Active) or QInfMaster.IsEmpty then
    Exit;
  RTest := QInfMaster.FieldByName('r_tests').AsString;

  QExec.Close;
  QExec.SQL.Text := 'DELETE FROM lis.infinity_test_master WHERE r_tests = :r_tests';
  QExec.ParamByName('r_tests').AsString := RTest;
  QExec.ExecSQL;

  ClearInfEditor;
  LoadInfPicker;
  LoadInfMaster;
  LoadTindakan;
  ShowToast('Master Infinity [' + RTest + '] dihapus.');
end;

initialization
  RegisterClass(TUniMapTindakanInfinity);

end.
