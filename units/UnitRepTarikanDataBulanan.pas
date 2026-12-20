unit UnitRepTarikanDataBulanan;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,
  System.Classes, System.DateUtils, System.Generics.Collections, System.Math, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Data.DB, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf,
  FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt, FireDAC.Comp.DataSet,
  FireDAC.Comp.Client, uniGUITypes, uniGUIAbstractClasses, uniGUIClasses,
  uniGUIFrame, uniGUIBaseClasses, uniPanel, uniPageControl, uniButton, uniLabel,
  uniMultiItem, uniComboBox, uniBasicGrid, uniDBGrid, uniHTMLFrame,
  uniDateTimePicker, uniChart, uniURLFrame, uniTimer;

type
  TUniRepTarikanDataBulanan = class(TUniFrame)
    pnlTop: TUniContainerPanel;
    lblPeriode: TUniLabel;
    cbPeriode: TUniComboBox;
    lblDari: TUniLabel;
    dtDari: TUniDateTimePicker;
    lblSampai: TUniLabel;
    dtSampai: TUniDateTimePicker;
    lblDivisi: TUniLabel;
    cbDivisi: TUniComboBox;
    lblDokter: TUniLabel;
    cbDokter: TUniComboBox;
    btnTampilkan: TUniButton;
    btnReset: TUniButton;
    btnCsv: TUniButton;
    btnPdf: TUniButton;
    btnExcel: TUniButton;
    lblScopeHint: TUniLabel;
    htmlKpi: TUniHTMLFrame;
    pcMain: TUniPageControl;
    tsRingkasan: TUniTabSheet;
    pnlChart: TUniContainerPanel;
    chtTrend: TUniChart;
    seriTrend: TUniAreaSeries;
    htmlMonthly: TUniHTMLFrame;
    tsDetail: TUniTabSheet;
    pnlDetailBar: TUniContainerPanel;
    lblDetailPage: TUniLabel;
    btnPrev: TUniButton;
    btnNext: TUniButton;
    grdDetail: TUniDBGrid;
    dsDetail: TDataSource;
    tsPdf: TUniTabSheet;
    urlPdf: TUniURLFrame;
    QSummary: TFDQuery;
    QDetail: TFDQuery;
    QExport: TFDQuery;
    QOptions: TFDQuery;
    tmKeepAlive: TUniTimer;
    procedure UniFrameCreate(Sender: TObject);
    procedure UniFrameDestroy(Sender: TObject);
    procedure UniFrameReady(Sender: TObject);
    procedure btnTampilkanClick(Sender: TObject);
    procedure btnResetClick(Sender: TObject);
    procedure btnCsvClick(Sender: TObject);
    procedure btnPdfClick(Sender: TObject);
    procedure btnExcelClick(Sender: TObject);
    procedure btnPrevClick(Sender: TObject);
    procedure btnNextClick(Sender: TObject);
    procedure cbPeriodeChange(Sender: TObject);
    procedure pcMainChange(Sender: TObject);
    procedure tmKeepAliveTimer(Sender: TObject);
  private
    FDoctorNames: TStringList;
    FPeriodPresets: TStringList;
    FDetailCursors: TStringList;
    FFromDate: TDateTime;
    FToDate: TDateTime;
    FDetailPage: Integer;
    FDetailTotal: Int64;
    FDetailLoaded: Boolean;
    FIsBusy: Boolean;
    FTrendMode: string;
    procedure Alert(const AMsg: string);
    procedure SetActionButtonsEnabled(AEnabled: Boolean);
    procedure LoadPeriodPresets;
    procedure LoadFilterLists;
    procedure ApplyPeriodPreset;
    procedure SelectedPeriod(out AFrom, ATo: TDateTime);
    function SelectedDivisi: string;
    function SelectedDokter: string;
    procedure RenderSkeleton;
    procedure LoadAll(AForce: Boolean);
    procedure LoadSummary(AForce: Boolean);
    procedure RenderSummary(const AFields: TArray<string>);
    procedure RenderMonthlyTable(const ATrendText: string);
    procedure ResetDetailState;
    procedure LoadDetailPage(APage: Integer);
    procedure UpdateDetailBar;
    function JasperPayload(const AFileType: string): string;
    procedure OnNumericDataSetAfterOpen(DataSet: TDataSet);
    procedure CacheKey(out AKey: string);
  public
    { Public declarations }
  end;

implementation

{$R *.dfm}

uses
  System.JSON, SyncObjs, StrUtils, MainModule, ServerModule, uniGUIApplication,
  uniGUIDialogs, UnitOpenLabsBrand, UnitJasper, UnitUtils;

const
  DETAIL_PAGE_SIZE = 500;
  SUMMARY_CACHE_TTL_SEC = 300;
  SUMMARY_CACHE_MAX = 200;

type
  TTarikanSummaryCache = class
  private
    FLock: TCriticalSection;
    FItems: TDictionary<string, string>;
  public
    constructor Create;
    destructor Destroy; override;
    function TryGet(const AKey: string; out AValue: string): Boolean;
    procedure Put(const AKey, AValue: string);
  end;

var
  GSummaryCache: TTarikanSummaryCache;

