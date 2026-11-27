unit UnitRepCprrInfinity;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,
  System.Classes, Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls,
  Data.DB, FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Stan.Async, FireDAC.DApt, FireDAC.Comp.DataSet, FireDAC.Comp.Client,
  uniGUITypes, uniGUIAbstractClasses, uniGUIClasses, uniGUIFrame,
  uniGUIBaseClasses, uniPanel, uniPageControl, uniButton, uniLabel,
  uniMultiItem, uniComboBox, uniBasicGrid, uniDBGrid, uniHTMLFrame,
  uniURLFrame;

type
  TUniRepCprrInfinity = class(TUniFrame)
    pnlTop: TUniContainerPanel;
    lblPeriode: TUniLabel;
    cbPeriode: TUniComboBox;
    lblGroup: TUniLabel;
    cbGroup: TUniComboBox;
    lblInstrument: TUniLabel;
    cbInstrument: TUniComboBox;
    lblReagent: TUniLabel;
    cbReagent: TUniComboBox;
    lblStatus: TUniLabel;
    cbStatus: TUniComboBox;
    btnTampilkan: TUniButton;
    btnReset: TUniButton;
    btnPdf: TUniButton;
    btnExcel: TUniButton;
    btnCsv: TUniButton;
    btnLockPeriod: TUniButton;
    lblScopeHint: TUniLabel;
    htmlKpi: TUniHTMLFrame;
    pcMain: TUniPageControl;
    tsGroupBilling: TUniTabSheet;
    grdGroupBill: TUniDBGrid;
    tsReagent: TUniTabSheet;
    grdReagent: TUniDBGrid;
    tsDetail: TUniTabSheet;
    grdDetail: TUniDBGrid;
    tsAudit: TUniTabSheet;
    pnlAuditActions: TUniContainerPanel;
    lblAuditScope: TUniLabel;
    cbAuditScope: TUniComboBox;
    btnMarkVendorFault: TUniButton;
    btnMarkCitoBillable: TUniButton;
    btnMarkExclude: TUniButton;
    btnClearAdj: TUniButton;
    grdAudit: TUniDBGrid;
    tsPdf: TUniTabSheet;
    urlPdf: TUniURLFrame;
    QMeta: TFDQuery;
    QKpi: TFDQuery;
    QGroupBill: TFDQuery;
    dsGroupBill: TDataSource;
    QReagent: TFDQuery;
    dsReagent: TDataSource;
    QDetail: TFDQuery;
    dsDetail: TDataSource;
    QAudit: TFDQuery;
    dsAudit: TDataSource;
    QExec: TFDQuery;
    procedure UniFrameCreate(Sender: TObject);
    procedure UniFrameDestroy(Sender: TObject);
    procedure UniFrameReady(Sender: TObject);
    procedure cbPeriodeKeyPress(Sender: TObject; var Key: Char);
    procedure OnFilterChanged(Sender: TObject);
    procedure cbGroupChange(Sender: TObject);
    procedure btnTampilkanClick(Sender: TObject);
    procedure btnResetClick(Sender: TObject);
    procedure btnPdfClick(Sender: TObject);
    procedure btnExcelClick(Sender: TObject);
    procedure btnCsvClick(Sender: TObject);
    procedure btnLockPeriodClick(Sender: TObject);
    procedure pcMainChange(Sender: TObject);
    procedure cbAuditScopeChange(Sender: TObject);
    procedure btnMarkVendorFaultClick(Sender: TObject);
    procedure btnMarkCitoBillableClick(Sender: TObject);
    procedure btnMarkExcludeClick(Sender: TObject);
    procedure btnClearAdjClick(Sender: TObject);
  private
    FGroupCodes: TStringList;
    FInstrumentIds: TStringList;
    FIsLoading: Boolean;
    FIsBusy: Boolean;
    FGroupBillLoaded: Boolean;
    FReagentLoaded: Boolean;
    FDetailLoaded: Boolean;
    FAuditLoaded: Boolean;
    FFilterDirty: Boolean;
    FCurrentLockStatus: string;
    FCurrentBarNo: string;
    function CurrentActor: string;
    function SelectedPeriode: string;
    function SelectedGroupFilter: string;
    function SelectedInstrumentFilter: string;
    function SelectedReagentFilter: string;
    function SelectedStatusFilter: string;
    procedure LoadFilterLists;
    procedure LoadInstrumentList;
    procedure SetActionButtonsEnabled(AEnabled: Boolean);
    procedure ResetTabCaptions;
    procedure UpdateLockButtonState;
    procedure UpdateScopeStatus(AElapsedMs: Int64 = -1);
    procedure LoadKpi;
    procedure LoadGroupBillingTab;
    procedure LoadReagentTab;
    procedure LoadDetailTab;
    procedure LoadAuditTab;
    procedure LoadActiveReportData(AShowProgress: Boolean = False);
    procedure RenderKpiCards;
    procedure ApplyOrderAdjustment(const AAdjType, AReason: string);
    procedure LockPeriodCallback(Sender: TComponent; Res: Integer);
    procedure UnlockPeriodCallback(Sender: TComponent; Res: Integer);
  public
    { Public declarations }
  end;

implementation

{$R *.dfm}

uses
  MainModule, ServerModule, uniGUIApplication, UnitOpenLabsBrand,
  UnitReportJasper;

function HtmlEsc(const S: string): string;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;

function CsvEsc(const S: string): string;
var
  Clean: string;
