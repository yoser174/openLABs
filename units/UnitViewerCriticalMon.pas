unit UnitViewerCriticalMon;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIFrame, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf,
  FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt, Vcl.Menus, uniMainMenu,
  uniImageList, uniGUIBaseClasses, uniTimer, Data.DB, FireDAC.Comp.DataSet,
  FireDAC.Comp.Client, uniBasicGrid, uniDBGrid, uniButton, uniBitBtn, uniPanel,
  uniHTMLFrame, uniLabel, StrUtils, uniStrUtils, uniPageControl, uniSpeedButton,
  uniDateTimePicker, uniURLFrame, DateUtils;

type
  TUniViewerCriticalMon = class(TUniFrame)
    UniContainerPanel1: TUniContainerPanel;
    lblInfo: TUniLabel;
    UniHTMLFrame1: TUniHTMLFrame;
    UniContainerPanel2: TUniContainerPanel;
    DSHasil: TDataSource;
    tmHasilAlarm: TUniTimer;
    tmLabel: TUniTimer;
    UniNativeImageList1: TUniNativeImageList;
    QParameters: TFDQuery;
    UniPageControl1: TUniPageControl;
    tsAlarm: TUniTabSheet;
    tsValidated: TUniTabSheet;
    tsReported: TUniTabSheet;
    UniContainerPanel3: TUniContainerPanel;
    UniContainerPanel4: TUniContainerPanel;
    UniContainerPanel5: TUniContainerPanel;
    DSValid: TDataSource;
    QValid: TFDQuery;
    UniDBGrid2: TUniDBGrid;
    UniDBGrid1: TUniDBGrid;
    QHasil: TFDQuery;
    btnRefreshValid: TUniButton;
    btnLaporkan: TUniBitBtn;
    UniContainerPanel6: TUniContainerPanel;
    UniLabel1: TUniLabel;
    dtStart: TUniDateTimePicker;
    UniLabel2: TUniLabel;
    dtEnd: TUniDateTimePicker;
    UniContainerPanel7: TUniContainerPanel;
    UniSpeedButton1: TUniSpeedButton;
    UniURLFrame1: TUniURLFrame;
    btnDownload: TUniSpeedButton;
    UniButton1: TUniButton;
    cmdHapus: TFDCommand;
    QTipeAlaram: TFDQuery;
    procedure tmLabelTimer(Sender: TObject);
    procedure tmHasilAlarmTimer(Sender: TObject);
    procedure UniFrameReady(Sender: TObject);
    procedure UniDBGrid1MultiColumnSort(Columns: TUniDBGridColumnArr;
      Directions: TUniSortDirections);
    procedure btnLaporkanClick(Sender: TObject);
    procedure Ruangan1Click(Sender: TObject);
    procedure UniDBGrid2ColumnSort(Column: TUniDBGridColumn;
      Direction: Boolean);
    procedure UniFrameCreate(Sender: TObject);
    procedure UniDBGrid1ColumnSort(Column: TUniDBGridColumn;
      Direction: Boolean);
    procedure btnRefreshValidClick(Sender: TObject);
    procedure UniSpeedButton1Click(Sender: TObject);
    procedure btnDownloadClick(Sender: TObject);
    procedure UniButton1Click(Sender: TObject);
    procedure UniDBGrid1DrawColumnCell(Sender: TObject; ACol, ARow: Integer;
      Column: TUniDBGridColumn; Attribs: TUniCellAttribs);
    procedure UniDBGrid2DrawColumnCell(Sender: TObject; ACol, ARow: Integer;
      Column: TUniDBGridColumn; Attribs: TUniCellAttribs);
    procedure UniFrameDestroy(Sender: TObject);
    procedure UniPageControl1Change(Sender: TObject);
  private
    { Private declarations }
    FRefreshingAlarm: Boolean;
    FValidLoaded: Boolean;
    procedure UpdateAlarmStatusLabel;
  public
    { Public declarations }
  end;

implementation

{$R *.dfm}

uses MainModule, UnitAksesLogin, UnitSettingAsal, UnitLapor,
  uniGUIApplication, UnitReportJasper,
  UnitReportDisplay;

procedure TUniViewerCriticalMon.btnDownloadClick(Sender: TObject);
var
  start_date, end_date: string;
