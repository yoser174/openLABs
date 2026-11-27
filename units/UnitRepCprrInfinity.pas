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
    btnPdf: TUniButton;
    btnExcel: TUniButton;
    btnCsv: TUniButton;
    lblScopeHint: TUniLabel;
    htmlKpi: TUniHTMLFrame;
    pcMain: TUniPageControl;
    tsReagent: TUniTabSheet;
    grdReagent: TUniDBGrid;
    tsDetail: TUniTabSheet;
    grdDetail: TUniDBGrid;
    tsAudit: TUniTabSheet;
    grdAudit: TUniDBGrid;
    tsPdf: TUniTabSheet;
    urlPdf: TUniURLFrame;
    QMeta: TFDQuery;
    QKpi: TFDQuery;
    QReagent: TFDQuery;
    dsReagent: TDataSource;
    QDetail: TFDQuery;
    dsDetail: TDataSource;
    QAudit: TFDQuery;
    dsAudit: TDataSource;
    procedure UniFrameCreate(Sender: TObject);
    procedure UniFrameDestroy(Sender: TObject);
    procedure UniFrameReady(Sender: TObject);
    procedure cbGroupChange(Sender: TObject);
    procedure btnTampilkanClick(Sender: TObject);
    procedure btnPdfClick(Sender: TObject);
    procedure btnExcelClick(Sender: TObject);
    procedure btnCsvClick(Sender: TObject);
  private
    FGroupCodes: TStringList;
    FInstrumentIds: TStringList;
    function SelectedPeriode: string;
    function SelectedGroupFilter: string;
    function SelectedInstrumentFilter: string;
    function SelectedReagentFilter: string;
    function SelectedStatusFilter: string;
    procedure LoadFilterLists;
    procedure LoadInstrumentList;
    procedure LoadReportData;
    procedure RenderKpiCards;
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

procedure TUniRepCprrInfinity.UniFrameCreate(Sender: TObject);
begin
  FGroupCodes := TStringList.Create;
  FInstrumentIds := TStringList.Create;
  QMeta.Connection := UniMainModule.FDConnection1;
  QKpi.Connection := UniMainModule.FDConnection1;
  QReagent.Connection := UniMainModule.FDConnection1;
  QDetail.Connection := UniMainModule.FDConnection1;
  QAudit.Connection := UniMainModule.FDConnection1;
end;

procedure TUniRepCprrInfinity.UniFrameDestroy(Sender: TObject);
begin
  FreeAndNil(FGroupCodes);
  FreeAndNil(FInstrumentIds);
end;

