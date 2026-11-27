unit UnitAdmInstrumentGroup;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,
  System.Classes, Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls,
  Data.DB, FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Stan.Async, FireDAC.DApt, FireDAC.Comp.DataSet, FireDAC.Comp.Client,
  uniGUITypes, uniGUIAbstractClasses, uniGUIClasses, uniGUIFrame,
  uniGUIBaseClasses, uniPanel, uniSplitter, uniButton, uniLabel, uniEdit,
  uniCheckBox, uniBasicGrid, uniDBGrid;

type
  TUniAdmInstrumentGroup = class(TUniFrame)
    pnlTop: TUniContainerPanel;
    lblTitle: TUniLabel;
    btnNew: TUniButton;
    btnRefresh: TUniButton;
    pnlLeft: TUniContainerPanel;
    pnlSearch: TUniContainerPanel;
    lblCari: TUniLabel;
    edCari: TUniEdit;
    btnCari: TUniButton;
    pnlEditor: TUniContainerPanel;
    lblGroupCode: TUniLabel;
    edGroupCode: TUniEdit;
    lblGroupName: TUniLabel;
    edGroupName: TUniEdit;
    lblSortOrder: TUniLabel;
    edSortOrder: TUniEdit;
    lblVendorName: TUniLabel;
    edVendorName: TUniEdit;
    lblNotes: TUniLabel;
    edNotes: TUniEdit;
    cbActive: TUniCheckBox;
    btnSave: TUniButton;
    btnDelete: TUniButton;
    grdGroup: TUniDBGrid;
    splMain: TUniSplitter;
    pnlRight: TUniContainerPanel;
    pnlRightHdr: TUniContainerPanel;
    lblGroupInstHdr: TUniLabel;
    grdGroupInst: TUniDBGrid;
    QGroup: TFDQuery;
    dsGroup: TDataSource;
    QGroupInst: TFDQuery;
    dsGroupInst: TDataSource;
    QExec: TFDQuery;
    procedure UniFrameCreate(Sender: TObject);
    procedure UniFrameReady(Sender: TObject);
    procedure btnNewClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnCariClick(Sender: TObject);
    procedure edCariKeyPress(Sender: TObject; var Key: Char);
    procedure btnSaveClick(Sender: TObject);
    procedure btnDeleteClick(Sender: TObject);
  private
    FIsLoading: Boolean;
    FSelectedGroupId: Integer;
    FSelectedGroupCode: string;
    FSelectedGroupName: string;

    function CurrentActor: string;
    procedure ShowToast(const AMsg: string);
    procedure ClearEditor;
    procedure LoadGroups;
    procedure LoadGroupInstruments;
    procedure QGroupAfterScroll(DataSet: TDataSet);
    procedure DeleteCallback(Sender: TComponent; Res: Integer);
  public
    { Public declarations }
  end;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication;

