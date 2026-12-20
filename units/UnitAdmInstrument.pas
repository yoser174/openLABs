unit UnitAdmInstrument;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,
  System.Classes, Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls,
  Data.DB, FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Stan.Async, FireDAC.DApt, FireDAC.Comp.DataSet, FireDAC.Comp.Client,
  uniGUITypes, uniGUIAbstractClasses, uniGUIClasses, uniGUIFrame,
  uniGUIBaseClasses, uniPanel, uniSplitter, uniButton, uniLabel, uniEdit,
  uniCheckBox, uniMultiItem, uniComboBox, uniBasicGrid, uniDBGrid;

type
  TUniAdmInstrument = class(TUniFrame)
    pnlTop: TUniContainerPanel;
    btnSyncRecap: TUniButton;
    btnRefresh: TUniButton;
    pnlLeft: TUniContainerPanel;
    pnlLeftFilter: TUniContainerPanel;
    lblCariInst: TUniLabel;
    edCariInst: TUniEdit;
    btnCariInst: TUniButton;
    lblFilterGroup: TUniLabel;
    cbFilterGroup: TUniComboBox;
    pnlInstEditor: TUniContainerPanel;
    lblInstId: TUniLabel;
    edInstId: TUniEdit;
    lblInstName: TUniLabel;
    edInstName: TUniEdit;
    lblInstGroup: TUniLabel;
    cbInstGroup: TUniComboBox;
    cbInstActive: TUniCheckBox;
    btnInstNew: TUniButton;
    btnInstSave: TUniButton;
    btnInstDelete: TUniButton;
    grdInst: TUniDBGrid;
    splMain: TUniSplitter;
    pnlRight: TUniContainerPanel;
    pnlRightHeader: TUniContainerPanel;
    lblSelectedInst: TUniLabel;
    pnlAddTest: TUniContainerPanel;
    lblMapRTests: TUniLabel;
    edMapRTests: TUniEdit;
    lblMapTestName: TUniLabel;
    edMapTestName: TUniEdit;
    btnAddTest: TUniButton;
    lblAddHint: TUniLabel;
    pnlMapped: TUniContainerPanel;
    pnlMappedHdr: TUniContainerPanel;
    lblMappedTitle: TUniLabel;
    pnlMapActions: TUniContainerPanel;
    btnDeleteTest: TUniButton;
    grdInstTests: TUniDBGrid;
    splRight: TUniSplitter;
    pnlPicker: TUniContainerPanel;
    pnlPickerTop: TUniContainerPanel;
    lblPickerTitle: TUniLabel;
    edCariPicker: TUniEdit;
    btnCariPicker: TUniButton;
    btnAddPicked: TUniButton;
    grdTestPicker: TUniDBGrid;
    QMeta: TFDQuery;
    QInst: TFDQuery;
    dsInst: TDataSource;
    QInstTests: TFDQuery;
    dsInstTests: TDataSource;
    QTestPicker: TFDQuery;
    dsTestPicker: TDataSource;
    QExec: TFDQuery;
    procedure UniFrameCreate(Sender: TObject);
    procedure UniFrameDestroy(Sender: TObject);
    procedure UniFrameReady(Sender: TObject);
    procedure btnSyncRecapClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnCariInstClick(Sender: TObject);
    procedure edCariInstKeyPress(Sender: TObject; var Key: Char);
    procedure cbFilterGroupChange(Sender: TObject);
    procedure btnInstNewClick(Sender: TObject);
    procedure btnInstSaveClick(Sender: TObject);
    procedure btnInstDeleteClick(Sender: TObject);
    procedure edMapInputKeyPress(Sender: TObject; var Key: Char);
    procedure btnAddTestClick(Sender: TObject);
    procedure btnDeleteTestClick(Sender: TObject);
    procedure edCariPickerKeyPress(Sender: TObject; var Key: Char);
    procedure btnCariPickerClick(Sender: TObject);
    procedure btnAddPickedClick(Sender: TObject);
    procedure grdTestPickerDblClick(Sender: TObject);
  private
    FIsLoading: Boolean;
    FSelectedInstId: string;
    FSelectedInstName: string;
    FSelectedGroupLabel: string;
    FFilterGroupIds: TStringList;
    FEditorGroupIds: TStringList;

    function CurrentActor: string;
    function SelectedFilterGroupId: string;
    function SelectedEditorGroupId: Integer;
    procedure SelectEditorGroupById(AGroupId: Integer);
    procedure ShowToast(const AMsg: string);
    procedure UpdateSelectedHeader;

    procedure LoadGroupLists;
    procedure LoadInstruments;
    procedure LoadInstrumentTests;
    procedure LoadTestPicker;
    procedure ClearInstEditor;
    procedure MapTestToInstrument(const ARTests, ATestName: string);

    procedure QInstAfterScroll(DataSet: TDataSet);
    procedure OnNumericDataSetAfterOpen(DataSet: TDataSet);
    procedure DeleteInstCallback(Sender: TComponent; Res: Integer);
    procedure DeleteMapCallback(Sender: TComponent; Res: Integer);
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

