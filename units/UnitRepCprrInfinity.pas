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
    btnMarkAutoDilution: TUniButton;
    btnMarkCitoBillable: TUniButton;
    btnMarkExclude: TUniButton;
    btnClearAdj: TUniButton;
    grdAudit: TUniDBGrid;
    tsAuditLog: TUniTabSheet;
    grdAuditLog: TUniDBGrid;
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
    tsQcCal: TUniTabSheet;
    grdQcCal: TUniDBGrid;
    QQcCal: TFDQuery;
    dsQcCal: TDataSource;
    QAuditLog: TFDQuery;
    dsAuditLog: TDataSource;
    QExec: TFDQuery;
    procedure UniFrameCreate(Sender: TObject);
    procedure UniFrameDestroy(Sender: TObject);
    procedure UniFrameReady(Sender: TObject);
    procedure cbPeriodeKeyPress(Sender: TObject; var Key: Char);
    procedure cbPeriodeChange(Sender: TObject);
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
    procedure btnMarkAutoDilutionClick(Sender: TObject);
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
    FQcCalLoaded: Boolean;
    FAuditLogLoaded: Boolean;
    FFilterDirty: Boolean;
    FCurrentLockStatus: string;
    FCurrentBarNo: string;
    function CurrentActor: string;
    function CanModifyCprr: Boolean;
    function CanUnlockBar: Boolean;
    function SelectedPeriode: string;
    function SelectedGroupFilter: string;
    function SelectedInstrumentFilter: string;
    function SelectedReagentFilter: string;
    function SelectedStatusFilter: string;
    function IsPeriodCacheFresh(const APeriode: string): Boolean;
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
    procedure LoadQcCalTab;
    procedure LoadAuditLogTab;
    procedure OnNumericDataSetAfterOpen(DataSet: TDataSet);
    procedure LoadActiveReportData(AShowProgress: Boolean = False);
    procedure RenderKpiCards;
    procedure ApplyOrderAdjustment(const AAdjType, AReason: string; const ATicketRef: string = '');
    procedure VendorFaultTicketCallback(Sender: TComponent; AResult: Integer; AText: string);
    procedure AutoDilutionNoteCallback(Sender: TComponent; AResult: Integer; AText: string);
    procedure LockPeriodPromptCallback(Sender: TComponent; AResult: Integer; AText: string);
    procedure UnlockPeriodPromptCallback(Sender: TComponent; AResult: Integer; AText: string);
  public
    { Public declarations }
  end;

implementation

{$R *.dfm}

uses
  MainModule, ServerModule, uniGUIApplication, uniGUIDialogs, UnitOpenLabsBrand,
  UnitReportJasper, UnitDbConfig, UnitUtils;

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

procedure TUniRepCprrInfinity.OnNumericDataSetAfterOpen(DataSet: TDataSet);
begin
  ApplyThousandSeparators(DataSet);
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
  QQcCal.Connection := UniMainModule.FDConnection1;
  QAuditLog.Connection := UniMainModule.FDConnection1;
  QExec.Connection := UniMainModule.FDConnection1;

  // Format angka ribuan pada seluruh grid tab laporan (server DisplayFormat + client ExtJS renderer)
  QGroupBill.AfterOpen := OnNumericDataSetAfterOpen;
  QReagent.AfterOpen := OnNumericDataSetAfterOpen;
  QDetail.AfterOpen := OnNumericDataSetAfterOpen;
  QAudit.AfterOpen := OnNumericDataSetAfterOpen;
  QQcCal.AfterOpen := OnNumericDataSetAfterOpen;

  AttachGridThousandSeparators(grdGroupBill);
  AttachGridThousandSeparators(grdReagent);
  AttachGridThousandSeparators(grdDetail);
  AttachGridThousandSeparators(grdAudit);
  AttachGridThousandSeparators(grdQcCal);

  // Tampilkan panduan agar tab Preview PDF (BAR) tidak tampak kosong sebelum tombol diklik
  urlPdf.HTML.Text :=
    '<!doctype html><html><head><meta charset="utf-8"><style>' +
    'html,body{height:100%;margin:0;background:' + OL_PAGE_BG_HEX + ';font-family:Roboto,Segoe UI,Arial,sans-serif;display:flex;align-items:center;justify-content:center;}' +
    '.card{max-width:460px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX + ';border-top:4px solid ' + OL_PRIMARY_HEX + ';border-radius:8px;padding:24px 28px;text-align:center;box-shadow:0 2px 6px rgba(26,36,51,0.06);}' +
    '.title{font-size:15px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-bottom:8px;}' +
    '.desc{font-size:12.5px;color:#5A6B7B;line-height:1.55;}' +
    '.hint{display:inline-block;margin-top:12px;padding:4px 10px;border-radius:4px;background:#E8EEF6;color:#2B3958;font-size:11.5px;font-weight:600;}' +
    '</style></head><body><div class="card">' +
    '<div class="title">Belum ada Preview PDF (BAR)</div>' +
    '<div class="desc">Tab ini akan menampilkan dokumen PDF Berita Acara Rekonsiliasi (BAR) sesuai filter yang aktif (Periode, Group/Vendor, Alat, Reagen, dan Status).</div>' +
    '<div class="hint">Klik tombol &ldquo;Preview PDF (BAR)&rdquo; di bilah atas untuk membuat PDF</div>' +
    '</div></body></html>';

  // Grids memakai paging di browser (PageSize = 50), sehingga server perlu fetch penuh
  // agar RecordCount pada judul tab, Locate, dan Export CSV tetap akurat.
  QReagent.FetchOptions.Mode := fmAll;
  QDetail.FetchOptions.Mode := fmAll;
  QAudit.FetchOptions.Mode := fmAll;
  QQcCal.FetchOptions.Mode := fmAll;
  QAuditLog.FetchOptions.Mode := fmAll;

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
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      DbLog('CPRR ready: start');
      FIsLoading := True;
      try
        LoadFilterLists;
      finally
        FIsLoading := False;
      end;
      DbLog('CPRR ready: filters loaded');
      // Jalur ready berjalan di dalam pembuatan frame (OpenMenuNode) yang sudah
      // memegang mask/Synchronize; memanggil mask/Synchronize lagi di sini memicu
      // "ProcessEventQueue(): Worker is not assigned".
      // Hindari full rebuild synchronous saat periode masih stale agar menu langsung terbuka.
      if IsPeriodCacheFresh(SelectedPeriode) then
        LoadActiveReportData(False)
      else
      begin
        FFilterDirty := True;
        lblScopeHint.Font.Color := $003B4ED9;
        lblScopeHint.Caption := Format('Cache periode %s belum siap / stale — klik Tampilkan untuk membangun ulang.', [SelectedPeriode]);
        htmlKpi.HTML.Text :=
          '<div style="margin:10px 14px;padding:16px 20px;background:#FFFFFF;border:1px solid ' +
          OL_CARD_BORDER_HEX + ';border-left:4px solid ' + OL_ACCENT_HEX + ';border-radius:6px;color:#334155;' +
          'font-family:Roboto,Segoe UI,Arial,sans-serif;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
          '<b>Cache periode ' + HtmlEsc(SelectedPeriode) + ' perlu diperbarui.</b><br>' +
          '<span style="color:#5A6B7B;font-size:12px;">Menu dibuka langsung agar tidak macet di layar memuat. ' +
          'Klik <b>Tampilkan</b> untuk rebuild periode ini, atau pilih periode lain yang sudah siap.</span></div>';
        DbLog('CPRR ready: skipped initial rebuild (period stale=' + SelectedPeriode + ')');
      end;
      DbLog('CPRR ready: done');
    except
      on E: Exception do
      begin
        DbLog('CPRR load error: ' + E.ClassName + ': ' + E.Message);
        UniSession.AddJS('Ext.Msg.alert("Laporan CPRR", "' +
          JsToastEsc('Gagal memuat Laporan CPRR Infinity: ' + E.Message) + '");');
      end;
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
  end;
