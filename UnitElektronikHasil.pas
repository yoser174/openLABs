unit UnitElektronikHasil;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniPanel, uniPageControl, uniGUIBaseClasses,
  uniButton, FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Stan.Async, FireDAC.DApt, Data.DB, FireDAC.Comp.DataSet,
  FireDAC.Comp.Client, uniBasicGrid, uniDBGrid, uniMemo, uniDateTimePicker,
  uniLabel;

type
  TfrmElektronikHasil = class(TUniForm)
    pcHasil: TUniPageControl;
    pgPending: TUniTabSheet;
    UniContainerPanel1: TUniContainerPanel;
    btnKirim: TUniButton;
    grdPending: TUniDBGrid;
    DSPending: TDataSource;
    QPending: TFDQuery;
    QParam: TFDQuery;
    QKirim: TFDQuery;
    cmd: TFDCommand;
    pgGagal: TUniTabSheet;
    btnViewPending: TUniButton;
    QGagal: TFDQuery;
    DSGagal: TDataSource;
    UniDBGrid1: TUniDBGrid;
    UniContainerPanel2: TUniContainerPanel;
    btnResetGagal: TUniButton;
    btnViewGagal: TUniButton;
    pgSukses: TUniTabSheet;
    UniContainerPanel3: TUniContainerPanel;
    UniContainerPanel4: TUniContainerPanel;
    btnViewSukses: TUniButton;
    UniDBGrid2: TUniDBGrid;
    Tanggal: TUniLabel;
    dtTgl: TUniDateTimePicker;
    QSukses: TFDQuery;
    dsSukses: TDataSource;
    btnResetSukses: TUniButton;
    procedure btnKirimClick(Sender: TObject);
    procedure UniFormAfterShow(Sender: TObject);
    procedure btnViewPendingClick(Sender: TObject);
    procedure UniFormBeforeShow(Sender: TObject);
    procedure btnResetGagalClick(Sender: TObject);
    procedure btnViewGagalClick(Sender: TObject);
    procedure grdPendingBodyDblClick(Sender: TObject);
    procedure UniDBGrid1BodyDblClick(Sender: TObject);
    procedure dtTglChange(Sender: TObject);
    procedure btnViewSuksesClick(Sender: TObject);
  private
    { Private declarations }

  public
    procedure kirim_by_nomor(nomor: string);
    // antri: array of Integer;
    // host: String;
    // port: Integer;
    // username: String;
    // password: String;
    // sender_name: String;

  end;

function frmElektronikHasil: TfrmElektronikHasil;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitEmail, UnitElektronikHasilView;

function frmElektronikHasil: TfrmElektronikHasil;
begin
  Result := TfrmElektronikHasil
    (UniMainModule.GetFormInstance(TfrmElektronikHasil));
end;

procedure aturView();
begin
  with frmElektronikHasil do
  begin
    if QPending.Active then
      QPending.Active := False;
    QPending.Active := True;
    if QPending.RecordCount = 0 then
    begin
      btnKirim.Enabled := False;
      btnViewPending.Enabled := False;
    end
    else
    begin
      btnKirim.Enabled := True;
      btnViewPending.Enabled := True;
    end;
    pgPending.Caption := 'Pending (' + IntToStr(QPending.RecordCount) + ')';
    // gagal
    if QGagal.Active then
      QGagal.Active := False;
    QGagal.Active := True;
    if QGagal.RecordCount = 0 then
    begin
      btnResetGagal.Enabled := False;
      btnViewGagal.Enabled := False;
    end
    else
    begin
      btnResetGagal.Enabled := True;
      btnViewGagal.Enabled := True;
    end;
    pgGagal.Caption := 'Gagal (' + IntToStr(QGagal.RecordCount) + ')';

    // sukses
    if QSukses.Active then
      QSukses.Active := False;
    QSukses.ParamByName('TANGGAL').Value := dtTgl.DateTime;
    QSukses.Active := True;
    if QSukses.RecordCount = 0 then
    begin
      btnResetSukses.Enabled := False;
      btnViewSukses.Enabled := False;
    end
    else
    begin
      btnResetSukses.Enabled := True;
      btnViewSukses.Enabled := True;
    end;
    pgSukses.Caption := 'Sukses (' + IntToStr(QSukses.RecordCount) + ')';

  end;
end;

procedure TfrmElektronikHasil.kirim_by_nomor(nomor: string);
var
  Cfg: TSmtpConfig;
  ErrMsg: string;
