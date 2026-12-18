unit UnitGantiPassword;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniPanel, uniButton, uniEdit, uniGUIBaseClasses,
  uniLabel, FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Error,
  FireDAC.Stan.Param, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Stan.Async, FireDAC.Comp.Client, FireDAC.DApt, Data.DB,
  FireDAC.Comp.DataSet;

type
  TfrmGantiPassword = class(TUniForm)
    pnlCaption: TUniPanel;
    lblCaption: TUniLabel;
    pnlFields: TUniPanel;
    UniLabel1: TUniLabel;
    edUser: TUniEdit;
    UniLabel3: TUniLabel;
    edPassLama: TUniEdit;
    UniLabel4: TUniLabel;
    edPassBaru: TUniEdit;
    UniLabel5: TUniLabel;
    edPassKonfirm: TUniEdit;
    UniButton1: TUniButton;
    UniButton2: TUniButton;
    updQuery: TFDQuery;
    procedure UniButton2Click(Sender: TObject);
    procedure UniFormAfterShow(Sender: TObject);
    procedure UniButton1Click(Sender: TObject);
  private
    { Private declarations }
  public
    { Public declarations }
  end;

function frmGantiPassword: TfrmGantiPassword;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitOpenLabsBrand;

function frmGantiPassword: TfrmGantiPassword;
begin
  Result := TfrmGantiPassword(UniMainModule.GetFormInstance(TfrmGantiPassword));
end;

procedure TfrmGantiPassword.UniButton1Click(Sender: TObject);
begin
  if edPassLama.Text = '' then
  begin
    MessageDlg('Password lama perlu diisi.', mtWarning, [mbOK]);
    edPassLama.SetFocus;
    Exit;
  end;
  if edPassBaru.Text = '' then
  begin
    MessageDlg('Password baru perlu diisi.', mtWarning, [mbOK]);
    edPassBaru.SetFocus;
    Exit;
  end;
  if edPassKonfirm.Text = '' then
  begin
    MessageDlg('Password konfirmasi perlu diisi.', mtWarning, [mbOK]);
    edPassKonfirm.SetFocus;
    Exit;
  end;
  if edPassBaru.Text <> edPassKonfirm.Text then
  begin
    MessageDlg('Password konfirmasi tidak cocok dengan password baru.',
      mtError, [mbOK]);
    edPassKonfirm.SetFocus;
    Exit;
  end;

  if updQuery.Active then
    updQuery.Active := False;
  updQuery.ParamByName('pass_lama').Value := edPassLama.Text;
  updQuery.ParamByName('pass_baru').Value := edPassBaru.Text;
  updQuery.ParamByName('user_id').AsInteger :=
    StrToIntDef(UniMainModule.UserId, 0);
  updQuery.ExecSQL;

  if updQuery.RowsAffected > 0 then
  begin
    MessageDlg('Password sudah berhasil diubah.', mtInformation, [mbOK]);
    Close;
  end
  else
  begin
    MessageDlg('Gagal mengubah password. Periksa password lama Anda.',
      mtError, [mbOK]);
    edPassLama.SetFocus;
  end;
end;

procedure TfrmGantiPassword.UniButton2Click(Sender: TObject);
begin
  Close;
end;

procedure TfrmGantiPassword.UniFormAfterShow(Sender: TObject);
begin
  UniSession.AddJS(
    'try {' +
    '  var b1 = document.getElementById("' + UniButton1.JSName + '_id");' +
    '  if (b1) { b1.classList.add("sf-btn-primary"); b1.style.backgroundImage="none"; b1.style.backgroundColor="' + OL_PRIMARY_HEX + '"; b1.style.borderColor="' + OL_PRIMARY_BORDER_HEX + '"; }' +
    '  var s1 = document.getElementById("' + UniButton1.JSName + '_id-btnInnerEl");' +
    '  if (s1) { s1.style.color="#ffffff"; }' +
    '  var b2 = document.getElementById("' + UniButton2.JSName + '_id");' +
    '  if (b2) { b2.classList.add("sf-btn-primary"); b2.style.backgroundImage="none"; b2.style.backgroundColor="' + OL_PRIMARY_HEX + '"; b2.style.borderColor="' + OL_PRIMARY_BORDER_HEX + '"; }' +
    '  var s2 = document.getElementById("' + UniButton2.JSName + '_id-btnInnerEl");' +
    '  if (s2) { s2.style.color="#ffffff"; }' +
    '} catch(e) {}'
  );
  edUser.Text := UniMainModule.UserName;
  edPassLama.Clear;
  edPassBaru.Clear;
  edPassKonfirm.Clear;
  edPassLama.SetFocus;
end;

end.
