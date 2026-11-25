unit UnitLapPenjualan;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniButton, uniMultiItem, uniComboBox,
  uniDateTimePicker, uniGUIBaseClasses, uniLabel, IdHTTP, IdCookieManager,
  System.JSON, System.NetEncoding,
  uniMemo, IPPeerClient, REST.Client, Data.Bind.Components,
  Data.Bind.ObjectScope, IdBaseComponent, IdComponent, IdTCPConnection, idUri,
  IdTCPClient, REST.Authenticator.Basic, uniPanel, uniHTMLFrame;

type
  TfrmLapPenjualan = class(TUniForm)
    UniLabel1: TUniLabel;
    dtStart: TUniDateTimePicker;
    UniLabel2: TUniLabel;
    dtEnd: TUniDateTimePicker;
    UniLabel3: TUniLabel;
    cbTipeLap: TUniComboBox;
    expXLSX: TUniButton;
    UniButton2: TUniButton;
    UniButton3: TUniButton;
    RESTClient1: TRESTClient;
    RESTRequest1: TRESTRequest;
    RESTResponse1: TRESTResponse;
    HTTPBasicAuthenticator1: THTTPBasicAuthenticator;
    HTTPx: TIdHTTP;
    IdCookieManager1: TIdCookieManager;
    procedure UniButton3Click(Sender: TObject);
    procedure UniButton2Click(Sender: TObject);
    procedure expXLSXClick(Sender: TObject);
    procedure UniFormBeforeShow(Sender: TObject);
  private
    { Private declarations }
  public
    { Public declarations }
  end;

function frmLapPenjualan: TfrmLapPenjualan;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitReportDisplay, ServerModule, UnitJasper;

function getReportName(): string;
begin
  if frmLapPenjualan.cbTipeLap.Text = 'Kelompok Test' then
    Result := 'laporan_penjualan_kelompok_test'
  else if frmLapPenjualan.cbTipeLap.Text = 'Test' then
    Result := 'laporan_penjualan_test'
  else if frmLapPenjualan.cbTipeLap.Text = 'Marketing' then
    Result := 'laporan_penjualan_marketing'
  else if frmLapPenjualan.cbTipeLap.Text = 'Tipe Pasien' then
    Result := 'laporan_penjualan_tipe_pasien'
  else if frmLapPenjualan.cbTipeLap.Text = 'Gender' then
    Result := 'laporan_penjualan_gender'
  else if frmLapPenjualan.cbTipeLap.Text = 'Kelompok Umur' then
    Result := 'laporan_penjualan_kelompok_umur'
  else if frmLapPenjualan.cbTipeLap.Text = 'Wilayah Pasien' then
    Result := 'laporan_penjualan_wilayah_pasien'
  else if frmLapPenjualan.cbTipeLap.Text = 'Tipe Pasien 2' then
    Result := 'laporan_penjualan_tipe_pasien_2'
  else if frmLapPenjualan.cbTipeLap.Text = 'Dokter Spesialis' then
    Result := 'laporan_penjualan_dokter_spesialis'
  else
    Result := '???';

end;

procedure reportExecutionRequest(file_type: String; report_name: string;
  start_date: string; end_date: string);
var
  ResUrlOrPath, ErrMsg: string;
begin
  ErrMsg := '';
  try
    ResUrlOrPath := UnitJasper.reportExecutionRequest(file_type, report_name,
      start_date, end_date, '', '', '');
    if file_type = 'pdf' then
    begin
      frmReportDisplay.UniURLFrame1.URL := ResUrlOrPath;
      frmReportDisplay.ShowModal();
    end
    else
    begin
      UniSession.SendFile(ResUrlOrPath);
    end;
  except
    on E: Exception do
    begin
      ErrMsg := E.Message;
    end;
  end;
  if ErrMsg <> '' then
    frmLapPenjualan.ShowMessageN(ErrMsg);
end;

function frmLapPenjualan: TfrmLapPenjualan;
begin
  Result := TfrmLapPenjualan(UniMainModule.GetFormInstance(TfrmLapPenjualan));
end;

procedure TfrmLapPenjualan.expXLSXClick(Sender: TObject);
var
  nama_laporan, start_date, end_date: string;
begin
  nama_laporan := getReportName();

  if nama_laporan <> '???' then
  begin
    ShowMask('Loading');
    UniSession.Synchronize();

    start_date := FormatDateTime('YYYY-MM-dd', dtStart.DateTime);
    end_date := FormatDateTime('YYYY-MM-dd', dtEnd.DateTime);

    reportExecutionRequest('xlsx', nama_laporan, start_date, end_date);

    HideMask;
  end;
end;

procedure TfrmLapPenjualan.UniButton2Click(Sender: TObject);
var
  nama_laporan, start_date, end_date: string;
begin
  nama_laporan := getReportName();

  if nama_laporan <> '???' then
  begin
    ShowMask('Loading');
    UniSession.Synchronize();

    start_date := FormatDateTime('YYYY-MM-dd', dtStart.DateTime);
    end_date := FormatDateTime('YYYY-MM-dd', dtEnd.DateTime);

    reportExecutionRequest('pdf', nama_laporan, start_date, end_date);

    HideMask;
  end;
end;

procedure TfrmLapPenjualan.UniButton3Click(Sender: TObject);
begin
  Close;
end;

procedure TfrmLapPenjualan.UniFormBeforeShow(Sender: TObject);
begin
dtStart.DateTime := Now;
dtEnd.DateTime := Now;
end;

end.