end;

function TUniRepCprrInfinity.CanModifyCprr: Boolean;
begin
  // Profile 0 (Viewer) dan 3 (Viewer - ALL) hanya read-only (Segregation of Duties)
  Result := not (UniMainModule.UserProfileIdInt in [0, 3]);
end;

function TUniRepCprrInfinity.CanUnlockBar: Boolean;
begin
  // Hanya Admin (profile 2) yang berwenang membuka kunci BAR
  Result := UniMainModule.UserProfileIdInt = 2;
end;

procedure TUniRepCprrInfinity.SetActionButtonsEnabled(AEnabled: Boolean);
begin
  btnTampilkan.Enabled := AEnabled;
  btnReset.Enabled := AEnabled;
  btnPdf.Enabled := AEnabled;
  btnExcel.Enabled := AEnabled;
  btnCsv.Enabled := AEnabled;
  if AEnabled then
    UpdateLockButtonState
  else
    btnLockPeriod.Enabled := False;
end;

procedure TUniRepCprrInfinity.ResetTabCaptions;
begin
  tsGroupBilling.Caption := 'Tagihan per Group / Vendor';
  tsReagent.Caption := 'Ringkasan per Reagen (CPRR)';
  tsDetail.Caption := 'Perbandingan SIMRS vs Infinity';
  tsAudit.Caption := 'Audit Selisih, Rerun & Penyesuaian';
  tsQcCal.Caption := 'QC, Kalibrasi & Botol Reagen';
  tsAuditLog.Caption := 'Log Audit CPRR (BPK/SPI)';
end;

procedure TUniRepCprrInfinity.UpdateLockButtonState;
var
  IsLocked, CanEdit: Boolean;
begin
  IsLocked := SameText(FCurrentLockStatus, 'LOCKED');
  if IsLocked then
  begin
    btnLockPeriod.Caption := 'Buka Kunci BAR';
    btnLockPeriod.IconCls := 'x-fas fa-lock-open';
    btnLockPeriod.Hint := 'Periode terkunci (' + FCurrentBarNo + '). Hanya Admin yang dapat membuka kunci revisi.';
    btnLockPeriod.Enabled := CanUnlockBar and (not FIsBusy);
  end
  else
  begin
    btnLockPeriod.Caption := 'Kunci Periode (BAR)';
    btnLockPeriod.IconCls := 'x-fas fa-lock';
    btnLockPeriod.Hint := 'Kunci snapshot periode ini sebagai Berita Acara Rekonsiliasi (BAR).';
    btnLockPeriod.Enabled := CanModifyCprr and (not FIsBusy);
  end;
  CanEdit := (not IsLocked) and CanModifyCprr;
  btnMarkVendorFault.Enabled := CanEdit;
  btnMarkAutoDilution.Enabled := CanEdit;
  btnMarkCitoBillable.Enabled := CanEdit;
  btnMarkExclude.Enabled := CanEdit;
  btnClearAdj.Enabled := CanEdit;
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
  if (Result = '') and (cbPeriode.Items.Count > 0) then
    Result := Trim(cbPeriode.Items[0]);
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
    9: Result := 'MANUAL_NO_INSTRUMENT';
    10: Result := 'PANEL_INCLUDED';
    11: Result := 'UNREGISTERED_NO_PATIENT';
  else
    Result := '';
  end;
