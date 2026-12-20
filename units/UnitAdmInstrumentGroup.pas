unit UnitAdmInstrumentGroup;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,
  System.Classes, Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls,
  Data.DB, FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Stan.Async, FireDAC.DApt, FireDAC.Comp.DataSet, FireDAC.Comp.Client,
  uniGUITypes, uniGUIAbstractClasses, uniGUIClasses, uniGUIFrame,
  uniGUIBaseClasses, uniPanel, uniPageControl, uniSplitter, uniButton,
  uniLabel, uniEdit, uniCheckBox, uniMultiItem, uniComboBox,
  uniBasicGrid, uniDBGrid;

type
  TUniAdmInstrumentGroup = class(TUniFrame)
    pnlTop: TUniContainerPanel;
    lblTitle: TUniLabel;
    btnSyncWorkUnit: TUniButton;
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
    lblRerunThreshold: TUniLabel;
    edRerunThreshold: TUniEdit;
    lblQcWarnPct: TUniLabel;
    edQcWarnPct: TUniEdit;
    lblMinVolume: TUniLabel;
    edMinVolume: TUniEdit;
    lblPpnMode: TUniLabel;
    cbPpnMode: TUniComboBox;
    lblPpnPct: TUniLabel;
    edPpnPct: TUniEdit;
    lblContractNo: TUniLabel;
    edContractNo: TUniEdit;
    lblContractPeriod: TUniLabel;
    edContractPeriod: TUniEdit;
    btnSave: TUniButton;
    btnDelete: TUniButton;
    grdGroup: TUniDBGrid;
    splMain: TUniSplitter;
    pnlRight: TUniContainerPanel;
    pnlRightHdr: TUniContainerPanel;
    lblGroupInstHdr: TUniLabel;
    pcRight: TUniPageControl;
    tsWorkUnit: TUniTabSheet;
    pnlWuAdd: TUniContainerPanel;
    lblWuInput: TUniLabel;
    edWorkUnit: TUniEdit;
    btnAddWu: TUniButton;
    lblWuHint: TUniLabel;
    pnlWuAssigned: TUniContainerPanel;
    pnlWuActions: TUniContainerPanel;
    btnRemoveWu: TUniButton;
    grdGroupWu: TUniDBGrid;
    splWu: TUniSplitter;
    pnlWuPicker: TUniContainerPanel;
    pnlWuPickerTop: TUniContainerPanel;
    lblWuPickerTitle: TUniLabel;
    edCariWu: TUniEdit;
    btnCariWu: TUniButton;
    btnAssignWu: TUniButton;
    grdWuPicker: TUniDBGrid;
    tsInst: TUniTabSheet;
    grdGroupInst: TUniDBGrid;
    QGroup: TFDQuery;
    dsGroup: TDataSource;
    QGroupInst: TFDQuery;
    dsGroupInst: TDataSource;
    QGroupWu: TFDQuery;
    dsGroupWu: TDataSource;
    QWuPicker: TFDQuery;
    dsWuPicker: TDataSource;
    QExec: TFDQuery;
    procedure UniFrameCreate(Sender: TObject);
    procedure UniFrameReady(Sender: TObject);
    procedure btnSyncWorkUnitClick(Sender: TObject);
    procedure btnNewClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnCariClick(Sender: TObject);
    procedure edCariKeyPress(Sender: TObject; var Key: Char);
    procedure btnSaveClick(Sender: TObject);
    procedure btnDeleteClick(Sender: TObject);
    procedure edWorkUnitKeyPress(Sender: TObject; var Key: Char);
    procedure btnAddWuClick(Sender: TObject);
    procedure btnRemoveWuClick(Sender: TObject);
    procedure edCariWuKeyPress(Sender: TObject; var Key: Char);
    procedure btnCariWuClick(Sender: TObject);
    procedure btnAssignWuClick(Sender: TObject);
    procedure grdWuPickerDblClick(Sender: TObject);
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
    procedure LoadGroupWorkUnits;
    procedure LoadWorkUnitPicker;
    procedure AssignWorkUnitToGroup(const AWorkUnit: string);
    procedure QGroupAfterScroll(DataSet: TDataSet);
    procedure OnNumericDataSetAfterOpen(DataSet: TDataSet);
    procedure DeleteCallback(Sender: TComponent; Res: Integer);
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
  QGroup.AfterOpen := OnNumericDataSetAfterOpen;
  QGroupInst.Connection := UniMainModule.FDConnection1;
  QGroupWu.Connection := UniMainModule.FDConnection1;
  QWuPicker.Connection := UniMainModule.FDConnection1;
  QExec.Connection := UniMainModule.FDConnection1;
