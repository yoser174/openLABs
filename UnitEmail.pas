unit UnitEmail;

interface

uses
  SysUtils, IdSMTP, IdSSLOpenSSL, IdMessage, IdText, IdAttachmentFile,
  IdExplicitTLSClientServerBase, IdBaseComponent, IdComponent, IdTCPConnection,
  IdTCPClient, IdMessageClient, IdSMTPBase;

type
  TSmtpConfig = record
    Host: string;
    Port: Integer;
    Username: string;
    Password: string;
    SenderName: string;
  end;

function kirim(host: string; port: integer; username: string; password: string;
  name: string; receipt: string; subject: string; body: string;
  attach_file: string): string;
function LoadSmtpConfig(out ACfg: TSmtpConfig; out AErrMsg: string): Boolean;
function SendAndLogHasilEmail(const ACfg: TSmtpConfig; AKirimId: Integer;
  const ANomor, AReceipt, ASubject, ABody, AAttachFile,
  AUserId: string): string;

implementation

uses
  FireDAC.Comp.Client, FireDAC.Stan.Param, MainModule, UnitParameters;

function kirim(host: string; port: integer; username: string; password: string;
  name: string; receipt: string; subject: string; body: string;
  attach_file: string): string;
var
  IdSSLIOHandlerSocket: TIdSSLIOHandlerSocketOpenSSL;
  IdSMTP: TIdSMTP;
  IdMessage: TIdMessage;
  IdText: TIdText;
  Attachment: TIdAttachmentFile;
begin
  IdSSLIOHandlerSocket := TIdSSLIOHandlerSocketOpenSSL.Create();
  IdSMTP := TIdSMTP.Create();
  IdMessage := TIdMessage.Create();

  try
    // Konfigurasi SSL
    IdSSLIOHandlerSocket.SSLOptions.Method := sslvSSLv23;
    IdSSLIOHandlerSocket.SSLOptions.Mode := sslmClient;

    // Konfigurasi SMTP
    IdSMTP.IOHandler := IdSSLIOHandlerSocket;
    IdSMTP.UseTLS := utUseImplicitTLS;
    IdSMTP.AuthType := satDefault;
    IdSMTP.port := port;
    IdSMTP.host := host;
    IdSMTP.username := username;
    IdSMTP.password := password;

    // Konfigurasi pesan
    IdMessage.From.Address := username;
    IdMessage.From.name := name;
    IdMessage.ReplyTo.EMailAddresses := IdMessage.From.Address;
    IdMessage.Recipients.Add.Text := receipt;
    IdMessage.subject := subject;
    IdMessage.Encoding := meMIME;

    // Attachment
    Attachment := TIdAttachmentFile.Create(IdMessage.MessageParts, attach_file);
    if Attachment = nil then
      ;

    // Isi pesan
    IdText := TIdText.Create(IdMessage.MessageParts);
    IdText.body.Add(body);
    IdText.ContentType := 'text/html';

    // Koneksi auth
    try
      IdSMTP.Connect;
      IdSMTP.Authenticate;
    except
      on E: Exception do
      begin
        Result := 'Cannot authenticate: ' + E.Message;
        Exit;
      end;
    end;

    // Kirim pesan
    try
      IdSMTP.Send(IdMessage);
      Result := 'Message sent successfully!';
    except
      on E: Exception do
      begin
        Result := 'Error while sending a message: ' + E.Message;
      end;
    end;
  finally
    FreeAndNil(IdMessage);
    FreeAndNil(IdSSLIOHandlerSocket);
    FreeAndNil(IdSMTP);
  end;
end;

function LoadSmtpConfig(out ACfg: TSmtpConfig; out AErrMsg: string): Boolean;
var
  HasPort: Boolean;
begin
  Result := False;
  AErrMsg := '';
  ACfg.Host := GetGlobalParamChar('MAIL_HOST');
  if ACfg.Host = '' then
  begin
    AErrMsg := 'MAIL_HOST tidak valid atau belum ada, cek konfigurasi parameter.';
    Exit;
  end;

  ACfg.Port := GetGlobalParamNum('MAIL_HOST_PORT', HasPort);
  if not HasPort then
  begin
    AErrMsg := 'MAIL_HOST_PORT tidak valid atau belum ada, cek konfigurasi parameter.';
    Exit;
  end;

  ACfg.Username := GetGlobalParamChar('MAIL_USERNAME');
  if ACfg.Username = '' then
  begin
    AErrMsg := 'MAIL_USERNAME tidak valid atau belum ada, cek konfigurasi parameter.';
    Exit;
  end;

  ACfg.Password := GetGlobalParamChar('MAIL_PASSWORD');
  if ACfg.Password = '' then
  begin
    AErrMsg := 'MAIL_PASSWORD tidak valid atau belum ada, cek konfigurasi parameter.';
    Exit;
  end;

  ACfg.SenderName := GetGlobalParamChar('MAIL_NAME');
  if ACfg.SenderName = '' then
  begin
    AErrMsg := 'MAIL_NAME tidak valid atau belum ada, cek konfigurasi parameter.';
    Exit;
  end;

  Result := True;
end;

function SendAndLogHasilEmail(const ACfg: TSmtpConfig; AKirimId: Integer;
  const ANomor, AReceipt, ASubject, ABody, AAttachFile,
  AUserId: string): string;
var
  StatusCode: Integer;
  Cmd: TFDCommand;
begin
  Result := kirim(ACfg.Host, ACfg.Port, ACfg.Username, ACfg.Password,
    ACfg.SenderName, AReceipt, ASubject, ABody, AAttachFile);

  if Result = 'Message sent successfully!' then
    StatusCode := 1
  else
    StatusCode := 9;

  Cmd := TFDCommand.Create(nil);
  try
    Cmd.Connection := UniMainModule.FDConnection1;

    Cmd.Params.Clear;
    Cmd.Params.Add.Name := 'status';
    Cmd.ParamByName('status').Value := StatusCode;
    Cmd.Params.Add.Name := 'last_update_by';
    Cmd.ParamByName('last_update_by').Value := AUserId;
    if AKirimId > 0 then
    begin
      Cmd.Params.Add.Name := 'id';
      Cmd.ParamByName('id').Value := AKirimId;
      Cmd.CommandText.Text :=
        'update kirim_hasil set status = :status, last_update_by = :last_update_by, last_update = NOW() where id = :id';
    end
    else
    begin
      Cmd.Params.Add.Name := 'nomor';
      Cmd.ParamByName('nomor').Value := ANomor;
      Cmd.CommandText.Text :=
        'update kirim_hasil set status = :status, last_update_by = :last_update_by, last_update = NOW() where nomor = :nomor';
    end;
    Cmd.Execute();

    Cmd.Params.Clear;
    Cmd.Params.Add.Name := 'status';
    Cmd.ParamByName('status').Value := StatusCode;
    Cmd.Params.Add.Name := 'nomor';
    Cmd.ParamByName('nomor').Value := ANomor;
    Cmd.Params.Add.Name := 'deskripsi';
    Cmd.ParamByName('deskripsi').Value := Result;
    Cmd.Params.Add.Name := 'audit_user';
    Cmd.ParamByName('audit_user').Value := AUserId;
    Cmd.CommandText.Text :=
      'insert into kirim_hasil_log(status,nomor,deskripsi,audit_user) ' +
      'VALUES(:status,:nomor,:deskripsi,:audit_user)';
    Cmd.Execute();
  finally
    Cmd.Free;
  end;
end;

end.
