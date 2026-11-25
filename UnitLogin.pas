unit UnitLogin;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIRegClasses, uniGUIForm, uniPanel, uniGUIBaseClasses,
  uniButton, uniEdit, uniLabel, uniImage,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Stan.Async, FireDAC.DApt, Data.DB,
  FireDAC.Comp.DataSet, FireDAC.Comp.Client;

type
  TUniLoginForm1 = class(TUniLoginForm)
    imgTop: TUniImage;
    lblProductHtml: TUniLabel;
    UniLabel1: TUniLabel;
    edUser: TUniEdit;
    UniLabel2: TUniLabel;
    edPass: TUniEdit;
    btnLogin: TUniButton;
    UniButton1: TUniButton;
    qLogin: TFDQuery;
    procedure UniLoginFormCreate(Sender: TObject);
    procedure btnLoginClick(Sender: TObject);
    procedure UniButton1Click(Sender: TObject);
    procedure UniLoginFormAfterShow(Sender: TObject);
    procedure edUserKeyPress(Sender: TObject; var Key: Char);
    procedure edPassKeyPress(Sender: TObject; var Key: Char);
  private
    { Private declarations }
  public
    { Public declarations }
  end;

function UniLoginForm1: TUniLoginForm1;

implementation

{$R *.dfm}

uses
  uniGUIVars, MainModule, uniGUIApplication, Main, UnitDbConfig,
  UnitOpenLabsBrand;

function UniLoginForm1: TUniLoginForm1;
begin
  Result := TUniLoginForm1(UniMainModule.GetFormInstance(TUniLoginForm1));
end;

procedure TUniLoginForm1.UniLoginFormCreate(Sender: TObject);
begin
  Caption := 'Logon';
  qLogin.Connection := UniMainModule.FDConnection1;
  imgTop.ClientEvents.UniEvents.Values['beforeInit'] :=
    BuildBeforeInitHtmlJs(BuildOpenLabsTopWaveSvg('olLoginTopWave', imgTop.Width, imgTop.Height), True);
  lblProductHtml.Caption :=
    '<div style="display:flex;align-items:center;justify-content:space-between;' +
    'padding:8px 26px 4px 26px;box-sizing:border-box;">' +
    '<div>' +
    '<div style="font-family:Arial,Helvetica,sans-serif;font-size:21px;font-weight:bold;' +
    'color:' + OL_DARK_INK_HEX + ';letter-spacing:-0.2px;line-height:1.2;">' +
    OL_PRODUCT_NAME + '</div>' +
    '<div style="font-family:''Times New Roman'',Georgia,serif;font-style:italic;' +
    'font-size:17px;color:' + OL_DARK_INK_HEX + ';margin-top:2px;">' +
    'Version 0.1.19</div>' +
    '</div>' +
    BuildOpenLabsLogoSvg('olLoginProdLogo', 142, 38) +
    '</div>';
end;

procedure TUniLoginForm1.edPassKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
    btnLoginClick(Self);
end;

procedure TUniLoginForm1.edUserKeyPress(Sender: TObject; var Key: Char);
begin
  if Ord(Key) = VK_RETURN then
    edPass.SetFocus;
end;