begin
  ShowMask('Loading');
  UniSession.Synchronize();
  start_date := FormatDateTime('YYYY-MM-dd', dtStart.DateTime);
  end_date := FormatDateTime('YYYY-MM-dd', dtEnd.DateTime);
  UniSession.SendFile(reportExecReqParams('xls', 'laporan_kritis', start_date,
    end_date, ''));
  HideMask;
end;

procedure TUniViewerCriticalMon.btnLaporkanClick(Sender: TObject);
begin
  if QValid.Active and (not QValid.IsEmpty) then
  begin
    frmLapor.fullname := UniMainModule.UserName;
    frmLapor.id_user := UniMainModule.UserId;
    frmLapor.nomor_lab := QValid.FieldByName('nomor').AsString;
    frmLapor.ShowModal;
  end;
end;

procedure TUniViewerCriticalMon.Ruangan1Click(Sender: TObject);
begin
  frmAsal.ShowModal();
end;

procedure TUniViewerCriticalMon.UpdateAlarmStatusLabel;
begin
  if QHasil.Active and (QHasil.RecordCount > 0) then
  begin
    if lblInfo.Font.Color = clRed then
      lblInfo.Font.Color := clBlue
    else
      lblInfo.Font.Color := clRed;
    lblInfo.Caption := 'KRITIS [ ' + IntToStr(QHasil.RecordCount) + ' ]';
  end
  else
  begin
    lblInfo.Font.Color := clGreen;
    lblInfo.Caption := 'Monitoring...';
  end;
end;

procedure TUniViewerCriticalMon.tmHasilAlarmTimer(Sender: TObject);
var
  HasCito: Boolean;
  HasRutin: Boolean;
  LabStr: string;
begin
  if FRefreshingAlarm then
    Exit;
  FRefreshingAlarm := True;
  try
    if QHasil.Active then
      QHasil.Active := False;
    QHasil.ParamByName('user').Value := UniMainModule.UserName;
    QHasil.Active := True;

    HasCito := False;
    HasRutin := False;
    if QHasil.RecordCount > 0 then
    begin
      QHasil.DisableControls;
      try
        QHasil.First;
        while not QHasil.Eof do
        begin
          LabStr := QHasil.FieldByName('lab').AsString;
          if SameText(LabStr, 'CITO') then
            HasCito := True
          else
            HasRutin := True;
          if HasCito and HasRutin then
            Break;
          QHasil.Next;
        end;
        QHasil.First;
      finally
        QHasil.EnableControls;
      end;
    end;

    if HasRutin then
      UniSession.AddJS
        ('var x_rutin = document.getElementById("myAudio"); if (x_rutin) { var p = x_rutin.play(); if (p && p.catch) p.catch(function(){}); }')
    else
      UniSession.AddJS
        ('var x_rutin = document.getElementById("myAudio"); if (x_rutin) { x_rutin.pause(); }');

    if HasCito then
      UniSession.AddJS
        ('var x_cito = document.getElementById("myAudio_cito"); if (x_cito) { var p = x_cito.play(); if (p && p.catch) p.catch(function(){}); }')
    else
      UniSession.AddJS
        ('var x_cito = document.getElementById("myAudio_cito"); if (x_cito) { x_cito.pause(); }');

    UpdateAlarmStatusLabel;
  finally
    FRefreshingAlarm := False;
  end;
end;

procedure TUniViewerCriticalMon.tmLabelTimer(Sender: TObject);
begin
  tmLabel.Enabled := False;
  UpdateAlarmStatusLabel;
end;

procedure TUniViewerCriticalMon.btnRefreshValidClick(Sender: TObject);
begin
  QValid.Close;
  QValid.Open;
  FValidLoaded := True;
end;

procedure TUniViewerCriticalMon.UniPageControl1Change(Sender: TObject);
begin
  if (UniPageControl1.ActivePage = tsValidated) and (not FValidLoaded) then
    btnRefreshValidClick(Self);
end;

procedure TUniViewerCriticalMon.UniButton1Click(Sender: TObject);
begin
  if (not QHasil.Active) or QHasil.IsEmpty then
    Exit;

  if cmdHapus.Active then
    cmdHapus.Active := False;
  cmdHapus.ParamByName('nomor').Value := QHasil.FieldByName('nomor').AsString;
  cmdHapus.Execute();

  tmHasilAlarmTimer(Self);
end;

procedure TUniViewerCriticalMon.UniDBGrid1ColumnSort(Column: TUniDBGridColumn;
  Direction: Boolean);