end;

function TUniRepCprrInfinity.IsPeriodCacheFresh(const APeriode: string): Boolean;
begin
  Result := True;
  if Trim(APeriode) = '' then
    Exit;
  try
    QMeta.Close;
    QMeta.SQL.Text :=
      'SELECT fact_stale FROM lis.cprr_period_state WHERE periode = :p';
    QMeta.ParamByName('p').AsString := Trim(APeriode);
    QMeta.Open;
    try
      Result := (not QMeta.IsEmpty) and (not QMeta.FieldByName('fact_stale').AsBoolean);
    finally
      QMeta.Close;
    end;
  except
    // Jika pengecekan metadata gagal, biarkan jalur load normal menampilkan error aslinya.
    Result := True;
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
      'SELECT periode FROM lis.fn_cprr_period_options()';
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
  finally
    cbPeriode.Items.EndUpdate;
  end;
  // Pastikan default selalu terisi periode terbaru dan tampil di browser (mandatory)
  if cbPeriode.Items.Count > 0 then
  begin
    cbPeriode.ItemIndex := 0;
    cbPeriode.Text := cbPeriode.Items[0];
  end
  else
    cbPeriode.Text := CurYm;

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
  finally
    cbReagent.Items.EndUpdate;
  end;
  if cbReagent.Items.Count > 0 then
  begin
    cbReagent.ItemIndex := 0;
    cbReagent.Text := cbReagent.Items[0];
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
  finally
    cbGroup.Items.EndUpdate;
  end;
  if cbGroup.Items.Count > 0 then
  begin
    cbGroup.ItemIndex := 0;
    cbGroup.Text := cbGroup.Items[0];
  end;
  if cbStatus.Items.Count > 0 then
  begin
    cbStatus.ItemIndex := 0;
    cbStatus.Text := cbStatus.Items[0];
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
      'SELECT s.inst_id::varchar(100) AS inst_id, ' +
      'COALESCE(NULLIF(BTRIM(s.inst_name), ''''), s.inst_id)::varchar(150) AS inst_name ' +
      'FROM lis.fn_cprr_instrument_options(:grp, :p) s ' +
      'ORDER BY 2 ASC';
    QMeta.ParamByName('grp').AsString := GrpCode;
    QMeta.ParamByName('p').AsString := SelectedPeriode;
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
  finally
    cbInstrument.Items.EndUpdate;
  end;
  if cbInstrument.Items.Count > 0 then
  begin
    cbInstrument.ItemIndex := 0;
    cbInstrument.Text := cbInstrument.Items[0];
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

procedure TUniRepCprrInfinity.cbPeriodeChange(Sender: TObject);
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
  PeriodLbl, RerunBorder, RerunValColor, ExcessBorder, ExcessValColor, LockBadge, CostHtml, PksInfo, QcWarnHtml: string;
  SimrsOrders, SimrsMapped, Reportable, TotalRuns, RerunCnt, MatchedCnt, UnmatchedCnt: Int64;
  VendorFault, ChargeableRerun, FreeQuota, ExcessRerun, TotalBillable, QcCalRuns, ExcludedRuns: Int64;
  QcRuns, CalRuns, BottlesLoaded, BottlesDiscarded, MinVol, MinVolShortfall: Int64;
  RerunPct, RerunThr, MatchedPct, QcOverheadPct, QcWarnPct, EstTotalCost, EstGrandTotal: Double;
  ContractNo, PpnMode, SnapBadge: string;
  IsFromSnapshot: Boolean;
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
  EstGrandTotal := QKpi.FieldByName('est_grand_total_cost').AsFloat;
  QcCalRuns := QKpi.FieldByName('qc_cal_runs').AsLargeInt;
  QcRuns := QKpi.FieldByName('qc_runs').AsLargeInt;
  CalRuns := QKpi.FieldByName('cal_runs').AsLargeInt;
  BottlesLoaded := QKpi.FieldByName('bottles_loaded').AsLargeInt;
  BottlesDiscarded := QKpi.FieldByName('bottles_discarded').AsLargeInt;
  QcOverheadPct := QKpi.FieldByName('qc_cal_overhead_pct').AsFloat;
  QcWarnPct := QKpi.FieldByName('qc_overhead_warn_pct').AsFloat;
  MinVol := QKpi.FieldByName('monthly_min_volume').AsLargeInt;
  MinVolShortfall := QKpi.FieldByName('min_volume_shortfall').AsLargeInt;
  ContractNo := Trim(QKpi.FieldByName('contract_no').AsString);
  PpnMode := Trim(QKpi.FieldByName('ppn_mode').AsString);
  IsFromSnapshot := QKpi.FieldByName('is_from_snapshot').AsBoolean;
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

  if (ExcessRerun > 0) or (MinVolShortfall > 0) then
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

  if IsFromSnapshot then
    SnapBadge := ' <span style="font-size:9.5px;color:#1E7E34;font-weight:600;">[FROZEN]</span>'
  else
    SnapBadge := '';

  if EstGrandTotal > 0 then
    CostHtml := 'Grand (+PPN ' + HtmlEsc(PpnMode) + '): <b>Rp ' + FormatFloat('#,##0', EstGrandTotal) + '</b>'
  else if EstTotalCost > 0 then
    CostHtml := 'Est. Tagihan: <b>Rp ' + FormatFloat('#,##0', EstTotalCost) + '</b>'
  else
    CostHtml := 'Excess &gt; ' + FormatFloat('0.##', RerunThr) + '%: <b>' + FormatFloat('#,##0', ExcessRerun) + ' tes</b>';

  if MinVolShortfall > 0 then
    CostHtml := CostHtml + ' <span style="color:' + OL_ACCENT_HEX + ';">| Shortfall MinVol: <b>' + FormatFloat('#,##0', MinVolShortfall) + '</b></span>'
  else if MinVol > 0 then
    CostHtml := CostHtml + ' | MinVol OK (' + FormatFloat('#,##0', MinVol) + ')';

  if (QcWarnPct > 0) and (QcOverheadPct > QcWarnPct) then
    QcWarnHtml := '<span style="color:' + OL_ACCENT_HEX + ';font-weight:700;">' + FormatFloat('0.00', QcOverheadPct) + '% (&gt;' + FormatFloat('0.##', QcWarnPct) + '%)</span>'
  else
    QcWarnHtml := FormatFloat('0.00', QcOverheadPct) + '%';

  if ContractNo <> '' then
    PksInfo := ' | PKS: <b>' + HtmlEsc(ContractNo) + '</b>'
  else
    PksInfo := '';

  htmlKpi.HTML.Text :=
    '<div style="display:flex;gap:10px;padding:10px 14px;background:' + OL_PAGE_BG_HEX +
    ';border-bottom:1px solid ' + OL_CARD_BORDER_HEX + ';font-family:Roboto,Segoe UI,Arial,sans-serif;">' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Order SIMRS (' + HtmlEsc(PeriodLbl) + ')</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:2px;font-variant-numeric:tabular-nums;">' + FormatFloat('#,##0', SimrsOrders) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">Ter-map Infinity: <b>' + FormatFloat('#,##0', SimrsMapped) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Carryover &amp; exclude batal aktif</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Reportable Billable</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:2px;font-variant-numeric:tabular-nums;">' + FormatFloat('#,##0', Reportable) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">Runs pasien: <b>' + FormatFloat('#,##0', TotalRuns) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Calc/Panel/Manual-NonAlat excl: <b>' + FormatFloat('#,##0', ExcludedRuns) + '</b></div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + RerunBorder + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Rerun &amp; % Rerun / Reportable</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + RerunValColor + ';margin-top:2px;font-variant-numeric:tabular-nums;">' +
    FormatFloat('#,##0', ChargeableRerun) + ' <span style="font-size:13.5px;">(' + FormatFloat('0.00', RerunPct) + '%)</span></div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">Total rerun: <b>' + FormatFloat('#,##0', RerunCnt) +
    '</b> | Exempt: <b>' + FormatFloat('#,##0', VendorFault) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Kuota bebas (' + FormatFloat('0.##', RerunThr) + '%): <b>' + FormatFloat('#,##0', FreeQuota) + '</b></div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + ExcessBorder + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Total Ditagihkan (CPRR)</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + ExcessValColor + ';margin-top:2px;font-variant-numeric:tabular-nums;">' +
    FormatFloat('#,##0', TotalBillable) + ' <span style="font-size:12px;font-weight:500;">(+' + FormatFloat('#,##0', ExcessRerun) + ' excess)</span></div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">' + CostHtml + '</div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">QC: <b>' + FormatFloat('#,##0', QcRuns) +
    '</b> | Kal: <b>' + FormatFloat('#,##0', CalRuns) +
    '</b> (' + QcWarnHtml + ') | Botol: <b>' +
    FormatFloat('#,##0', BottlesLoaded) + '/' + FormatFloat('#,##0', BottlesDiscarded) + '</b></div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:8px 11px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="display:flex;justify-content:space-between;align-items:center;">' +
    '<span style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">SIMRS &amp; Status BAR</span>' +
    LockBadge + '</div>' +
    '<div style="font-size:19px;font-weight:700;color:' + OL_PRIMARY_HEX + ';margin-top:2px;font-variant-numeric:tabular-nums;">' +
    FormatFloat('0.00', MatchedPct) + '%' + SnapBadge + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:3px;">Cocok: <b>' + FormatFloat('#,##0', MatchedCnt) +
    '</b> | Selisih: <b>' + FormatFloat('#,##0', UnmatchedCnt) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">BAR: <b>' + HtmlEsc(FCurrentBarNo) + '</b>' + PksInfo + '</div>' +
    '</div>' +

    '</div>';
end;

procedure TUniRepCprrInfinity.LoadKpi;
begin
  QKpi.Close;
  QKpi.SQL.Text := 'SELECT * FROM lis.fn_cprr_monthly_kpi_effective(:p, :inst, :grp)';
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
    'qc_cal_runs, qc_runs, cal_runs, bottles_loaded, bottles_discarded, ' +
    'qc_cal_overhead_pct, qc_overhead_warn_pct, ' +
    'non_billable_excluded_runs, matched_pct, ' +
    'lock_status::varchar(20) AS lock_status, ' +
    'bar_number::varchar(80) AS bar_number, ' +
    'monthly_min_volume, min_volume_shortfall, qc_overhead_alert, ' +
    'contract_no::varchar(80) AS contract_no, ' +
    'ppn_mode::varchar(20) AS ppn_mode, ' +
    'est_ppn_amount, est_grand_total_cost ' +
    'FROM lis.fn_cprr_monthly_by_group(:p)';
  QGroupBill.ParamByName('p').AsString := SelectedPeriode;
  QGroupBill.Open;
  FGroupBillLoaded := True;
  tsGroupBilling.Caption := Format('Tagihan per Group / Vendor (%d)', [QGroupBill.RecordCount]);
end;

procedure TUniRepCprrInfinity.LoadReagentTab;
var
  WhereSql: string;
begin
  // Saat filter Group aktif, sembunyikan baris fallback manual/non-alat dengan reportable = 0
  // agar tes milik group lain (mis. IMUN/ISE) tidak ikut tampil sebagai 0 di group ini.
  if SelectedGroupFilter <> '' then
    WhereSql := ' WHERE reportable_tests > 0'
  else
    WhereSql := '';

  QReagent.Close;
  QReagent.SQL.Text :=
    'SELECT reagent_code::varchar(50) AS reagent_code, ' +
    'reagent_name::varchar(255) AS reagent_name, ' +
    'test_variety_cnt, simrs_order_cnt, simrs_matched_orders, ' +
    'reportable_tests, matched_tests, unmatched_tests, ' +
    'total_runs, reagent_used, rerun_count, rerun_pct, matched_pct, ' +
    'vendor_fault_rerun, chargeable_rerun, free_rerun_quota, ' +
    'billable_excess_rerun, total_billable_tests, unit_cost, est_billable_cost, ' +
    'qc_cal_runs, qc_runs, cal_runs, bottles_loaded, bottles_discarded ' +
    'FROM lis.fn_cprr_monthly_by_reagent_effective(:p, :inst, :grp)' +
    WhereSql;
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
    '  WHEN ''MANUAL_NO_INSTRUMENT'' THEN ''Manual Tanpa Alat'' ' +
    '  WHEN ''PANEL_INCLUDED'' THEN ''Paket (Included)'' ' +
    '  WHEN ''UNREGISTERED_NO_PATIENT'' THEN ''Alat Tanpa Pasien'' ' +
    '  ELSE reconcile_status ' +
    'END::varchar(40) AS reconcile_status, ' +
    'simrs_order_cnt, reportable_tests, matched_tests, unmatched_tests, ' +
    'total_runs, reagent_used, rerun_count, rerun_pct, simrs_gap, ' +
    'vendor_fault_rerun, chargeable_rerun, billable_excess_rerun, ' +
    'total_billable_tests, is_calculated, unit_cost, est_billable_cost ' +
    'FROM lis.fn_cprr_monthly_detail_effective(:p, :reag, :st, :inst, :grp)';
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
  ScopeCode: string;
begin
  case cbAuditScope.ItemIndex of
    1: ScopeCode := 'UNMATCHED_BILLABLE';
    2: ScopeCode := 'RERUN_ONLY';
    3: ScopeCode := 'NON_BILLABLE';
    4: ScopeCode := 'UNREGISTERED_NO_PATIENT';
    5: ScopeCode := 'UNVALIDATED_INST';
  else
    ScopeCode := 'ALL';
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
    '  WHEN ''MANUAL_NO_INSTRUMENT'' THEN ''Manual Tanpa Alat'' ' +
    '  WHEN ''PANEL_INCLUDED'' THEN ''Paket (Included)'' ' +
    '  WHEN ''UNREGISTERED_NO_PATIENT'' THEN ''Alat Tanpa Pasien'' ' +
    '  ELSE reconcile_status ' +
    'END::varchar(40) AS reconcile_status, ' +
    'CASE WHEN vendor_name <> ''-'' THEN (group_name || '' ('' || vendor_name || '')'') ' +
    '  ELSE group_name END::varchar(220) AS group_name, ' +
    'instrument_name::varchar(150) AS instrument_name, ' +
    'COALESCE(NULLIF(BTRIM(module_id), ''''), ''-'')::varchar(60) AS module_id, ' +
    'COALESCE(ext_sample_id::text, ''-'')::varchar(80) AS ext_sample_id, ' +
    'r_order_tests::varchar(100) AS r_order_tests, ' +
    'r_tests::varchar(100) AS r_tests, ' +
    'COALESCE(test_name, r_tests)::varchar(255) AS test_name, ' +
    'sample_class::varchar(20) AS sample_class, ' +
    'COALESCE(has_validated, true) AS has_validated, ' +
    'COALESCE(flag_codes, ''-'')::varchar(60) AS flag_codes, ' +
    'dilution_runs, ' +
    'COALESCE(NULLIF(BTRIM(reagent_lot), ''''), ''-'')::varchar(60) AS reagent_lot, ' +
    'jum, rerun_count, ' +
    'COALESCE(NULLIF(BTRIM(order_origin), ''''), ''-'')::varchar(40) AS order_origin, ' +
    'COALESCE(NULLIF(BTRIM(register_user), ''''), ''-'')::varchar(80) AS register_user, ' +
    'COALESCE(NULLIF(BTRIM(rack_info), ''''), ''-'')::varchar(60) AS rack_info, ' +
    'COALESCE(adjustment_type, ''-'')::varchar(30) AS adjustment_type, ' +
    'COALESCE(adjustment_reason, '''')::varchar(255) AS adjustment_reason, ' +
    'COALESCE(ticket_ref, ''-'')::varchar(80) AS ticket_ref ' +
    'FROM lis.fn_cprr_audit_rows(:p, :scope, :inst, :grp, 1000)';
  QAudit.ParamByName('p').AsString := SelectedPeriode;
  QAudit.ParamByName('scope').AsString := ScopeCode;
  QAudit.ParamByName('inst').AsString := SelectedInstrumentFilter;
  QAudit.ParamByName('grp').AsString := SelectedGroupFilter;
  QAudit.Open;
  FAuditLoaded := True;
  tsAudit.Caption := Format('Audit Selisih, Rerun & Penyesuaian (%d)', [QAudit.RecordCount]);
end;

procedure TUniRepCprrInfinity.LoadQcCalTab;
begin
  QQcCal.Close;
  QQcCal.SQL.Text :=
    'SELECT ' +
    'CASE WHEN vendor_name <> ''-'' THEN (group_name || '' ('' || vendor_name || '')'') ' +
    '  ELSE group_name END::varchar(220) AS group_name, ' +
    'instrument_name::varchar(150) AS instrument_name, ' +
    'module_id::varchar(80) AS module_id, ' +
    'r_tests::varchar(100) AS r_tests, ' +
    'test_name::varchar(255) AS test_name, ' +
    'reagent_name::varchar(255) AS reagent_name, ' +
    'qc_runs, cal_runs, total_qc_cal_runs, manual_runs, alarm_runs, ' +
    'control_names::varchar(255) AS control_names, ' +
    'bottles_loaded, bottles_discarded, ' +
    'lot_numbers::varchar(255) AS lot_numbers, ' +
    'tests_per_bottle, patient_runs, est_bottle_capacity, reagent_yield_pct ' +
    'FROM lis.fn_cprr_monthly_qc_cal_detail(:p, :inst, :grp)';
  QQcCal.ParamByName('p').AsString := SelectedPeriode;
  QQcCal.ParamByName('inst').AsString := SelectedInstrumentFilter;
  QQcCal.ParamByName('grp').AsString := SelectedGroupFilter;
  QQcCal.Open;
  FQcCalLoaded := True;
  tsQcCal.Caption := Format('QC, Kalibrasi & Botol (%d)', [QQcCal.RecordCount]);
end;

procedure TUniRepCprrInfinity.LoadAuditLogTab;
begin
  QAuditLog.Close;
  QAuditLog.SQL.Text :=
    'SELECT ' +
    'TO_CHAR(event_time AT TIME ZONE ''Asia/Jakarta'', ''YYYY-MM-DD HH24:MI:SS'')::varchar(24) AS event_time, ' +
    'action_type::varchar(40) AS action_type, ' +
    'actor::varchar(120) AS actor, ' +
    'COALESCE(NULLIF(BTRIM(group_code), ''''), ''-'')::varchar(40) AS group_code, ' +
    'COALESCE(NULLIF(BTRIM(r_order_tests), ''''), ''-'')::varchar(100) AS r_order_tests, ' +
    'COALESCE(NULLIF(BTRIM(ticket_ref), ''''), ''-'')::varchar(80) AS ticket_ref, ' +
    'COALESCE(reason, '''')::varchar(500) AS reason ' +
    'FROM lis.cprr_audit_log ' +
    'WHERE periode = :p ' +
    '  AND (:grp = '''' OR COALESCE(BTRIM(group_code), '''') = '''' OR UPPER(BTRIM(group_code)) = UPPER(BTRIM(:grp))) ' +
    'ORDER BY event_time DESC, id DESC ' +
    'LIMIT 500';
  QAuditLog.ParamByName('p').AsString := SelectedPeriode;
  QAuditLog.ParamByName('grp').AsString := SelectedGroupFilter;
  QAuditLog.Open;
  FAuditLogLoaded := True;
  tsAuditLog.Caption := Format('Log Audit CPRR (%d)', [QAuditLog.RecordCount]);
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
  FQcCalLoaded := False;
  FAuditLogLoaded := False;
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
  else if pcMain.ActivePage = tsQcCal then
    LoadQcCalTab
  else if pcMain.ActivePage = tsAuditLog then
    LoadAuditLogTab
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
  end
  else if (pcMain.ActivePage = tsQcCal) and (not FQcCalLoaded) then
  begin
    FIsBusy := True;
    SetActionButtonsEnabled(False);
    ShowMask('Memuat QC, Kalibrasi & Botol Reagen...');
    UniSession.Synchronize();
    try
      try
        LoadQcCalTab;
      except
        on E: Exception do
          ShowMessage('Gagal memuat QC & Kalibrasi: ' + sLineBreak + E.Message);
      end;
    finally
      HideMask;
      SetActionButtonsEnabled(True);
      FIsBusy := False;
    end;
  end
  else if (pcMain.ActivePage = tsAuditLog) and (not FAuditLogLoaded) then
  begin
    FIsBusy := True;
    SetActionButtonsEnabled(False);
    ShowMask('Memuat Log Audit CPRR...');
    UniSession.Synchronize();
    try
      try
        LoadAuditLogTab;
      except
        on E: Exception do
          ShowMessage('Gagal memuat Log Audit CPRR: ' + sLineBreak + E.Message);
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