procedure TUniRepCprrInfinity.UniFrameReady(Sender: TObject);
begin
  LoadFilterLists;
  LoadReportData;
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
      '      OR UPPER(BTRIM(COALESCE(g.group_code, ''''))) = UPPER(BTRIM(:grp))) ' +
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

procedure TUniRepCprrInfinity.cbGroupChange(Sender: TObject);
begin
  LoadInstrumentList;
end;

procedure TUniRepCprrInfinity.RenderKpiCards;
var
  PeriodLbl, RerunBorder, RerunValColor: string;
  SimrsOrders, SimrsMapped, Reportable, TotalRuns, RerunCnt, MatchedCnt, UnmatchedCnt: Int64;
  ReagentUsed, RerunPct, MatchedPct: Double;
begin
  if (not QKpi.Active) or QKpi.IsEmpty then
  begin
    htmlKpi.HTML.Text := '<div style="padding:16px;color:#556;">Belum ada data KPI untuk periode ini.</div>';
    Exit;
  end;

  PeriodLbl := QKpi.FieldByName('period_label').AsString;
  SimrsOrders := QKpi.FieldByName('simrs_total_orders').AsLargeInt;
  SimrsMapped := QKpi.FieldByName('simrs_mapped_orders').AsLargeInt;
  Reportable := QKpi.FieldByName('total_reportable_tests').AsLargeInt;
  TotalRuns := QKpi.FieldByName('total_runs').AsLargeInt;
  ReagentUsed := QKpi.FieldByName('total_reagent_used').AsFloat;
  RerunCnt := QKpi.FieldByName('total_rerun_count').AsLargeInt;
  RerunPct := QKpi.FieldByName('overall_rerun_pct').AsFloat;
  MatchedCnt := QKpi.FieldByName('matched_tests').AsLargeInt;
  UnmatchedCnt := QKpi.FieldByName('unmatched_tests').AsLargeInt;
  MatchedPct := QKpi.FieldByName('matched_pct').AsFloat;

  if RerunPct >= 5.0 then
  begin
    RerunBorder := OL_ACCENT_HEX;
    RerunValColor := OL_ACCENT_HEX;
  end
  else
  begin
    RerunBorder := OL_PRIMARY_HEX;
    RerunValColor := OL_DARK_INK_HEX;
  end;

  htmlKpi.HTML.Text :=
    '<div style="display:flex;gap:10px;padding:8px 10px;background:' + OL_PAGE_BG_HEX +
    ';border-bottom:1px solid ' + OL_CARD_BORDER_HEX + ';font-family:Roboto,Segoe UI,Arial,sans-serif;">' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:8px 12px;">' +
    '<div style="font-size:11px;color:#5A6B7B;text-transform:uppercase;">Order SIMRS (' + HtmlEsc(PeriodLbl) + ')</div>' +
    '<div style="font-size:20px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:2px;">' + FormatFloat('#,##0', SimrsOrders) + '</div>' +
    '<div style="font-size:11px;color:#5A6B7B;margin-top:2px;">Ter-map ke Infinity: <b>' + FormatFloat('#,##0', SimrsMapped) + '</b></div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:8px 12px;">' +
    '<div style="font-size:11px;color:#5A6B7B;text-transform:uppercase;">Reportable Test Infinity</div>' +
    '<div style="font-size:20px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:2px;">' + FormatFloat('#,##0', Reportable) + '</div>' +
    '<div style="font-size:11px;color:#5A6B7B;margin-top:2px;">Jumlah item hasil unik</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:8px 12px;">' +
    '<div style="font-size:11px;color:#5A6B7B;text-transform:uppercase;">Test Terpakai (Total Run)</div>' +
    '<div style="font-size:20px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:2px;">' + FormatFloat('#,##0', TotalRuns) + '</div>' +
    '<div style="font-size:11px;color:#5A6B7B;margin-top:2px;">Konsumsi reagen: <b>' + FormatFloat('#,##0.##', ReagentUsed) + '</b></div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + RerunBorder + ';border-radius:6px;padding:8px 12px;">' +
    '<div style="font-size:11px;color:#5A6B7B;text-transform:uppercase;">Pengulangan &amp; % Rerun</div>' +
    '<div style="font-size:20px;font-weight:700;color:' + RerunValColor + ';margin-top:2px;">' +
    FormatFloat('#,##0', RerunCnt) + ' <span style="font-size:14px;">(' + FormatFloat('0.00', RerunPct) + '%)</span></div>' +
    '<div style="font-size:11px;color:#5A6B7B;margin-top:2px;">Rerun / Total Terpakai</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:8px 12px;">' +
    '<div style="font-size:11px;color:#5A6B7B;text-transform:uppercase;">Kecocokan SIMRS</div>' +
    '<div style="font-size:20px;font-weight:700;color:' + OL_PRIMARY_HEX + ';margin-top:2px;">' +
    FormatFloat('0.00', MatchedPct) + '%</div>' +
    '<div style="font-size:11px;color:#5A6B7B;margin-top:2px;">Cocok: <b>' + FormatFloat('#,##0', MatchedCnt) +
    '</b> | Selisih: <b>' + FormatFloat('#,##0', UnmatchedCnt) + '</b></div>' +
    '</div>' +

    '</div>';
end;

procedure TUniRepCprrInfinity.LoadReportData;
var
  P, Grp, Inst, Reag, St: string;
begin
  P := SelectedPeriode;
  Grp := SelectedGroupFilter;
  Inst := SelectedInstrumentFilter;
  Reag := SelectedReagentFilter;
  St := SelectedStatusFilter;

  QKpi.Close;
  QKpi.SQL.Text := 'SELECT * FROM lis.fn_cprr_monthly_kpi(:p, :inst, :grp)';
  QKpi.ParamByName('p').AsString := P;
  QKpi.ParamByName('inst').AsString := Inst;
  QKpi.ParamByName('grp').AsString := Grp;
  QKpi.Open;
  RenderKpiCards;

  QReagent.Close;
  QReagent.SQL.Text :=
    'SELECT reagent_code::varchar(50) AS reagent_code, ' +
    'reagent_name::varchar(255) AS reagent_name, ' +
    'test_variety_cnt, simrs_order_cnt, simrs_matched_orders, ' +
    'reportable_tests, matched_tests, unmatched_tests, ' +
    'total_runs, reagent_used, rerun_count, rerun_pct, matched_pct ' +
    'FROM lis.fn_cprr_monthly_by_reagent(:p, :inst, :grp)';
  QReagent.ParamByName('p').AsString := P;
  QReagent.ParamByName('inst').AsString := Inst;
  QReagent.ParamByName('grp').AsString := Grp;
  QReagent.Open;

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
    '  ELSE reconcile_status ' +
    'END::varchar(40) AS reconcile_status, ' +
    'simrs_order_cnt, reportable_tests, matched_tests, unmatched_tests, ' +
    'total_runs, reagent_used, rerun_count, rerun_pct, simrs_gap ' +
    'FROM lis.fn_cprr_monthly_detail(:p, :reag, :st, :inst, :grp)';
  QDetail.ParamByName('p').AsString := P;
  QDetail.ParamByName('reag').AsString := Reag;
  QDetail.ParamByName('st').AsString := St;
  QDetail.ParamByName('inst').AsString := Inst;
  QDetail.ParamByName('grp').AsString := Grp;
  QDetail.Open;

  QAudit.Close;
  QAudit.SQL.Text :=
    'SELECT ' +
    'CASE reconcile_status ' +
    '  WHEN ''MATCHED'' THEN ''Cocok'' ' +
    '  WHEN ''UNMAPPED_TEST'' THEN ''Belum Di-map'' ' +
    '  WHEN ''NO_SIMRS_ORDER'' THEN ''Tanpa Order SIMRS'' ' +
    '  WHEN ''ORDER_MISMATCH'' THEN ''Order Berbeda'' ' +
    '  ELSE reconcile_status ' +
    'END::varchar(40) AS reconcile_status, ' +
    'CASE WHEN vendor_name <> ''-'' THEN (group_name || '' ('' || vendor_name || '')'') ' +
    '  ELSE group_name END::varchar(220) AS group_name, ' +
    'instrument_name::varchar(150) AS instrument_name, ' +
    'COALESCE(ext_sample_id::text, ''-'')::varchar(80) AS ext_sample_id, ' +
    'r_tests::varchar(100) AS r_tests, ' +
    'COALESCE(test_name, r_tests)::varchar(255) AS test_name, ' +
    'jum, rerun_count ' +
    'FROM lis.v_infinity_recap_reconcile ' +
    'WHERE periode = :p AND reconcile_status <> ''MATCHED'' ' +
    '  AND (:inst = '''' ' +
    '    OR (:inst = ''__MANUAL__'' AND COALESCE(instrument_id, '''') = '''') ' +
    '    OR instrument_id = :inst) ' +
    '  AND (:grp = '''' ' +
    '    OR (:grp = ''__UNGROUPED__'' AND COALESCE(group_code, '''') = '''') ' +
    '    OR UPPER(BTRIM(group_code)) = UPPER(BTRIM(:grp))) ' +
    'ORDER BY jum DESC, ext_sample_id ASC ' +
    'LIMIT 1000';
  QAudit.ParamByName('p').AsString := P;
  QAudit.ParamByName('inst').AsString := Inst;
  QAudit.ParamByName('grp').AsString := Grp;
  QAudit.Open;
end;

procedure TUniRepCprrInfinity.btnTampilkanClick(Sender: TObject);
begin
  LoadReportData;
end;

procedure TUniRepCprrInfinity.btnPdfClick(Sender: TObject);
var
  PdfUrl: string;
begin
  ShowMask('Menghasilkan preview PDF JasperReports...');
  try
    try
      PdfUrl := reportExecReqParams6('pdf', 'laporan_cprr_infinity',
        SelectedPeriode, SelectedReagentFilter, SelectedStatusFilter,
        SelectedGroupFilter, SelectedInstrumentFilter, '');
      if PdfUrl <> '' then
      begin
        urlPdf.URL := PdfUrl;
        pcMain.ActivePage := tsPdf;
      end;
    except
      on E: Exception do
        ShowMessage('Gagal memanggil JasperReports (PDF): ' + sLineBreak + E.Message);
    end;
  finally
    HideMask;
  end;
end;

procedure TUniRepCprrInfinity.btnExcelClick(Sender: TObject);
var
  LocalPath: string;
begin
  ShowMask('Menghasilkan file Excel dari JasperReports...');
  try
    try
      LocalPath := reportExecReqParams6Download('xlsx', 'laporan_cprr_infinity',
        SelectedPeriode, SelectedReagentFilter, SelectedStatusFilter,
        SelectedGroupFilter, SelectedInstrumentFilter, '');
      if LocalPath <> '' then
        UniSession.SendFile(LocalPath);
    except
      on E: Exception do
        ShowMessage('Gagal memanggil JasperReports (Excel): ' + sLineBreak + E.Message +
          sLineBreak + 'Tips: Anda tetap bisa memakai tombol "Export CSV".');
    end;
  finally
    HideMask;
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
end;

initialization
  RegisterClass(TUniRepCprrInfinity);

end.