procedure TUniLoginForm1.UniButton1Click(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TUniLoginForm1.btnLoginClick(Sender: TObject);
var
  user_id, user_profile_id, errMsg: string;
begin
  if Trim(edUser.Text) = '' then
  begin
    ShowMessage('Silakan masukkan username terlebih dahulu.');
    edUser.SetFocus;
    Exit;
  end;

  if edPass.Text = '' then
  begin
    ShowMessage('Silakan masukkan password terlebih dahulu.');
    edPass.SetFocus;
    Exit;
  end;

  errMsg := '';
  ShowMask('Memeriksa akun...');
  UniSession.Synchronize();
  try
    try
      if qLogin.Active then
        qLogin.Active := False;
      qLogin.SQL.Text := 'select id,user_profile_id from aguser where user_name =' +
        QuotedStr(Trim(edUser.Text)) +
        ' and password = ''*'' || upper(encode(digest(digest(cast(' +
        QuotedStr(edPass.Text) + ' as text),''sha1''),''sha1''),''hex''))' +
        ' and flg_aktif = ' + QuotedStr('Y') + '';
      qLogin.Active := True;

      if qLogin.RecordCount > 0 then
      begin
        user_id := qLogin.FieldByName('id').AsString;
        user_profile_id := qLogin.FieldByName('user_profile_id').AsString;

        // lokasi default user
        if qLogin.Active then
          qLogin.Active := False;
        qLogin.SQL.Text :=
          ' SELECT organisasi.id organisasi_id,organisasi.nama organisasi,lokasi.id lokasi_id,lokasi.nama lokasi ' +
          'FROM aguser_lokasi LEFT JOIN lokasi ON aguser_lokasi.lokasi_id = lokasi.id ' +
          ' LEFT JOIN organisasi ON lokasi.organisasi_id = organisasi.id WHERE user_id = ' +
          QuotedStr(user_id) + ' AND is_default = 1 ';
        qLogin.Active := True;

        UniMainModule.SetSessionContext(
          user_id,
          Trim(edUser.Text),
          user_profile_id,
          qLogin.FieldByName('organisasi_id').AsString,
          qLogin.FieldByName('organisasi').AsString,
          qLogin.FieldByName('lokasi_id').AsString,
          qLogin.FieldByName('lokasi').AsString
        );
        ModalResult := mrOK;
        Exit;
      end
      else
      begin
        errMsg := 'Username atau password tidak valid.';
      end;
    except
      on E: Exception do
      begin
        errMsg := 'Gagal terhubung ke database: ' + E.Message;
        if qLogin.Connection <> nil then
          DbLog(Format('login fail conn=%p driver=%s params=%d paramsDriver=%s',
            [Pointer(qLogin.Connection), qLogin.Connection.DriverName,
             qLogin.Connection.Params.Count,
             qLogin.Connection.Params.Values['DriverID']]))
        else
          DbLog('login fail: qLogin.Connection = nil');
      end;
    end;
  finally
    HideMask;
  end;

  if errMsg <> '' then
  begin
    ShowMessage(errMsg);
    edPass.SelectAll;
    edPass.SetFocus;
  end;
end;

procedure TUniLoginForm1.UniLoginFormAfterShow(Sender: TObject);
begin
  UniSession.AddJS(
    'try {' +
    '  var b1 = document.getElementById("' + btnLogin.JSName + '_id");' +
    '  if (b1) { b1.classList.add("sf-btn-primary"); b1.style.backgroundImage="none"; b1.style.backgroundColor="' + OL_PRIMARY_HEX + '"; b1.style.borderColor="' + OL_PRIMARY_BORDER_HEX + '"; }' +
    '  var s1 = document.getElementById("' + btnLogin.JSName + '_id-btnInnerEl");' +
    '  if (s1) { s1.style.color="#ffffff"; }' +
    '  var b2 = document.getElementById("' + UniButton1.JSName + '_id");' +
    '  if (b2) { b2.classList.add("sf-btn-primary"); b2.style.backgroundImage="none"; b2.style.backgroundColor="' + OL_PRIMARY_HEX + '"; b2.style.borderColor="' + OL_PRIMARY_BORDER_HEX + '"; }' +
    '  var s2 = document.getElementById("' + UniButton1.JSName + '_id-btnInnerEl");' +
    '  if (s2) { s2.style.color="#ffffff"; }' +
    '} catch(e) {}'
  );
  if Trim(edUser.Text) <> '' then
    edPass.SetFocus
  else
    edUser.SetFocus;
end;

initialization

RegisterAppFormClass(TUniLoginForm1);

end.