procedure TUniRepCprrInfinity.ApplyOrderAdjustment(const AAdjType, AReason: string; const ATicketRef: string);
var
  RotId, PeriodeVal: string;
begin
  if FIsBusy then
    Exit;
  if not CanModifyCprr then
  begin
    ShowMessage('Akun Viewer (read-only) tidak berwenang mengubah data penyesuaian CPRR.');
    Exit;
  end;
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

  FIsBusy := True;
  SetActionButtonsEnabled(False);
  ShowMask('Menyimpan penyesuaian & memuat ulang...');
  UniSession.Synchronize();
  try
    try
      QExec.Close;
      QExec.SQL.Text :=
        'SELECT lis.fn_cprr_apply_adjustment(:p, :rot, :adj, 0, :rsn, :tkt, :actor, :prof)';
      QExec.ParamByName('p').AsString := PeriodeVal;
      QExec.ParamByName('rot').AsString := RotId;
      QExec.ParamByName('adj').AsString := AAdjType;
      QExec.ParamByName('rsn').AsString := AReason;
      QExec.ParamByName('tkt').AsString := ATicketRef;
      QExec.ParamByName('actor').AsString := CurrentActor;
      QExec.ParamByName('prof').AsInteger := UniMainModule.UserProfileIdInt;
      QExec.Open;
      QExec.Close;

      LoadActiveReportData(False);
      if not FAuditLoaded then
        LoadAuditTab;
      if QAudit.Active and (not QAudit.IsEmpty) then
        QAudit.Locate('r_order_tests', RotId, []);

      if AAdjType = '' then
        ShowToast('Penyesuaian untuk ' + RotId + ' di-reset.')
      else
        ShowToast('Penyesuaian [' + AAdjType + '] disimpan untuk ' + RotId + '.');
    except
      on E: Exception do
        ShowMessage('Gagal menyimpan penyesuaian CPRR: ' + sLineBreak + E.Message);
    end;
  finally
    HideMask;
    SetActionButtonsEnabled(True);
    FIsBusy := False;
  end;