procedure TUniAdmInstrument.ShowToast(const AMsg: string);
begin
  UniSession.AddJS(
    'Ext.toast({html: "' + JsStrEscape(AMsg) + '", header: false, autoCloseDelay: 3500});'
  );
end;

function TUniAdmInstrument.CurrentActor: string;
begin
  Result := Trim(UniMainModule.UserName);
  if Result = '' then
    Result := 'openlab';
end;

procedure TUniAdmInstrument.UniFrameCreate(Sender: TObject);
begin
  FFilterGroupIds := TStringList.Create;
  FEditorGroupIds := TStringList.Create;
  QMeta.Connection := UniMainModule.FDConnection1;
  QInst.Connection := UniMainModule.FDConnection1;
  QInst.AfterScroll := QInstAfterScroll;
  QInst.AfterOpen := OnNumericDataSetAfterOpen;
  QInstTests.Connection := UniMainModule.FDConnection1;
  QInstTests.AfterOpen := OnNumericDataSetAfterOpen;
  QTestPicker.Connection := UniMainModule.FDConnection1;
  QExec.Connection := UniMainModule.FDConnection1;
end;

procedure TUniAdmInstrument.OnNumericDataSetAfterOpen(DataSet: TDataSet);
begin
  ApplyThousandSeparators(DataSet);
end;

procedure TUniAdmInstrument.UniFrameDestroy(Sender: TObject);
begin
  FreeAndNil(FFilterGroupIds);
  FreeAndNil(FEditorGroupIds);
end;

procedure TUniAdmInstrument.UniFrameReady(Sender: TObject);
begin
  LoadGroupLists;
  LoadInstruments;
end;

function TUniAdmInstrument.SelectedFilterGroupId: string;
var
  Idx: Integer;
begin
  Idx := cbFilterGroup.ItemIndex;
  if (FFilterGroupIds <> nil) and (Idx >= 0) and (Idx < FFilterGroupIds.Count) then
    Result := FFilterGroupIds[Idx]
  else
    Result := '';
end;

function TUniAdmInstrument.SelectedEditorGroupId: Integer;
var
  Idx: Integer;
begin
  Idx := cbInstGroup.ItemIndex;
  if (FEditorGroupIds <> nil) and (Idx >= 0) and (Idx < FEditorGroupIds.Count) then
    Result := StrToIntDef(FEditorGroupIds[Idx], 0)
  else
    Result := 0;
end;

procedure TUniAdmInstrument.SelectEditorGroupById(AGroupId: Integer);
var
  I: Integer;
  TargetStr: string;
begin
  if FEditorGroupIds = nil then
    Exit;
  TargetStr := IntToStr(AGroupId);
  for I := 0 to FEditorGroupIds.Count - 1 do
  begin
    if FEditorGroupIds[I] = TargetStr then
    begin
      cbInstGroup.ItemIndex := I;
      Exit;
    end;
  end;
  if cbInstGroup.Items.Count > 0 then
    cbInstGroup.ItemIndex := 0;
end;

procedure TUniAdmInstrument.UpdateSelectedHeader;
var
  TestCnt: Integer;
begin
  if FSelectedInstId = '' then
  begin
    lblSelectedInst.Caption := 'Pilih atau tambah Instrumen di panel kiri';
    Exit;
  end;
  TestCnt := 0;
  if QInst.Active and (not QInst.IsEmpty) then
    TestCnt := QInst.FieldByName('test_cnt').AsInteger;
  lblSelectedInst.Caption := Format(
    'Instrumen: [%s] %s   |   Group: %s   |   Test ter-map: %d',
    [FSelectedInstId, FSelectedInstName, FSelectedGroupLabel, TestCnt]
  );
