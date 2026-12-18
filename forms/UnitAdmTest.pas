unit UnitAdmTest;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniEdit, uniBasicGrid, uniDBGrid,
  uniGUIBaseClasses, uniPanel, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf,
  FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt, Data.DB,
  FireDAC.Comp.DataSet, FireDAC.Comp.Client, uniButton, uniLabel,
  uniMultiItem, uniComboBox, uniDBComboBox, uniDBLookupComboBox, uniBitBtn,
  uniSpeedButton, uniCheckBox, uniMemo, uniGroupBox, uniPageControl;

type
  TfrmAdmTest = class(TUniForm)
    UniContainerPanel1: TUniContainerPanel;
    UniDBGrid1: TUniDBGrid;
    UniContainerPanel3: TUniContainerPanel;
    edCariNama: TUniEdit;
    QTubes: TFDQuery;
    DSTubes: TDataSource;
    UniContainerPanel7: TUniContainerPanel;
    cmdExec: TFDCommand;
    UniContainerPanel2: TUniContainerPanel;
    UniLabel1: TUniLabel;
    edNama: TUniEdit;
    UniLabel3: TUniLabel;
    QCek: TFDQuery;
    btnHapus: TUniSpeedButton;
    QTest: TFDQuery;
    DSTest: TDataSource;
    UniSpeedButton1: TUniSpeedButton;
    btnSave: TUniSpeedButton;
    btnHarga: TUniSpeedButton;
    QConTest: TFDQuery;
    dsCon: TDataSource;
    pcAddConf: TUniPageControl;
    tsGeneral: TUniTabSheet;
    tsConTest: TUniTabSheet;
    UniGroupBox1: TUniGroupBox;
    UniContainerPanel4: TUniContainerPanel;
    UniSpeedButton2: TUniSpeedButton;
    UniSpeedButton3: TUniSpeedButton;
    UniDBGrid2: TUniDBGrid;
    UniLabel2: TUniLabel;
    cbTube: TUniDBLookupComboBox;
    UniLabel4: TUniLabel;
    edAbbr: TUniEdit;
    cbConfidential: TUniCheckBox;
    edKode: TUniEdit;
    cbAdaHarga: TUniCheckBox;
    UniTabSheet1: TUniTabSheet;
    UniContainerPanel5: TUniContainerPanel;
    UniDBGrid3: TUniDBGrid;
    QNilaiNormal: TFDQuery;
    dsNilaiNormal: TDataSource;
    UniButton1: TUniButton;
    UniButton2: TUniButton;
    btnNNBaru: TUniButton;
    UniButton4: TUniButton;
    tsLabelTube: TUniTabSheet;
    UniContainerPanel8: TUniContainerPanel;
    UniLabel5: TUniLabel;
    cbLabelTube: TUniDBLookupComboBox;
    UniLabel6: TUniLabel;
    edLabelQty: TUniNumberEdit;
    btnLabelAdd: TUniButton;
    btnLabelDel: TUniButton;
    UniDBGrid4: TUniDBGrid;
    QLabelTube: TFDQuery;
    dsLabelTube: TDataSource;
    QLabelTubeList: TFDQuery;
    dsLabelTubeList: TDataSource;
    procedure UniFormBeforeShow(Sender: TObject);
    procedure edCariNamaChange(Sender: TObject);
    procedure UniDBGrid1CellClick(Column: TUniDBGridColumn);
    procedure btnNNBaruClick(Sender: TObject);
    procedure UniButton2Click(Sender: TObject);
    procedure btnHapusClick(Sender: TObject);
    procedure UniSpeedButton1Click(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnHargaClick(Sender: TObject);
    procedure UniSpeedButton2Click(Sender: TObject);
    procedure btnLabelAddClick(Sender: TObject);
    procedure btnLabelDelClick(Sender: TObject);
    procedure UniDBGrid4CellClick(Column: TUniDBGridColumn);
  private
    { Private declarations }
    FLabelTubeId: Integer;
    procedure LoadView();
    procedure DisplayValue();
    procedure LoadLabelTubes();
    procedure DeleteHargaCallback(Sender: TComponent; Res: Integer);
    procedure DeleteLabelTubeCallback(Sender: TComponent; Res: Integer);
  public
    { Public declarations }
  end;

function frmAdmTest: TfrmAdmTest;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitHarga, UnitSelTest, UnitNilaiNormal;

procedure TfrmAdmTest.btnHargaClick(Sender: TObject);
begin
  frmHarga.test_id := QTest.FieldByName('id').AsString;
  frmHarga.ShowModal;
end;

procedure TfrmAdmTest.btnSaveClick(Sender: TObject);
var
  confidential: Integer;
  ada_harga: string;
begin

  confidential := 0;
  ada_harga := 'N';

  if edKode.Text = '' then
  begin
    ShowMessage('Kode tidak boleh kosong.');
    edKode.SetFocus;
    exit;
  end;
  if edNama.Text = '' then
  begin
    ShowMessage('Nama tidak boleh kosong.');
    edNama.SetFocus;
    exit;
  end;
  // if edHarga.Text = '' then
  // begin
  // ShowMessage('Harga tidak boleh kosong.');
  // edHarga.SetFocus;
  // exit;
  // end;

  if cbTube.Text = '' then
  begin
    ShowMessage('Specimen tidak boleh kosong.');
    cbTube.SetFocus;
    exit;
  end;

  // if edAbbr.Text = '' then
  // begin
  // ShowMessage('Abbreviation tidak boleh kosong.');
  // edAbbr.SetFocus;
  // exit;
  // end;

  if btnSave.Caption = 'Simpan' then
  begin
    if QCek.Active then
      QCek.Active := False;
    QCek.ParamByName('kode').Value := edKode.Text;
    QCek.ParamByName('organisasi_id').AsInteger :=
      StrToIntDef(UniMainModule.OrganisasiId, 0);
    QCek.Active := True;
    if QCek.RecordCount > 0 then
    begin
      ShowMessage('Kode test sudah terpakai [' + QCek.FieldByName('nama')
        .AsString + ']');
      edKode.SetFocus;
      exit;
    end;
    // add new test
    if cmdExec.Active then
      cmdExec.Active := False;
    cmdExec.Params.Clear;
    cmdExec.Params.Add.Name := 'kode';
    cmdExec.Params.Add.Name := 'nama';
    cmdExec.Params.Add.Name := 'organisasi_id';
    cmdExec.CommandText.Text :=
      'INSERT INTO test (id,kode,nama,organisasi_id) VALUES (:kode,:kode,:nama,:organisasi_id)';
    cmdExec.ParamByName('kode').Value := edKode.Text;
    cmdExec.ParamByName('nama').Value := edNama.Text;
    cmdExec.ParamByName('organisasi_id').AsInteger :=
      StrToIntDef(UniMainModule.OrganisasiId, 0);
    cmdExec.execute();
  end;

  // ShowMessage(QTubes.FieldByName('id').AsString);
  // exit;

  if cbConfidential.Checked then
    confidential := 1;

  if cbAdaHarga.Checked then
    ada_harga := 'Y';

  if cmdExec.Active then
    cmdExec.Active := False;
  cmdExec.Params.Clear;
  // // cmdExec.Params.Add.Name := 'id';
  cmdExec.Params.Add.Name := 'kode';
  cmdExec.Params.Add.Name := 'nama';
  // // cmdExec.Params.Add.Name := 'harga';
  cmdExec.Params.Add.Name := 'tube_id';
  cmdExec.Params.Add.Name := 'abbreviation';
  cmdExec.Params.Add.Name := 'flg_confidential';
  cmdExec.Params.Add.Name := 'organisasi_id';
  cmdExec.Params.Add.Name := 'ada_harga';
  // cmdExec.ParamByName('id').Value := edKode.Value;

  // cmdExec.CommandText.Text :=
  // 'delete from test where kode = :kode and organisasi_id = :organisasi_id; insert into test(kode,nama,cetak_nota,ada_harga,tube_id,abbreviation,flg_confidential,organisasi_id) values (:kode,:nama,'
  // + QuotedStr('Y') + ',' + QuotedStr('Y') +
  // ',:tube_id,:abbreviation,:flg_confidential,:organisasi_id); ';
  // cmdExec.CommandText.Text := '';
  // cmdExec.CommandText.Text :=
  // 'update test set tube_id = :tube_id, abbreviation = :abbreviation, nama = :nama, flg_confidential = :flg_confidential where kode = :kode and organisasi_id = :organisasi_id';
  // cmdExec.Prepare();

  cmdExec.CommandText.Text :=
    'update test set tube_id = :tube_id, abbreviation = :abbreviation, nama = :nama, flg_confidential = :flg_confidential, ada_harga = :ada_harga where kode = :kode and organisasi_id = :organisasi_id';

  cmdExec.ParamByName('kode').Value := edKode.Text;
  cmdExec.ParamByName('nama').Value := edNama.Text;
  // cmdExec.ParamByName('harga').Value := edHarga.Value;
  cmdExec.ParamByName('tube_id').AsInteger :=
    QTubes.FieldByName('id').AsInteger;
  cmdExec.ParamByName('abbreviation').Value := edAbbr.Text;
  cmdExec.ParamByName('flg_confidential').Value := confidential;
  cmdExec.ParamByName('ada_harga').Value := ada_harga;
  cmdExec.ParamByName('organisasi_id').AsInteger :=
    StrToIntDef(UniMainModule.OrganisasiId, 0);

  // ShowMessage(cmdExec.CommandText.Text);
  cmdExec.execute();
  LoadView;
  QTest.Refresh;
  DisplayValue;
end;

procedure TfrmAdmTest.DeleteHargaCallback(Sender: TComponent; Res: Integer);
begin
  case Res of
    mrYes:
      begin
        if cmdExec.Active then
          cmdExec.Active := False;
        cmdExec.Params.Clear;
        cmdExec.Params.Add.Name := 'id';
        cmdExec.ParamByName('id').AsInteger :=
          QTest.FieldByName('id').AsInteger;
        cmdExec.CommandText.Text :=
          'delete from harga where test_id::text = cast(:id as text)';
        cmdExec.execute();
        cmdExec.CommandText.Text :=
          'delete from test where id = :id';
        cmdExec.ParamByName('id').AsInteger :=
          QTest.FieldByName('id').AsInteger;
        cmdExec.execute();
        LoadView;
        DisplayValue;
      end;
  end;
end;

procedure TfrmAdmTest.btnHapusClick(Sender: TObject);
begin
  MessageDlg('Hapus : (' + QTest.FieldByName('kode').AsString + '|' +
    QTest.FieldByName('nama').AsString + '|' + QTest.FieldByName('harga')
    .AsString + ') ?', mtConfirmation, mbYesNo, DeleteHargaCallback);

end;

procedure TfrmAdmTest.DisplayValue();
begin

  if QTest.RecordCount > 0 then
  begin
    btnSave.Caption := 'Update';
    edKode.Text := QTest.FieldByName('kode').AsString;
    edNama.Text := QTest.FieldByName('nama').AsString;
    // edHarga.Value := QTest.FieldByName('harga').AsInteger;
    cbTube.ItemIndex := cbTube.Items.IndexOf(QTest.FieldByName('tube')
      .AsString);
    edAbbr.Text := QTest.FieldByName('abbreviation').AsString;
    cbConfidential.Checked := False;
    cbAdaHarga.Checked := False;
    if QTest.FieldByName('flg_confidential').AsInteger > 0 then
      cbConfidential.Checked := True;
    if QTest.FieldByName('ada_harga').AsString = 'Y' then
      cbAdaHarga.Checked := True;

    if QConTest.Active then
      QConTest.Active := False;
    QConTest.ParamByName('test_id').Value := QTest.FieldByName('id').AsString;
    QConTest.Active := True;

    if QNilaiNormal.Active then
      QNilaiNormal.Active := False;
    QNilaiNormal.ParamByName('test_id').Value :=
      QTest.FieldByName('id').AsString;
    QNilaiNormal.Active := True;

    LoadLabelTubes();
  end
  else if QLabelTube.Active then
    QLabelTube.Active := False;

end;

procedure TfrmAdmTest.LoadLabelTubes();
begin
  if QLabelTube.Active then
    QLabelTube.Active := False;
  if (not QTest.Active) or (QTest.RecordCount = 0) then
    exit;
  QLabelTube.ParamByName('test_kode').Value :=
    UpperCase(Trim(QTest.FieldByName('kode').AsString));
  QLabelTube.Active := True;
end;

procedure TfrmAdmTest.edCariNamaChange(Sender: TObject);
begin
  LoadView;
end;

procedure TfrmAdmTest.LoadView();
begin
  if QTest.Active then
    QTest.Active := False;
  QTest.ParamByName('nama').Value := '%' + edCariNama.Text + '%';
  QTest.ParamByName('organisasi_id').Value := UniMainModule.OrganisasiId;
  QTest.Active := True;

end;

function frmAdmTest: TfrmAdmTest;
begin
  Result := TfrmAdmTest(UniMainModule.GetFormInstance(TfrmAdmTest));
end;

procedure TfrmAdmTest.UniButton2Click(Sender: TObject);
begin
  MessageDlg('Hapus : (' + QTest.FieldByName('kode').AsString + '|' +
    QTest.FieldByName('nama').AsString + '|' + QTest.FieldByName('harga')
    .AsString + ') ?', mtConfirmation, mbYesNo, DeleteHargaCallback);

end;

procedure TfrmAdmTest.btnNNBaruClick(Sender: TObject);
begin
//  btnSave.Caption := 'Simpan';
//  edKode.Text := '';
//  edNama.Text := '';
//  // edHarga.Text := '';
//  edAbbr.Text := '';
//  edKode.SetFocus;
frmNilaiNormal.ShowModal;
end;

procedure TfrmAdmTest.UniDBGrid1CellClick(Column: TUniDBGridColumn);
begin
  DisplayValue();
end;

procedure TfrmAdmTest.UniFormBeforeShow(Sender: TObject);
begin
  edCariNama.Clear;
  LoadView();
  DisplayValue();
  if QTubes.Active then
    QTubes.Active := False;
  QTubes.ParamByName('organisasi_id').Value := UniMainModule.OrganisasiId;
  QTubes.Active := True;

  if QLabelTubeList.Active then
    QLabelTubeList.Active := False;
  QLabelTubeList.ParamByName('organisasi_id').Value :=
    UniMainModule.OrganisasiId;
  QLabelTubeList.Active := True;

  edLabelQty.Value := 1;
  pcAddConf.ActivePage := tsGeneral;

  // frmAdmTest.Caption := UniApplication.Cookies.GetCookie('OrganisasiId');
end;

procedure TfrmAdmTest.UniSpeedButton1Click(Sender: TObject);
begin
  btnSave.Caption := 'Simpan';
  edKode.Text := '';
  edNama.Text := '';
  // edHarga.Text := '';
  edAbbr.Text := '';
  edKode.SetFocus;
  if QLabelTube.Active then
    QLabelTube.Active := False;
  cbLabelTube.ItemIndex := -1;
  edLabelQty.Value := 1;
end;

procedure TfrmAdmTest.UniSpeedButton2Click(Sender: TObject);
begin
  frmSelTest.exclude := QTest.FieldByName('id').AsString;
  frmSelTest.parent_test_id := QTest.FieldByName('id').AsString;
  frmSelTest.ShowModal;
end;

procedure TfrmAdmTest.btnLabelAddClick(Sender: TObject);
var
  qty: Integer;
begin
  if (not QTest.Active) or (QTest.RecordCount = 0) then
  begin
    ShowMessage('Pilih test terlebih dahulu.');
    exit;
  end;

  if (cbLabelTube.Text = '') or VarIsNull(cbLabelTube.KeyValue) or
    VarIsEmpty(cbLabelTube.KeyValue) then
  begin
    ShowMessage('Pilih tabung label.');
    cbLabelTube.SetFocus;
    exit;
  end;

  qty := Round(edLabelQty.Value);
  if qty < 1 then
    qty := 1;
  if qty > 99 then
    qty := 99;

  if cmdExec.Active then
    cmdExec.Active := False;
  cmdExec.Params.Clear;
  cmdExec.Params.Add.Name := 'test_kode';
  cmdExec.Params.Add.Name := 'tube_id';
  cmdExec.Params.Add.Name := 'qty';
  cmdExec.CommandText.Text :=
    'insert into test_label_tube (test_kode,tube_id,qty) ' +
    'values (:test_kode,:tube_id,:qty) ' +
    'on conflict (test_kode,tube_id) do update ' +
    'set qty = excluded.qty, updated_at = now()';
  cmdExec.ParamByName('test_kode').Value :=
    UpperCase(Trim(QTest.FieldByName('kode').AsString));
  cmdExec.ParamByName('tube_id').Value := cbLabelTube.KeyValue;
  cmdExec.ParamByName('qty').Value := qty;
  cmdExec.execute();

  LoadLabelTubes();
end;

procedure TfrmAdmTest.DeleteLabelTubeCallback(Sender: TComponent; Res: Integer);
begin
  if Res <> mrYes then
    exit;
  if cmdExec.Active then
    cmdExec.Active := False;
  cmdExec.Params.Clear;
  cmdExec.Params.Add.Name := 'id';
  cmdExec.ParamByName('id').Value := FLabelTubeId;
  cmdExec.CommandText.Text := 'delete from test_label_tube where id = :id';
  cmdExec.execute();
  FLabelTubeId := 0;
  LoadLabelTubes();
end;

procedure TfrmAdmTest.btnLabelDelClick(Sender: TObject);
begin
  if (not QLabelTube.Active) or (QLabelTube.RecordCount = 0) then
    exit;
  FLabelTubeId := QLabelTube.FieldByName('id').AsInteger;
  MessageDlg('Hapus label tabung (' + QLabelTube.FieldByName('tube').AsString +
    ') ?', mtConfirmation, mbYesNo, DeleteLabelTubeCallback);
end;

procedure TfrmAdmTest.UniDBGrid4CellClick(Column: TUniDBGridColumn);
begin
  if QLabelTube.RecordCount = 0 then
    exit;
  cbLabelTube.KeyValue := QLabelTube.FieldByName('tube_id').Value;
  edLabelQty.Value := QLabelTube.FieldByName('qty').AsInteger;
end;

end.