function JsStrEscape(const S: string): string;
begin
  Result := StringReplace(S, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
  Result := StringReplace(Result, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
end;

procedure TUniAdmInstrumentGroup.ShowToast(const AMsg: string);
begin
  UniSession.AddJS(
    'Ext.toast({html: "' + JsStrEscape(AMsg) + '", header: false, autoCloseDelay: 3500});'
  );
end;

function TUniAdmInstrumentGroup.CurrentActor: string;
begin
  Result := Trim(UniMainModule.UserName);
  if Result = '' then
    Result := 'openlab';
end;

procedure TUniAdmInstrumentGroup.UniFrameCreate(Sender: TObject);
begin
  FSelectedGroupId := 0;
  QGroup.Connection := UniMainModule.FDConnection1;
  QGroup.AfterScroll := QGroupAfterScroll;
  QGroupInst.Connection := UniMainModule.FDConnection1;
  QExec.Connection := UniMainModule.FDConnection1;
end;

procedure TUniAdmInstrumentGroup.UniFrameReady(Sender: TObject);
begin
  LoadGroups;
end;

procedure TUniAdmInstrumentGroup.ClearEditor;
begin
  FSelectedGroupId := 0;
  FSelectedGroupCode := '';
  FSelectedGroupName := '';
  edGroupCode.Text := '';
  edGroupName.Text := '';
  edVendorName.Text := '';
  edSortOrder.Text := '10';
  edNotes.Text := '';
  cbActive.Checked := True;
  lblGroupInstHdr.Caption := 'Group Baru (simpan terlebih dahulu)';
  QGroupInst.Close;
  if edGroupCode.CanFocus then
    edGroupCode.SetFocus;
end;

procedure TUniAdmInstrumentGroup.LoadGroups;
var
  PrevId: Integer;
  Q: string;
begin
  PrevId := FSelectedGroupId;
  Q := Trim(edCari.Text);

  FIsLoading := True;
  try
    QGroup.Close;
    QGroup.SQL.Text :=
      'SELECT g.id, g.group_code, g.group_name, ' +
      'COALESCE(g.vendor_name, '''')::varchar(120) AS vendor_name, ' +
      'g.sort_order, g.is_active, ' +
      'COALESCE(g.notes, '''')::varchar(255) AS notes, ' +
      'COUNT(im.instrument_id)::int AS inst_cnt ' +
      'FROM lis.infinity_instrument_group g ' +
      'LEFT JOIN lis.infinity_instrument_master im ON im.group_id = g.id ' +
      'WHERE (:q = '''' OR g.group_code ILIKE :pat OR g.group_name ILIKE :pat ' +
      '  OR COALESCE(g.vendor_name, '''') ILIKE :pat) ' +
      'GROUP BY g.id, g.group_code, g.group_name, g.vendor_name, g.sort_order, g.is_active, g.notes ' +
      'ORDER BY g.sort_order ASC, g.group_name ASC';
    QGroup.ParamByName('q').AsString := Q;
    QGroup.ParamByName('pat').AsString := '%' + Q + '%';
    QGroup.Open;

    if (PrevId > 0) and (not QGroup.IsEmpty) then
      QGroup.Locate('id', PrevId, []);
  finally
    FIsLoading := False;
  end;

  if QGroup.IsEmpty then
  begin
    FSelectedGroupId := 0;
    FSelectedGroupCode := '';
    FSelectedGroupName := '';
    lblGroupInstHdr.Caption := 'Belum ada Group Instrument';
    QGroupInst.Close;
  end
  else
  begin
    FSelectedGroupId := QGroup.FieldByName('id').AsInteger;
    FSelectedGroupCode := QGroup.FieldByName('group_code').AsString;
    FSelectedGroupName := QGroup.FieldByName('group_name').AsString;
    edGroupCode.Text := FSelectedGroupCode;
    edGroupName.Text := FSelectedGroupName;
    edVendorName.Text := QGroup.FieldByName('vendor_name').AsString;
    edSortOrder.Text := IntToStr(QGroup.FieldByName('sort_order').AsInteger);
    edNotes.Text := QGroup.FieldByName('notes').AsString;
    cbActive.Checked := QGroup.FieldByName('is_active').AsBoolean;
    LoadGroupInstruments;
  end;
end;

procedure TUniAdmInstrumentGroup.LoadGroupInstruments;
begin
  QGroupInst.Close;
  if FSelectedGroupId <= 0 then
    Exit;

  lblGroupInstHdr.Caption := Format(
    'Instrumen pada [%s] %s:', [FSelectedGroupCode, FSelectedGroupName]
  );

  QGroupInst.SQL.Text :=
    'SELECT im.instrument_id::varchar(100) AS instrument_id, ' +
    'COALESCE(im.instrument_name, im.instrument_id)::varchar(150) AS instrument_name, ' +
    'im.is_active, ' +
    'COUNT(tm.id) FILTER (WHERE tm.is_active)::int AS test_cnt ' +
    'FROM lis.infinity_instrument_master im ' +
    'LEFT JOIN lis.infinity_instrument_test_map tm ON tm.instrument_id = im.instrument_id ' +
    'WHERE im.group_id = :gid ' +
    'GROUP BY im.instrument_id, im.instrument_name, im.is_active ' +
    'ORDER BY im.instrument_name ASC, im.instrument_id ASC';
  QGroupInst.ParamByName('gid').AsInteger := FSelectedGroupId;
  QGroupInst.Open;
end;

procedure TUniAdmInstrumentGroup.QGroupAfterScroll(DataSet: TDataSet);
begin
  if FIsLoading or (not QGroup.Active) or QGroup.IsEmpty then
    Exit;
  FSelectedGroupId := QGroup.FieldByName('id').AsInteger;
  FSelectedGroupCode := QGroup.FieldByName('group_code').AsString;
  FSelectedGroupName := QGroup.FieldByName('group_name').AsString;
  edGroupCode.Text := FSelectedGroupCode;
  edGroupName.Text := FSelectedGroupName;
  edVendorName.Text := QGroup.FieldByName('vendor_name').AsString;
  edSortOrder.Text := IntToStr(QGroup.FieldByName('sort_order').AsInteger);
  edNotes.Text := QGroup.FieldByName('notes').AsString;
  cbActive.Checked := QGroup.FieldByName('is_active').AsBoolean;
  LoadGroupInstruments;
end;

procedure TUniAdmInstrumentGroup.btnNewClick(Sender: TObject);
begin
  ClearEditor;
end;

procedure TUniAdmInstrumentGroup.btnRefreshClick(Sender: TObject);
begin
  LoadGroups;
end;

procedure TUniAdmInstrumentGroup.btnCariClick(Sender: TObject);
begin
  LoadGroups;
end;

procedure TUniAdmInstrumentGroup.edCariKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    LoadGroups;
  end;
end;

procedure TUniAdmInstrumentGroup.btnSaveClick(Sender: TObject);
var
  CodeVal, NameVal, VendorVal, NotesVal, Actor: string;
  SortVal: Integer;
begin
  CodeVal := UpperCase(Trim(edGroupCode.Text));
  NameVal := Trim(edGroupName.Text);
  VendorVal := Trim(edVendorName.Text);
  NotesVal := Trim(edNotes.Text);
  SortVal := StrToIntDef(Trim(edSortOrder.Text), 10);

  if (CodeVal = '') or (NameVal = '') then
  begin
    ShowMessage('Kode Group dan Nama Group wajib diisi.');
    Exit;
  end;
  Actor := CurrentActor;

  QExec.Close;
  if FSelectedGroupId > 0 then
  begin
    QExec.SQL.Text :=
      'UPDATE lis.infinity_instrument_group ' +
      'SET group_code = :code, group_name = :name, ' +
      '  vendor_name = NULLIF(:vendor, ''''), sort_order = :sort_ord, ' +
      '  is_active = :active, notes = NULLIF(:notes, ''''), ' +
      '  updated_by = :actor, updated_at = CURRENT_TIMESTAMP ' +
      'WHERE id = :id';
    QExec.ParamByName('id').AsInteger := FSelectedGroupId;
  end
  else
  begin
    QExec.SQL.Text :=
      'INSERT INTO lis.infinity_instrument_group ' +
      '  (group_code, group_name, vendor_name, sort_order, is_active, notes, created_by, updated_by, updated_at) ' +
      'VALUES ' +
      '  (:code, :name, NULLIF(:vendor, ''''), :sort_ord, :active, NULLIF(:notes, ''''), :actor, :actor, CURRENT_TIMESTAMP) ' +
      'ON CONFLICT (group_code) DO UPDATE SET ' +
      '  group_name = EXCLUDED.group_name, ' +
      '  vendor_name = EXCLUDED.vendor_name, ' +
      '  sort_order = EXCLUDED.sort_order, ' +
      '  is_active = EXCLUDED.is_active, ' +
      '  notes = EXCLUDED.notes, ' +
      '  updated_by = EXCLUDED.updated_by, ' +
      '  updated_at = CURRENT_TIMESTAMP';
  end;
  QExec.ParamByName('code').AsString := CodeVal;
  QExec.ParamByName('name').AsString := NameVal;
  QExec.ParamByName('vendor').AsString := VendorVal;
  QExec.ParamByName('sort_ord').AsInteger := SortVal;
  QExec.ParamByName('active').AsBoolean := cbActive.Checked;
  QExec.ParamByName('notes').AsString := NotesVal;
  QExec.ParamByName('actor').AsString := Actor;
  QExec.ExecSQL;

  LoadGroups;
  if QGroup.Locate('group_code', CodeVal, []) then
    FSelectedGroupId := QGroup.FieldByName('id').AsInteger;
  ShowToast('Group Instrument [' + CodeVal + '] berhasil disimpan.');
end;

procedure TUniAdmInstrumentGroup.btnDeleteClick(Sender: TObject);
begin
  if (FSelectedGroupId <= 0) or QGroup.IsEmpty then
    Exit;
  MessageDlg(
    Format('Hapus Group [%s] (%s)? Instrumen di dalamnya menjadi "Belum Dikelompokkan".',
      [FSelectedGroupCode, FSelectedGroupName]),
    mtConfirmation,
    mbYesNo,
    DeleteCallback
  );
end;

procedure TUniAdmInstrumentGroup.DeleteCallback(Sender: TComponent; Res: Integer);
begin
  if (Res <> mrYes) or (FSelectedGroupId <= 0) then
    Exit;

  QExec.Close;
  QExec.SQL.Text := 'DELETE FROM lis.infinity_instrument_group WHERE id = :id';
  QExec.ParamByName('id').AsInteger := FSelectedGroupId;
  QExec.ExecSQL;

  FSelectedGroupId := 0;
  LoadGroups;
  ShowToast('Group Instrument dihapus.');
end;

initialization
  RegisterClass(TUniAdmInstrumentGroup);

end.
