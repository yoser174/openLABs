unit UnitFOWorklist;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIFrame, uniGUIBaseClasses, uniPanel, uniButton, uniBitBtn,
  uniSpeedButton, uniEdit, uniLabel, UnitReportDisplay, UnitQz,
  System.NetEncoding, uniURLFrame, FireDAC.Stan.Intf,
  FireDAC.Stan.Option, FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS,
  FireDAC.Phys.Intf, FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt,
  Data.DB, FireDAC.Comp.DataSet, FireDAC.Comp.Client, MainModule,
  uniGUIApplication, uniStatusBar, Vcl.ExtCtrls, uniTimer, uniMultiItem,
  uniComboBox, uniDBComboBox, uniDBLookupComboBox, uniCheckBox,
  System.StrUtils, System.Types, uniMemo, uniGroupBox;

type
  TUniFOWorklist = class(TUniFrame)
    UniContainerPanel1: TUniContainerPanel;
    UniLabel1: TUniLabel;
    edNamaPrinter: TUniEdit;
    btnSimpan: TUniSpeedButton;
    UniContainerPanel2: TUniContainerPanel;
    UniLabel2: TUniLabel;
    edNoTrans: TUniEdit;
    btnPreview: TUniSpeedButton;
    btnCetak: TUniSpeedButton;
    btnStar: TUniSpeedButton;
    btnStop: TUniSpeedButton;
    UniURLFrame1: TUniURLFrame;
    QData: TFDQuery;
    cmdExe: TFDCommand;
    QHdr: TFDQuery;
    stBar: TUniStatusBar;
    UniTimer1: TUniTimer;
    UniSpeedButton1: TUniSpeedButton;
    UniLabel3: TUniLabel;
    cbESCPOS: TUniCheckBox;
    UniLabel4: TUniLabel;
    UniSpeedButton2: TUniSpeedButton;
    lblRjk: TUniLabel;
    edLastNo: TUniEdit;
    QRec: TFDQuery;
    QGrup: TFDQuery;
    QDtl: TFDQuery;
    Like: TUniCheckBox;
    edLike: TUniEdit;
    btnLabel: TUniSpeedButton;
    UniLabel5: TUniLabel;
    edPrinterLabel: TUniEdit;
    QLabel: TFDQuery;
    cbPrintLabel: TUniCheckBox;
    grpTipeSampel: TUniGroupBox;
    btnTubeAll: TUniSpeedButton;
    btnTubeNone: TUniSpeedButton;
    procedure btnCetakClick(Sender: TObject);
    procedure btnPreviewClick(Sender: TObject);
    procedure UniFrameBeforeReady(Sender: TObject);
    procedure btnSimpanClick(Sender: TObject);
    procedure btnStarClick(Sender: TObject);
    procedure btnStopClick(Sender: TObject);
    procedure UniTimer1Timer(Sender: TObject);
    procedure UniSpeedButton1Click(Sender: TObject);
    procedure UniSpeedButton2Click(Sender: TObject);
    procedure UniButton1Click(Sender: TObject);
    procedure LikeChange(Sender: TObject);
    procedure btnLabelClick(Sender: TObject);
    procedure btnTubeAllClick(Sender: TObject);
    procedure btnTubeNoneClick(Sender: TObject);
  private
    { Private declarations }
    procedure cetakWorklist(no_transaksi: String);
    procedure cetakWorklistESCPOS(no_transaksi: String);
    procedure SaveUserParameter(const AName, AValue: string);
    procedure printLabel(no_pendaftaran: string);
    procedure RefreshTubeChecks;
    procedure SetAllTubeChecks(AValue: Boolean);
    function IsTubeChecked(const AKode: string): Boolean;
    function SelectedTubeCodes: string;
    function sqlStr(): string;

  var
    LastNo: String;
    FTubeCodes: TStringList;
  public
    { Public declarations }
    destructor Destroy; override;
  end;

implementation

{$R *.dfm}

uses UnitPilihRujukan, UnitReportJasper;

