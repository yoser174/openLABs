unit UnitCariPasien;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics, Jpeg,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniBasicGrid, uniDBGrid, uniButton, uniEdit,
  uniLabel, uniGUIBaseClasses, uniPanel, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf,
  FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt, Data.DB,
  FireDAC.Comp.DataSet, FireDAC.Comp.Client;

type
  TfrmCariPasien = class(TUniForm)
    UniPanel1: TUniPanel;
    UniLabel1: TUniLabel;
    edText: TUniEdit;
    btnCari: TUniButton;
    UniPanel2: TUniPanel;
    grdPasien: TUniDBGrid;
    btnPilih: TUniButton;
    UniButton3: TUniButton;
    btnExit: TUniButton;
    QPasien: TFDQuery;
    DSPasien: TDataSource;
    btnNoKTP: TUniButton;
    QFoto: TFDQuery;
    procedure UniFormShow(Sender: TObject);
    procedure btnExitClick(Sender: TObject);
    procedure UniFormKeyDown(Sender: TObject; var Key: Word;
      Shift: TShiftState);
    procedure edTextKeyPress(Sender: TObject; var Key: Char);
    procedure grdPasienKeyDown(Sender: TObject; var Key: Word;
      Shift: TShiftState);
    procedure btnPilihClick(Sender: TObject);
    procedure UniButton3Click(Sender: TObject);
    procedure btnCariClick(Sender: TObject);
    procedure btnNoKTPClick(Sender: TObject);
  private
    procedure SearchPasienByFilter(const AWhereExpr: string;
      AUseMask: Boolean = False);
  public
  var
    call_form: string;
  end;

function frmCariPasien: TfrmCariPasien;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitFODaftar, UnitPasienBaru,
  UnitFOHomeService, UnitPendaftaran, UnitHomeService, UnitUtils,
  UnitPasienService, ServerModule;

function frmCariPasien: TfrmCariPasien;
begin
  Result := TfrmCariPasien(UniMainModule.GetFormInstance(TfrmCariPasien));
end;

procedure TfrmCariPasien.SearchPasienByFilter(const AWhereExpr: string;
  AUseMask: Boolean);
begin
  if Length(edText.Text) < 3 then
  begin
    ShowMessage('Pencarian minimum 3 huruf/angka');
    Exit;
  end;

  if AUseMask then
  begin
    ShowMask('Loading');
    UniSession.Synchronize();
  end;
  try
    if QPasien.Active then
      QPasien.Active := False;
    QPasien.SQL.Text :=
      'select p.id,p.jenis_kelamin_id,CONCAT(pf.nama,' + QuotedStr(' ') +
      ', p.nama) nama,k.nama kelamin,p.telepon,p.hp,p.noreg,p.wilayah,CONCAT(p.telepon,' +
      QuotedStr('/') + ',p.hp) tlp,p.alamat,p.no_ktp, CONCAT(EXTRACT(YEAR FROM age(now(), p.tanggal_lahir))::int,' +
      QuotedStr(' th ') + ',EXTRACT(MONTH FROM age(now(), p.tanggal_lahir))::int % 12,' +
      QuotedStr(' bl ') + ',FLOOR( EXTRACT(DAY FROM age(now(), p.tanggal_lahir))::int % 30.4375 )) as umur, p.catatan, p.email ' +
      'from pasien p, prefix pf, jenis_kelamin k where p.prefix_id = pf.id ' +
      'and p.jenis_kelamin_id=k.id and ' + AWhereExpr + ' order by p.nama';
    QPasien.Active := True;
  finally
    if AUseMask then
      HideMask();
  end;
  grdPasien.SetFocus;
end;

procedure TfrmCariPasien.btnCariClick(Sender: TObject);
begin
  SearchPasienByFilter('p.alamat like ' + QuotedStr('%' + edText.Text + '%'));
end;

procedure TfrmCariPasien.btnExitClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmCariPasien.edTextKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
    SearchPasienByFilter('CONCAT(p.nama,p.telepon,p.hp) like ' +
      QuotedStr('%' + edText.Text + '%'), True);
end;

procedure TfrmCariPasien.grdPasienKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if Key = VK_RETURN then
    btnPilihClick(self);
end;