end;

procedure TUniAdmInstrument.LoadGroupLists;
var
  PrevFilter, GidStr, LabelStr: string;
begin
  PrevFilter := SelectedFilterGroupId;

  cbFilterGroup.Items.BeginUpdate;
  cbInstGroup.Items.BeginUpdate;
  try
    cbFilterGroup.Items.Clear;
    FFilterGroupIds.Clear;
    cbFilterGroup.Items.Add('Semua Group');
    FFilterGroupIds.Add('');

    cbInstGroup.Items.Clear;
    FEditorGroupIds.Clear;
    cbInstGroup.Items.Add('(Belum Dikelompokkan)');
    FEditorGroupIds.Add('0');

    QMeta.Close;
    QMeta.SQL.Text :=
      'SELECT id, group_name::varchar(100) AS group_name, ' +
      'COALESCE(NULLIF(BTRIM(vendor_name), ''''), '''')::varchar(120) AS vendor_name ' +
      'FROM lis.infinity_instrument_group ' +
      'WHERE is_active = true ' +
      'ORDER BY sort_order ASC, group_name ASC';
    QMeta.Open;
    while not QMeta.Eof do
    begin
      GidStr := IntToStr(QMeta.FieldByName('id').AsInteger);
      LabelStr := Trim(QMeta.FieldByName('group_name').AsString);
      if Trim(QMeta.FieldByName('vendor_name').AsString) <> '' then
        LabelStr := LabelStr + ' (' + Trim(QMeta.FieldByName('vendor_name').AsString) + ')';

      cbFilterGroup.Items.Add(LabelStr);
      FFilterGroupIds.Add(GidStr);

      cbInstGroup.Items.Add(LabelStr);
      FEditorGroupIds.Add(GidStr);
      QMeta.Next;
    end;
    QMeta.Close;

    cbFilterGroup.Items.Add('Belum Dikelompokkan');
    FFilterGroupIds.Add('__UNGROUPED__');

    cbFilterGroup.ItemIndex := 0;
    if PrevFilter <> '' then
    begin
      if FFilterGroupIds.IndexOf(PrevFilter) >= 0 then
        cbFilterGroup.ItemIndex := FFilterGroupIds.IndexOf(PrevFilter);
    end;
    cbInstGroup.ItemIndex := 0;
  finally
    cbInstGroup.Items.EndUpdate;
    cbFilterGroup.Items.EndUpdate;
  end;
end;

procedure TUniAdmInstrument.LoadInstruments;
var
  PrevId, Q, FltGrp, WhereSql: string;
