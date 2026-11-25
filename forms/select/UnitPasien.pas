unit UnitPasien;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniBasicGrid, uniDBGrid, uniButton, uniEdit,
  uniLabel, uniGUIBaseClasses, uniPanel, FireDAC.Stan.Intf, FireDAC.Stan.Option,
  FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf,
  FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt, Data.DB,
  FireDAC.Comp.DataSet, FireDAC.Comp.Client, Vcl.Imaging.jpeg, uniGUIFrame;

type
  TfrmPasien = class(TUniForm)
    UniContainerPanel1: TUniContainerPanel;
    UniContainerPanel3: TUniContainerPanel;
    UniLabel1: TUniLabel;
    edText: TUniEdit;
    grdPasien: TUniDBGrid;
    QPasien: TFDQuery;
    DSPasien: TDataSource;
    UniContainerPanel2: TUniContainerPanel;
    UniButton2: TUniButton;
    UniButton3: TUniButton;
    QEditPasien: TFDQuery;
    procedure edTextKeyPress(Sender: TObject; var Key: Char);
    procedure UniButton1Click(Sender: TObject);
    procedure UniButton2Click(Sender: TObject);
    procedure UniButton3Click(Sender: TObject);
    procedure grdPasienDblClick(Sender: TObject);
  private
    { Private declarations }
  public
    { Public declarations }
    call_form: string;
    pasien_id: integer;
  end;

function frmPasien: TfrmPasien;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitPasienBaru, PatologiAnatomiCase;

function frmPasien: TfrmPasien;
begin
  Result := TfrmPasien(UniMainModule.GetFormInstance(TfrmPasien));
end;

procedure TfrmPasien.edTextKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
  begin
    if length(edText.Text) < 1 then
    begin
      ShowMessage('Pencarian minimum 1 huruf/angka');
      exit;
    end;
    ShowMask('Loading');
    UniSession.Synchronize();
    // find pasien
    if QPasien.Active then
      QPasien.Active := False;
    QPasien.ParamByName('cari').Value := '%' + edText.Text + '%';
    QPasien.ParamByName('organisasi_id').Value :=
      UniMainModule.OrganisasiId;
    QPasien.Active := True;

    HideMask();
    grdPasien.SetFocus;
  end;
end;

procedure TfrmPasien.grdPasienDblClick(Sender: TObject);
begin
  pasien_id := QPasien.FieldByName('id').AsInteger;
  Self.ModalResult := mrOK;

  Close;
end;

procedure TfrmPasien.UniButton1Click(Sender: TObject);
begin
  if length(edText.Text) < 3 then
  begin
    ShowMessage('Pencarian minimum 3 huruf/angka');
    exit;
  end;
  // find pasien
  if QPasien.Active then
    QPasien.Active := False;
  QPasien.SQL.Text := 'select p.id,p.jenis_kelamin_id,CONCAT(pf.nama,' +
    QuotedStr(' ') +
    ', p.nama) nama,k.nama kelamin,p.telepon,p.hp,p.noreg,p.wilayah,CONCAT(p.telepon,'
    + QuotedStr('/') +
    ',p.hp) tlp,p.alamat, CONCAT(EXTRACT(YEAR FROM age(now(), p.tanggal_lahir))::int,'
    + QuotedStr(' th ') +
    ',EXTRACT(MONTH FROM age(now(), p.tanggal_lahir))::int % 12,' + QuotedStr(' bl ')
    + ',FLOOR( EXTRACT(DAY FROM age(now(), p.tanggal_lahir))::int % 30.4375 )) as umur, p.catatan, p.email  '
    + 'from pasien p, prefix pf, jenis_kelamin k where p.prefix_id = pf.id ' +
    'and p.jenis_kelamin_id=k.id and p.alamat like ' +
    QuotedStr('%' + edText.Text + '%') + ' order by p.nama';
  QPasien.Active := True;
  grdPasien.SetFocus;
end;

procedure TfrmPasien.UniButton2Click(Sender: TObject);
begin
  frmPasienBaru.call_form := 'pasien';
  frmPasienBaru.ShowModal;
end;

procedure TfrmPasien.UniButton3Click(Sender: TObject);
begin
  if QPasien.Active and (not QPasien.IsEmpty) then
    frmPasienBaru.LoadPatientForEdit(QPasien.FieldByName('id').AsString,
      'pasien');
end;

end.
