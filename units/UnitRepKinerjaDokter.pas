unit UnitRepKinerjaDokter;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,
  System.Classes, System.DateUtils, Vcl.Graphics, Vcl.Controls, Vcl.Forms,
  Vcl.StdCtrls, Data.DB, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf,
  FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt, FireDAC.Comp.DataSet,
  FireDAC.Comp.Client, uniGUITypes, uniGUIAbstractClasses, uniGUIClasses,
  uniGUIFrame, uniGUIBaseClasses, uniPanel, uniPageControl, uniButton, uniLabel,
  uniMultiItem, uniComboBox, uniBasicGrid, uniDBGrid, uniHTMLFrame,
  uniDateTimePicker, uniChart, uniURLFrame;

type
  TUniRepKinerjaDokter = class(TUniFrame)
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
    lblTindakan: TUniLabel;
    cbTindakan: TUniComboBox;
    btnTampilkan: TUniButton;
    btnReset: TUniButton;
    btnCsv: TUniButton;
    btnPdf: TUniButton;
    btnExcel: TUniButton;
    lblScopeHint: TUniLabel;
    htmlKpi: TUniHTMLFrame;
    pcMain: TUniPageControl;
    tsRingkasan: TUniTabSheet;
    pnlCharts: TUniContainerPanel;
    chtTrend: TUniChart;
    seriTrend: TUniAreaSeries;
    pnlBottom: TUniContainerPanel;
    chtDoctor: TUniChart;
    seriDoctor: TUniHorizBarSeries;
    chtTat: TUniChart;
    seriTat: TUniPieSeries;
    tsPerDokter: TUniTabSheet;
    grdDoctor: TUniDBGrid;
    dsDoctor: TDataSource;
    tsDetail: TUniTabSheet;
    pnlDetailBar: TUniContainerPanel;
    lblDetailPage: TUniLabel;
    btnPrev: TUniButton;
    btnNext: TUniButton;
    grdDetail: TUniDBGrid;
    dsDetail: TDataSource;
    tsOperasional: TUniTabSheet;
    pnlOps: TUniContainerPanel;
    htmlOps: TUniHTMLFrame;
    grdSync: TUniDBGrid;
    dsSync: TDataSource;
    tsPdf: TUniTabSheet;
    urlPdf: TUniURLFrame;
    QKpi: TFDQuery;
    QDaily: TFDQuery;
    QBucket: TFDQuery;
    QDoctor: TFDQuery;
    QDetail: TFDQuery;
    QOptions: TFDQuery;
    QOps: TFDQuery;
    QSync: TFDQuery;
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
  private
    FDoctorNames: TStringList;
    FTindakanKd: TStringList;
    FFromDate: TDateTime;
    FToDate: TDateTime;
    FDetailOffset: Integer;
    FDetailTotal: Int64;
    FDetailLoaded: Boolean;
    FDocsLoaded: Boolean;
    FOpsLoaded: Boolean;
    FIsBusy: Boolean;
    FPeriodPresets: TStringList;
    procedure SetActionButtonsEnabled(AEnabled: Boolean);
    procedure LoadPeriodPresets;
    procedure LoadFilterLists;
    procedure ApplyPeriodPreset;
    procedure SelectedPeriod(out AFrom, ATo: TDateTime);
    function SelectedDivisi: string;
    function SelectedDokter: string;
    function SelectedTindakanKd: string;
    procedure LoadAll;
    procedure LoadKpi;
    procedure RenderKpi;
    procedure LoadCharts;
    procedure LoadDoctorTab;
    procedure LoadDetailTab(AOffset: Integer);
    procedure LoadOpsTab;
    procedure UpdateDetailBar;
    procedure ShowOpsPlaceholder;
    procedure OnNumericDataSetAfterOpen(DataSet: TDataSet);
    function JasperPayload(const AFileType: string): string;
  public
    { Public declarations }
  end;

implementation

{$R *.dfm}

uses
  MainModule, ServerModule, uniGUIApplication, uniGUIDialogs, UnitOpenLabsBrand,
  UnitJasper, UnitUtils;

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