begin
  PrevId := FSelectedInstId;
  Q := Trim(edCariInst.Text);
  FltGrp := SelectedFilterGroupId;

  WhereSql :=
    'WHERE (:q = '''' OR im.instrument_id ILIKE :pat OR COALESCE(im.instrument_name, '''') ILIKE :pat ' +
    '  OR COALESCE(g.group_name, '''') ILIKE :pat OR COALESCE(g.vendor_name, '''') ILIKE :pat) ';

  if FltGrp = '__UNGROUPED__' then
    WhereSql := WhereSql + 'AND im.group_id IS NULL '
  else if FltGrp <> '' then
    WhereSql := WhereSql + 'AND im.group_id = ' + IntToStr(StrToIntDef(FltGrp, -1)) + ' ';

  FIsLoading := True;
  try
    QInst.Close;
    QInst.SQL.Text :=
      'SELECT im.instrument_id::varchar(100) AS instrument_id, ' +
      'COALESCE(im.instrument_name, im.instrument_id)::varchar(150) AS instrument_name, ' +
      'COALESCE(im.group_id, 0)::int AS group_id, ' +
      'CASE WHEN g.id IS NULL THEN ''Belum Dikelompokkan'' ' +
      '  WHEN NULLIF(BTRIM(g.vendor_name), '''') IS NOT NULL THEN (g.group_name || '' - '' || g.vendor_name) ' +
      '  ELSE g.group_name END::varchar(220) AS group_label, ' +
      'im.is_active, ' +
      'COUNT(tm.id) FILTER (WHERE tm.is_active)::int AS test_cnt ' +
      'FROM lis.infinity_instrument_master im ' +
      'LEFT JOIN lis.infinity_instrument_group g ON g.id = im.group_id ' +
      'LEFT JOIN lis.infinity_instrument_test_map tm ON tm.instrument_id = im.instrument_id ' +
      WhereSql +
      'GROUP BY im.instrument_id, im.instrument_name, im.group_id, g.id, g.group_name, g.vendor_name, im.is_active ' +
      'ORDER BY im.instrument_name ASC, im.instrument_id ASC';
    QInst.ParamByName('q').AsString := Q;
    QInst.ParamByName('pat').AsString := '%' + Q + '%';
    QInst.Open;

    if (PrevId <> '') and (not QInst.IsEmpty) then
      QInst.Locate('instrument_id', PrevId, []);
  finally
    FIsLoading := False;
  end;

  if QInst.IsEmpty then
  begin
    FSelectedInstId := '';
    FSelectedInstName := '';
    FSelectedGroupLabel := '';
    UpdateSelectedHeader;
    QInstTests.Close;
    LoadTestPicker;
  end
  else
  begin
    FSelectedInstId := QInst.FieldByName('instrument_id').AsString;
    FSelectedInstName := QInst.FieldByName('instrument_name').AsString;
    FSelectedGroupLabel := QInst.FieldByName('group_label').AsString;
    edInstId.Text := FSelectedInstId;
    edInstName.Text := FSelectedInstName;
    SelectEditorGroupById(QInst.FieldByName('group_id').AsInteger);
    cbInstActive.Checked := QInst.FieldByName('is_active').AsBoolean;
    UpdateSelectedHeader;
    LoadInstrumentTests;
    LoadTestPicker;
  end;
end;

procedure TUniAdmInstrument.LoadInstrumentTests;
begin
  QInstTests.Close;
  if FSelectedInstId = '' then
    Exit;

  QInstTests.SQL.Text :=
    'SELECT tm.id, tm.r_tests::varchar(100) AS r_tests, ' +
    'COALESCE(im.test_name, tm.r_tests)::varchar(255) AS test_name, ' +
    'tm.source::varchar(20) AS source ' +
    'FROM lis.infinity_instrument_test_map tm ' +
    'JOIN lis.infinity_test_master im ON im.r_tests = tm.r_tests ' +
    'WHERE tm.instrument_id = :iid AND tm.is_active = true ' +
    'ORDER BY im.test_name ASC, tm.r_tests ASC';
  QInstTests.ParamByName('iid').AsString := FSelectedInstId;
  QInstTests.Open;
end;

procedure TUniAdmInstrument.LoadTestPicker;
var
  Q: string;
begin
  Q := Trim(edCariPicker.Text);
  QTestPicker.Close;
  QTestPicker.SQL.Text :=
    'SELECT im.r_tests::varchar(100) AS r_tests, ' +
    'im.test_name::varchar(255) AS test_name ' +
    'FROM lis.infinity_test_master im ' +
    'WHERE im.is_active = true ' +
    '  AND (:iid = '''' OR NOT EXISTS (' +
    '    SELECT 1 FROM lis.infinity_instrument_test_map tm ' +
    '    WHERE tm.instrument_id = :iid AND tm.r_tests = im.r_tests AND tm.is_active = true' +
    '  )) ' +
    '  AND (:q = '''' OR im.r_tests ILIKE :pat OR im.test_name ILIKE :pat) ' +
    'ORDER BY im.test_name ASC, im.r_tests ASC ' +
    'LIMIT 500';
  QTestPicker.ParamByName('iid').AsString := FSelectedInstId;
  QTestPicker.ParamByName('q').AsString := Q;
  QTestPicker.ParamByName('pat').AsString := '%' + Q + '%';
  QTestPicker.Open;
end;

procedure TUniAdmInstrument.QInstAfterScroll(DataSet: TDataSet);
begin
  if FIsLoading or (not QInst.Active) or QInst.IsEmpty then
    Exit;
  FSelectedInstId := QInst.FieldByName('instrument_id').AsString;
  FSelectedInstName := QInst.FieldByName('instrument_name').AsString;
  FSelectedGroupLabel := QInst.FieldByName('group_label').AsString;
  edInstId.Text := FSelectedInstId;
  edInstName.Text := FSelectedInstName;
  SelectEditorGroupById(QInst.FieldByName('group_id').AsInteger);
  cbInstActive.Checked := QInst.FieldByName('is_active').AsBoolean;
  UpdateSelectedHeader;
  LoadInstrumentTests;
  LoadTestPicker;
end;

procedure TUniAdmInstrument.ClearInstEditor;
begin
  edInstId.Text := '';
  edInstName.Text := '';
  SelectEditorGroupById(0);
  cbInstActive.Checked := True;
  if edInstId.CanFocus then
    edInstId.SetFocus;
end;

procedure TUniAdmInstrument.btnSyncRecapClick(Sender: TObject);
var
  InstCnt, MapCnt: Integer;
begin
  ShowMask('Menyinkronkan instrumen & test dari lis.infinity_test_recap...');
  UniSession.Synchronize();
  try
    QExec.Close;
    QExec.SQL.Text := 'SELECT instrument_cnt, map_cnt FROM lis.fn_sync_instrument_test_map()';
    QExec.Open;
    InstCnt := QExec.FieldByName('instrument_cnt').AsInteger;
    MapCnt := QExec.FieldByName('map_cnt').AsInteger;
    QExec.Close;

    LoadGroupLists;
    LoadInstruments;
    ShowToast(Format('Sync selesai: %d instrumen, %d mapping test baru.', [InstCnt, MapCnt]));
  finally
    HideMask;
  end;
end;

procedure TUniAdmInstrument.btnRefreshClick(Sender: TObject);
begin
  LoadGroupLists;
  LoadInstruments;
end;

procedure TUniAdmInstrument.btnCariInstClick(Sender: TObject);
begin
  LoadInstruments;
end;

procedure TUniAdmInstrument.edCariInstKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    LoadInstruments;
  end;
end;

procedure TUniAdmInstrument.cbFilterGroupChange(Sender: TObject);
begin
  LoadInstruments;
end;

procedure TUniAdmInstrument.btnInstNewClick(Sender: TObject);
begin
  ClearInstEditor;
end;

procedure TUniAdmInstrument.btnInstSaveClick(Sender: TObject);
var
  InstId, InstName, Actor: string;
  GrpId: Integer;
begin
  InstId := Trim(edInstId.Text);
  InstName := Trim(edInstName.Text);
  if InstId = '' then
  begin
    ShowMessage('Instrument ID wajib diisi.');
    Exit;
  end;
  if InstName = '' then
    InstName := InstId;
  GrpId := SelectedEditorGroupId;
  Actor := CurrentActor;

  QExec.Close;
  QExec.SQL.Text :=
    'INSERT INTO lis.infinity_instrument_master ' +
    '  (instrument_id, instrument_name, group_id, is_active, created_by, updated_by, updated_at) ' +
    'VALUES ' +
    '  (:iid, :iname, NULLIF(:gid, 0), :active, :actor, :actor, CURRENT_TIMESTAMP) ' +
    'ON CONFLICT (instrument_id) DO UPDATE SET ' +
    '  instrument_name = EXCLUDED.instrument_name, ' +
    '  group_id = EXCLUDED.group_id, ' +
    '  is_active = EXCLUDED.is_active, ' +
    '  updated_by = EXCLUDED.updated_by, ' +
    '  updated_at = CURRENT_TIMESTAMP';
  QExec.ParamByName('iid').AsString := InstId;
  QExec.ParamByName('iname').AsString := InstName;
  QExec.ParamByName('gid').AsInteger := GrpId;
  QExec.ParamByName('active').AsBoolean := cbInstActive.Checked;
  QExec.ParamByName('actor').AsString := Actor;
  QExec.ExecSQL;

  FSelectedInstId := InstId;
  LoadInstruments;
  ShowToast('Master Instrument [' + InstId + '] berhasil disimpan.');
end;

procedure TUniAdmInstrument.btnInstDeleteClick(Sender: TObject);
begin
  if FSelectedInstId = '' then
    Exit;
  MessageDlg(
    Format('Hapus Instrument [%s] (%s)? Semua mapping test pada alat ini juga ikut terhapus.',
      [FSelectedInstId, FSelectedInstName]),
    mtConfirmation,
    mbYesNo,
    DeleteInstCallback
  );
end;

procedure TUniAdmInstrument.DeleteInstCallback(Sender: TComponent; Res: Integer);
begin
  if (Res <> mrYes) or (FSelectedInstId = '') then
    Exit;

  QExec.Close;
  QExec.SQL.Text := 'DELETE FROM lis.infinity_instrument_master WHERE instrument_id = :iid';
  QExec.ParamByName('iid').AsString := FSelectedInstId;
  QExec.ExecSQL;

  FSelectedInstId := '';
  LoadInstruments;
  ShowToast('Instrument dihapus.');
end;

procedure TUniAdmInstrument.MapTestToInstrument(const ARTests, ATestName: string);
var
  RTest, TName, Actor: string;
begin
  if FSelectedInstId = '' then
  begin
    ShowMessage('Pilih atau simpan Instrumen di panel kiri terlebih dahulu.');
    Exit;
  end;
  RTest := Trim(ARTests);
  TName := Trim(ATestName);
  if RTest = '' then
  begin
    ShowMessage('Kode Infinity (r_tests) wajib diisi.');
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
    'INSERT INTO lis.infinity_instrument_test_map ' +
    '  (instrument_id, r_tests, source, is_active, created_by, updated_by, updated_at) ' +
    'VALUES ' +
    '  (:iid, :r_tests, ''MANUAL'', true, :actor, :actor, CURRENT_TIMESTAMP) ' +
    'ON CONFLICT (instrument_id, r_tests) DO UPDATE SET ' +
    '  source = ''MANUAL'', ' +
    '  is_active = true, ' +
    '  updated_by = EXCLUDED.updated_by, ' +
    '  updated_at = CURRENT_TIMESTAMP';
  QExec.ParamByName('iid').AsString := FSelectedInstId;
  QExec.ParamByName('r_tests').AsString := RTest;
  QExec.ParamByName('actor').AsString := Actor;
  QExec.ExecSQL;

  LoadInstruments;
  ShowToast(Format('Test [%s] ditambahkan ke [%s].', [RTest, FSelectedInstId]));
end;

procedure TUniAdmInstrument.edMapInputKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    btnAddTestClick(Sender);
  end;
end;

procedure TUniAdmInstrument.btnAddTestClick(Sender: TObject);
begin
  MapTestToInstrument(edMapRTests.Text, edMapTestName.Text);
  if FSelectedInstId <> '' then
  begin
    edMapRTests.Text := '';
    edMapTestName.Text := '';
    if edMapRTests.CanFocus then
      edMapRTests.SetFocus;
  end;
end;

procedure TUniAdmInstrument.btnDeleteTestClick(Sender: TObject);
begin
  if (not QInstTests.Active) or QInstTests.IsEmpty then
    Exit;
  MessageDlg(
    Format('Hapus test [%s] dari instrumen [%s]?',
      [QInstTests.FieldByName('r_tests').AsString, FSelectedInstId]),
    mtConfirmation,
    mbYesNo,
    DeleteMapCallback
  );
end;

procedure TUniAdmInstrument.DeleteMapCallback(Sender: TComponent; Res: Integer);
var
  MapId: Int64;
begin
  if (Res <> mrYes) or (not QInstTests.Active) or QInstTests.IsEmpty then
    Exit;
  MapId := QInstTests.FieldByName('id').AsLargeInt;

  QExec.Close;
  QExec.SQL.Text := 'DELETE FROM lis.infinity_instrument_test_map WHERE id = :id';
  QExec.ParamByName('id').AsLargeInt := MapId;
  QExec.ExecSQL;

  LoadInstruments;
  ShowToast('Test dihapus dari instrumen.');
end;

procedure TUniAdmInstrument.edCariPickerKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    LoadTestPicker;
  end;
end;

procedure TUniAdmInstrument.btnCariPickerClick(Sender: TObject);
begin
  LoadTestPicker;
end;

procedure TUniAdmInstrument.btnAddPickedClick(Sender: TObject);
begin
  if (not QTestPicker.Active) or QTestPicker.IsEmpty then
  begin
    ShowToast('Pilih test pada daftar Master Test Infinity di bawah terlebih dahulu.');
    Exit;
  end;
  MapTestToInstrument(
    QTestPicker.FieldByName('r_tests').AsString,
    QTestPicker.FieldByName('test_name').AsString
  );
end;

procedure TUniAdmInstrument.grdTestPickerDblClick(Sender: TObject);
begin
  btnAddPickedClick(Sender);
end;

initialization
  RegisterClass(TUniAdmInstrument);

end.