begin
  Clean := StringReplace(S, '"', '""', [rfReplaceAll]);
  Clean := StringReplace(Clean, #13, ' ', [rfReplaceAll]);
  Clean := StringReplace(Clean, #10, ' ', [rfReplaceAll]);
  Result := '"' + Clean + '"';
end;

function JsToastEsc(const S: string): string;
begin
  Result := StringReplace(S, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
  Result := StringReplace(Result, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
end;

function TUniRepCprrInfinity.CurrentActor: string;
begin
  Result := Trim(UniMainModule.UserName);
  if Result = '' then
    Result := 'openlab';
end;

procedure TUniRepCprrInfinity.UniFrameCreate(Sender: TObject);
begin
  FGroupCodes := TStringList.Create;
  FInstrumentIds := TStringList.Create;
  FCurrentLockStatus := 'OPEN';
  FCurrentBarNo := '-';

  QMeta.Connection := UniMainModule.FDConnection1;
  QKpi.Connection := UniMainModule.FDConnection1;
  QGroupBill.Connection := UniMainModule.FDConnection1;
  QReagent.Connection := UniMainModule.FDConnection1;
  QDetail.Connection := UniMainModule.FDConnection1;
  QAudit.Connection := UniMainModule.FDConnection1;
  QExec.Connection := UniMainModule.FDConnection1;

  btnTampilkan.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-primary"; }';
  btnReset.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnPdf.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnExcel.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnCsv.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnLockPeriod.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
end;

procedure TUniRepCprrInfinity.UniFrameDestroy(Sender: TObject);
begin
  FreeAndNil(FGroupCodes);
  FreeAndNil(FInstrumentIds);
end;

procedure TUniRepCprrInfinity.UniFrameReady(Sender: TObject);
begin
  FIsLoading := True;
  try
    LoadFilterLists;
  finally
    FIsLoading := False;
  end;
  LoadActiveReportData(False);
end;

procedure TUniRepCprrInfinity.SetActionButtonsEnabled(AEnabled: Boolean);
begin
  btnTampilkan.Enabled := AEnabled;
  btnReset.Enabled := AEnabled;
  btnPdf.Enabled := AEnabled;
  btnExcel.Enabled := AEnabled;
  btnCsv.Enabled := AEnabled;
  btnLockPeriod.Enabled := AEnabled;
end;

procedure TUniRepCprrInfinity.ResetTabCaptions;
begin
  tsGroupBilling.Caption := 'Tagihan per Group / Vendor';
  tsReagent.Caption := 'Ringkasan per Reagen (CPRR)';
  tsDetail.Caption := 'Perbandingan SIMRS vs Infinity';
  tsAudit.Caption := 'Audit Selisih, Rerun & Penyesuaian';
end;

procedure TUniRepCprrInfinity.UpdateLockButtonState;
var
  IsLocked: Boolean;
begin
  IsLocked := SameText(FCurrentLockStatus, 'LOCKED');
  if IsLocked then
  begin
    btnLockPeriod.Caption := 'Buka Kunci BAR';
    btnLockPeriod.IconCls := 'x-fas fa-lock-open';
    btnLockPeriod.Hint := 'Periode terkunci (' + FCurrentBarNo + '). Klik untuk membuka kunci revisi.';
  end
  else
  begin
    btnLockPeriod.Caption := 'Kunci Periode (BAR)';
    btnLockPeriod.IconCls := 'x-fas fa-lock';
    btnLockPeriod.Hint := 'Kunci snapshot periode ini sebagai Berita Acara Rekonsiliasi (BAR).';
  end;
  btnMarkVendorFault.Enabled := not IsLocked;
  btnMarkCitoBillable.Enabled := not IsLocked;
  btnMarkExclude.Enabled := not IsLocked;
  btnClearAdj.Enabled := not IsLocked;
end;

procedure TUniRepCprrInfinity.UpdateScopeStatus(AElapsedMs: Int64);
var
  GrpLbl, InstLbl, TimingText: string;
begin
  if FFilterDirty then
  begin
    lblScopeHint.Font.Color := $003B4ED9;
    lblScopeHint.Caption := 'Filter diubah — klik Tampilkan untuk memperbarui data.';
    Exit;
  end;

  lblScopeHint.Font.Color := $0064584D;
  GrpLbl := Trim(cbGroup.Text);
  if GrpLbl = '' then
    GrpLbl := 'Semua Group';
  InstLbl := Trim(cbInstrument.Text);
  if InstLbl = '' then
    InstLbl := 'Semua Alat';
  if AElapsedMs >= 0 then
    TimingText := Format(' (%s dtk)', [FormatFloat('0.00', AElapsedMs / 1000.0)])
  else
    TimingText := '';
  lblScopeHint.Caption := Format('Periode %s | %s | %s%s', [SelectedPeriode, GrpLbl, InstLbl, TimingText]);
end;

function TUniRepCprrInfinity.SelectedPeriode: string;
begin
  Result := Trim(cbPeriode.Text);
  if Result = '' then
    Result := FormatDateTime('yyyymm', Now);
end;

function TUniRepCprrInfinity.SelectedGroupFilter: string;
var
  Idx: Integer;
begin
  Idx := cbGroup.ItemIndex;
  if (FGroupCodes <> nil) and (Idx >= 0) and (Idx < FGroupCodes.Count) then
    Result := FGroupCodes[Idx]
  else
    Result := '';
end;

function TUniRepCprrInfinity.SelectedInstrumentFilter: string;
var
  Idx: Integer;
begin
  Idx := cbInstrument.ItemIndex;
  if (FInstrumentIds <> nil) and (Idx >= 0) and (Idx < FInstrumentIds.Count) then
    Result := FInstrumentIds[Idx]
  else
    Result := '';
end;

function TUniRepCprrInfinity.SelectedReagentFilter: string;
begin
  if cbReagent.ItemIndex <= 0 then
    Result := ''
  else
    Result := Trim(cbReagent.Text);
end;

function TUniRepCprrInfinity.SelectedStatusFilter: string;
begin
  case cbStatus.ItemIndex of
    1: Result := 'MATCHED';
    2: Result := 'UNMAPPED_TEST';
    3: Result := 'ORDER_MISMATCH';
    4: Result := 'NO_SIMRS_ORDER';
    5: Result := 'NON_PATIENT_QC';
    6: Result := 'NON_BILLABLE_CALC';
    7: Result := 'UNVALIDATED_NO_RESULT';
    8: Result := 'DUPLICATE_PREV_PERIOD';
  else
    Result := '';
  end;
end;

procedure TUniRepCprrInfinity.LoadFilterLists;
var
  CurYm, Val: string;
begin
  CurYm := FormatDateTime('yyyymm', Now);

  cbPeriode.Items.BeginUpdate;
  try
    cbPeriode.Items.Clear;
    QMeta.Close;
    QMeta.SQL.Text :=
      'SELECT DISTINCT periode FROM lis.infinity_test_recap ORDER BY periode DESC';
    QMeta.Open;
    while not QMeta.Eof do
    begin
      Val := Trim(QMeta.FieldByName('periode').AsString);
      if Val <> '' then
        cbPeriode.Items.Add(Val);
      QMeta.Next;
    end;
    QMeta.Close;
    if cbPeriode.Items.IndexOf(CurYm) < 0 then
      cbPeriode.Items.Add(CurYm);
    if cbPeriode.Items.Count > 0 then
      cbPeriode.ItemIndex := 0
    else
      cbPeriode.Text := CurYm;
  finally
    cbPeriode.Items.EndUpdate;
  end;

  cbReagent.Items.BeginUpdate;
  try
    cbReagent.Items.Clear;
    cbReagent.Items.Add('Semua Reagen');
    QMeta.Close;
    QMeta.SQL.Text :=
      'SELECT DISTINCT COALESCE(NULLIF(BTRIM(reagent_name), ''''), test_name, r_tests) AS r_name ' +
      'FROM lis.infinity_test_master ' +
      'WHERE is_active = true ' +
      'ORDER BY 1 ASC';
    QMeta.Open;
    while not QMeta.Eof do
    begin
      Val := Trim(QMeta.FieldByName('r_name').AsString);
      if Val <> '' then
        cbReagent.Items.Add(Val);
      QMeta.Next;
    end;
    QMeta.Close;
    cbReagent.ItemIndex := 0;
  finally
    cbReagent.Items.EndUpdate;
  end;

  cbGroup.Items.BeginUpdate;
  try
    cbGroup.Items.Clear;
    FGroupCodes.Clear;
    cbGroup.Items.Add('Semua Group / Vendor');
    FGroupCodes.Add('');

    QMeta.Close;
    QMeta.SQL.Text :=
      'SELECT group_code::varchar(30) AS group_code, ' +
      'CASE WHEN NULLIF(BTRIM(vendor_name), '''') IS NOT NULL ' +
      '  THEN (group_name || '' ('' || vendor_name || '')'') ' +
      '  ELSE group_name END::varchar(220) AS grp_label ' +
      'FROM lis.infinity_instrument_group ' +
      'WHERE is_active = true ' +
      'ORDER BY sort_order ASC, group_name ASC';
    QMeta.Open;
    while not QMeta.Eof do
    begin
      Val := Trim(QMeta.FieldByName('group_code').AsString);
      if Val <> '' then
      begin
        cbGroup.Items.Add(Trim(QMeta.FieldByName('grp_label').AsString));
        FGroupCodes.Add(Val);
      end;
      QMeta.Next;
    end;
    QMeta.Close;

    cbGroup.Items.Add('Belum Dikelompokkan');
    FGroupCodes.Add('__UNGROUPED__');
    cbGroup.ItemIndex := 0;
  finally
    cbGroup.Items.EndUpdate;
  end;

  LoadInstrumentList;
end;

procedure TUniRepCprrInfinity.LoadInstrumentList;
var
  GrpCode, Val: string;
begin
  GrpCode := SelectedGroupFilter;
  cbInstrument.Items.BeginUpdate;
  try
    cbInstrument.Items.Clear;
    FInstrumentIds.Clear;
    if GrpCode = '' then
      cbInstrument.Items.Add('Semua Alat')
    else
      cbInstrument.Items.Add('Semua Alat (Group Ini)');
    FInstrumentIds.Add('');

    QMeta.Close;
    QMeta.SQL.Text :=
      'SELECT inst_id::varchar(100) AS inst_id, ' +
      'COALESCE(NULLIF(BTRIM(inst_name), ''''), inst_id)::varchar(150) AS inst_name ' +
      'FROM (' +
      '  SELECT im.instrument_id AS inst_id, MAX(im.instrument_name) AS inst_name ' +
      '  FROM lis.infinity_instrument_master im ' +
      '  LEFT JOIN lis.infinity_instrument_group g ON g.id = im.group_id ' +
      '  WHERE im.is_active = true ' +
      '    AND (:grp = '''' ' +
      '      OR (:grp = ''__UNGROUPED__'' AND im.group_id IS NULL) ' +
      '      OR UPPER(BTRIM(COALESCE(g.group_code, ''''))) = UPPER(BTRIM(:grp)) ' +
      '      OR EXISTS (' +
      '        SELECT 1 FROM lis.infinity_workunit_master wu ' +
      '        JOIN lis.infinity_instrument_group gw ON gw.id = wu.group_id ' +
      '        WHERE wu.instrument_id = im.instrument_id ' +
      '          AND wu.is_active = true ' +
      '          AND UPPER(BTRIM(gw.group_code)) = UPPER(BTRIM(:grp))' +
      '      )) ' +
      '  GROUP BY im.instrument_id ' +
      '  UNION ' +
      '  SELECT r.instrument_id AS inst_id, MAX(r.instrument_name) AS inst_name ' +
      '  FROM lis.infinity_test_recap r ' +
      '  WHERE (:grp = '''' OR :grp = ''__UNGROUPED__'') ' +
      '    AND NULLIF(BTRIM(r.instrument_id), '''') IS NOT NULL ' +
      '    AND NOT EXISTS (' +
      '      SELECT 1 FROM lis.infinity_instrument_master m WHERE m.instrument_id = r.instrument_id' +
      '    ) ' +
      '  GROUP BY r.instrument_id' +
      ') s ' +
      'ORDER BY 2 ASC';
    QMeta.ParamByName('grp').AsString := GrpCode;
    QMeta.Open;
    while not QMeta.Eof do
    begin
      Val := Trim(QMeta.FieldByName('inst_id').AsString);
      if Val <> '' then
      begin
        cbInstrument.Items.Add(Trim(QMeta.FieldByName('inst_name').AsString));
        FInstrumentIds.Add(Val);
      end;
      QMeta.Next;
    end;
    QMeta.Close;

    if (GrpCode = '') or (GrpCode = '__UNGROUPED__') then
    begin
      cbInstrument.Items.Add('Manual / Tanpa Alat');
      FInstrumentIds.Add('__MANUAL__');
    end;
    cbInstrument.ItemIndex := 0;
  finally
    cbInstrument.Items.EndUpdate;
  end;
end;

procedure TUniRepCprrInfinity.OnFilterChanged(Sender: TObject);
begin
  if FIsLoading then
    Exit;
  FFilterDirty := True;
  UpdateScopeStatus(-1);
end;

procedure TUniRepCprrInfinity.cbPeriodeKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    Key := #0;
    btnTampilkanClick(Sender);
  end;
end;

procedure TUniRepCprrInfinity.cbGroupChange(Sender: TObject);
begin
  if FIsLoading then
    Exit;
  FIsLoading := True;
  try
    LoadInstrumentList;
  finally
    FIsLoading := False;
  end;
  FFilterDirty := True;
  UpdateScopeStatus(-1);
end;

procedure TUniRepCprrInfinity.RenderKpiCards;
var
  PeriodLbl, RerunBorder, RerunValColor, ExcessBorder, ExcessValColor, LockBadge, CostHtml: string;
  SimrsOrders, SimrsMapped, Reportable, TotalRuns, RerunCnt, MatchedCnt, UnmatchedCnt: Int64;
  VendorFault, ChargeableRerun, FreeQuota, ExcessRerun, TotalBillable, QcCalRuns, ExcludedRuns: Int64;
  RerunPct, RerunThr, MatchedPct, QcOverheadPct, EstTotalCost: Double;
begin
  if (not QKpi.Active) or QKpi.IsEmpty then
  begin
    FCurrentLockStatus := 'OPEN';
    FCurrentBarNo := '-';
    UpdateLockButtonState;
    htmlKpi.HTML.Text :=
      '<div style="margin:10px 14px;padding:16px 20px;background:#FFFFFF;border:1px solid ' +
      OL_CARD_BORDER_HEX + ';border-radius:6px;color:#5A6B7B;font-family:Roboto,Segoe UI,Arial,sans-serif;' +
      'box-shadow:0 1px 3px rgba(26,36,51,0.06);">Belum ada data KPI untuk filter ini.</div>';
    Exit;
  end;

  PeriodLbl := QKpi.FieldByName('period_label').AsString;
  SimrsOrders := QKpi.FieldByName('simrs_total_orders').AsLargeInt;
  SimrsMapped := QKpi.FieldByName('simrs_mapped_orders').AsLargeInt;
  Reportable := QKpi.FieldByName('total_reportable_tests').AsLargeInt;
  TotalRuns := QKpi.FieldByName('total_runs').AsLargeInt;
  RerunCnt := QKpi.FieldByName('total_rerun_count').AsLargeInt;
  RerunPct := QKpi.FieldByName('overall_rerun_pct').AsFloat;
  RerunThr := QKpi.FieldByName('rerun_threshold_pct').AsFloat;
  VendorFault := QKpi.FieldByName('vendor_fault_rerun').AsLargeInt;
  ChargeableRerun := QKpi.FieldByName('chargeable_rerun_count').AsLargeInt;
  FreeQuota := QKpi.FieldByName('free_rerun_quota').AsLargeInt;
  ExcessRerun := QKpi.FieldByName('billable_excess_rerun').AsLargeInt;
  TotalBillable := QKpi.FieldByName('total_billable_tests').AsLargeInt;
  EstTotalCost := QKpi.FieldByName('est_total_billable_cost').AsFloat;
  QcCalRuns := QKpi.FieldByName('qc_cal_runs').AsLargeInt;
  QcOverheadPct := QKpi.FieldByName('qc_cal_overhead_pct').AsFloat;
  ExcludedRuns := QKpi.FieldByName('non_billable_excluded_runs').AsLargeInt;
  MatchedCnt := QKpi.FieldByName('matched_tests').AsLargeInt;
  UnmatchedCnt := QKpi.FieldByName('unmatched_tests').AsLargeInt;
  MatchedPct := QKpi.FieldByName('matched_pct').AsFloat;
  FCurrentLockStatus := Trim(QKpi.FieldByName('period_lock_status').AsString);
  FCurrentBarNo := Trim(QKpi.FieldByName('bar_number').AsString);
  UpdateLockButtonState;

  if RerunPct > RerunThr then
  begin
    RerunBorder := OL_ACCENT_HEX;
    RerunValColor := OL_ACCENT_HEX;
  end
  else
  begin
    RerunBorder := OL_PRIMARY_HEX;
    RerunValColor := OL_DARK_INK_HEX;
  end;

  if ExcessRerun > 0 then
  begin
    ExcessBorder := OL_ACCENT_HEX;
    ExcessValColor := OL_ACCENT_HEX;
  end
  else
  begin
    ExcessBorder := OL_PRIMARY_HEX;
    ExcessValColor := OL_PRIMARY_HEX;
  end;

  if SameText(FCurrentLockStatus, 'LOCKED') then
    LockBadge := '<span style="display:inline-block;padding:1px 6px;border-radius:3px;background:#E6F4EA;color:#1E7E34;font-weight:700;font-size:10px;">TERKUNCI</span>'
  else if SameText(FCurrentLockStatus, 'REOPENED') then
    LockBadge := '<span style="display:inline-block;padding:1px 6px;border-radius:3px;background:#FEF3C7;color:#B45309;font-weight:700;font-size:10px;">REVISI</span>'
  else
    LockBadge := '<span style="display:inline-block;padding:1px 6px;border-radius:3px;background:#E8EEF6;color:#2B3958;font-weight:700;font-size:10px;">TERBUKA</span>';

  if EstTotalCost > 0 then
    CostHtml := 'Est. Tagihan: <b>Rp ' + FormatFloat('#,##0', EstTotalCost) + '</b>'
  else
    CostHtml := 'Excess &gt; ' + FormatFloat('0.##', RerunThr) + '%: <b>' + FormatFloat('#,##0', ExcessRerun) + ' tes</b>';

  htmlKpi.HTML.Text :=
    '<div style="display:flex;gap:10px;padding:10px 14px;background:' + OL_PAGE_BG_HEX +
    ';border-bottom:1px solid ' + OL_CARD_BORDER_HEX + ';font-family:Roboto,Segoe UI,Arial,sans-serif;">' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Order SIMRS (' + HtmlEsc(PeriodLbl) + ')</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:2px;font-variant-numeric:tabular-nums;">' + FormatFloat('#,##0', SimrsOrders) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">Ter-map Infinity: <b>' + FormatFloat('#,##0', SimrsMapped) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Exclude batal/rujuk keluar aktif</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Reportable Billable</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:2px;font-variant-numeric:tabular-nums;">' + FormatFloat('#,##0', Reportable) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">Runs pasien: <b>' + FormatFloat('#,##0', TotalRuns) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Calc/Unval/Dup dikecualikan: <b>' + FormatFloat('#,##0', ExcludedRuns) + '</b></div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + RerunBorder + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Rerun &amp; % Rerun / Reportable</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + RerunValColor + ';margin-top:2px;font-variant-numeric:tabular-nums;">' +
    FormatFloat('#,##0', ChargeableRerun) + ' <span style="font-size:13.5px;">(' + FormatFloat('0.00', RerunPct) + '%)</span></div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">Total rerun: <b>' + FormatFloat('#,##0', RerunCnt) +
    '</b> | Exempt vendor: <b>' + FormatFloat('#,##0', VendorFault) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Kuota bebas (' + FormatFloat('0.##', RerunThr) + '%): <b>' + FormatFloat('#,##0', FreeQuota) + '</b></div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + ExcessBorder + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Total Ditagihkan (CPRR)</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + ExcessValColor + ';margin-top:2px;font-variant-numeric:tabular-nums;">' +
    FormatFloat('#,##0', TotalBillable) + ' <span style="font-size:12px;font-weight:500;">(+' + FormatFloat('#,##0', ExcessRerun) + ' excess)</span></div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">' + CostHtml + '</div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">QC/Cal non-billable: <b>' + FormatFloat('#,##0', QcCalRuns) +
    '</b> (' + FormatFloat('0.00', QcOverheadPct) + '%)</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="display:flex;justify-content:space-between;align-items:center;">' +
    '<span style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">SIMRS &amp; Status BAR</span>' +
    LockBadge + '</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + OL_PRIMARY_HEX + ';margin-top:2px;font-variant-numeric:tabular-nums;">' +
    FormatFloat('0.00', MatchedPct) + '%</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">Cocok: <b>' + FormatFloat('#,##0', MatchedCnt) +
    '</b> | Selisih: <b>' + FormatFloat('#,##0', UnmatchedCnt) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">No BAR: <b>' + HtmlEsc(FCurrentBarNo) + '</b></div>' +
    '</div>' +

    '</div>';
end;

procedure TUniRepCprrInfinity.LoadKpi;
begin
  QKpi.Close;
  QKpi.SQL.Text := 'SELECT * FROM lis.fn_cprr_monthly_kpi(:p, :inst, :grp)';
  QKpi.ParamByName('p').AsString := SelectedPeriode;
  QKpi.ParamByName('inst').AsString := SelectedInstrumentFilter;
  QKpi.ParamByName('grp').AsString := SelectedGroupFilter;
  QKpi.Open;
  RenderKpiCards;
end;

procedure TUniRepCprrInfinity.LoadGroupBillingTab;
begin
  QGroupBill.Close;
  QGroupBill.SQL.Text :=
    'SELECT group_code::varchar(40) AS group_code, ' +
    'group_name::varchar(120) AS group_name, ' +
    'vendor_name::varchar(120) AS vendor_name, ' +
    'rerun_threshold_pct, reportable_tests, total_runs, reagent_used, ' +
    'total_rerun_count, vendor_fault_rerun, chargeable_rerun, rerun_pct, ' +
    'free_rerun_quota, billable_excess_rerun, total_billable_tests, ' +
    'est_reportable_cost, est_excess_rerun_cost, est_total_billable_cost, ' +
    'qc_cal_runs, qc_cal_overhead_pct, qc_overhead_warn_pct, ' +
    'non_billable_excluded_runs, matched_pct, ' +
    'lock_status::varchar(20) AS lock_status, ' +
    'bar_number::varchar(80) AS bar_number ' +
    'FROM lis.fn_cprr_monthly_by_group(:p)';
  QGroupBill.ParamByName('p').AsString := SelectedPeriode;
  QGroupBill.Open;
  FGroupBillLoaded := True;
  tsGroupBilling.Caption := Format('Tagihan per Group / Vendor (%d)', [QGroupBill.RecordCount]);
end;

procedure TUniRepCprrInfinity.LoadReagentTab;
begin
  QReagent.Close;
  QReagent.SQL.Text :=
    'SELECT reagent_code::varchar(50) AS reagent_code, ' +
    'reagent_name::varchar(255) AS reagent_name, ' +
    'test_variety_cnt, simrs_order_cnt, simrs_matched_orders, ' +
    'reportable_tests, matched_tests, unmatched_tests, ' +
    'total_runs, reagent_used, rerun_count, rerun_pct, matched_pct, ' +
    'vendor_fault_rerun, chargeable_rerun, free_rerun_quota, ' +
    'billable_excess_rerun, total_billable_tests, unit_cost, est_billable_cost, qc_cal_runs ' +
    'FROM lis.fn_cprr_monthly_by_reagent(:p, :inst, :grp)';
  QReagent.ParamByName('p').AsString := SelectedPeriode;
  QReagent.ParamByName('inst').AsString := SelectedInstrumentFilter;
  QReagent.ParamByName('grp').AsString := SelectedGroupFilter;
  QReagent.Open;
  FReagentLoaded := True;
  tsReagent.Caption := Format('Ringkasan per Reagen (%d)', [QReagent.RecordCount]);
end;

procedure TUniRepCprrInfinity.LoadDetailTab;
begin
  QDetail.Close;
  QDetail.SQL.Text :=
    'SELECT reagent_code::varchar(50) AS reagent_code, ' +
    'reagent_name::varchar(255) AS reagent_name, ' +
    'r_tests::varchar(100) AS r_tests, ' +
    'test_name::varchar(255) AS test_name, ' +
    'kd_tindakan, ' +
    'nm_tindakan::varchar(255) AS nm_tindakan, ' +
    'CASE reconcile_status ' +
    '  WHEN ''MATCHED'' THEN ''Cocok'' ' +
    '  WHEN ''UNMAPPED_TEST'' THEN ''Belum Di-map'' ' +
    '  WHEN ''NO_SIMRS_ORDER'' THEN ''Tanpa Order SIMRS'' ' +
    '  WHEN ''ORDER_MISMATCH'' THEN ''Order Berbeda'' ' +
    '  WHEN ''NON_PATIENT_QC'' THEN ''Non-Pasien / QC'' ' +
    '  WHEN ''NON_BILLABLE_CALC'' THEN ''Kalkulasi Non-Bill'' ' +
    '  WHEN ''UNVALIDATED_NO_RESULT'' THEN ''Belum Valid'' ' +
    '  WHEN ''DUPLICATE_PREV_PERIOD'' THEN ''Duplikat Bln Lalu'' ' +
    '  ELSE reconcile_status ' +
    'END::varchar(40) AS reconcile_status, ' +
    'simrs_order_cnt, reportable_tests, matched_tests, unmatched_tests, ' +
    'total_runs, reagent_used, rerun_count, rerun_pct, simrs_gap, ' +
    'vendor_fault_rerun, chargeable_rerun, billable_excess_rerun, ' +
    'total_billable_tests, is_calculated, unit_cost, est_billable_cost ' +
    'FROM lis.fn_cprr_monthly_detail(:p, :reag, :st, :inst, :grp)';
  QDetail.ParamByName('p').AsString := SelectedPeriode;
  QDetail.ParamByName('reag').AsString := SelectedReagentFilter;
  QDetail.ParamByName('st').AsString := SelectedStatusFilter;
  QDetail.ParamByName('inst').AsString := SelectedInstrumentFilter;
  QDetail.ParamByName('grp').AsString := SelectedGroupFilter;
  QDetail.Open;
  FDetailLoaded := True;
  tsDetail.Caption := Format('Perbandingan SIMRS vs Infinity (%d)', [QDetail.RecordCount]);
end;

procedure TUniRepCprrInfinity.LoadAuditTab;
var
  ScopeCond: string;
begin
  case cbAuditScope.ItemIndex of
    1: ScopeCond := 'reconcile_status <> ''MATCHED'' AND is_billable_reportable = true';
    2: ScopeCond := 'rerun_count > 0';
    3: ScopeCond := 'is_billable_reportable = false';
  else
    ScopeCond := '(reconcile_status <> ''MATCHED'' OR rerun_count > 0 OR adjustment_type IS NOT NULL)';
  end;

  QAudit.Close;
  QAudit.SQL.Text :=
    'SELECT ' +
    'CASE reconcile_status ' +
    '  WHEN ''MATCHED'' THEN ''Cocok'' ' +
    '  WHEN ''UNMAPPED_TEST'' THEN ''Belum Di-map'' ' +
    '  WHEN ''NO_SIMRS_ORDER'' THEN ''Tanpa Order SIMRS'' ' +
    '  WHEN ''ORDER_MISMATCH'' THEN ''Order Berbeda'' ' +
    '  WHEN ''NON_PATIENT_QC'' THEN ''Non-Pasien / QC'' ' +
    '  WHEN ''NON_BILLABLE_CALC'' THEN ''Kalkulasi Non-Bill'' ' +
    '  WHEN ''UNVALIDATED_NO_RESULT'' THEN ''Belum Valid'' ' +
    '  WHEN ''DUPLICATE_PREV_PERIOD'' THEN ''Duplikat Bln Lalu'' ' +
    '  ELSE reconcile_status ' +
    'END::varchar(40) AS reconcile_status, ' +
    'CASE WHEN vendor_name <> ''-'' THEN (group_name || '' ('' || vendor_name || '')'') ' +
    '  ELSE group_name END::varchar(220) AS group_name, ' +
    'instrument_name::varchar(150) AS instrument_name, ' +
    'COALESCE(ext_sample_id::text, ''-'')::varchar(80) AS ext_sample_id, ' +
    'r_order_tests::varchar(100) AS r_order_tests, ' +
    'r_tests::varchar(100) AS r_tests, ' +
    'COALESCE(test_name, r_tests)::varchar(255) AS test_name, ' +
    'sample_class::varchar(20) AS sample_class, ' +
    'COALESCE(has_validated, true) AS has_validated, ' +
    'COALESCE(flag_codes, ''-'')::varchar(60) AS flag_codes, ' +
    'jum, rerun_count, ' +
    'COALESCE(adjustment_type, ''-'')::varchar(30) AS adjustment_type, ' +
    'COALESCE(adjustment_reason, '''')::varchar(255) AS adjustment_reason ' +
    'FROM lis.v_infinity_recap_reconcile ' +
    'WHERE periode = :p AND ' + ScopeCond + ' ' +
    '  AND (:inst = '''' ' +
    '    OR (:inst = ''__MANUAL__'' AND COALESCE(instrument_id, '''') = '''') ' +
    '    OR instrument_id = :inst) ' +
    '  AND (:grp = '''' ' +
    '    OR (:grp = ''__UNGROUPED__'' AND COALESCE(group_code, '''') = '''') ' +
    '    OR UPPER(BTRIM(group_code)) = UPPER(BTRIM(:grp))) ' +
    'ORDER BY (adjustment_type IS NOT NULL) DESC, rerun_count DESC, jum DESC, ext_sample_id ASC ' +
    'LIMIT 1000';
  QAudit.ParamByName('p').AsString := SelectedPeriode;
  QAudit.ParamByName('inst').AsString := SelectedInstrumentFilter;
  QAudit.ParamByName('grp').AsString := SelectedGroupFilter;
  QAudit.Open;
  FAuditLoaded := True;
  tsAudit.Caption := Format('Audit Selisih, Rerun & Penyesuaian (%d)', [QAudit.RecordCount]);
end;

procedure TUniRepCprrInfinity.LoadActiveReportData(AShowProgress: Boolean);
var
  StartTick: UInt64;
begin
  StartTick := GetTickCount64;
  FGroupBillLoaded := False;
  FReagentLoaded := False;
  FDetailLoaded := False;
  FAuditLoaded := False;
  ResetTabCaptions;

  if AShowProgress then
  begin
    ShowMask('Memuat KPI CPRR (1/2)...');
    UniSession.Synchronize();
  end;
  LoadKpi;

  if AShowProgress then
  begin
    ShowMask('Memuat data tab aktif (2/2)...');
    UniSession.Synchronize();
  end;
  if pcMain.ActivePage = tsReagent then
    LoadReagentTab
  else if pcMain.ActivePage = tsDetail then
    LoadDetailTab
  else if pcMain.ActivePage = tsAudit then
    LoadAuditTab
  else
    LoadGroupBillingTab;

  FFilterDirty := False;
  UpdateScopeStatus(Int64(GetTickCount64 - StartTick));
end;

procedure TUniRepCprrInfinity.pcMainChange(Sender: TObject);
begin
  if FIsLoading or FIsBusy then
    Exit;

  if (pcMain.ActivePage = tsGroupBilling) and (not FGroupBillLoaded) then
  begin
    FIsBusy := True;
    SetActionButtonsEnabled(False);
    ShowMask('Memuat Tagihan per Group / Vendor...');
    UniSession.Synchronize();
    try
      try
        LoadGroupBillingTab;
      except
        on E: Exception do
          ShowMessage('Gagal memuat Tagihan per Group / Vendor: ' + sLineBreak + E.Message);
      end;
    finally
      HideMask;
      SetActionButtonsEnabled(True);
      FIsBusy := False;
    end;
  end
  else if (pcMain.ActivePage = tsReagent) and (not FReagentLoaded) then
  begin
    FIsBusy := True;
    SetActionButtonsEnabled(False);
    ShowMask('Memuat Ringkasan per Reagen...');
    UniSession.Synchronize();
    try
      try
        LoadReagentTab;
      except
        on E: Exception do
          ShowMessage('Gagal memuat Ringkasan per Reagen: ' + sLineBreak + E.Message);
      end;
    finally
      HideMask;
      SetActionButtonsEnabled(True);
      FIsBusy := False;
    end;
  end
  else if (pcMain.ActivePage = tsDetail) and (not FDetailLoaded) then
  begin
    FIsBusy := True;
    SetActionButtonsEnabled(False);
    ShowMask('Memuat Perbandingan SIMRS vs Infinity...');
    UniSession.Synchronize();
    try
      try
        LoadDetailTab;
      except
        on E: Exception do
          ShowMessage('Gagal memuat Perbandingan SIMRS vs Infinity: ' + sLineBreak + E.Message);
      end;
    finally
      HideMask;
      SetActionButtonsEnabled(True);
      FIsBusy := False;
    end;
  end
  else if (pcMain.ActivePage = tsAudit) and (not FAuditLoaded) then
  begin
    FIsBusy := True;
    SetActionButtonsEnabled(False);
    ShowMask('Memuat Audit Selisih & Rerun...');
    UniSession.Synchronize();
    try
      try
        LoadAuditTab;
      except
        on E: Exception do
          ShowMessage('Gagal memuat Audit Selisih: ' + sLineBreak + E.Message);
      end;
    finally
      HideMask;
      SetActionButtonsEnabled(True);
      FIsBusy := False;
    end;
  end;
end;

procedure TUniRepCprrInfinity.cbAuditScopeChange(Sender: TObject);
begin
  if FIsLoading or FIsBusy then
    Exit;
  LoadAuditTab;
end;

procedure TUniRepCprrInfinity.ApplyOrderAdjustment(const AAdjType, AReason: string);
var
  RotId, PeriodeVal: string;
begin
  if SameText(FCurrentLockStatus, 'LOCKED') then
  begin
    ShowMessage('Periode ini sudah TERKUNCI (' + FCurrentBarNo + '). Buka kunci BAR terlebih dahulu jika ingin melakukan koreksi audit.');
    Exit;
  end;
  if (not QAudit.Active) or QAudit.IsEmpty then
  begin
    ShowToast('Pilih baris pada tabel Audit terlebih dahulu.');
    Exit;
  end;
  RotId := Trim(QAudit.FieldByName('r_order_tests').AsString);
  if RotId = '' then
    Exit;
  PeriodeVal := SelectedPeriode;

  QExec.Close;
  if AAdjType = '' then
  begin
    QExec.SQL.Text :=
      'DELETE FROM lis.cprr_reconcile_adjustment ' +
      'WHERE periode = :p AND r_order_tests = :rot';
    QExec.ParamByName('p').AsString := PeriodeVal;
    QExec.ParamByName('rot').AsString := RotId;
  end
  else
  begin
    QExec.SQL.Text :=
      'INSERT INTO lis.cprr_reconcile_adjustment ' +
      '  (periode, r_order_tests, adjustment_type, exempt_rerun_qty, reason, created_by, updated_at) ' +
      'VALUES (:p, :rot, :adj, 0, :rsn, :actor, CURRENT_TIMESTAMP) ' +
      'ON CONFLICT (periode, r_order_tests) DO UPDATE SET ' +
      '  adjustment_type = EXCLUDED.adjustment_type, ' +
      '  exempt_rerun_qty = EXCLUDED.exempt_rerun_qty, ' +
      '  reason = EXCLUDED.reason, ' +
      '  created_by = EXCLUDED.created_by, ' +
      '  updated_at = CURRENT_TIMESTAMP';
    QExec.ParamByName('p').AsString := PeriodeVal;
    QExec.ParamByName('rot').AsString := RotId;
    QExec.ParamByName('adj').AsString := AAdjType;
    QExec.ParamByName('rsn').AsString := AReason;
    QExec.ParamByName('actor').AsString := CurrentActor;
  end;
  QExec.ExecSQL;

  LoadActiveReportData(False);
  if not FAuditLoaded then
    LoadAuditTab;
  if QAudit.Active and (not QAudit.IsEmpty) then
    QAudit.Locate('r_order_tests', RotId, []);

  if AAdjType = '' then
    ShowToast('Penyesuaian untuk ' + RotId + ' di-reset.')
  else
    ShowToast('Penyesuaian [' + AAdjType + '] disimpan untuk ' + RotId + '.');
end;

procedure TUniRepCprrInfinity.btnMarkVendorFaultClick(Sender: TObject);
begin
  ApplyOrderAdjustment('VENDOR_FAULT_RERUN', 'Rerun akibat error alat / lot reagen (tanggungan vendor)');
end;

procedure TUniRepCprrInfinity.btnMarkCitoBillableClick(Sender: TObject);
begin
  ApplyOrderAdjustment('VERIFIED_CITO_BILLABLE', 'Order manual/CITO diverifikasi sah sebagai layanan pasien');
end;

procedure TUniRepCprrInfinity.btnMarkExcludeClick(Sender: TObject);
begin
  ApplyOrderAdjustment('EXCLUDE_NON_BILLABLE', 'Dikecualikan dari tagihan CPRR (non-billable / batal)');
end;

procedure TUniRepCprrInfinity.btnClearAdjClick(Sender: TObject);
begin
  ApplyOrderAdjustment('', '');
end;

procedure TUniRepCprrInfinity.btnLockPeriodClick(Sender: TObject);
var
  GrpLbl: string;
begin
  if FIsBusy then
    Exit;
  GrpLbl := SelectedGroupFilter;
  if GrpLbl = '' then
    GrpLbl := 'SEMUA GROUP';

  if SameText(FCurrentLockStatus, 'LOCKED') then
  begin
    MessageDlg(
      Format('Buka kunci BAR [%s] untuk periode %s (%s)? Data periode ini dapat direvisi kembali.',
        [FCurrentBarNo, SelectedPeriode, GrpLbl]),
      mtConfirmation, mbYesNo, UnlockPeriodCallback
    );
  end
  else
  begin
    MessageDlg(
      Format('Kunci periode %s (%s) sebagai Berita Acara Rekonsiliasi (BAR)? Data tersimpan immutable dan terlindung dari overwrite sync.',
        [SelectedPeriode, GrpLbl]),
      mtConfirmation, mbYesNo, LockPeriodCallback
    );
  end;
end;

procedure TUniRepCprrInfinity.LockPeriodCallback(Sender: TComponent; Res: Integer);
var
  BarNo: string;
begin
  if Res <> mrYes then
    Exit;
  QExec.Close;
  QExec.SQL.Text :=
    'SELECT bar_number FROM lis.fn_cprr_lock_period(:p, :grp, :actor, '''', '''', :notes)';
  QExec.ParamByName('p').AsString := SelectedPeriode;
  QExec.ParamByName('grp').AsString := SelectedGroupFilter;
  QExec.ParamByName('actor').AsString := CurrentActor;
  QExec.ParamByName('notes').AsString := 'Dikunci melalui OpenLABs CPRR UI';
  QExec.Open;
  BarNo := Trim(QExec.FieldByName('bar_number').AsString);
  QExec.Close;

  LoadActiveReportData(False);
  ShowToast('Periode dikunci sebagai ' + BarNo + '.');
end;

procedure TUniRepCprrInfinity.UnlockPeriodCallback(Sender: TComponent; Res: Integer);
begin
  if Res <> mrYes then
    Exit;
  QExec.Close;
  QExec.SQL.Text :=
    'SELECT lis.fn_cprr_unlock_period(:p, :grp, :actor, :notes)';
  QExec.ParamByName('p').AsString := SelectedPeriode;
  QExec.ParamByName('grp').AsString := SelectedGroupFilter;
  QExec.ParamByName('actor').AsString := CurrentActor;
  QExec.ParamByName('notes').AsString := 'Dibuka ulang melalui OpenLABs CPRR UI';
  QExec.Open;
  QExec.Close;

  LoadActiveReportData(False);
  ShowToast('Kunci periode dibuka untuk revisi.');
end;

procedure TUniRepCprrInfinity.btnTampilkanClick(Sender: TObject);
var
  ActiveCnt: Integer;
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      LoadActiveReportData(True);
      if pcMain.ActivePage = tsReagent then
        ActiveCnt := QReagent.RecordCount
      else if pcMain.ActivePage = tsDetail then
        ActiveCnt := QDetail.RecordCount
      else if pcMain.ActivePage = tsAudit then
        ActiveCnt := QAudit.RecordCount
      else
        ActiveCnt := QGroupBill.RecordCount;
      UniSession.AddJS('Ext.toast({html: "' + JsToastEsc(Format('Data CPRR %s dimuat (%d baris).', [SelectedPeriode, ActiveCnt])) + '", header: false, autoCloseDelay: 3000});');
    except
      on E: Exception do
        ShowMessage('Gagal memuat data CPRR: ' + sLineBreak + E.Message);
    end;
  finally
    HideMask;
    SetActionButtonsEnabled(True);
    FIsBusy := False;
  end;
end;

procedure TUniRepCprrInfinity.btnResetClick(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  FIsLoading := True;
  try
    if cbGroup.Items.Count > 0 then
      cbGroup.ItemIndex := 0;
    LoadInstrumentList;
    if cbReagent.Items.Count > 0 then
      cbReagent.ItemIndex := 0;
    if cbStatus.Items.Count > 0 then
      cbStatus.ItemIndex := 0;
  finally
    FIsLoading := False;
  end;
  btnTampilkanClick(Sender);
end;

procedure TUniRepCprrInfinity.btnPdfClick(Sender: TObject);
var
  PdfUrl: string;
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  ShowMask('Menghasilkan preview PDF BAR JasperReports...');
  UniSession.Synchronize();
  try
    try
      PdfUrl := reportExecReqParams6('pdf', 'laporan_cprr_infinity',
        SelectedPeriode, SelectedReagentFilter, SelectedStatusFilter,
        SelectedGroupFilter, SelectedInstrumentFilter, '');
      if PdfUrl <> '' then
      begin
        urlPdf.URL := PdfUrl;
        pcMain.ActivePage := tsPdf;
        UniSession.AddJS('Ext.toast({html: "' + JsToastEsc('Preview PDF BAR JasperReports berhasil dimuat.') + '", header: false, autoCloseDelay: 3000});');
      end
      else
        ShowMessage('JasperReports tidak mengembalikan preview PDF. Pastikan template laporan_cprr_infinity sudah tersedia di JasperReports Server.');
    except
      on E: Exception do
        ShowMessage('Gagal memanggil JasperReports (PDF): ' + sLineBreak + E.Message);
    end;
  finally
    HideMask;
    SetActionButtonsEnabled(True);
    FIsBusy := False;
  end;
end;

procedure TUniRepCprrInfinity.btnExcelClick(Sender: TObject);
var
  LocalPath: string;
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  ShowMask('Menghasilkan file Excel dari JasperReports...');
  UniSession.Synchronize();
  try
    try
      LocalPath := reportExecReqParams6Download('xlsx', 'laporan_cprr_infinity',
        SelectedPeriode, SelectedReagentFilter, SelectedStatusFilter,
        SelectedGroupFilter, SelectedInstrumentFilter, '');
      if LocalPath <> '' then
      begin
        UniSession.SendFile(LocalPath);
        UniSession.AddJS('Ext.toast({html: "' + JsToastEsc('File Excel JasperReports siap diunduh.') + '", header: false, autoCloseDelay: 3000});');
      end
      else
        ShowMessage('JasperReports tidak mengembalikan file Excel. Pastikan template laporan_cprr_infinity sudah tersedia di JasperReports Server.');
    except
      on E: Exception do
        ShowMessage('Gagal memanggil JasperReports (Excel): ' + sLineBreak + E.Message +
          sLineBreak + 'Tips: Anda tetap bisa memakai tombol "Export CSV".');
    end;
  finally
    HideMask;
    SetActionButtonsEnabled(True);
    FIsBusy := False;
  end;
end;

procedure TUniRepCprrInfinity.btnCsvClick(Sender: TObject);
var
  SL: TStringList;
  LocalPath, DummyUrl, Line: string;
  I: Integer;
  FS: TFileStream;
  Bom, Bytes: TBytes;
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  ShowMask('Menyiapkan file Export CSV...');
  UniSession.Synchronize();
  try
    if not FDetailLoaded then
      LoadDetailTab;

    if (not QDetail.Active) or QDetail.IsEmpty then
    begin
      ShowMessage('Tidak ada data untuk diexport.');
      Exit;
    end;

    SL := TStringList.Create;
    try
      Line := '';
      for I := 0 to QDetail.FieldCount - 1 do
      begin
        if I > 0 then
          Line := Line + ',';
        Line := Line + CsvEsc(QDetail.Fields[I].FieldName);
      end;
      SL.Add(Line);

      QDetail.DisableControls;
      try
        QDetail.First;
        while not QDetail.Eof do
        begin
          Line := '';
          for I := 0 to QDetail.FieldCount - 1 do
          begin
            if I > 0 then
              Line := Line + ',';
            Line := Line + CsvEsc(QDetail.Fields[I].AsString);
          end;
          SL.Add(Line);
          QDetail.Next;
        end;
      finally
        QDetail.EnableControls;
      end;

      LocalPath := UniServerModule.NewCacheFileUrl(False, 'csv', '', 'cprr_' + SelectedPeriode, DummyUrl);
      FS := TFileStream.Create(LocalPath, fmCreate);
      try
        Bom := TEncoding.UTF8.GetPreamble;
        if Length(Bom) > 0 then
          FS.WriteBuffer(Bom[0], Length(Bom));
        Bytes := TEncoding.UTF8.GetBytes(SL.Text);
        if Length(Bytes) > 0 then
          FS.WriteBuffer(Bytes[0], Length(Bytes));
      finally
        FS.Free;
      end;

      UniSession.SendFile(LocalPath, 'CPRR_Infinity_' + SelectedPeriode + '.csv');
      UniSession.AddJS('Ext.toast({html: "' + JsToastEsc('File CSV berhasil dibuat.') + '", header: false, autoCloseDelay: 3000});');
    finally
      SL.Free;
    end;
  finally
    HideMask;
    SetActionButtonsEnabled(True);
    FIsBusy := False;
  end;
end;

initialization
  RegisterClass(TUniRepCprrInfinity);

end.