function FmtTat(const AMinutes: Double): string;
begin
  if AMinutes <= 0 then
    Exit('-');
  if AMinutes >= 120 then
    Result := FmtNum(AMinutes / 60, 1) + ' jam'
  else
    Result := FmtNum(AMinutes, 0) + ' mnt';
end;

{ TUniRepKinerjaDokter }

procedure TUniRepKinerjaDokter.OnNumericDataSetAfterOpen(DataSet: TDataSet);
begin
  ApplyThousandSeparators(DataSet);
end;

procedure TUniRepKinerjaDokter.UniFrameCreate(Sender: TObject);
begin
  FDoctorNames := TStringList.Create;
  FTindakanKd := TStringList.Create;
  FPeriodPresets := TStringList.Create;

  QKpi.Connection := UniMainModule.FDConnection1;
  QDaily.Connection := UniMainModule.FDConnection1;
  QBucket.Connection := UniMainModule.FDConnection1;
  QDoctor.Connection := UniMainModule.FDConnection1;
  QDetail.Connection := UniMainModule.FDConnection1;
  QOptions.Connection := UniMainModule.FDConnection1;
  QOps.Connection := UniMainModule.FDConnection1;
  QSync.Connection := UniMainModule.FDConnection1;

  QDoctor.FetchOptions.Mode := fmAll;
  QDetail.FetchOptions.Mode := fmAll;
  QSync.FetchOptions.Mode := fmAll;

  QDoctor.AfterOpen := OnNumericDataSetAfterOpen;
  QDetail.AfterOpen := OnNumericDataSetAfterOpen;
  QSync.AfterOpen := OnNumericDataSetAfterOpen;

  AttachGridThousandSeparators(grdDoctor);
  AttachGridThousandSeparators(grdDetail);
  AttachGridThousandSeparators(grdSync);

  btnTampilkan.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-primary"; }';
  btnReset.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnCsv.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnPrev.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnNext.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnPdf.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';
  btnExcel.ClientEvents.UniEvents.Values['beforeInit'] :=
    'function beforeInit(sender, config){ config.cls = (config.cls ? config.cls + " " : "") + "ol-btn-secondary"; }';

  chtTrend.Color := BrandColor(OL_PAGE_BG_HEX);
  chtDoctor.Color := BrandColor(OL_PAGE_BG_HEX);
  chtTat.Color := BrandColor(OL_PAGE_BG_HEX);
  chtTrend.Legend.Visible := False;
  chtDoctor.Legend.Visible := False;
  chtTat.Legend.Visible := False;

  seriTrend.Brush.Color := BrandColor(OL_PRIMARY_HEX);
  seriDoctor.Brush.Color := BrandColor(OL_PRIMARY_HEX);
  seriDoctor.Pen.Color := BrandColor(OL_PRIMARY_BORDER_HEX);
  seriTat.Colors.Clear;
  seriTat.Colors.Add(OL_PRIMARY_HEX);
  seriTat.Colors.Add(OL_PRIMARY_DARK_HEX);
  seriTat.Colors.Add('#8FB0B1');
  seriTat.Colors.Add(OL_ACCENT_HEX);
end;

procedure TUniRepKinerjaDokter.UniFrameDestroy(Sender: TObject);
begin
  FreeAndNil(FDoctorNames);
  FreeAndNil(FTindakanKd);
  FreeAndNil(FPeriodPresets);
end;