function HtmlEsc(const S: string): string;
begin
  Result := StringReplace(StringReplace(StringReplace(StringReplace(S,
    '&', '&amp;', [rfReplaceAll]), '<', '&lt;', [rfReplaceAll]),
    '>', '&gt;', [rfReplaceAll]), '"', '&quot;', [rfReplaceAll]);
end;

function CsvEsc(const S: string): string;
begin
  Result := StringReplace(S, '"', '""', [rfReplaceAll]);
  if (Pos(',', Result) > 0) or (Pos('"', Result) > 0) or
     (Pos(#13, Result) > 0) or (Pos(#10, Result) > 0) then
    Result := '"' + Result + '"';
end;

function SqlStr(const S: string): string;
begin
  Result := '''' + StringReplace(S, '''', '''''', [rfReplaceAll]) + '''';
end;

function SqlDate(const ADate: TDateTime): string;
begin
  Result := '''' + FormatDateTime('yyyy-mm-dd', ADate) + '''';
end;

function JsToastEsc(const S: string): string;
begin
  Result := StringReplace(StringReplace(S, '\', '\\', [rfReplaceAll]),
    '"', '\"', [rfReplaceAll]);
end;

function JsAlertEsc(const S: string): string;
begin
  Result := StringReplace(S, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '''', '\''', [rfReplaceAll]);
  Result := StringReplace(Result, #13#10, '<br>', [rfReplaceAll]);
  Result := StringReplace(Result, #10, '<br>', [rfReplaceAll]);
  Result := StringReplace(Result, #13, '<br>', [rfReplaceAll]);
end;

function BrandColor(const AHex: string): TColor;
begin
  Result := RGB(StrToInt('$' + Copy(AHex, 2, 2)),
                StrToInt('$' + Copy(AHex, 4, 2)),
                StrToInt('$' + Copy(AHex, 6, 2)));
end;

function FmtInt(const AValue: Int64): string;
begin
  Result := FormatFloat('#,##0', AValue);
end;

function FmtNum(const AValue: Double; const ADigits: Integer = 1): string;
begin
  Result := FormatFloat('#,##0.' + StringOfChar('0', ADigits), AValue);
end;

function JoinFields(const AFields: TArray<string>): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(AFields) do
  begin
    if I > 0 then
      Result := Result + #1;
    Result := Result + AFields[I];
  end;
end;

function SplitFields(const AValue: string): TArray<string>;
var
  SL: TStringList;
  I: Integer;
begin
  SL := TStringList.Create;
  try
    SL.LineBreak := #1;
    SL.Text := AValue;
    SetLength(Result, SL.Count);
    for I := 0 to SL.Count - 1 do
      Result[I] := SL[I];
  finally
    SL.Free;
  end;
end;

{ TTarikanSummaryCache }

constructor TTarikanSummaryCache.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FItems := TDictionary<string, string>.Create;
end;

destructor TTarikanSummaryCache.Destroy;
begin
  FItems.Free;
  FLock.Free;
  inherited;
end;

function TTarikanSummaryCache.TryGet(const AKey: string; out AValue: string): Boolean;
var
  Raw: string;
  Tick, Fields: string;
  P: Integer;
begin
  Result := False;
  AValue := '';
  FLock.Enter;
  try
    if not FItems.TryGetValue(AKey, Raw) then
      Exit;
    P := Pos(#2, Raw);
    if P = 0 then
      Exit;
    Tick := Copy(Raw, 1, P - 1);
    Fields := Copy(Raw, P + 1, MaxInt);
    if (Now - StrToFloatDef(Tick, 0)) * SecsPerDay > SUMMARY_CACHE_TTL_SEC then
    begin
      FItems.Remove(AKey);
      Exit;
    end;
    AValue := Fields;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure TTarikanSummaryCache.Put(const AKey, AValue: string);
var
  K: string;
begin
  FLock.Enter;
  try
    if FItems.Count > SUMMARY_CACHE_MAX then
      FItems.Clear;
    K := AKey;
    FItems.AddOrSetValue(K, FloatToStr(Now) + #2 + AValue);
  finally
    FLock.Leave;
  end;
end;

{ TUniRepTarikanDataBulanan }

procedure TUniRepTarikanDataBulanan.OnNumericDataSetAfterOpen(DataSet: TDataSet);
begin
  ApplyThousandSeparators(DataSet);
end;

procedure TUniRepTarikanDataBulanan.UniFrameCreate(Sender: TObject);
begin
  FDoctorNames := TStringList.Create;
  FPeriodPresets := TStringList.Create;
  FDetailCursors := TStringList.Create;
  FDetailCursors.Add('');

  QSummary.Connection := UniMainModule.FDConnection1;
  QDetail.Connection := UniMainModule.FDConnection1;
  QExport.Connection := UniMainModule.FDConnection1;
  QOptions.Connection := UniMainModule.FDConnection1;

  QDetail.FetchOptions.Mode := fmAll;
  QExport.FetchOptions.Mode := fmAll;
  QDetail.FetchOptions.RecsMax := DETAIL_PAGE_SIZE;

  QSummary.AfterOpen := OnNumericDataSetAfterOpen;
  QDetail.AfterOpen := OnNumericDataSetAfterOpen;

  AttachGridThousandSeparators(grdDetail);

  btnTampilkan.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-primary"; }';
  btnReset.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnCsv.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnPdf.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnExcel.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnPrev.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnNext.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';

  chtTrend.Color := BrandColor(OL_PAGE_BG_HEX);
  chtTrend.Legend.Visible := False;
  seriTrend.Brush.Color := BrandColor(OL_PRIMARY_HEX);
end;

procedure TUniRepTarikanDataBulanan.UniFrameDestroy(Sender: TObject);
begin
  tmKeepAlive.Enabled := False;
  FreeAndNil(FDoctorNames);
  FreeAndNil(FPeriodPresets);
  FreeAndNil(FDetailCursors);
end;

procedure TUniRepTarikanDataBulanan.UniFrameReady(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    RenderSkeleton;
    try
      LoadPeriodPresets;
      ApplyPeriodPreset;
      LoadFilterLists;
      LoadAll(False);
    except
      on E: Exception do
        Alert('Gagal memuat Tarikan Data Bulanan: ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepTarikanDataBulanan.SetActionButtonsEnabled(AEnabled: Boolean);
begin
  btnTampilkan.Enabled := AEnabled;
  btnReset.Enabled := AEnabled;
  btnCsv.Enabled := AEnabled;
  btnPdf.Enabled := AEnabled;
  btnExcel.Enabled := AEnabled;
  btnPrev.Enabled := AEnabled and (FDetailPage > 0);
  btnNext.Enabled := AEnabled and
    ((FDetailPage + 1) * DETAIL_PAGE_SIZE < FDetailTotal);
end;

procedure TUniRepTarikanDataBulanan.Alert(const AMsg: string);
begin
  { ShowMessage blocking tidak boleh dipanggil di dalam event AJAX
    (mis. saat Jasper error) karena akan memutus sesi. }
  UniSession.AddJS('Ext.Msg.alert(''Tarikan Data Bulanan'', ''' +
    JsAlertEsc(AMsg) + ''');');
end;

procedure TUniRepTarikanDataBulanan.LoadPeriodPresets;
begin
  FPeriodPresets.Add('Bulan ini');
  FPeriodPresets.Add('Bulan lalu');
  FPeriodPresets.Add('7 hari terakhir');
  FPeriodPresets.Add('30 hari terakhir');
  FPeriodPresets.Add('Tahun ini');
  FPeriodPresets.Add('Kustom');
  cbPeriode.Items.Assign(FPeriodPresets);
  cbPeriode.ItemIndex := 0;
end;

procedure TUniRepTarikanDataBulanan.ApplyPeriodPreset;
var
  Today: TDateTime;
begin
  Today := Date;
  case cbPeriode.ItemIndex of
    1: begin
         FFromDate := StartOfTheMonth(IncMonth(Today, -1));
         FToDate := EndOfTheMonth(IncMonth(Today, -1));
       end;
    2: begin
         FFromDate := Today - 6;
         FToDate := Today;
       end;
    3: begin
         FFromDate := Today - 29;
         FToDate := Today;
       end;
    4: begin
         FFromDate := EncodeDate(YearOf(Today), 1, 1);
         FToDate := Today;
       end;
    5: begin
         FFromDate := Trunc(dtDari.DateTime);
         FToDate := Trunc(dtSampai.DateTime);
       end;
  else
    FFromDate := StartOfTheMonth(Today);
    FToDate := Today;
  end;
  dtDari.DateTime := FFromDate;
  dtSampai.DateTime := FToDate;
  dtDari.Enabled := cbPeriode.ItemIndex = 5;
  dtSampai.Enabled := cbPeriode.ItemIndex = 5;
end;

procedure TUniRepTarikanDataBulanan.SelectedPeriod(out AFrom, ATo: TDateTime);
begin
  if cbPeriode.ItemIndex = 5 then
  begin
    FFromDate := Trunc(dtDari.DateTime);
    FToDate := Trunc(dtSampai.DateTime);
  end;
  if FToDate < FFromDate then
    FToDate := FFromDate;
  AFrom := FFromDate;
  ATo := FToDate + 1;
end;

function TUniRepTarikanDataBulanan.SelectedDivisi: string;
begin
  case cbDivisi.ItemIndex of
    1: Result := 'PK';
    2: Result := 'MK';
  else
    Result := '';
  end;
end;

function TUniRepTarikanDataBulanan.SelectedDokter: string;
begin
  Result := Trim(cbDokter.Text);
  if (cbDokter.ItemIndex <= 0) or (FDoctorNames.IndexOf(Result) < 0) then
    Result := '';
end;

procedure TUniRepTarikanDataBulanan.LoadFilterLists;
begin
  cbDivisi.Items.Clear;
  cbDivisi.Items.Add('Semua divisi');
  cbDivisi.Items.Add('PK - Patologi Klinik');
  cbDivisi.Items.Add('MK - Mikrobiologi');
  cbDivisi.ItemIndex := 0;

  FDoctorNames.Clear;
  cbDokter.Items.Clear;
  cbDokter.Items.Add('Semua dokter');
  QOptions.Close;
  QOptions.SQL.Text :=
    'SELECT nm_pelaksana FROM lis.fn_tarikan_doctor_options(500)';
  QOptions.Open;
  while not QOptions.Eof do
  begin
    FDoctorNames.Add(QOptions.Fields[0].AsString);
    cbDokter.Items.Add(QOptions.Fields[0].AsString);
    QOptions.Next;
  end;
  cbDokter.ItemIndex := 0;
end;

procedure TUniRepTarikanDataBulanan.RenderSkeleton;
begin
  htmlKpi.HTML.Text :=
    '<div style="display:flex;flex-wrap:wrap;gap:10px;padding:10px 14px;background:' +
    OL_PAGE_BG_HEX + ';border-bottom:1px solid ' + OL_CARD_BORDER_HEX +
    ';font-family:Roboto,Segoe UI,Arial,sans-serif;">' +
    '<div style="flex:1 1 180px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid #C2D6D6;border-radius:6px;padding:9px 12px;">' +
    '<div style="font-size:10.5px;color:#8FA3A4;text-transform:uppercase;letter-spacing:0.3px;">Memuat ringkasan</div>' +
    '<div style="font-size:25px;font-weight:700;color:#C2D6D6;margin-top:1px;">&hellip;</div>' +
    '<div style="font-size:10px;color:#A8BCBC;margin-top:2px;">Menyiapkan data</div></div>' +
    '<div style="flex:1 1 180px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid #C2D6D6;border-radius:6px;padding:9px 12px;">' +
    '<div style="font-size:10.5px;color:#8FA3A4;text-transform:uppercase;letter-spacing:0.3px;">Pasien unik</div>' +
    '<div style="font-size:25px;font-weight:700;color:#C2D6D6;margin-top:1px;">&hellip;</div>' +
    '<div style="font-size:10px;color:#A8BCBC;margin-top:2px;">Dari worklist</div></div>' +
    '<div style="flex:1 1 180px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid #C2D6D6;border-radius:6px;padding:9px 12px;">' +
    '<div style="font-size:10.5px;color:#8FA3A4;text-transform:uppercase;letter-spacing:0.3px;">Tindakan</div>' +
    '<div style="font-size:25px;font-weight:700;color:#C2D6D6;margin-top:1px;">&hellip;</div>' +
    '<div style="font-size:10px;color:#A8BCBC;margin-top:2px;">Kode unik</div></div>' +
    '<div style="flex:1 1 180px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid #C2D6D6;border-radius:6px;padding:9px 12px;">' +
    '<div style="font-size:10.5px;color:#8FA3A4;text-transform:uppercase;letter-spacing:0.3px;">Dokter aktif</div>' +
    '<div style="font-size:25px;font-weight:700;color:#C2D6D6;margin-top:1px;">&hellip;</div>' +
    '<div style="font-size:10px;color:#A8BCBC;margin-top:2px;">Pelaksana validasi</div></div>' +
    '<div style="flex:1 1 180px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid #C2D6D6;border-radius:6px;padding:9px 12px;">' +
    '<div style="font-size:10.5px;color:#8FA3A4;text-transform:uppercase;letter-spacing:0.3px;">Hari aktif</div>' +
    '<div style="font-size:25px;font-weight:700;color:#C2D6D6;margin-top:1px;">&hellip;</div>' +
    '<div style="font-size:10px;color:#A8BCBC;margin-top:2px;">Tanggal hasil</div></div>' +
    '</div>';
  htmlMonthly.HTML.Text :=
    '<div style="padding:14px;color:#8FA3A4;font-family:Roboto,Segoe UI,Arial,sans-serif;">' +
    'Memuat rekap periode...</div>';
end;

procedure TUniRepTarikanDataBulanan.CacheKey(out AKey: string);
var
  AFrom, ATo: TDateTime;
begin
  SelectedPeriod(AFrom, ATo);
  AKey := FormatDateTime('yyyymmdd', AFrom) + '|' +
          FormatDateTime('yyyymmdd', ATo - 1) + '|' +
          SelectedDivisi + '|' + SelectedDokter;
end;

procedure TUniRepTarikanDataBulanan.LoadAll(AForce: Boolean);
begin
  ResetDetailState;
  LoadSummary(AForce);
  if pcMain.ActivePage = tsDetail then
    LoadDetailPage(0);
end;

procedure TUniRepTarikanDataBulanan.LoadSummary(AForce: Boolean);
var
  AFrom, ATo: TDateTime;
  Key, Cached: string;
  F: TArray<string>;
begin
  SelectedPeriod(AFrom, ATo);
  CacheKey(Key);

  if (not AForce) and GSummaryCache.TryGet(Key, Cached) then
  begin
    RenderSummary(SplitFields(Cached));
    Exit;
  end;

  QSummary.Close;
  QSummary.SQL.Text :=
    'SELECT total, patients, tindakan, doctors, active_days, prev_total, ' +
    'trend_mode, trend::text AS trend_text, first_hasil, last_hasil ' +
    'FROM lis.fn_tarikan_summary(' + SqlDate(AFrom) + ', ' + SqlDate(ATo) +
    ', ' + SqlStr(SelectedDivisi) + ', ' + SqlStr(SelectedDokter) + ')';
  QSummary.Open;

  if QSummary.IsEmpty then
  begin
    F := TArray<string>.Create('0', '0', '0', '0', '0', '0', 'bulan', '[]', '', '');
    RenderSummary(F);
    Exit;
  end;

  F := TArray<string>.Create(
    QSummary.FieldByName('total').AsString,
    QSummary.FieldByName('patients').AsString,
    QSummary.FieldByName('tindakan').AsString,
    QSummary.FieldByName('doctors').AsString,
    QSummary.FieldByName('active_days').AsString,
    QSummary.FieldByName('prev_total').AsString,
    QSummary.FieldByName('trend_mode').AsString,
    QSummary.FieldByName('trend_text').AsString,
    QSummary.FieldByName('first_hasil').AsString,
    QSummary.FieldByName('last_hasil').AsString);

  GSummaryCache.Put(Key, JoinFields(F));
  RenderSummary(F);
end;

procedure TUniRepTarikanDataBulanan.RenderSummary(const AFields: TArray<string>);
var
  Total, Patients, Tindakan, Doctors, ActiveDays, PrevTotal: Int64;
  DeltaHtml, PeriodLbl, PeriodHint, TrendTitle: string;
  AFrom, ATo: TDateTime;
begin
  if Length(AFields) < 10 then
    Exit;

  Total := StrToInt64Def(AFields[0], 0);
  Patients := StrToInt64Def(AFields[1], 0);
  Tindakan := StrToInt64Def(AFields[2], 0);
  Doctors := StrToInt64Def(AFields[3], 0);
  ActiveDays := StrToInt64Def(AFields[4], 0);
  PrevTotal := StrToInt64Def(AFields[5], 0);
  FTrendMode := AFields[6];

  FDetailTotal := Total;

  if PrevTotal > 0 then
  begin
    if Total >= PrevTotal then
      DeltaHtml := '<span style="color:' + OL_PRIMARY_HEX + ';">+' +
        FmtNum(100.0 * (Total - PrevTotal) / PrevTotal, 1) + '%</span> vs periode sebelumnya'
    else
      DeltaHtml := '<span style="color:' + OL_ACCENT_HEX + ';">-' +
        FmtNum(100.0 * (PrevTotal - Total) / PrevTotal, 1) + '%</span> vs periode sebelumnya';
  end
  else
    DeltaHtml := 'Tidak ada pembanding periode sebelumnya';

  SelectedPeriod(AFrom, ATo);
  PeriodLbl := FormatDateTime('dd/mm/yyyy', AFrom) + ' - ' +
    FormatDateTime('dd/mm/yyyy', ATo - 1);
  PeriodHint := HtmlEsc(PeriodLbl);
  if Total = 0 then
    PeriodHint := PeriodHint + ' - belum ada data';

  if Total = 0 then
  begin
    htmlKpi.HTML.Text :=
      '<div style="margin:10px 14px;padding:16px 20px;background:#FFFFFF;border:1px solid ' +
      OL_CARD_BORDER_HEX + ';border-radius:6px;color:#5A6B7B;' +
      'font-family:Roboto,Segoe UI,Arial,sans-serif;">' +
      'Belum ada data validasi (send_status_2 = 1) untuk filter ini. ' +
      'Periode: ' + PeriodHint + '. Coba perluas periode atau ubah filter.</div>';
    seriTrend.Clear;
    htmlMonthly.HTML.Text :=
      '<div style="padding:14px;color:#5A6B7B;font-family:Roboto,Segoe UI,Arial,sans-serif;">' +
      'Tidak ada data untuk filter ini.</div>';
    UpdateDetailBar;
    Exit;
  end;

  htmlKpi.HTML.Text :=
    '<div style="display:flex;flex-wrap:wrap;gap:10px;padding:10px 14px;background:' +
    OL_PAGE_BG_HEX + ';border-bottom:1px solid ' + OL_CARD_BORDER_HEX +
    ';font-family:Roboto,Segoe UI,Arial,sans-serif;">' +

    '<div style="flex:1 1 190px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:9px 12px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Total Baris Tarikan</div>' +
    '<div style="font-size:25px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:1px;font-variant-numeric:tabular-nums;">' +
    FmtInt(Total) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:2px;">' + DeltaHtml + '</div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">' + PeriodHint + '</div>' +
    '</div>' +

    '<div style="flex:1 1 170px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:9px 12px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Pasien Unik</div>' +
    '<div style="font-size:25px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:1px;font-variant-numeric:tabular-nums;">' +
    FmtInt(Patients) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:2px;">Berdasarkan No. RM</div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Dari worklist header</div>' +
    '</div>' +

    '<div style="flex:1 1 170px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:9px 12px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Tindakan Unik</div>' +
    '<div style="font-size:25px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:1px;font-variant-numeric:tabular-nums;">' +
    FmtInt(Tindakan) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:2px;">Kode pemeriksaan</div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Master test PK/MK</div>' +
    '</div>' +

    '<div style="flex:1 1 170px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:9px 12px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Dokter Aktif</div>' +
    '<div style="font-size:25px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:1px;font-variant-numeric:tabular-nums;">' +
    FmtInt(Doctors) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:2px;">Pelaksana validasi</div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Distinct nm_pelaksana</div>' +
    '</div>' +

    '<div style="flex:1 1 170px;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:9px 12px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Hari Aktif</div>' +
    '<div style="font-size:25px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:1px;font-variant-numeric:tabular-nums;">' +
    FmtInt(ActiveDays) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:2px;">Tanggal hasil terisi</div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">' +
    Format('Rata-rata %s baris/hari', [FmtNum(Total / Max(ActiveDays, 1))]) + '</div>' +
    '</div>' +

    '</div>';

  seriTrend.Clear;
  if FTrendMode = 'hari' then
    TrendTitle := 'Tren tarikan harian'
  else
    TrendTitle := 'Tren tarikan bulanan';
  RenderMonthlyTable(AFields[7]);
  chtTrend.Title.Text.Clear;
  chtTrend.Title.Text.Add(TrendTitle);
  UpdateDetailBar;
end;

procedure TUniRepTarikanDataBulanan.RenderMonthlyTable(const ATrendText: string);
var
  J: TJSONValue;
  Arr: TJSONArray;
  Obj: TJSONObject;
  I: Integer;
  Html, Lbl: string;
  Total, Doctors: Int64;
begin
  Html := '<div style="padding:10px 14px;font-family:Roboto,Segoe UI,Arial,sans-serif;">';
  J := TJSONObject.ParseJSONValue(ATrendText);
  try
    if (J is TJSONArray) and (TJSONArray(J).Count > 0) then
    begin
      Arr := TJSONArray(J);
      Html := Html +
        '<div style="font-size:11px;color:#5A6B7B;margin-bottom:6px;text-transform:uppercase;letter-spacing:0.3px;">' +
        'Rekap per ' + IfThen(FTrendMode = 'hari', 'hari', 'bulan') + '</div>' +
        '<div style="max-height:210px;overflow:auto;border:1px solid ' + OL_CARD_BORDER_HEX + ';border-radius:6px;background:#FFFFFF;">' +
        '<table style="width:100%;border-collapse:collapse;font-size:12px;">' +
        '<thead><tr style="background:#E8F1F1;color:#2B3958;">' +
        '<th style="text-align:left;padding:6px 10px;font-weight:600;">Periode</th>' +
        '<th style="text-align:right;padding:6px 10px;font-weight:600;">Total</th>' +
        '<th style="text-align:right;padding:6px 10px;font-weight:600;">Dokter</th>' +
        '</tr></thead><tbody>';
      for I := 0 to Arr.Count - 1 do
      begin
        if not (Arr.Items[I] is TJSONObject) then
          Continue;
        Obj := TJSONObject(Arr.Items[I]);
        Lbl := '';
        if Obj.GetValue('label') <> nil then
          Lbl := Obj.GetValue('label').Value;
        Total := StrToInt64Def(Obj.GetValue('total').Value, 0);
        Doctors := StrToInt64Def(Obj.GetValue('doctors').Value, 0);
        Html := Html + '<tr style="border-top:1px solid #EDF3F3;">' +
          '<td style="padding:5px 10px;color:#1A2433;">' + HtmlEsc(Lbl) + '</td>' +
          '<td style="padding:5px 10px;text-align:right;font-variant-numeric:tabular-nums;">' + FmtInt(Total) + '</td>' +
          '<td style="padding:5px 10px;text-align:right;font-variant-numeric:tabular-nums;">' + FmtInt(Doctors) + '</td>' +
          '</tr>';
        seriTrend.Add(Total, Lbl);
      end;
      Html := Html + '</tbody></table></div>';
    end
    else
    begin
      seriTrend.Clear;
      Html := Html + '<div style="color:#5A6B7B;">Tidak ada data tren untuk filter ini.</div>';
    end;
  finally
    J.Free;
  end;
  Html := Html + '</div>';
  htmlMonthly.HTML.Text := Html;
end;

procedure TUniRepTarikanDataBulanan.ResetDetailState;
begin
  FDetailCursors.Clear;
  FDetailCursors.Add('');
  FDetailPage := 0;
  FDetailLoaded := False;
  UpdateDetailBar;
end;

procedure TUniRepTarikanDataBulanan.LoadDetailPage(APage: Integer);
var
  AFrom, ATo: TDateTime;
  Cursor, CurTs, CurId: string;
  P: Integer;
  CursorSql: string;
  NextCursor: string;
begin
  if (APage < 0) or (APage >= FDetailCursors.Count) then
    Exit;

  SelectedPeriod(AFrom, ATo);
  Cursor := FDetailCursors[APage];

  if Cursor = '' then
    CursorSql := 'NULL, NULL'
  else
  begin
    P := Pos('|', Cursor);
    CurTs := Copy(Cursor, 1, P - 1);
    CurId := Copy(Cursor, P + 1, MaxInt);
    CursorSql := SqlStr(CurTs) + '::timestamp, ' + CurId;
  end;

  QDetail.Close;
  QDetail.SQL.Text :=
    'SELECT id, no_pendaftaran_lab, kd_tindakan, nm_tindakan, norm, ' +
    'nama_pasien, ruangan, asal, cara_bayar, nm_pelaksana, ' +
    'tgl_tindakan, tgl_hasil, tgl_hasil_cursor, send_status ' +
    'FROM lis.fn_tarikan_detail(' + SqlDate(AFrom) + ', ' + SqlDate(ATo) +
    ', ' + SqlStr(SelectedDivisi) + ', ' + SqlStr(SelectedDokter) + ', ' +
    CursorSql + ', ' + IntToStr(DETAIL_PAGE_SIZE) + ')';
  QDetail.Open;

  FDetailPage := APage;
  FDetailLoaded := True;

  if QDetail.RecordCount > 0 then
  begin
    QDetail.Last;
    NextCursor := QDetail.FieldByName('tgl_hasil_cursor').AsString + '|' +
      QDetail.FieldByName('id').AsString;
    if APage + 1 < FDetailCursors.Count then
      FDetailCursors[APage + 1] := NextCursor
    else
      FDetailCursors.Add(NextCursor);
    QDetail.First;
  end;

  UpdateDetailBar;
end;

procedure TUniRepTarikanDataBulanan.UpdateDetailBar;
var
  PageCount: Integer;
begin
  if not FDetailLoaded then
  begin
    lblDetailPage.Caption := 'Detail dimuat saat tab dibuka';
    btnPrev.Enabled := False;
    btnNext.Enabled := False;
    Exit;
  end;
  PageCount := (FDetailTotal + DETAIL_PAGE_SIZE - 1) div DETAIL_PAGE_SIZE;
  if PageCount < 1 then
    PageCount := 1;
  lblDetailPage.Caption := Format('Halaman %d dari %d  |  %s baris',
    [FDetailPage + 1, PageCount, FmtInt(FDetailTotal)]);
  btnPrev.Enabled := (not FIsBusy) and (FDetailPage > 0);
  btnNext.Enabled := (not FIsBusy) and
    ((FDetailPage + 1) * DETAIL_PAGE_SIZE < FDetailTotal);
end;

procedure TUniRepTarikanDataBulanan.btnTampilkanClick(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      LoadAll(True);
      UniSession.AddJS('Ext.toast({html: "' +
        JsToastEsc(Format('Tarikan %s dimuat (%s baris).',
          [FormatDateTime('dd/mm/yyyy', FFromDate) + ' - ' +
           FormatDateTime('dd/mm/yyyy', FToDate), FmtInt(FDetailTotal)])) +
        '", header: false, autoCloseDelay: 3000});');
    except
      on E: Exception do
        Alert('Gagal memuat tarikan data: ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepTarikanDataBulanan.btnResetClick(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  cbPeriode.ItemIndex := 0;
  ApplyPeriodPreset;
  cbDivisi.ItemIndex := 0;
  if cbDokter.Items.Count > 0 then
    cbDokter.ItemIndex := 0;
  btnTampilkanClick(Sender);
end;

procedure TUniRepTarikanDataBulanan.btnPrevClick(Sender: TObject);
begin
  if (FIsBusy) or (FDetailPage <= 0) then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      LoadDetailPage(FDetailPage - 1);
    except
      on E: Exception do
        Alert('Gagal memuat detail: ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepTarikanDataBulanan.btnNextClick(Sender: TObject);
begin
  if (FIsBusy) or ((FDetailPage + 1) * DETAIL_PAGE_SIZE >= FDetailTotal) then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      LoadDetailPage(FDetailPage + 1);
    except
      on E: Exception do
        Alert('Gagal memuat detail: ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepTarikanDataBulanan.btnCsvClick(Sender: TObject);
const
  FIELDS: array[0..11] of string = (
    'no_pendaftaran_lab', 'nama_pasien', 'norm', 'ruangan', 'asal',
    'cara_bayar', 'kd_tindakan', 'nm_tindakan', 'nm_pelaksana',
    'tgl_tindakan', 'tgl_hasil', 'send_status');
  CAPTIONS: array[0..11] of string = (
    'No. Order Lab', 'Nama Pasien', 'No. RM', 'Ruangan', 'Rujukan/Asal',
    'Cara Bayar', 'Kode Tindakan', 'Nama Tindakan', 'Dokter',
    'Tgl Tindakan', 'Tgl Hasil', 'Send Status');
var
  AFrom, ATo: TDateTime;
  SL: TStringList;
  LocalPath, DummyUrl, Line, BaseName: string;
  I: Integer;
  FS: TFileStream;
  Bom, Bytes: TBytes;
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      SelectedPeriod(AFrom, ATo);
      UniSession.AddJS('Ext.toast({html: "Menyiapkan CSV tarikan...", header: false, autoCloseDelay: 2500});');

      QExport.Close;
      QExport.SQL.Text :=
        'SELECT no_pendaftaran_lab, nama_pasien, norm, ruangan, asal, ' +
        'cara_bayar, kd_tindakan, nm_tindakan, nm_pelaksana, ' +
        'tgl_tindakan, tgl_hasil, send_status ' +
        'FROM lis.fn_tarikan_detail(' + SqlDate(AFrom) + ', ' + SqlDate(ATo) +
        ', ' + SqlStr(SelectedDivisi) + ', ' + SqlStr(SelectedDokter) +
        ', NULL, NULL, 500000)';
      QExport.Open;

      if QExport.IsEmpty then
      begin
        Alert('Tidak ada data untuk diexport.');
        Exit;
      end;

      SL := TStringList.Create;
      try
        Line := '';
        for I := 0 to High(CAPTIONS) do
        begin
          if I > 0 then
            Line := Line + ',';
          Line := Line + CsvEsc(CAPTIONS[I]);
        end;
        SL.Add(Line);

        QExport.DisableControls;
        try
          QExport.First;
          while not QExport.Eof do
          begin
            Line := '';
            for I := 0 to High(FIELDS) do
            begin
              if I > 0 then
                Line := Line + ',';
              Line := Line + CsvEsc(QExport.FieldByName(FIELDS[I]).AsString);
            end;
            SL.Add(Line);
            QExport.Next;
          end;
        finally
          QExport.EnableControls;
        end;

        LocalPath := UniServerModule.NewCacheFileUrl(False, 'csv', '', 'tarikan_data',
          DummyUrl);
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

        BaseName := 'Tarikan_Data_' + FormatDateTime('yyyymmdd', FFromDate) + '_' +
          FormatDateTime('yyyymmdd', FToDate);
        UniSession.SendFile(LocalPath, BaseName + '.csv');
        UniSession.AddJS('Ext.toast({html: "' +
          JsToastEsc(Format('CSV siap: %s baris.', [FmtInt(QExport.RecordCount)])) +
          '", header: false, autoCloseDelay: 3000});');
      finally
        SL.Free;
      end;
    except
      on E: Exception do
        Alert('Gagal membuat CSV: ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepTarikanDataBulanan.btnPdfClick(Sender: TObject);
var
  PdfUrl: string;
  St: Boolean;
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      PdfUrl := ExecuteJasperPost('reportExecParams', JasperPayload('pdf'),
        'pdf', jrmPdfOrHtmlUrlElsePath, St);
      if PdfUrl <> '' then
      begin
        urlPdf.URL := PdfUrl;
        pcMain.ActivePage := tsPdf;
        UniSession.AddJS('Ext.toast({html: "' +
          JsToastEsc('Preview PDF JasperReports berhasil dimuat.') +
          '", header: false, autoCloseDelay: 3000});');
      end
      else
        Alert('JasperReports tidak mengembalikan preview PDF. Pastikan template ' +
          'laporan_tarikan_data_bulanan sudah terpasang di JasperReports Server.');
    except
      on E: Exception do
        Alert('Gagal memanggil JasperReports (PDF): ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepTarikanDataBulanan.btnExcelClick(Sender: TObject);
var
  LocalPath: string;
  St: Boolean;
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      LocalPath := ExecuteJasperPost('reportExecParams', JasperPayload('xlsx'),
        'xlsx', jrmForceFullPath, St, False);
      if (LocalPath <> '') and FileExists(LocalPath) then
      begin
        UniSession.SendFile(LocalPath,
          'Tarikan_Data_' + FormatDateTime('yyyymmdd', FFromDate) + '_' +
          FormatDateTime('yyyymmdd', FToDate) + '.xlsx');
        UniSession.AddJS('Ext.toast({html: "' +
          JsToastEsc('File Excel JasperReports siap diunduh.') +
          '", header: false, autoCloseDelay: 3000});');
      end
      else
        Alert('JasperReports tidak mengembalikan file Excel. Pastikan template ' +
          'laporan_tarikan_data_bulanan sudah terpasang di JasperReports Server.');
    except
      on E: Exception do
        Alert('Gagal memanggil JasperReports (Excel): ' + sLineBreak + E.Message +
          sLineBreak + 'Tips: Anda tetap bisa memakai tombol "Export CSV".');
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

function TUniRepTarikanDataBulanan.JasperPayload(const AFileType: string): string;
var
  AFrom, ATo: TDateTime;
begin
  SelectedPeriod(AFrom, ATo);
  Result := '{"reportExecReqParams": {"fileType": "' + AFileType +
    '","reportName": "laporan_tarikan_data_bulanan"' +
    ',"param1": "' + FormatDateTime('yyyy-mm-dd', AFrom) + '"' +
    ',"param2": "' + FormatDateTime('yyyy-mm-dd', ATo) + '"' +
    ',"param3": "' + SelectedDivisi + '"' +
    ',"param4": "' + JsToastEsc(SelectedDokter) + '"' +
    ',"param5": ""}}';
end;

procedure TUniRepTarikanDataBulanan.cbPeriodeChange(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  ApplyPeriodPreset;
end;

procedure TUniRepTarikanDataBulanan.pcMainChange(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  if pcMain.ActivePage = tsDetail then
  begin
    if not FDetailLoaded then
      LoadDetailPage(0);
  end;
end;

procedure TUniRepTarikanDataBulanan.tmKeepAliveTimer(Sender: TObject);
begin
  { Menjaga backend PostgreSQL tetap "hot" (Windows hybrid-core demotion):
    koneksi sesi yang idle >~15 detik bisa 4-5x lebih lambat pada query pertama. }
  if FIsBusy then
    Exit;
  try
    QSummary.Connection.ExecSQL('SELECT 1');
  except
    { diamkan; koneksi akan reconnect otomatis saat query berikutnya }
  end;
end;

initialization
  RegisterClass(TUniRepTarikanDataBulanan);
  GSummaryCache := TTarikanSummaryCache.Create;

finalization
  FreeAndNil(GSummaryCache);

end.