end;

procedure TUniRepCprrInfinity.btnMarkVendorFaultClick(Sender: TObject);
begin
  if not CanModifyCprr then
  begin
    ShowMessage('Akun Viewer (read-only) tidak berwenang melakukan koreksi audit.');
    Exit;
  end;
  if SameText(FCurrentLockStatus, 'LOCKED') then
  begin
    ShowMessage('Periode ini sudah TERKUNCI (' + FCurrentBarNo + ').');
    Exit;
  end;
  if (not QAudit.Active) or QAudit.IsEmpty then
  begin
    ShowToast('Pilih baris pada tabel Audit terlebih dahulu.');
    Exit;
  end;
  Prompt('Wajib isi No. Tiket / BA Servis FSE Vendor untuk Error Alat:', '', mtInformation, mbOKCancel, VendorFaultTicketCallback);
end;

procedure TUniRepCprrInfinity.VendorFaultTicketCallback(Sender: TComponent; AResult: Integer; AText: string);
var
  Tkt: string;
begin
  if AResult <> mrOK then
    Exit;
  Tkt := Trim(AText);
  if Tkt = '' then
  begin
    ShowMessage('No. Tiket FSE vendor wajib diisi agar audit BPK/SPI & vendor dapat diverifikasi.');
    Exit;
  end;
  ApplyOrderAdjustment(
    'VENDOR_FAULT_RERUN',
    'Rerun akibat error alat / lot reagen (tiket FSE: ' + Tkt + ')',
    Tkt
  );