procedure TUniRepKinerjaDokter.UniFrameReady(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      LoadPeriodPresets;
      LoadFilterLists;
      ApplyPeriodPreset;
      LoadAll;
    except
      on E: Exception do
        ShowMessage('Gagal memuat Laporan Kinerja Dokter: ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepKinerjaDokter.SetActionButtonsEnabled(AEnabled: Boolean);
begin
  btnTampilkan.Enabled := AEnabled;
  btnReset.Enabled := AEnabled;
  btnCsv.Enabled := AEnabled;
  btnPdf.Enabled := AEnabled;
  btnExcel.Enabled := AEnabled;
  btnPrev.Enabled := AEnabled and (FDetailOffset > 0);
  btnNext.Enabled := AEnabled and (FDetailOffset + 500 < FDetailTotal);
end;

procedure TUniRepKinerjaDokter.LoadPeriodPresets;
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

procedure TUniRepKinerjaDokter.ApplyPeriodPreset;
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

procedure TUniRepKinerjaDokter.SelectedPeriod(out AFrom, ATo: TDateTime);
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

function TUniRepKinerjaDokter.SelectedDivisi: string;
begin
  case cbDivisi.ItemIndex of
    1: Result := 'PK';
    2: Result := 'MK';
  else
    Result := '';
  end;
end;

function TUniRepKinerjaDokter.SelectedDokter: string;
begin
  Result := Trim(cbDokter.Text);
  if (cbDokter.ItemIndex <= 0) or (FDoctorNames.IndexOf(Result) < 0) then
    Result := '';
end;

function TUniRepKinerjaDokter.SelectedTindakanKd: string;
begin
  Result := '';
  if (cbTindakan.ItemIndex > 0) and (cbTindakan.ItemIndex <= FTindakanKd.Count) then
    Result := FTindakanKd[cbTindakan.ItemIndex - 1];
end;

procedure TUniRepKinerjaDokter.LoadFilterLists;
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
    'SELECT nm_pelaksana FROM lis.fn_kinerja_doctor_options(365) ORDER BY total DESC';
  QOptions.Open;
  while not QOptions.Eof do
  begin
    FDoctorNames.Add(QOptions.Fields[0].AsString);
    cbDokter.Items.Add(QOptions.Fields[0].AsString);
    QOptions.Next;
  end;
  cbDokter.ItemIndex := 0;

  FTindakanKd.Clear;
  cbTindakan.Items.Clear;
  cbTindakan.Items.Add('Semua tindakan');
  QOptions.Close;
  QOptions.SQL.Text :=
    'SELECT kd_tindakan, nm_tindakan FROM lis.fn_kinerja_test_options(365) ' +
    'ORDER BY total DESC LIMIT 500';
  QOptions.Open;
  while not QOptions.Eof do
  begin
    FTindakanKd.Add(QOptions.Fields[0].AsString);
    cbTindakan.Items.Add(Copy(QOptions.Fields[1].AsString, 1, 60));
    QOptions.Next;
  end;
  cbTindakan.ItemIndex := 0;
end;

procedure TUniRepKinerjaDokter.LoadAll;
begin
  // Tab lain dimuat saat dibuka (pcMainChange / btnCsvClick) agar frame cepat tampil.
  LoadKpi;
  LoadCharts;
  FDetailOffset := 0;
  FDetailTotal := 0;
  FDetailLoaded := False;
  FOpsLoaded := False;
  UpdateDetailBar;
end;

procedure TUniRepKinerjaDokter.LoadKpi;
var
  AFrom, ATo: TDateTime;
begin
  SelectedPeriod(AFrom, ATo);
  QKpi.Close;
  QKpi.SQL.Text :=
    'SELECT * FROM lis.fn_kinerja_kpi(' + SqlDate(AFrom) + ', ' + SqlDate(ATo) +
    ', ' + SqlStr(SelectedDivisi) + ', ' + SqlStr(SelectedDokter) + ', 60)';
  QKpi.Open;
  RenderKpi;
end;

procedure TUniRepKinerjaDokter.RenderKpi;
var
  Total, TotalPk, TotalMk, Doctors, PrevTotal: Int64;
  MedianTat, P90, OnTimePct, CoveragePct: Double;
  DeltaHtml, PeriodLbl, PeriodHint: string;
begin
  if (not QKpi.Active) or QKpi.IsEmpty then
  begin
    htmlKpi.HTML.Text :=
      '<div style="margin:10px 14px;padding:16px 20px;background:#FFFFFF;border:1px solid ' +
      OL_CARD_BORDER_HEX + ';border-radius:6px;color:#5A6B7B;font-family:Roboto,Segoe UI,Arial,sans-serif;">' +
      'Belum ada data validasi untuk filter ini. Coba perluas periode atau ubah filter divisi/dokter.</div>';
    Exit;
  end;

  Total := QKpi.FieldByName('total').AsLargeInt;
  TotalPk := QKpi.FieldByName('total_pk').AsLargeInt;
  TotalMk := QKpi.FieldByName('total_mk').AsLargeInt;
  Doctors := QKpi.FieldByName('doctors').AsLargeInt;
  MedianTat := QKpi.FieldByName('median_tat').AsFloat;
  P90 := QKpi.FieldByName('p90_tat').AsFloat;
  OnTimePct := QKpi.FieldByName('on_time_pct').AsFloat;
  CoveragePct := QKpi.FieldByName('tat_coverage_pct').AsFloat;
  PrevTotal := QKpi.FieldByName('prev_total').AsLargeInt;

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

  PeriodLbl := FormatDateTime('dd/mm/yyyy', FFromDate) + ' - ' + FormatDateTime('dd/mm/yyyy', FToDate);
  PeriodHint := HtmlEsc(PeriodLbl);
  if Total = 0 then
    PeriodHint := PeriodHint + ' - belum ada validasi';

  htmlKpi.HTML.Text :=
    '<div style="display:flex;gap:10px;padding:10px 14px;background:' + OL_PAGE_BG_HEX +
    ';border-bottom:1px solid ' + OL_CARD_BORDER_HEX + ';font-family:Roboto,Segoe UI,Arial,sans-serif;">' +

    '<div style="flex:1.15;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:9px 12px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Total Validasi</div>' +
    '<div style="font-size:25px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:1px;font-variant-numeric:tabular-nums;">' +
    FmtInt(Total) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:2px;">PK: <b>' + FmtInt(TotalPk) +
    '</b> | MK: <b>' + FmtInt(TotalMk) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">' + DeltaHtml + '</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:9px 12px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Dokter Aktif</div>' +
    '<div style="font-size:25px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:1px;font-variant-numeric:tabular-nums;">' +
    FmtInt(Doctors) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:2px;">Memvalidasi hasil pada periode ini</div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">' + PeriodHint + '</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:9px 12px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Median TAT</div>' +
    '<div style="font-size:25px;font-weight:700;color:' + OL_DARK_INK_HEX + ';margin-top:1px;font-variant-numeric:tabular-nums;">' +
    FmtTat(MedianTat) + '</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:2px;">P90: <b>' + FmtTat(P90) + '</b></div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Cakupan TAT: ' + FmtNum(CoveragePct) + '% baris</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-top:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:9px 12px;box-shadow:0 1px 3px rgba(26,36,51,0.06);">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Tepat Waktu &le; 1 Jam</div>' +
    '<div style="font-size:25px;font-weight:700;color:' + OL_PRIMARY_HEX + ';margin-top:1px;font-variant-numeric:tabular-nums;">' +
    FmtNum(OnTimePct) + '%</div>' +
    '<div style="font-size:10.5px;color:#5A6B7B;margin-top:2px;">Dari validasi yang memiliki TAT</div>' +
    '<div style="font-size:10px;color:#64748B;margin-top:1px;">Target internal: &ge; 80%</div>' +
    '</div>' +

    '</div>';
end;

procedure TUniRepKinerjaDokter.LoadCharts;
var
  AFrom, ATo: TDateTime;
  Lbl: string;
  I: Integer;
begin
  SelectedPeriod(AFrom, ATo);

  seriTrend.Clear;
  QDaily.Close;
  QDaily.SQL.Text := 'SELECT * FROM lis.fn_kinerja_daily(' + SqlDate(AFrom) +
    ', ' + SqlDate(ATo) + ', ' + SqlStr(SelectedDivisi) + ', ' +
    SqlStr(SelectedDokter) + ') ORDER BY kerja_tgl';
  QDaily.Open;
  I := 0;
  while not QDaily.Eof do
  begin
    if (I mod 7) = 0 then
      Lbl := FormatDateTime('dd/mm', QDaily.FieldByName('kerja_tgl').AsDateTime)
    else
      Lbl := '';
    seriTrend.Add(QDaily.FieldByName('total').AsLargeInt, Lbl);
    Inc(I);
    QDaily.Next;
  end;
  chtTrend.Title.Text.Clear;
  chtTrend.Title.Text.Add('Tren validasi harian');

  seriTat.Clear;
  QBucket.Close;
  QBucket.SQL.Text := 'SELECT * FROM lis.fn_kinerja_tat_buckets(' + SqlDate(AFrom) +
    ', ' + SqlDate(ATo) + ', ' + SqlStr(SelectedDivisi) + ', ' +
    SqlStr(SelectedDokter) + ') ORDER BY urutan';
  QBucket.Open;
  while not QBucket.Eof do
  begin
    seriTat.Add(QBucket.FieldByName('total').AsLargeInt, QBucket.FieldByName('bucket').AsString);
    QBucket.Next;
  end;
  chtTat.Title.Text.Clear;
  chtTat.Title.Text.Add('Distribusi TAT');

  seriDoctor.Clear;
  QDoctor.Close;
  QDoctor.SQL.Text :=
    'SELECT nm_pelaksana, divisi, total, total_pk, total_mk, active_days, ' +
    'per_day, median_tat, p90_tat, on_time_pct, top_tindakan::varchar(240) AS top_tindakan ' +
    'FROM lis.fn_kinerja_by_doctor(' + SqlDate(AFrom) + ', ' + SqlDate(ATo) +
    ', ' + SqlStr(SelectedDivisi) + ', ' + SqlStr(SelectedDokter) + ', 60)';
  QDoctor.Open;
  FDocsLoaded := True;   // dataset yang sama dipakai grid tab Per Dokter
  I := 0;
  while (not QDoctor.Eof) and (I < 10) do
  begin
    seriDoctor.Add(QDoctor.FieldByName('total').AsLargeInt,
      Copy(QDoctor.FieldByName('nm_pelaksana').AsString, 1, 28));
    Inc(I);
    QDoctor.Next;
  end;
  QDoctor.First;
  chtDoctor.Title.Text.Clear;
  chtDoctor.Title.Text.Add('Beban validasi per dokter (top 10)');
end;

procedure TUniRepKinerjaDokter.LoadDoctorTab;
var
  AFrom, ATo: TDateTime;
begin
  SelectedPeriod(AFrom, ATo);
  QDoctor.Close;
  QDoctor.SQL.Text :=
    'SELECT nm_pelaksana, divisi, total, total_pk, total_mk, active_days, ' +
    'per_day, median_tat, p90_tat, on_time_pct, top_tindakan::varchar(240) AS top_tindakan ' +
    'FROM lis.fn_kinerja_by_doctor(' + SqlDate(AFrom) + ', ' + SqlDate(ATo) +
    ', ' + SqlStr(SelectedDivisi) + ', ' + SqlStr(SelectedDokter) + ', 60)';
  QDoctor.Open;
  FDocsLoaded := True;
end;

procedure TUniRepKinerjaDokter.LoadDetailTab(AOffset: Integer);
var
  AFrom, ATo: TDateTime;
begin
  SelectedPeriod(AFrom, ATo);
  FDetailOffset := AOffset;
  QDetail.Close;
  QDetail.SQL.Text :=
    'SELECT total_count, no_pendaftaran_lab, nama_pasien, ruangan, cara_bayar, ' +
    'kd_tindakan, nm_tindakan::varchar(120) AS nm_tindakan, divisi, ' +
    'to_char(tgl_daftar, ''DD/MM/YYYY HH24:MI'')::varchar(16) AS tgl_daftar, ' +
    'to_char(tgl_tindakan, ''DD/MM/YYYY HH24:MI'')::varchar(16) AS tgl_tindakan, ' +
    'to_char(tgl_hasil, ''DD/MM/YYYY HH24:MI'')::varchar(16) AS tgl_hasil, ' +
    'tat_menit, nm_pelaksana, userid ' +
    'FROM lis.fn_kinerja_detail(' + SqlDate(AFrom) + ', ' + SqlDate(ATo) +
    ', ' + SqlStr(SelectedDivisi) + ', ' + SqlStr(SelectedDokter) + ', ' +
    SqlStr(SelectedTindakanKd) + ', 500, ' + IntToStr(AOffset) + ')';
  QDetail.Open;
  if not QDetail.IsEmpty then
    FDetailTotal := QDetail.FieldByName('total_count').AsLargeInt
  else
    FDetailTotal := AOffset;
  FDetailLoaded := True;
  UpdateDetailBar;
end;

procedure TUniRepKinerjaDokter.UpdateDetailBar;
var
  PageNo, PageCnt: Integer;
begin
  if not FDetailLoaded then
  begin
    lblDetailPage.Caption := 'Detail dimuat saat tab dibuka';
    btnPrev.Enabled := False;
    btnNext.Enabled := False;
    Exit;
  end;
  PageCnt := (FDetailTotal + 499) div 500;
  if PageCnt < 1 then
    PageCnt := 1;
  PageNo := (FDetailOffset div 500) + 1;
  lblDetailPage.Caption := Format('Halaman %d dari %d  |  %s baris',
    [PageNo, PageCnt, FmtInt(FDetailTotal)]);
  btnPrev.Enabled := (not FIsBusy) and (FDetailOffset > 0);
  btnNext.Enabled := (not FIsBusy) and (FDetailOffset + 500 < FDetailTotal);
end;

procedure TUniRepKinerjaDokter.ShowOpsPlaceholder;
begin
  htmlOps.HTML.Text :=
    '<div style="padding:12px 14px;color:#5A6B7B;font-family:Roboto,Segoe UI,Arial,sans-serif;">' +
    'Membaca status sinkronisasi...</div>';
end;

procedure TUniRepKinerjaDokter.LoadOpsTab;
var
  Backlog, Unmatched: Int64;
  UnmatchedPct: Double;
  LastVal, Oldest: TDateTime;
  LastValHtml, OldestHtml: string;
begin
  ShowOpsPlaceholder;

  QSync.Close;
  QSync.SQL.Text :=
    'SELECT stream_name, watermark_ts, watermark_id, rows_synced_total, ' +
    'last_batch_rows, last_skipped_simrs, last_error::varchar(200) AS last_error, updated_at ' +
    'FROM lis.fn_kinerja_sync_state()';
  QSync.Open;

  QOps.Close;
  QOps.SQL.Text := 'SELECT * FROM lis.fn_kinerja_ops(4)';
  QOps.Open;

  Backlog := QOps.FieldByName('backlog_orders').AsLargeInt;
  Unmatched := QOps.FieldByName('unmatched_master_30d').AsLargeInt;
  UnmatchedPct := QOps.FieldByName('unmatched_pct').AsFloat;
  LastVal := 0;
  Oldest := 0;
  if not QOps.FieldByName('last_validation_at').IsNull then
    LastVal := QOps.FieldByName('last_validation_at').AsDateTime;
  if not QOps.FieldByName('backlog_oldest').IsNull then
    Oldest := QOps.FieldByName('backlog_oldest').AsDateTime;

  if LastVal > 0 then
    LastValHtml := FormatDateTime('dd/mm/yyyy hh:nn', LastVal)
  else
    LastValHtml := '-';
  if Oldest > 0 then
    OldestHtml := 'Tertua: ' + FormatDateTime('dd/mm hh:nn', Oldest)
  else
    OldestHtml := 'Tidak ada tunggakan';

  htmlOps.HTML.Text :=
    '<div style="display:flex;gap:10px;padding:10px 14px;background:' + OL_PAGE_BG_HEX +
    ';font-family:Roboto,Segoe UI,Arial,sans-serif;">' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-left:3px solid ' + OL_ACCENT_HEX + ';border-radius:6px;padding:8px 12px;">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Order &gt; 4 jam belum divalidasi</div>' +
    '<div style="font-size:20px;font-weight:700;color:' + OL_ACCENT_HEX + ';font-variant-numeric:tabular-nums;">' +
    FmtInt(Backlog) + '</div>' +
    '<div style="font-size:10px;color:#64748B;">' + HtmlEsc(OldestHtml) + ' (7 hari terakhir)</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-left:3px solid ' + OL_PRIMARY_HEX + ';border-radius:6px;padding:8px 12px;">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Kode tindakan tanpa master test (30 hari)</div>' +
    '<div style="font-size:20px;font-weight:700;color:' + OL_DARK_INK_HEX + ';font-variant-numeric:tabular-nums;">' +
    FmtInt(Unmatched) + ' <span style="font-size:12px;">(' + FmtNum(UnmatchedPct) + '%)</span></div>' +
    '<div style="font-size:10px;color:#64748B;">Diklasifikasikan PK secara default; lengkapi master test</div>' +
    '</div>' +

    '<div style="flex:1;background:#FFFFFF;border:1px solid ' + OL_CARD_BORDER_HEX +
    ';border-left:3px solid ' + OL_PRIMARY_DARK_HEX + ';border-radius:6px;padding:8px 12px;">' +
    '<div style="font-size:10.5px;color:#5A6B7B;text-transform:uppercase;letter-spacing:0.3px;">Validasi terakhir tersinkron</div>' +
    '<div style="font-size:20px;font-weight:700;color:' + OL_DARK_INK_HEX + ';font-variant-numeric:tabular-nums;">' +
    HtmlEsc(LastValHtml) + '</div>' +
    '<div style="font-size:10px;color:#64748B;">Sumber: lis.tlyn_hsl_lab (PK + MK)</div>' +
    '</div>' +

    '</div>';

  if QSync.IsEmpty then
    htmlOps.HTML.Text := htmlOps.HTML.Text +
      '<div style="margin:0 14px 10px;padding:10px 12px;background:#FFFFFF;border:1px dashed ' +
      OL_CARD_BORDER_HEX + ';border-radius:6px;color:#5A6B7B;font-size:11.5px;' +
      'font-family:Roboto,Segoe UI,Arial,sans-serif;">Belum ada status sinkronisasi PK/MK ' +
      'di server ini. Grid di bawah akan terisi setelah proses sinkronisasi berjalan.</div>';

  FOpsLoaded := True;
end;

procedure TUniRepKinerjaDokter.btnTampilkanClick(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      LoadAll;
      UniSession.AddJS('Ext.toast({html: "' +
        JsToastEsc(Format('Kinerja dokter dimuat (%s validasi).', [FmtInt(QKpi.FieldByName('total').AsLargeInt)])) +
        '", header: false, autoCloseDelay: 3000});');
    except
      on E: Exception do
        ShowMessage('Gagal memuat data kinerja: ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepKinerjaDokter.btnResetClick(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  cbPeriode.ItemIndex := 0;
  ApplyPeriodPreset;
  cbDivisi.ItemIndex := 0;
  if cbDokter.Items.Count > 0 then
    cbDokter.ItemIndex := 0;
  if cbTindakan.Items.Count > 0 then
    cbTindakan.ItemIndex := 0;
  btnTampilkanClick(Sender);
end;

procedure TUniRepKinerjaDokter.btnPrevClick(Sender: TObject);
begin
  if (FIsBusy) or (FDetailOffset <= 0) then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      LoadDetailTab(FDetailOffset - 500);
    except
      on E: Exception do
        ShowMessage('Gagal memuat detail: ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepKinerjaDokter.btnNextClick(Sender: TObject);
begin
  if (FIsBusy) or (FDetailOffset + 500 >= FDetailTotal) then
    Exit;
  FIsBusy := True;
  SetActionButtonsEnabled(False);
  try
    try
      LoadDetailTab(FDetailOffset + 500);
    except
      on E: Exception do
        ShowMessage('Gagal memuat detail: ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepKinerjaDokter.btnCsvClick(Sender: TObject);
var
  Q: TFDQuery;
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
    if pcMain.ActivePage = tsPerDokter then
    begin
      if not FDocsLoaded then
        LoadDoctorTab;
      Q := QDoctor;
      BaseName := 'Kinerja_Dokter_Rekap';
    end
    else if pcMain.ActivePage = tsOperasional then
    begin
      if not FOpsLoaded then
        LoadOpsTab;
      Q := QSync;
      BaseName := 'Kinerja_Dokter_Sync';
    end
    else
    begin
      if not FDetailLoaded then
        LoadDetailTab(0);
      Q := QDetail;
      BaseName := 'Kinerja_Dokter_Detail';
    end;

    if (not Q.Active) or Q.IsEmpty then
    begin
      ShowMessage('Tidak ada data untuk diexport.');
      Exit;
    end;

    SL := TStringList.Create;
    try
      Line := '';
      for I := 0 to Q.FieldCount - 1 do
      begin
        if I > 0 then
          Line := Line + ',';
        Line := Line + CsvEsc(Q.Fields[I].FieldName);
      end;
      SL.Add(Line);

      Q.DisableControls;
      try
        Q.First;
        while not Q.Eof do
        begin
          Line := '';
          for I := 0 to Q.FieldCount - 1 do
          begin
            if I > 0 then
              Line := Line + ',';
            Line := Line + CsvEsc(Q.Fields[I].AsString);
          end;
          SL.Add(Line);
          Q.Next;
        end;
      finally
        Q.EnableControls;
      end;

      LocalPath := UniServerModule.NewCacheFileUrl(False, 'csv', '', 'kinerja_dokter',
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

      UniSession.SendFile(LocalPath,
        BaseName + '_' + FormatDateTime('yyyymmdd', FFromDate) + '_' +
        FormatDateTime('yyyymmdd', FToDate) + '.csv');
      UniSession.AddJS('Ext.toast({html: "' +
        JsToastEsc('File CSV berhasil dibuat.') + '", header: false, autoCloseDelay: 3000});');
    finally
      SL.Free;
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepKinerjaDokter.btnPdfClick(Sender: TObject);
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
      if (PdfUrl <> '') then
      begin
        urlPdf.URL := PdfUrl;
        pcMain.ActivePage := tsPdf;
        UniSession.AddJS('Ext.toast({html: "' + JsToastEsc('Preview PDF JasperReports berhasil dimuat.') + '", header: false, autoCloseDelay: 3000});');
      end
      else
        ShowMessage('JasperReports tidak mengembalikan preview PDF. Pastikan template laporan_kinerja_dokter sudah terpasang di JasperReports Server.');
    except
      on E: Exception do
        ShowMessage('Gagal memanggil JasperReports (PDF): ' + sLineBreak + E.Message);
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

procedure TUniRepKinerjaDokter.btnExcelClick(Sender: TObject);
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
          'Kinerja_Dokter_' + FormatDateTime('yyyymmdd', FFromDate) + '_' +
          FormatDateTime('yyyymmdd', FToDate) + '.xlsx');
        UniSession.AddJS('Ext.toast({html: "' + JsToastEsc('File Excel JasperReports siap diunduh.') + '", header: false, autoCloseDelay: 3000});');
      end
      else
        ShowMessage('JasperReports tidak mengembalikan file Excel. Pastikan template laporan_kinerja_dokter sudah terpasang di JasperReports Server.');
    except
      on E: Exception do
        ShowMessage('Gagal memanggil JasperReports (Excel): ' + sLineBreak + E.Message +
          sLineBreak + 'Tips: Anda tetap bisa memakai tombol "Export CSV".');
    end;
  finally
    SetActionButtonsEnabled(True);
    FIsBusy := False;
    UpdateDetailBar;
  end;
end;

function TUniRepKinerjaDokter.JasperPayload(const AFileType: string): string;
var
  AFrom, ATo: TDateTime;
begin
  SelectedPeriod(AFrom, ATo);
  Result := '{"reportExecReqParams": {"fileType": "' + AFileType +
    '","reportName": "laporan_kinerja_dokter"' +
    ',"param1": "' + FormatDateTime('yyyy-mm-dd', AFrom) + '"' +
    ',"param2": "' + FormatDateTime('yyyy-mm-dd', ATo) + '"' +
    ',"param3": "' + SelectedDivisi + '"' +
    ',"param4": "' + JsToastEsc(SelectedDokter) + '"' +
    ',"param5": "60"' +
    ',"param6": ""}}';
end;

procedure TUniRepKinerjaDokter.cbPeriodeChange(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  ApplyPeriodPreset;
end;

procedure TUniRepKinerjaDokter.pcMainChange(Sender: TObject);
begin
  if FIsBusy then
    Exit;
  if pcMain.ActivePage = tsPerDokter then
  begin
    if not FDocsLoaded then
      LoadDoctorTab;
  end
  else if pcMain.ActivePage = tsDetail then
  begin
    if not FDetailLoaded then
      LoadDetailTab(FDetailOffset);
  end
  else if pcMain.ActivePage = tsOperasional then
  begin
    if not FOpsLoaded then
      LoadOpsTab;
  end;
end;

initialization
  RegisterClass(TUniRepKinerjaDokter);

end.