// Nilai ini disisipkan ke string literal JavaScript ("...") oleh UnitQz;
// satu quote/backslash saja membuat script print gagal tanpa pesan apa pun.
function JsSafe(const S: string): string;
begin
  Result := StringReplace(S, '\', '', [rfReplaceAll]);
  Result := StringReplace(Result, '"', ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
end;

function TUniFOWorklist.sqlStr(): string;
var
  rjkArr: TStringDynArray;
  sqlStr, sRjk: string;
begin
  rjkArr := SplitString(lblRjk.Caption, ',');
  sqlStr := '';
  for sRjk in rjkArr do
  begin
    if sqlStr <> '' then
      sqlStr := sqlStr + ',';
    sqlStr := sqlStr + QuotedStr(sRjk);
  end;
  Result := '(' + sqlStr + ')';
end;

// Pilihan tipe barcode memakai master tube agar tetap bisa diatur walau
// antrean kosong. Pilihan operator dipertahankan saat daftar dimuat ulang.
procedure TUniFOWorklist.RefreshTubeChecks;
var
  cb: TUniCheckBox;
  i, rows, colW, step: Integer;
  hadChecks, hasSaved, allChecked: Boolean;
  kode, saved: string;
  checkedNow: TStringList;
begin
  if not Assigned(FTubeCodes) then
    FTubeCodes := TStringList.Create;

  hadChecks := FTubeCodes.Count > 0;
  checkedNow := TStringList.Create;
  try
    for i := 0 to FTubeCodes.Count - 1 do
      if TUniCheckBox(FTubeCodes.Objects[i]).Checked then
        checkedNow.Add(FTubeCodes[i]);
    while FTubeCodes.Count > 0 do
    begin
      TUniCheckBox(FTubeCodes.Objects[0]).Free;
      FTubeCodes.Delete(0);
    end;

    hasSaved := False;
    saved := '';
    if not hadChecks then
    begin
      if QData.Active then
        QData.Active := False;
      QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
        QuotedStr('WORKLIST_TUBES') + ' AND user_id = ' +
        UniMainModule.UserId;
      QData.Active := True;
      if QData.RecordCount > 0 then
      begin
        hasSaved := True;
        saved := QData.FieldByName('value').AsString;
      end;
      checkedNow.StrictDelimiter := True;
      checkedNow.Delimiter := ',';
      checkedNow.DelimitedText := saved;
    end;
    allChecked := (not hadChecks) and (not hasSaved);

    if QData.Active then
      QData.Active := False;
    QData.SQL.Text :=
      'SELECT kode, nama FROM tubes ORDER BY kode';
    QData.Active := True;

    if QData.RecordCount = 0 then
    begin
      grpTipeSampel.Visible := False;
      UniContainerPanel1.Height := 140;
      Exit;
    end;

    while not QData.Eof do
    begin
      kode := QData.FieldByName('kode').AsString;
      cb := TUniCheckBox.Create(Self);
      cb.Name := 'cbTube' + IntToStr(FTubeCodes.Count + 1);
      cb.Parent := grpTipeSampel;
      cb.ParentFont := True;
      cb.Caption := QData.FieldByName('nama').AsString;
      cb.Checked := allChecked or (checkedNow.IndexOf(kode) >= 0);
      FTubeCodes.AddObject(kode, cb);
      QData.Next;
    end;
    QData.Active := False;

    rows := (FTubeCodes.Count + 1) div 2;
    colW := (grpTipeSampel.Width - 24) div 2;
    step := 18;
    for i := 0 to FTubeCodes.Count - 1 do
    begin
      cb := TUniCheckBox(FTubeCodes.Objects[i]);
      cb.Left := 12 + (i mod 2) * colW;
      cb.Top := 48 + (i div 2) * step;
      cb.Width := colW - 8;
      cb.Height := 17;
    end;

    grpTipeSampel.Height := 52 + rows * step;
    grpTipeSampel.Visible := True;
    if UniContainerPanel1.Height < grpTipeSampel.Top + grpTipeSampel.Height + 6 then
      UniContainerPanel1.Height := grpTipeSampel.Top + grpTipeSampel.Height + 6;
  finally
    checkedNow.Free;
  end;
end;

procedure TUniFOWorklist.SetAllTubeChecks(AValue: Boolean);
var
  i: Integer;
begin
  if not Assigned(FTubeCodes) then
    Exit;
  for i := 0 to FTubeCodes.Count - 1 do
    TUniCheckBox(FTubeCodes.Objects[i]).Checked := AValue;
end;

procedure TUniFOWorklist.btnTubeAllClick(Sender: TObject);
begin
  SetAllTubeChecks(True);
end;

procedure TUniFOWorklist.btnTubeNoneClick(Sender: TObject);
begin
  SetAllTubeChecks(False);
end;

function TUniFOWorklist.IsTubeChecked(const AKode: string): Boolean;
var
  i: Integer;
begin
  Result := True;
  if (not Assigned(FTubeCodes)) or (FTubeCodes.Count = 0) then
    Exit;
  for i := 0 to FTubeCodes.Count - 1 do
    if SameText(FTubeCodes[i], AKode) then
    begin
      Result := TUniCheckBox(FTubeCodes.Objects[i]).Checked;
      Exit;
    end;
end;

function TUniFOWorklist.SelectedTubeCodes: string;
var
  i: Integer;
begin
  Result := '';
  if not Assigned(FTubeCodes) then
    Exit;
  for i := 0 to FTubeCodes.Count - 1 do
    if TUniCheckBox(FTubeCodes.Objects[i]).Checked then
    begin
      if Result <> '' then
        Result := Result + ',';
      Result := Result + FTubeCodes[i];
    end;
end;

procedure TUniFOWorklist.cetakWorklist(no_transaksi: String);
var
  filename, printer, ErrMsg: string;
  status: boolean;
begin
  ErrMsg := '';
  // ShowMask('Loading');
  try
    // UniSession.Synchronize();
    // filename := reportExecReqPrinterParams(edNamaPrinter.Text, 'pdf',
    // 'worklist', no_transaksi, '', '', status);
    filename := reportExecReqFileParams('pdf', 'worklist', no_transaksi, '',
      '', status);

    if status then
    begin
      UniSession.AddJS(printKePrinter(edNamaPrinter.Text, filename));
      if cmdExe.Active then
        cmdExe.Active := False;
      cmdExe.Params.Clear;
      cmdExe.Params.Add.Name := 'no_pendaftaran';
      cmdExe.ParamByName('no_pendaftaran').Value := no_transaksi;
      cmdExe.CommandText.Text :=
        'UPDATE worklist_header set print_status = 1 WHERE no_pendaftaran=:no_pendaftaran ';
      cmdExe.Execute();

      // update parameters
      if no_transaksi <> '' then
      begin
        if cmdExe.Active then
          cmdExe.Active := False;
        cmdExe.Params.Clear;
        cmdExe.Params.Add.Name := 'name';
        cmdExe.ParamByName('name').Value := 'WORKLIST_LASTNO';
        cmdExe.Params.Add.Name := 'no_pendaftaran';
        cmdExe.ParamByName('no_pendaftaran').Value := no_transaksi;
        cmdExe.Params.Add.Name := 'user_id';
        cmdExe.ParamByName('user_id').Value := UniMainModule.UserIdInt;
        cmdExe.CommandText.Text :=
          'UPDATE user_parameters set value = :no_pendaftaran WHERE name=:name and user_id=:user_id ';
        cmdExe.Execute();
      end;

    end
    else
      ErrMsg := filename;
  except
    on E: Exception do
    begin
      ErrMsg := E.ClassName + ' error raised, with message : ' + E.Message;
    end;
  end;

  if ErrMsg <> '' then
    ShowMessageN(ErrMsg);

  // HideMask;
end;

procedure TUniFOWorklist.cetakWorklistESCPOS(no_transaksi: String);
var
  filename, printer, headerTemplate, grupTemplate, detailTemplate, headerPrint,
    grupPrint, detailPrint, ErrMsg: string;
  status: boolean;
begin
  ErrMsg := '';
  try
    UniSession.Synchronize();

    // header template
    if QData.Active then
      QData.Active := False;
    QData.SQL.Text := 'select value_text from parameters where name = ' +
      QuotedStr('ESCPOS_WORKLIST_HEADER') + '';
    QData.Active := True;
    headerTemplate := QData.FieldByName('value_text').AsString;

    // grup template
    if QData.Active then
      QData.Active := False;
    QData.SQL.Text := 'select value_text from parameters where name = ' +
      QuotedStr('ESCPOS_WORKLIST_GRUP') + '';
    QData.Active := True;
    grupTemplate := QData.FieldByName('value_text').AsString;

    // detail template
    if QData.Active then
      QData.Active := False;
    QData.SQL.Text := 'select value_text from parameters where name = ' +
      QuotedStr('ESCPOS_WORKLIST_DETAIL') + '';
    QData.Active := True;
    detailTemplate := QData.FieldByName('value_text').AsString;

    // Header
    if QData.Active then
      QData.Active := False;
    QData.SQL.Text :=
      'select no_urutlab,nama,no_pendaftaran,tanggal_lahir,kd_jenis_kelamin,norm,ruangan,tanggal_terima,cara_bayar,diagnosa from worklist_header where no_pendaftaran = '
      + QuotedStr(no_transaksi) + '';
    QData.Active := True;

    headerPrint := headerTemplate;
    headerPrint := StringReplace(headerPrint, '<no_urutlab>',
      QData.FieldByName('no_urutlab').AsString, [rfReplaceAll]);
    headerPrint := StringReplace(headerPrint, '<nama>',
      QData.FieldByName('nama').AsString, [rfReplaceAll]);
    headerPrint := StringReplace(headerPrint, '<no_pendaftaran>',
      QData.FieldByName('no_pendaftaran').AsString, [rfReplaceAll]);
    headerPrint := StringReplace(headerPrint, '<tanggal_lahir>',
      QData.FieldByName('tanggal_lahir').AsString, [rfReplaceAll]);
    headerPrint := StringReplace(headerPrint, '<kd_jenis_kelamin>',
      QData.FieldByName('kd_jenis_kelamin').AsString, [rfReplaceAll]);
    headerPrint := StringReplace(headerPrint, '<norm>',
      QData.FieldByName('norm').AsString, [rfReplaceAll]);
    headerPrint := StringReplace(headerPrint, '<ruangan>',
      QData.FieldByName('ruangan').AsString, [rfReplaceAll]);
    headerPrint := StringReplace(headerPrint, '<tanggal_terima>',
      QData.FieldByName('tanggal_terima').AsString, [rfReplaceAll]);
    headerPrint := StringReplace(headerPrint, '<cara_bayar>',
      QData.FieldByName('cara_bayar').AsString, [rfReplaceAll]);
    headerPrint := StringReplace(headerPrint, '<diagnosa>',
      QData.FieldByName('diagnosa').AsString, [rfReplaceAll]);

    // print berdasarkan grup
    if QGrup.Active then
      QGrup.Active := False;
    QGrup.SQL.Text :=
      'select distinct grup_id,grup.nama grup from worklist_tindakan left join test_grup on worklist_tindakan.kd_tindakan = test_grup.kode left join grup on  test_grup.grup_id = grup.id where no_pendaftaran = '
      + QuotedStr(no_transaksi) + '';
    QGrup.Active := True;

    QGrup.First;
    while not QGrup.Eof do
    begin
      if QDtl.Active then
        QDtl.Active := False;
      QDtl.ParamByName('no_pendaftaran').Value := no_transaksi;
      QDtl.ParamByName('grup_id').Value := QGrup.FieldByName('grup_id')
        .AsInteger;
      QDtl.Active := True;

      // grup template
      grupPrint := grupTemplate;
      grupPrint := StringReplace(grupPrint, '<grup>', QGrup.FieldByName('grup')
        .AsString, [rfReplaceAll]);

      // detail template
      detailPrint := '';

      QDtl.First;
      while not QDtl.Eof do
      begin
        detailPrint := detailPrint + StringReplace(detailTemplate,
          '<nm_tindakan>', QDtl.FieldByName('nm_tindakan').AsString,
          [rfReplaceAll]);
        QDtl.Next;
      end;

      // printing disini
      UniSession.AddJS(printKePrinterESCPOS(edNamaPrinter.Text, headerPrint,
        grupPrint, detailPrint));

      QGrup.Next;

    end;

  except
    on E: Exception do
    begin
      ErrMsg := E.ClassName + ' error raised, with message : ' + E.Message;
    end;
  end;

  if ErrMsg <> '' then
    ShowMessageN(ErrMsg);

  // HideMask;
end;

procedure TUniFOWorklist.LikeChange(Sender: TObject);
begin
  edLike.Enabled := False;
  if Like.Checked then
  begin
    edLike.Enabled := True;
  end;
end;

procedure TUniFOWorklist.UniButton1Click(Sender: TObject);
begin
  showMessage(sqlStr);
end;

procedure TUniFOWorklist.UniFrameBeforeReady(Sender: TObject);
begin
  if QData.Active then
    QData.Active := False;
  QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
    QuotedStr('WORKLIST_PRINTER') + ' AND user_id = ' +
    UniMainModule.UserId;
  QData.Active := True;
  if QData.RecordCount > 0 then
    edNamaPrinter.Text := QData.FieldByName('value').AsString;

  if QData.Active then
    QData.Active := False;
  QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
    QuotedStr('LABEL_PRINTER') + ' AND user_id = ' +
    UniMainModule.UserId;
  QData.Active := True;
  if QData.RecordCount > 0 then
    edPrinterLabel.Text := QData.FieldByName('value').AsString
  else
    edPrinterLabel.Text := 'LABEL';

  if QData.Active then
    QData.Active := False;
  QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
    QuotedStr('LABEL_PRINTER_CHECKED') + ' AND user_id = ' +
    UniMainModule.UserId;
  QData.Active := True;
  if QData.RecordCount > 0 then
  begin
    cbPrintLabel.Checked := False;
    if QData.FieldByName('value').AsString = '1' then
      cbPrintLabel.Checked := True;
  end;

  if QData.Active then
    QData.Active := False;
  QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
    QuotedStr('WORKLIST_LASTNO') + ' AND user_id = ' +
    UniMainModule.UserId;
  QData.Active := True;
  if QData.RecordCount > 0 then
    edLastNo.Text := QData.FieldByName('value').AsString;

  if QData.Active then
    QData.Active := False;
  QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
    QuotedStr('WORKLIST_RUJUKAN') + ' AND user_id = ' +
    UniMainModule.UserId;
  QData.Active := True;
  if QData.RecordCount > 0 then
    lblRjk.Caption := QData.FieldByName('value').AsString;

  if QData.Active then
    QData.Active := False;
  QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
    QuotedStr('WORKLIST_LIKE') + ' AND user_id = ' +
    UniMainModule.UserId;
  QData.Active := True;
  if QData.RecordCount > 0 then
    edLike.Text := QData.FieldByName('value').AsString;

  if QData.Active then
    QData.Active := False;
  QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
    QuotedStr('WORKLIST_LIKE_CHECKED') + ' AND user_id = ' +
    UniMainModule.UserId;
  QData.Active := True;
  if QData.RecordCount > 0 then
  begin
    Like.Checked := False;
    if QData.FieldByName('value').AsString = '1' then
    begin
      Like.Checked := True;
      edLike.Enabled := True;
    End;

  end;

  RefreshTubeChecks;
end;

procedure TUniFOWorklist.UniSpeedButton1Click(Sender: TObject);
begin
  if QData.Active then
    QData.Active := False;
  QData.SQL.Text :=
    'SELECT count(*) jum FROM worklist_header WHERE no_pendaftaran = ' +
    QuotedStr(edNoTrans.Text);
  QData.Active := True;

  if QData.FieldByName('jum').AsInteger > 0 then
  begin

    if cmdExe.Active then
      cmdExe.Active := False;
    cmdExe.Params.Clear;
    cmdExe.Params.Add.Name := 'nomor';
    cmdExe.ParamByName('nomor').Value := edNoTrans.Text;
    cmdExe.Params.Add.Name := 'user_id';
    cmdExe.ParamByName('user_id').Value := UniMainModule.UserIdInt;
    cmdExe.CommandText.Text :=
      'insert into kirim_order (nomor,user_id) values (:nomor,:user_id)';
    cmdExe.Execute();
    showMessage('Pengiriman diproses.');
  end
  else
  begin
    showMessage('No pendaftaran [' + edNoTrans.Text + '] tidak ditemukan.');
  end;
end;

procedure TUniFOWorklist.UniSpeedButton2Click(Sender: TObject);
begin
  if frmPilihRujukan.ShowModal = mrOK then
  begin
    lblRjk.Caption := frmPilihRujukan.selectedRjk;
  end;
end;

procedure TUniFOWorklist.SaveUserParameter(const AName, AValue: string);

  procedure ExecCmd(const ASql: string; AWithValue: Boolean);
  begin
    if cmdExe.Active then
      cmdExe.Active := False;
    cmdExe.Params.Clear;
    cmdExe.Params.Add.Name := 'name';
    cmdExe.ParamByName('name').Value := AName;
    cmdExe.Params.Add.Name := 'user_id';
    cmdExe.ParamByName('user_id').Value := UniMainModule.UserIdInt;
    if AWithValue then
    begin
      cmdExe.Params.Add.Name := 'value';
      cmdExe.ParamByName('value').Value := AValue;
    end;
    cmdExe.CommandText.Text := ASql;
    cmdExe.Execute();
  end;

begin
  // libpq menolak banyak perintah dalam satu prepared statement,
  // jadi DELETE dan INSERT harus dieksekusi terpisah.
  ExecCmd('DELETE FROM user_parameters WHERE name=:name and user_id=:user_id',
    False);
  ExecCmd('INSERT INTO user_parameters (user_id,name,value) ' +
    'VALUES (:user_id,:name,:value)', True);
end;

procedure TUniFOWorklist.btnSimpanClick(Sender: TObject);
var
  ErrMsg: string;
begin
  ErrMsg := '';
  ShowMask('Loading');
  try
    try
      SaveUserParameter('WORKLIST_PRINTER', edNamaPrinter.Text);
      SaveUserParameter('LABEL_PRINTER', edPrinterLabel.Text);
      SaveUserParameter('WORKLIST_RUJUKAN', lblRjk.Caption);

      if (edLastNo.Text = '') and (Trim(lblRjk.Caption) <> '') and
        (lblRjk.Caption <> '<empty>') then
      begin
        if QRec.Active then
          QRec.Active := False;
        QRec.SQL.Text :=
          'SELECT no_pendaftaran FROM worklist_header  WHERE print_status = 0 and rujukan in '
          + sqlStr() +
          'and  (case when tanggal_terima like ''%/%'' then to_timestamp(tanggal_terima, ''DD/MM/YYYY HH24:MI:SS'') when tanggal_terima ~ ''^[0-9]{4}-[0-9]{2}-[0-9]{2}'' then tanggal_terima::timestamp end)  >= now() ';
        QRec.Active := True;
        QRec.First;
        edLastNo.Text := QRec.FieldByName('no_pendaftaran').AsString;
      end;

      SaveUserParameter('WORKLIST_LASTNO', edLastNo.Text);
      SaveUserParameter('WORKLIST_LIKE', edLike.Text);

      if Like.Checked then
        SaveUserParameter('WORKLIST_LIKE_CHECKED', '1')
      else
        SaveUserParameter('WORKLIST_LIKE_CHECKED', '0');

      if cbPrintLabel.Checked then
        SaveUserParameter('LABEL_PRINTER_CHECKED', '1')
      else
        SaveUserParameter('LABEL_PRINTER_CHECKED', '0');

      if grpTipeSampel.Visible then
        SaveUserParameter('WORKLIST_TUBES', SelectedTubeCodes);
    except
      on E: Exception do
        ErrMsg := 'Gagal menyimpan parameter: ' + E.Message;
    end;
  finally
    HideMask;
  end;
  RefreshTubeChecks;
  if ErrMsg <> '' then
    ShowMessageN(ErrMsg);
end;

procedure TUniFOWorklist.printLabel(no_pendaftaran: string);
var
  I, qty: integer;
  Lbl: TStringList;
  ErrMsg: string;
begin
  ErrMsg := '';
  ShowMask('Loading');
  try
    try
      UniSession.Synchronize();
      if QLabel.Active then
        QLabel.Active := False;

      QLabel.ParamByName('no_pendaftaran').Value := no_pendaftaran;
      // QHdr.FieldByName('no_pendaftaran').AsString;
      QLabel.Active := True;
      QLabel.First;

      Lbl := TStringList.Create;
      try
        while not QLabel.Eof do
        begin
          if IsTubeChecked(QLabel.FieldByName('kode').AsString) then
          begin
            qty := QLabel.FieldByName('print_qty').AsInteger;
            if qty < 1 then
              qty := 1;
            for I := 1 to qty do
              addWorklistLabelData(Lbl,
                QLabel.FieldByName('no_pendaftaran').AsString,
                QLabel.FieldByName('kode').AsString,
                QLabel.FieldByName('sid_desc').AsString,
                QLabel.FieldByName('nama').AsString,
                QLabel.FieldByName('tanggal_terima').AsString,
                QLabel.FieldByName('usia').AsString);
          end;
          QLabel.Next;
        end;
        if QLabel.IsEmpty then
          stBar.Panels[0].Text := 'Label tidak ditemukan untuk ' + no_pendaftaran
        else if Lbl.Count > 0 then
          UniSession.AddJS(printDataBatch(JsSafe(edPrinterLabel.Text), Lbl))
        else
          stBar.Panels[0].Text := 'Label dilewati (tipe barcode tidak tercentang) untuk ' + no_pendaftaran;
      finally
        Lbl.Free;
      end;
    except
      on E: Exception do
      begin
        ErrMsg := E.ClassName + ' error raised, with message : ' + E.Message;
      end;
    end;
  finally
    HideMask;
  end;
  if ErrMsg <> '' then
    ShowMessageN(ErrMsg);
end;

procedure TUniFOWorklist.btnLabelClick(Sender: TObject);
var
  I, qty: integer;
  Lbl: TStringList;
  ErrMsg: string;
begin
  ErrMsg := '';
  if Assigned(FTubeCodes) and (FTubeCodes.Count > 0) and
    (SelectedTubeCodes = '') then
  begin
    showMessage('Pilih minimal satu tipe barcode.');
    Exit;
  end;
  ShowMask('Loading');
  try
    try
      if QLabel.Active then
        QLabel.Active := False;

      QLabel.ParamByName('no_pendaftaran').Value := edNoTrans.Text;
      // QHdr.FieldByName('no_pendaftaran').AsString;
      QLabel.Active := True;
      QLabel.First;
      UniSession.Synchronize();

      Lbl := TStringList.Create;
      try
        while not QLabel.Eof do
        begin
          if IsTubeChecked(QLabel.FieldByName('kode').AsString) then
          begin
            qty := QLabel.FieldByName('print_qty').AsInteger;
            if qty < 1 then
              qty := 1;
            for I := 1 to qty do
              addWorklistLabelData(Lbl,
                QLabel.FieldByName('no_pendaftaran').AsString,
                QLabel.FieldByName('kode').AsString,
                QLabel.FieldByName('sid_desc').AsString,
                QLabel.FieldByName('nama').AsString,
                QLabel.FieldByName('tanggal_terima').AsString,
                QLabel.FieldByName('usia').AsString);
          end;
          QLabel.Next;
        end;
        if QLabel.IsEmpty then
          ErrMsg := 'Data label tidak ditemukan untuk no transaksi [' +
            edNoTrans.Text + '] (pastikan order ada dan tes sudah punya mapping tabung).'
        else if Lbl.Count > 0 then
          UniSession.AddJS(printDataBatch(JsSafe(edPrinterLabel.Text), Lbl))
        else
          ErrMsg := 'Tidak ada label yang dicetak untuk no transaksi [' +
            edNoTrans.Text + '] — pastikan tipe barcode untuk tes ini tercentang.';
      finally
        Lbl.Free;
      end;
      UniSession.Synchronize();
    except
      on E: Exception do
      begin
        ErrMsg := E.ClassName + ' error raised, with message : ' + E.Message;
      end;
    end;
  finally
    HideMask;
  end;
  if ErrMsg <> '' then
    ShowMessageN(ErrMsg);
end;

procedure TUniFOWorklist.btnPreviewClick(Sender: TObject);
var
  Result, filter1, filter2, filter3: string;
  nama_report, printer, ErrMsg: string;
  status: boolean;
begin
  ErrMsg := '';
  ShowMask('Loading');
  try
    try
      UniSession.Synchronize();
      if Trim(edNoTrans.Text) = '' then
      begin
        ErrMsg := 'No. Transaksi belum diisi.';
        Exit;
      end;
      if QData.Active then
        QData.Active := False;
      QData.SQL.Text :=
        'SELECT count(*) AS jum FROM worklist_header WHERE no_pendaftaran = ' +
        QuotedStr(Trim(edNoTrans.Text));
      QData.Active := True;
      if QData.FieldByName('jum').AsInteger = 0 then
      begin
        ErrMsg := 'No. transaksi [' + Trim(edNoTrans.Text) +
          '] tidak ditemukan di worklist_header (belum masuk dari SIMRS atau sudah dibatalkan).';
        Exit;
      end;
      UniURLFrame1.URL := reportExecReqParams('pdf', 'worklist',
        Trim(edNoTrans.Text), '', '');
    except
      on E: Exception do
        ErrMsg := E.ClassName + ' error raised, with message : ' + E.Message;
    end;
  finally
    HideMask;
  end;
  if ErrMsg <> '' then
    ShowMessageN(ErrMsg);
end;

procedure TUniFOWorklist.btnCetakClick(Sender: TObject);
var
  filename, printer, ErrMsg: string;
  status: boolean;
begin
  ErrMsg := '';
  ShowMask('Loading');
  try
    try
      UniSession.Synchronize();
      if Trim(edNoTrans.Text) = '' then
      begin
        ErrMsg := 'No. Transaksi belum diisi.';
        Exit;
      end;
      if QData.Active then
        QData.Active := False;
      QData.SQL.Text :=
        'SELECT count(*) AS jum FROM worklist_header WHERE no_pendaftaran = ' +
        QuotedStr(Trim(edNoTrans.Text));
      QData.Active := True;
      if QData.FieldByName('jum').AsInteger = 0 then
      begin
        ErrMsg := 'No. transaksi [' + Trim(edNoTrans.Text) +
          '] tidak ditemukan di worklist_header (belum masuk dari SIMRS atau sudah dibatalkan).';
        Exit;
      end;

      if cbESCPOS.Checked then
      begin
        cetakWorklistESCPOS(edNoTrans.Text);
      end
      else
      begin
        filename := reportExecReqFileParams('pdf', 'worklist', edNoTrans.Text,
          '', '', status);
        if status then
        begin
          UniSession.AddJS(printKePrinter(edNamaPrinter.Text, filename));
        end
        else
          ErrMsg := filename;
      end;
    except
      on E: Exception do
      begin
        ErrMsg := E.ClassName + ' error raised, with message : ' + E.Message;
      end;
    end;
  finally
    HideMask;
  end;
  if ErrMsg <> '' then
    ShowMessageN(ErrMsg);
end;

procedure TUniFOWorklist.UniTimer1Timer(Sender: TObject);
var
  nama: string;
begin
  UniSession.Synchronize();
  stBar.Panels[0].Text := 'Processing...';
  if QHdr.Active then
    QHdr.Active := False;

  if edLastNo.Text = '' then
  begin
    if QData.Active then
      QData.Active := False;
    QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
      QuotedStr('WORKLIST_LASTNO') + ' AND user_id = ' +
      UniMainModule.UserId;
    QData.Active := True;
    if QData.RecordCount > 0 then
      edLastNo.Text := QData.FieldByName('value').AsString;
  end;

  LastNo := edLastNo.Text;

  // Klaim & cetak satu baris antrean per iterasi. DELETE ... RETURNING
  // dijalankan sebagai satu statement, sehingga setiap baris hanya mungkin
  // dicetak sekali walau dua sesi/tab memantau antrean bersamaan atau timer
  // terputus di tengah proses batch.
  while True do
  begin
    if QHdr.Active then
      QHdr.Active := False;

    if not Like.Checked then
      QHdr.SQL.Text :=
        'DELETE FROM worklist_print WHERE no_pendaftaran = ' +
        '(SELECT no_pendaftaran FROM worklist_print WHERE rujukan in ' +
        sqlStr() + ' and no_pendaftaran > ' + QuotedStr(LastNo) +
        ' ORDER BY no_pendaftaran LIMIT 1) ' +
        'RETURNING no_pendaftaran, nama'
    else
      QHdr.SQL.Text :=
        'DELETE FROM worklist_print WHERE no_pendaftaran = ' +
        '(SELECT no_pendaftaran FROM worklist_print WHERE rujukan in ' +
        sqlStr() + ' and no_pendaftaran > ' + QuotedStr(LastNo) +
        ' and no_urutlab like ' + QuotedStr(edLike.Text) +
        ' ORDER BY no_pendaftaran LIMIT 1) ' +
        'RETURNING no_pendaftaran, nama';

    QHdr.Active := True;
    if QHdr.IsEmpty then
      Break;

    LastNo := QHdr.FieldByName('no_pendaftaran').AsString;
    nama := QHdr.FieldByName('nama').AsString;
    QHdr.Active := False;

    edLastNo.Text := LastNo;

    UniSession.Synchronize();
    stBar.Panels[0].Text := 'Proses no pendaftaran [' + LastNo +
      '] nama pasien [' + nama + '] ...';
    UniSession.Synchronize();
    stBar.Panels[0].Text := 'Printing...';
    if cbESCPOS.Checked then
      cetakWorklistESCPOS(LastNo)
    else
      cetakWorklist(LastNo);

    if cbPrintLabel.Checked then
      printLabel(LastNo);

    Sleep(500);
  end;

  edLastNo.Text := LastNo;

  // ambil edit text
  // if QData.Active then
  // QData.Active := False;
  // QData.SQL.Text := 'SELECT value FROM user_parameters WHERE name = ' +
  // QuotedStr('WORKLIST_LASTNO') + ' AND user_id = ' +
  // UniApplication.Cookies.GetCookie('UserId');
  // QData.Active := True;
  // if QData.RecordCount > 0 then
  // edLastNo.Text := QData.FieldByName('value').AsString;

  Sleep(2000);
  UniSession.Synchronize();

  if btnStop.Enabled then
  begin
    UniTimer1.Enabled := True;
    UniSession.Synchronize();
    stBar.Panels[0].Text := 'Sleeping...';
  end
  else
  begin
    UniTimer1.Enabled := False;
    UniSession.Synchronize();
    stBar.Panels[0].Text := 'Stoped.';
  end;
end;

procedure TUniFOWorklist.btnStarClick(Sender: TObject);
begin
  if lblRjk.Caption = '<empty>' then
  begin
    showMessage('Rujukan belum dipilih, pilih rujukan dan Simpan dahulu.');
    exit;
  end;

  if edLastNo.Text = '' then
  begin
    showMessage('Last nomor transaksi kosong isi transaksi terakhir.');
    edLastNo.SetFocus;
    exit;
  end;

  // simpan
  btnSimpanClick(self);

  stBar.Panels[0].Text := 'Starting with printer [' + edNamaPrinter.Text
    + '] ...';

  edNamaPrinter.Enabled := False;
  btnSimpan.Enabled := False;
  btnStop.Enabled := True;
  btnStar.Enabled := False;
  edLastNo.Enabled := False;

  stBar.Panels[0].Text := 'Starting timer...';
  UniTimer1.Enabled := True;

end;

procedure TUniFOWorklist.btnStopClick(Sender: TObject);
begin

  edNamaPrinter.Enabled := True;
  btnSimpan.Enabled := True;
  btnStop.Enabled := False;
  btnStar.Enabled := True;
  edLastNo.Enabled := True;
  UniSession.Synchronize();
  UniTimer1.Enabled := False;

  // simpan last no
  if QHdr.FieldByName('no_pendaftaran').AsString <> '' then
    SaveUserParameter('WORKLIST_LASTNO',
      QHdr.FieldByName('no_pendaftaran').AsString);

  stBar.Panels[0].Text := 'Stoped.';
end;

destructor TUniFOWorklist.Destroy;
begin
  FTubeCodes.Free;
  inherited;
end;

initialization

RegisterClass(TUniFOWorklist);

end.