end;

procedure TUniAdmInstrumentGroup.OnNumericDataSetAfterOpen(DataSet: TDataSet);
begin
  ApplyThousandSeparators(DataSet);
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
  edRerunThreshold.Text := '5.00';
  edQcWarnPct.Text := '15.00';
  edMinVolume.Text := '0';
  cbPpnMode.ItemIndex := 0;
  edPpnPct.Text := '11.00';
  edContractNo.Text := '';
  edContractPeriod.Text := '';
  cbActive.Checked := True;
  lblGroupInstHdr.Caption := 'Group Baru (simpan terlebih dahulu)';
  QGroupInst.Close;
  QGroupWu.Close;
  LoadWorkUnitPicker;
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
      'g.rerun_threshold_pct, g.qc_overhead_warn_pct, ' +
      'COALESCE(g.monthly_min_volume, 0)::int AS monthly_min_volume, ' +
      'COALESCE(g.contract_no, '''')::varchar(80) AS contract_no, ' +
      'COALESCE(g.contract_period, '''')::varchar(80) AS contract_period, ' +
      'COALESCE(g.ppn_mode, ''EXCLUDE_PPN'')::varchar(20) AS ppn_mode, ' +
      'COALESCE(g.ppn_pct, 11.00)::numeric(5,2) AS ppn_pct, ' +
      'COALESCE(g.notes, '''')::varchar(255) AS notes, ' +
      'COUNT(DISTINCT im.instrument_id)::int AS inst_cnt, ' +
      'COUNT(DISTINCT wu.work_unit) FILTER (WHERE wu.is_active)::int AS wu_cnt ' +
      'FROM lis.infinity_instrument_group g ' +
      'LEFT JOIN lis.infinity_instrument_master im ON im.group_id = g.id ' +
      'LEFT JOIN lis.infinity_workunit_master wu ON wu.group_id = g.id ' +
      'WHERE (:q = '''' OR g.group_code ILIKE :pat OR g.group_name ILIKE :pat ' +
      '  OR COALESCE(g.vendor_name, '''') ILIKE :pat) ' +
      'GROUP BY g.id, g.group_code, g.group_name, g.vendor_name, g.sort_order, ' +
      '  g.is_active, g.rerun_threshold_pct, g.qc_overhead_warn_pct, ' +
      '  g.monthly_min_volume, g.contract_no, g.contract_period, g.ppn_mode, g.ppn_pct, g.notes ' +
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
    QGroupWu.Close;
    LoadWorkUnitPicker;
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
    edRerunThreshold.Text := FormatFloat('0.00', QGroup.FieldByName('rerun_threshold_pct').AsFloat, TFormatSettings.Invariant);
    edQcWarnPct.Text := FormatFloat('0.00', QGroup.FieldByName('qc_overhead_warn_pct').AsFloat, TFormatSettings.Invariant);
    edMinVolume.Text := IntToStr(QGroup.FieldByName('monthly_min_volume').AsInteger);
    if SameText(QGroup.FieldByName('ppn_mode').AsString, 'INCLUDE_PPN') then
      cbPpnMode.ItemIndex := 1
    else if SameText(QGroup.FieldByName('ppn_mode').AsString, 'EXEMPT_PPN') then
      cbPpnMode.ItemIndex := 2
    else
      cbPpnMode.ItemIndex := 0;
    edPpnPct.Text := FormatFloat('0.00', QGroup.FieldByName('ppn_pct').AsFloat, TFormatSettings.Invariant);
    edContractNo.Text := QGroup.FieldByName('contract_no').AsString;
    edContractPeriod.Text := QGroup.FieldByName('contract_period').AsString;
    edNotes.Text := QGroup.FieldByName('notes').AsString;
    cbActive.Checked := QGroup.FieldByName('is_active').AsBoolean;
    lblGroupInstHdr.Caption := Format(
      'Group: [%s] %s', [FSelectedGroupCode, FSelectedGroupName]
    );
    LoadGroupWorkUnits;
    LoadWorkUnitPicker;
    LoadGroupInstruments;
  end;
end;

procedure TUniAdmInstrumentGroup.LoadGroupInstruments;
begin
  QGroupInst.Close;
  if FSelectedGroupId <= 0 then
    Exit;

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

procedure TUniAdmInstrumentGroup.LoadGroupWorkUnits;
begin
  QGroupWu.Close;
  if FSelectedGroupId <= 0 then
    Exit;

  QGroupWu.SQL.Text :=
    'SELECT wu.work_unit::varchar(150) AS work_unit, ' +
    'COALESCE(NULLIF(BTRIM(im.instrument_name), ''''), NULLIF(BTRIM(wu.instrument_id), ''''), ''-'')::varchar(150) AS instrument_name, ' +
    'wu.is_active ' +
    'FROM lis.infinity_workunit_master wu ' +
    'LEFT JOIN lis.infinity_instrument_master im ON im.instrument_id = wu.instrument_id ' +
    'WHERE wu.group_id = :gid ' +
    'ORDER BY wu.work_unit ASC';
  QGroupWu.ParamByName('gid').AsInteger := FSelectedGroupId;
  QGroupWu.Open;
end;

procedure TUniAdmInstrumentGroup.LoadWorkUnitPicker;
var
  Q: string;
begin
  Q := Trim(edCariWu.Text);
  QWuPicker.Close;
  QWuPicker.SQL.Text :=
    'SELECT wu.work_unit::varchar(150) AS work_unit, ' +
    'COALESCE(NULLIF(BTRIM(im.instrument_name), ''''), NULLIF(BTRIM(wu.instrument_id), ''''), ''-'')::varchar(150) AS instrument_name, ' +
    'COALESCE(NULLIF(BTRIM(g.group_name), ''''), ''(Belum Dikelompokkan)'')::varchar(120) AS current_group ' +
    'FROM lis.infinity_workunit_master wu ' +
    'LEFT JOIN lis.infinity_instrument_master im ON im.instrument_id = wu.instrument_id ' +
    'LEFT JOIN lis.infinity_instrument_group g ON g.id = wu.group_id ' +
    'WHERE wu.is_active = true ' +
    '  AND COALESCE(wu.group_id, 0) <> :gid ' +
    '  AND (:q = '''' OR wu.work_unit ILIKE :pat ' +
    '    OR COALESCE(im.instrument_name, wu.instrument_id, '''') ILIKE :pat ' +
    '    OR COALESCE(g.group_name, '''') ILIKE :pat) ' +
    'ORDER BY (wu.group_id IS NOT NULL) ASC, wu.work_unit ASC ' +
    'LIMIT 500';
  QWuPicker.ParamByName('gid').AsInteger := FSelectedGroupId;
  QWuPicker.ParamByName('q').AsString := Q;
  QWuPicker.ParamByName('pat').AsString := '%' + Q + '%';
  QWuPicker.Open;
end;

procedure TUniAdmInstrumentGroup.AssignWorkUnitToGroup(const AWorkUnit: string);
var
  WuVal, Actor: string;
begin
  if FSelectedGroupId <= 0 then
  begin
    ShowMessage('Pilih atau simpan Group Instrument terlebih dahulu.');
    Exit;
  end;
  WuVal := Trim(AWorkUnit);
  if WuVal = '' then
  begin
    ShowMessage('WorkUnit wajib diisi.');
    Exit;
  end;
  Actor := CurrentActor;

  QExec.Close;
  QExec.SQL.Text :=
    'INSERT INTO lis.infinity_workunit_master ' +
    '  (work_unit, group_id, is_active, created_by, updated_by, updated_at) ' +
    'VALUES ' +
    '  (:wu, :gid, true, :actor, :actor, CURRENT_TIMESTAMP) ' +
    'ON CONFLICT (work_unit) DO UPDATE SET ' +
    '  group_id = EXCLUDED.group_id, ' +
    '  is_active = true, ' +
    '  updated_by = EXCLUDED.updated_by, ' +
    '  updated_at = CURRENT_TIMESTAMP';
  QExec.ParamByName('wu').AsString := WuVal;
  QExec.ParamByName('gid').AsInteger := FSelectedGroupId;
  QExec.ParamByName('actor').AsString := Actor;
  QExec.ExecSQL;

  LoadGroups;
  ShowToast(Format('WorkUnit [%s] dimasukkan ke Group [%s].', [WuVal, FSelectedGroupCode]));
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
  edRerunThreshold.Text := FormatFloat('0.00', QGroup.FieldByName('rerun_threshold_pct').AsFloat, TFormatSettings.Invariant);
  edQcWarnPct.Text := FormatFloat('0.00', QGroup.FieldByName('qc_overhead_warn_pct').AsFloat, TFormatSettings.Invariant);
  edMinVolume.Text := IntToStr(QGroup.FieldByName('monthly_min_volume').AsInteger);
  if SameText(QGroup.FieldByName('ppn_mode').AsString, 'INCLUDE_PPN') then
    cbPpnMode.ItemIndex := 1
  else if SameText(QGroup.FieldByName('ppn_mode').AsString, 'EXEMPT_PPN') then
    cbPpnMode.ItemIndex := 2
  else
    cbPpnMode.ItemIndex := 0;
  edPpnPct.Text := FormatFloat('0.00', QGroup.FieldByName('ppn_pct').AsFloat, TFormatSettings.Invariant);
  edContractNo.Text := QGroup.FieldByName('contract_no').AsString;
  edContractPeriod.Text := QGroup.FieldByName('contract_period').AsString;
  edNotes.Text := QGroup.FieldByName('notes').AsString;
  cbActive.Checked := QGroup.FieldByName('is_active').AsBoolean;
  lblGroupInstHdr.Caption := Format(
    'Group: [%s] %s', [FSelectedGroupCode, FSelectedGroupName]
  );
  LoadGroupWorkUnits;
  LoadWorkUnitPicker;
  LoadGroupInstruments;
end;

procedure TUniAdmInstrumentGroup.btnSyncWorkUnitClick(Sender: TObject);
var
  Cnt: Integer;
begin
  ShowMask('Menyinkronkan daftar WorkUnit dari lis.infinity_test_recap...');
  UniSession.Synchronize();
  try
    QExec.Close;
    QExec.SQL.Text := 'SELECT lis.fn_sync_workunit_master() AS cnt';
    QExec.Open;
    Cnt := QExec.FieldByName('cnt').AsInteger;
    QExec.Close;

    LoadGroups;
    ShowToast(Format('Sync WorkUnit selesai: %d unit disinkronkan.', [Cnt]));
  finally
    HideMask;
  end;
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
  CodeVal, NameVal, VendorVal, NotesVal, Actor, ContractNoVal, ContractPeriodVal, PpnModeVal: string;
  SortVal, MinVolVal: Integer;
  RerunThrVal, QcWarnVal, PpnPctVal: Double;
begin
  CodeVal := UpperCase(Trim(edGroupCode.Text));
  NameVal := Trim(edGroupName.Text);
  VendorVal := Trim(edVendorName.Text);
  NotesVal := Trim(edNotes.Text);
  ContractNoVal := Trim(edContractNo.Text);
  ContractPeriodVal := Trim(edContractPeriod.Text);
  SortVal := StrToIntDef(Trim(edSortOrder.Text), 10);
  MinVolVal := StrToIntDef(Trim(edMinVolume.Text), 0);
  if MinVolVal < 0 then
    MinVolVal := 0;
  RerunThrVal := StrToFloatDef(StringReplace(Trim(edRerunThreshold.Text), ',', '.', [rfReplaceAll]), 5.00, TFormatSettings.Invariant);
  if (RerunThrVal < 0) or (RerunThrVal > 100) then
    RerunThrVal := 5.00;
  QcWarnVal := StrToFloatDef(StringReplace(Trim(edQcWarnPct.Text), ',', '.', [rfReplaceAll]), 15.00, TFormatSettings.Invariant);
  if (QcWarnVal < 0) or (QcWarnVal > 200) then
    QcWarnVal := 15.00;
  PpnPctVal := StrToFloatDef(StringReplace(Trim(edPpnPct.Text), ',', '.', [rfReplaceAll]), 11.00, TFormatSettings.Invariant);
  if (PpnPctVal < 0) or (PpnPctVal > 100) then
    PpnPctVal := 11.00;
  case cbPpnMode.ItemIndex of
    1: PpnModeVal := 'INCLUDE_PPN';
    2: PpnModeVal := 'EXEMPT_PPN';
  else
    PpnModeVal := 'EXCLUDE_PPN';
  end;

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
      '  rerun_threshold_pct = :rerun_thr, qc_overhead_warn_pct = :qc_warn, ' +
      '  monthly_min_volume = :min_vol, contract_no = NULLIF(:cno, ''''), ' +
      '  contract_period = NULLIF(:cper, ''''), ppn_mode = :ppn_mode, ppn_pct = :ppn_pct, ' +
      '  is_active = :active, notes = NULLIF(:notes, ''''), ' +
      '  updated_by = :actor, updated_at = CURRENT_TIMESTAMP ' +
      'WHERE id = :id';
    QExec.ParamByName('id').AsInteger := FSelectedGroupId;
  end
  else
  begin
    QExec.SQL.Text :=
      'INSERT INTO lis.infinity_instrument_group ' +
      '  (group_code, group_name, vendor_name, sort_order, rerun_threshold_pct, qc_overhead_warn_pct, ' +
      '   monthly_min_volume, contract_no, contract_period, ppn_mode, ppn_pct, ' +
      '   is_active, notes, created_by, updated_by, updated_at) ' +
      'VALUES ' +
      '  (:code, :name, NULLIF(:vendor, ''''), :sort_ord, :rerun_thr, :qc_warn, ' +
      '   :min_vol, NULLIF(:cno, ''''), NULLIF(:cper, ''''), :ppn_mode, :ppn_pct, ' +
      '   :active, NULLIF(:notes, ''''), :actor, :actor, CURRENT_TIMESTAMP) ' +
      'ON CONFLICT (group_code) DO UPDATE SET ' +
      '  group_name = EXCLUDED.group_name, ' +
      '  vendor_name = EXCLUDED.vendor_name, ' +
      '  sort_order = EXCLUDED.sort_order, ' +
      '  rerun_threshold_pct = EXCLUDED.rerun_threshold_pct, ' +
      '  qc_overhead_warn_pct = EXCLUDED.qc_overhead_warn_pct, ' +
      '  monthly_min_volume = EXCLUDED.monthly_min_volume, ' +
      '  contract_no = EXCLUDED.contract_no, ' +
      '  contract_period = EXCLUDED.contract_period, ' +
      '  ppn_mode = EXCLUDED.ppn_mode, ' +
      '  ppn_pct = EXCLUDED.ppn_pct, ' +
      '  is_active = EXCLUDED.is_active, ' +
      '  notes = EXCLUDED.notes, ' +
      '  updated_by = EXCLUDED.updated_by, ' +
      '  updated_at = CURRENT_TIMESTAMP';
  end;
  QExec.ParamByName('code').AsString := CodeVal;
  QExec.ParamByName('name').AsString := NameVal;
  QExec.ParamByName('vendor').AsString := VendorVal;
  QExec.ParamByName('sort_ord').AsInteger := SortVal;
  QExec.ParamByName('rerun_thr').AsFloat := RerunThrVal;
  QExec.ParamByName('qc_warn').AsFloat := QcWarnVal;
  QExec.ParamByName('min_vol').AsInteger := MinVolVal;
  QExec.ParamByName('cno').AsString := ContractNoVal;
  QExec.ParamByName('cper').AsString := ContractPeriodVal;
  QExec.ParamByName('ppn_mode').AsString := PpnModeVal;
  QExec.ParamByName('ppn_pct').AsFloat := PpnPctVal;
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
    Format('Hapus Group [%s] (%s)? Instrumen dan WorkUnit di dalamnya menjadi "Belum Dikelompokkan".',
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

procedure TUniAdmInstrumentGroup.edWorkUnitKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    btnAddWuClick(Sender);
  end;
end;

procedure TUniAdmInstrumentGroup.btnAddWuClick(Sender: TObject);
begin
  AssignWorkUnitToGroup(edWorkUnit.Text);
  if FSelectedGroupId > 0 then
  begin
    edWorkUnit.Text := '';
    if edWorkUnit.CanFocus then
      edWorkUnit.SetFocus;
  end;
end;

procedure TUniAdmInstrumentGroup.btnRemoveWuClick(Sender: TObject);
var
  WuVal: string;
begin
  if (not QGroupWu.Active) or QGroupWu.IsEmpty then
    Exit;
  WuVal := QGroupWu.FieldByName('work_unit').AsString;

  QExec.Close;
  QExec.SQL.Text :=
    'UPDATE lis.infinity_workunit_master ' +
    'SET group_id = NULL, updated_by = :actor, updated_at = CURRENT_TIMESTAMP ' +
    'WHERE work_unit = :wu';
  QExec.ParamByName('wu').AsString := WuVal;
  QExec.ParamByName('actor').AsString := CurrentActor;
  QExec.ExecSQL;

  LoadGroups;
  ShowToast(Format('WorkUnit [%s] dikeluarkan dari Group.', [WuVal]));
end;

procedure TUniAdmInstrumentGroup.edCariWuKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    LoadWorkUnitPicker;
  end;
end;

procedure TUniAdmInstrumentGroup.btnCariWuClick(Sender: TObject);
begin
  LoadWorkUnitPicker;
end;

procedure TUniAdmInstrumentGroup.btnAssignWuClick(Sender: TObject);
begin
  if (not QWuPicker.Active) or QWuPicker.IsEmpty then
  begin
    ShowToast('Pilih WorkUnit dari daftar WorkUnit Tersedia di bawah terlebih dahulu.');
    Exit;
  end;
  AssignWorkUnitToGroup(QWuPicker.FieldByName('work_unit').AsString);
end;

procedure TUniAdmInstrumentGroup.grdWuPickerDblClick(Sender: TObject);
begin
  btnAssignWuClick(Sender);
end;

initialization
  RegisterClass(TUniAdmInstrumentGroup);

end.