end;

procedure TUniRepCprrInfinity.btnMarkAutoDilutionClick(Sender: TObject);
begin
  if not CanModifyCprr then
  begin
    ShowMessage('Akun Viewer (read-only) tidak berwenang melakukan koreksi audit.');
    Exit;
  end;
  if SameText(FCurrentLockStatus, 'LOCKED') then
  begin
    ShowMessage('Periode ini sudah TERKUNCI (' + FCurrentBarNo + ').');
    Exit;
  end;
  if (not QAudit.Active) or QAudit.IsEmpty then
  begin
    ShowToast('Pilih baris pada tabel Audit terlebih dahulu.');
    Exit;
  end;
  Prompt('Catatan Auto-Dilution (OK untuk default):', 'Rerun otomatis akibat pengenceran/auto-dilution alat', mtInformation, mbOKCancel, AutoDilutionNoteCallback);
end;

procedure TUniRepCprrInfinity.AutoDilutionNoteCallback(Sender: TComponent; AResult: Integer; AText: string);
var
  NoteTxt: string;
begin
  if AResult <> mrOK then
    Exit;
  NoteTxt := Trim(AText);
  if NoteTxt = '' then
    NoteTxt := 'Rerun otomatis akibat pengenceran/auto-dilution alat';
  ApplyOrderAdjustment('AUTO_DILUTION_EXEMPT', NoteTxt, '');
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
    if not CanUnlockBar then
    begin
      ShowMessage('Hanya user Admin (Supervisor/Ka.Lab) yang berwenang membuka kunci BAR.');
      Exit;
    end;
    Prompt(
      Format('Buka kunci BAR [%s] periode %s (%s)? Wajib isi alasan revisi (min. 5 karakter):',
        [FCurrentBarNo, SelectedPeriode, GrpLbl]),
      '',
      mtInformation, mbOKCancel, UnlockPeriodPromptCallback
    );
  end
  else
  begin
    if not CanModifyCprr then
    begin
      ShowMessage('Akun Viewer (read-only) tidak berwenang mengunci periode BAR.');
      Exit;
    end;
    Prompt(
      Format('Kunci periode %s (%s) menjadi snapshot BAR immutable? Isi nama PIC RS (opsional):',
        [SelectedPeriode, GrpLbl]),
      '',
      mtInformation, mbOKCancel, LockPeriodPromptCallback
    );
  end;