begin
  if QHasil.Active and SameText(Column.FieldName, 'nomor') then
    QHasil.IndexName := 'NomorIndex';
end;

procedure TUniViewerCriticalMon.UniDBGrid1DrawColumnCell(Sender: TObject;
  ACol, ARow: Integer; Column: TUniDBGridColumn; Attribs: TUniCellAttribs);
begin
  if SameText(Column.FieldName, 'hasil') then
  begin
    Attribs.Color := $002626DC;
    Attribs.Font.Color := clWhite;
    Attribs.Font.Style := [fsBold];
  end;
end;

procedure TUniViewerCriticalMon.UniDBGrid1MultiColumnSort
  (Columns: TUniDBGridColumnArr; Directions: TUniSortDirections);
var
  OrderStr: string;
  I: Integer;
begin
  // if QHasil.Active then
  // QHasil.Active := False;
  //
  // OrderStr := 'select * from v_critical_mon ' + ' order by ';
  //
  // for I := Low(Columns) to High(Columns) do
  // begin
  // OrderStr := OrderStr + '' + Columns[I].FieldName + ' ' +
  // IfThen(Directions[I], 'ASC', 'DESC') + ',';
  //
  // end;
  //
  // OrderStr := RemoveTrailingChar(OrderStr, ',');
  //
  // QHasil.SQL.Text := OrderStr;
  QHasil.Active := True;
end;

procedure TUniViewerCriticalMon.UniDBGrid2ColumnSort(Column: TUniDBGridColumn;
  Direction: Boolean);
begin
  if QValid.Active and SameText(Column.FieldName, 'nomor') then
    QValid.IndexName := 'NomorIndex';
end;

procedure TUniViewerCriticalMon.UniDBGrid2DrawColumnCell(Sender: TObject;
  ACol, ARow: Integer; Column: TUniDBGridColumn; Attribs: TUniCellAttribs);
begin
  if SameText(Column.FieldName, 'hasil') then
  begin
    Attribs.Color := $002626DC;
    Attribs.Font.Color := clWhite;
    Attribs.Font.Style := [fsBold];
  end;
end;

procedure TUniViewerCriticalMon.UniFrameCreate(Sender: TObject);
begin
  QValid.IndexDefs.Add('NomorIndex', 'nomor', []);
  QHasil.IndexDefs.Add('NomorIndex', 'nomor', []);
end;

procedure TUniViewerCriticalMon.UniFrameReady(Sender: TObject);
var
  RefreshSec: Integer;
begin
  tmLabel.Enabled := False;
  tmHasilAlarm.Enabled := False;
  tmHasilAlarm.ChainMode := True;
  FValidLoaded := False;

  UniPageControl1.ActivePage := tsAlarm;

  dtStart.DateTime := EncodeDate(DateUtils.YearOf(Now),
    DateUtils.MonthOf(Now), 1);
  dtEnd.DateTime := Now;

  RefreshSec := 10;
  if QParameters.Active then
    QParameters.Active := False;
  QParameters.ParamByName('name').Value := 'REFRESH_TIME';
  QParameters.Active := True;

  if QParameters.RecordCount > 0 then
    RefreshSec := QParameters.FieldByName('value_num').AsInteger;
  QParameters.Close;

  if RefreshSec < 10 then
    RefreshSec := 10;
  tmHasilAlarm.Interval := RefreshSec * 1000;

  tmHasilAlarmTimer(Self);
  tmHasilAlarm.Enabled := True;
end;

procedure TUniViewerCriticalMon.UniFrameDestroy(Sender: TObject);
begin
  tmHasilAlarm.Enabled := False;
  tmLabel.Enabled := False;
  QHasil.Close;
  QValid.Close;
  QParameters.Close;
end;

procedure TUniViewerCriticalMon.UniSpeedButton1Click(Sender: TObject);
var
  start_date, end_date: string;
begin
  ShowMask('Loading');
  UniSession.Synchronize();
  start_date := FormatDateTime('YYYY-MM-dd', dtStart.DateTime);
  end_date := FormatDateTime('YYYY-MM-dd', dtEnd.DateTime);
  UniURLFrame1.URL := reportExecReqParams('html', 'laporan_kritis', start_date,
    end_date, '');

  btnDownload.Enabled := False;
  if UniURLFrame1.URL <> '' then
    btnDownload.Enabled := True;
  HideMask;

end;

initialization

RegisterClass(TUniViewerCriticalMon);

end.