begin
  if not LoadSmtpConfig(Cfg, ErrMsg) then
  begin
    ShowMessage(ErrMsg);
    Exit;
  end;

  ShowMask('Loading');
  UniSession.Synchronize();
  try
    if QKirim.Active then
      QKirim.Active := False;
    QKirim.ParamByName('nomor').Value := nomor;
    QKirim.Active := True;

    try
      SendAndLogHasilEmail(Cfg, 0, nomor,
        QKirim.FieldByName('mail_receipt').AsString,
        QKirim.FieldByName('mail_subject').AsString,
        QKirim.FieldByName('mail_body').AsString,
        QKirim.FieldByName('mail_file_pdf').AsString,
        UniMainModule.UserId);
    except
      Exit;
    end;

    aturView();
  finally
    HideMask;
  end;
end;

procedure TfrmElektronikHasil.btnKirimClick(Sender: TObject);
var
  Cfg: TSmtpConfig;
  ErrMsg: string;
  I, jum_antri: Integer;
  antri: array of Integer;
begin
  if not LoadSmtpConfig(Cfg, ErrMsg) then
  begin
    ShowMessage(ErrMsg);
    Exit;
  end;

  // data antrian array
  jum_antri := grdPending.SelectedRows.Count;
  SetLength(antri, jum_antri);

  for I := 0 to jum_antri - 1 do
  begin
    QPending.Bookmark := grdPending.SelectedRows[I];
    antri[I] := QPending.FieldByName('id').AsInteger;
  end;

  for I := 0 to jum_antri - 1 do
  begin
    ShowMask('Loading');
    UniSession.Synchronize();
    try
      if QKirim.Active then
        QKirim.Active := False;
      QKirim.ParamByName('id').Value := antri[I];
      QKirim.Active := True;

      try
        SendAndLogHasilEmail(Cfg, 0,
          QKirim.FieldByName('nomor').AsString,
          QKirim.FieldByName('mail_receipt').AsString,
          QKirim.FieldByName('mail_subject').AsString,
          QKirim.FieldByName('mail_body').AsString,
          QKirim.FieldByName('mail_file_pdf').AsString,
          UniMainModule.UserId);
      except
        Exit;
      end;
    finally
      HideMask;
    end;
  end;

  // refresh
  aturView();
end;

procedure TfrmElektronikHasil.btnResetGagalClick(Sender: TObject);
begin
  if cmd.Active then
    cmd.Active := False;
  cmd.Params.Clear;
  cmd.Params.Add.name := 'nomor';
  cmd.ParamByName('nomor').Value := QGagal.FieldByName('nomor').AsString;
  cmd.CommandText.Text :=
    'update kirim_hasil set status = 0 where nomor = :nomor ';
  cmd.Execute();
  aturView();
end;

procedure TfrmElektronikHasil.btnViewGagalClick(Sender: TObject);
begin
  frmElektronikHasilView.OpenView(QGagal.FieldByName('id').AsInteger,
    QGagal.FieldByName('nomor').AsString, False, False);
end;

procedure TfrmElektronikHasil.btnViewPendingClick(Sender: TObject);
begin
  frmElektronikHasilView.OpenView(QPending.FieldByName('id').AsInteger,
    QPending.FieldByName('nomor').AsString, False, True);
end;

procedure TfrmElektronikHasil.btnViewSuksesClick(Sender: TObject);
begin
  frmElektronikHasilView.OpenView(QSukses.FieldByName('id').AsInteger,
    QSukses.FieldByName('nomor').AsString, True, False);
end;

procedure TfrmElektronikHasil.dtTglChange(Sender: TObject);
begin
  aturView();
end;

procedure TfrmElektronikHasil.grdPendingBodyDblClick(Sender: TObject);
begin
  frmElektronikHasilView.OpenView(QPending.FieldByName('id').AsInteger,
    QPending.FieldByName('nomor').AsString, False, True);
end;

procedure TfrmElektronikHasil.UniDBGrid1BodyDblClick(Sender: TObject);
begin
  frmElektronikHasilView.OpenView(QGagal.FieldByName('id').AsInteger,
    QGagal.FieldByName('nomor').AsString, False, False);
end;

procedure TfrmElektronikHasil.UniFormAfterShow(Sender: TObject);
begin
  dtTgl.DateTime := Now;
  aturView();
end;

procedure TfrmElektronikHasil.UniFormBeforeShow(Sender: TObject);
begin
  pcHasil.ActivePage := pgPending;
end;

end.