end;

procedure TUniRepCprrInfinity.LockPeriodPromptCallback(Sender: TComponent; AResult: Integer; AText: string);
var
  BarNo, PicRs: string;
begin
  if AResult <> mrOK then
    Exit;
  if FIsBusy then
    Exit;
  PicRs := Trim(AText);
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  ShowMask('Mengunci periode BAR & menyimpan snapshot...');
  UniSession.Synchronize();
  try
    try
      QExec.Close;
      QExec.SQL.Text :=
        'SELECT bar_number FROM lis.fn_cprr_lock_period(:p, :grp, :actor, :rspic, '''', :notes, :prof)';
      QExec.ParamByName('p').AsString := SelectedPeriode;
      QExec.ParamByName('grp').AsString := SelectedGroupFilter;
      QExec.ParamByName('actor').AsString := CurrentActor;
      QExec.ParamByName('rspic').AsString := PicRs;
      QExec.ParamByName('notes').AsString := 'Dikunci melalui OpenLABs CPRR UI (immutable snapshot)';
      QExec.ParamByName('prof').AsInteger := UniMainModule.UserProfileIdInt;
      QExec.Open;
      BarNo := Trim(QExec.FieldByName('bar_number').AsString);
      QExec.Close;

      LoadActiveReportData(False);
      ShowToast('Periode dikunci sebagai ' + BarNo + ' (snapshot frozen).');
    except
      on E: Exception do
        ShowMessage('Gagal mengunci periode BAR: ' + sLineBreak + E.Message);
    end;
  finally
    HideMask;
    SetActionButtonsEnabled(True);
    FIsBusy := False;
  end;
end;

procedure TUniRepCprrInfinity.UnlockPeriodPromptCallback(Sender: TComponent; AResult: Integer; AText: string);
var
  ReasonTxt: string;
begin
  if AResult <> mrOK then
    Exit;
  if FIsBusy then
    Exit;
  ReasonTxt := Trim(AText);
  if Length(ReasonTxt) < 5 then
  begin
    ShowMessage('Alasan buka kunci BAR wajib diisi (minimal 5 karakter) untuk jejak audit BPK/SPI.');
    Exit;
  end;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  ShowMask('Membuka kunci periode BAR...');
  UniSession.Synchronize();
  try
    try
      QExec.Close;
      QExec.SQL.Text :=
        'SELECT lis.fn_cprr_unlock_period(:p, :grp, :actor, :notes, :prof)';
      QExec.ParamByName('p').AsString := SelectedPeriode;
      QExec.ParamByName('grp').AsString := SelectedGroupFilter;
      QExec.ParamByName('actor').AsString := CurrentActor;
      QExec.ParamByName('notes').AsString := ReasonTxt;
      QExec.ParamByName('prof').AsInteger := UniMainModule.UserProfileIdInt;
      QExec.Open;
      QExec.Close;

      LoadActiveReportData(False);
      ShowToast('Kunci periode dibuka untuk revisi.');
    except
      on E: Exception do
        ShowMessage('Gagal membuka kunci BAR: ' + sLineBreak + E.Message);
    end;
  finally
    HideMask;
    SetActionButtonsEnabled(True);
    FIsBusy := False;
  end;
end;

procedure TUniRepCprrInfinity.btnTampilkanClick(Sender: TObject);
var
  ActiveCnt: Integer;
begin
  if FIsBusy then
    Exit;
  if Trim(cbPeriode.Text) = '' then
  begin
    if cbPeriode.Items.Count > 0 then
    begin
      cbPeriode.ItemIndex := 0;
      cbPeriode.Text := cbPeriode.Items[0];
    end
    else
    begin
      ShowMessage('Periode wajib dipilih.');
      Exit;
    end;
  end;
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
      else if pcMain.ActivePage = tsQcCal then
        ActiveCnt := QQcCal.RecordCount
      else if pcMain.ActivePage = tsAuditLog then
        ActiveCnt := QAuditLog.RecordCount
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
  if Trim(cbPeriode.Text) = '' then
  begin
    if cbPeriode.Items.Count > 0 then
    begin
      cbPeriode.ItemIndex := 0;
      cbPeriode.Text := cbPeriode.Items[0];
    end
    else
    begin
      ShowMessage('Periode wajib dipilih.');
      Exit;
    end;
  end;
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
  if Trim(cbPeriode.Text) = '' then
  begin
    if cbPeriode.Items.Count > 0 then
    begin
      cbPeriode.ItemIndex := 0;
      cbPeriode.Text := cbPeriode.Items[0];
    end
    else
    begin
      ShowMessage('Periode wajib dipilih.');
      Exit;
    end;
  end;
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
  if Trim(cbPeriode.Text) = '' then
  begin
    if cbPeriode.Items.Count > 0 then
    begin
      cbPeriode.ItemIndex := 0;
      cbPeriode.Text := cbPeriode.Items[0];
    end
    else
    begin
      ShowMessage('Periode wajib dipilih.');
      Exit;
    end;
  end;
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