procedure TfrmCariPasien.btnPilihClick(Sender: TObject);
begin
  if QPasien.Active and (QPasien.RecordCount > 0) then
  begin
    ShowMask('Loading');
    UniSession.Synchronize();
    try
      if QFoto.Active then
        QFoto.Active := False;
      QFoto.SQL.Text := 'select * from pasien_photo where pasien_id = ' +
        QPasien.FieldByName('id').AsString;
      QFoto.Active := True;

      if call_form = 'home_service' then
      begin
        frmFOHomeService.edPasienId.Text := QPasien.FieldByName('id').AsString;
        frmFOHomeService.edNama.Text := QPasien.FieldByName('nama').AsString;
        frmFOHomeService.edKelamin.Text := QPasien.FieldByName('kelamin').AsString;
        frmFOHomeService.edUmur.Text := QPasien.FieldByName('umur').AsString;
        frmFOHomeService.edAlamat.Text := QPasien.FieldByName('alamat').AsString;
        frmFOHomeService.edTelepon.Text := QPasien.FieldByName('tlp').AsString;
        frmFOHomeService.edNoReg.Text := QPasien.FieldByName('noreg').AsString;
        frmFOHomeService.btnSave.Enabled := True;
      end
      else if call_form = 'home_service_legacy' then
      begin
        frmHomeService.edPasienId.Text := QPasien.FieldByName('id').AsString;
        frmHomeService.edNama.Text := QPasien.FieldByName('nama').AsString;
        frmHomeService.edKelamin.Text := QPasien.FieldByName('kelamin').AsString;
        frmHomeService.edUmur.Text := QPasien.FieldByName('umur').AsString;
        frmHomeService.edAlamat.Text := QPasien.FieldByName('alamat').AsString;
        frmHomeService.edTelepon.Text := QPasien.FieldByName('tlp').AsString;
        frmHomeService.edNoReg.Text := QPasien.FieldByName('noreg').AsString;
      end
      else if call_form = 'pendaftaran_legacy' then
      begin
        frmPendaftaran.edNama.Text := QPasien.FieldByName('nama').AsString;
        frmPendaftaran.edKelamin.Text := QPasien.FieldByName('kelamin').AsString;
        frmPendaftaran.edUmur.Text := QPasien.FieldByName('umur').AsString;
        frmPendaftaran.edAlamat.Text := QPasien.FieldByName('alamat').AsString;
        frmPendaftaran.edTelp.Text := QPasien.FieldByName('telepon').AsString;
        frmPendaftaran.edHp.Text := QPasien.FieldByName('hp').AsString;
        frmPendaftaran.edPatientID.Text := QPasien.FieldByName('noreg').AsString;
        frmPendaftaran.edPasienId.Text := QPasien.FieldByName('id').AsString;
        frmPendaftaran.edJenisKelaminId.Text :=
          QPasien.FieldByName('jenis_kelamin_id').AsString;
      end
      else if call_form = 'register_mcu' then
      begin
        // Placeholder preserved for batch MCU registration
      end
      else
      begin
        frmFODaftar.imFotoPasien.Picture.LoadFromFile(
          UniServerModule.FilesFolderPath + 'foto-kosong.jpg');
        frmFODaftar.edNama.Text := QPasien.FieldByName('nama').AsString;
        frmFODaftar.edKelamin.Text := QPasien.FieldByName('kelamin').AsString;
        frmFODaftar.edUmur.Text := QPasien.FieldByName('umur').AsString;
        frmFODaftar.edAlamat.Text := QPasien.FieldByName('alamat').AsString;
        frmFODaftar.edTelp.Text := QPasien.FieldByName('telepon').AsString;
        frmFODaftar.edHp.Text := QPasien.FieldByName('hp').AsString;
        frmFODaftar.edPatientID.Text := QPasien.FieldByName('noreg').AsString;
        frmFODaftar.edPasienId.Text := QPasien.FieldByName('id').AsString;
        frmFODaftar.edJenisKelaminId.Text :=
          QPasien.FieldByName('jenis_kelamin_id').AsString;
        frmFODaftar.jenis_kelamin_id :=
          QPasien.FieldByName('jenis_kelamin_id').AsString;
        frmFODaftar.edHasilEmail.Text := QPasien.FieldByName('email').AsString;
        frmFODaftar.edHasilWa.Text := QPasien.FieldByName('hp').AsString;
        frmFODaftar.mmCatatanPasien.Lines.Text :=
          QPasien.FieldByName('catatan').AsString;

        frmFODaftar.pcPasien.Pages[0].TabVisible := True;
        frmFODaftar.pcPasien.Pages[1].TabVisible := True;
        frmFODaftar.pcPasien.Pages[2].TabVisible := True;

        LoadPatientHistoryTree(QPasien.FieldByName('id').AsString,
          frmFODaftar.tvHistori);

        if QFoto.RecordCount > 0 then
          LoadJpegBlobToImage(QFoto.FieldByName('photo'), QFoto,
            frmFODaftar.imFotoPasien);
      end;
    finally
      HideMask();
    end;
    Close;
  end;
end;

procedure TfrmCariPasien.btnNoKTPClick(Sender: TObject);
begin
  SearchPasienByFilter('p.no_ktp like ' + QuotedStr('%' + edText.Text + '%'));
end;

procedure TfrmCariPasien.UniButton3Click(Sender: TObject);
begin
  frmPasienBaru.call_form := call_form;
  frmPasienBaru.ShowModal;
end;

procedure TfrmCariPasien.UniFormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if Key = VK_F1 then
    btnPilihClick(self);
  if Key = VK_F2 then
    UniButton3Click(self);
  if Key = VK_F3 then
    btnExitClick(self);
  if Key = VK_F4 then
    btnCariClick(self);
  if Key = VK_F5 then
    btnNoKTPClick(self);
  if Key = VK_ESCAPE then
    Close;
end;

procedure TfrmCariPasien.UniFormShow(Sender: TObject);
begin
  edText.SetFocus;
end;

end.
