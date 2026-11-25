unit UnitDbConfig;

interface

uses
  FireDAC.Comp.Client;

type
  TDbConfig = record
    Host: string;
    Port: Integer;
    DatabaseName: string;
    UserName: string;
    Password: string;
    VendorLib: string;
  end;

function DbIniFileName: string;
function ReadDbConfig: TDbConfig;
procedure ApplyDbConfig(const AConfig: TDbConfig; AConnection: TFDConnection);
procedure DbLog(const Msg: string);

implementation

uses
  System.SysUtils, System.IniFiles, FireDAC.Stan.Intf, FireDAC.Stan.Option;

const
  DB_SECTION       = 'Db';
  DEFAULT_HOST     = '127.0.0.1';
  DEFAULT_PORT     = 5433;
  DEFAULT_DATABASE = 'openlab';
  DEFAULT_USER     = 'lis_app';

function DbIniFileName: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + 'OpenLab.ini';
end;

function ReadDbConfig: TDbConfig;
var
  Ini: TIniFile;
begin
  Result.Host         := DEFAULT_HOST;
  Result.Port         := DEFAULT_PORT;
  Result.DatabaseName := DEFAULT_DATABASE;
  Result.UserName     := DEFAULT_USER;
  Result.Password     := '';
  Result.VendorLib    := '';

  Ini := TIniFile.Create(DbIniFileName);
  try
    Result.Host         := Trim(Ini.ReadString(DB_SECTION, 'Host', Result.Host));
    Result.Port         := Ini.ReadInteger(DB_SECTION, 'Port', Result.Port);
    Result.DatabaseName := Trim(Ini.ReadString(DB_SECTION, 'Database', Result.DatabaseName));
    Result.UserName     := Trim(Ini.ReadString(DB_SECTION, 'User', Result.UserName));
    Result.Password     := Ini.ReadString(DB_SECTION, 'Password', '');
    Result.VendorLib    := Trim(Ini.ReadString(DB_SECTION, 'VendorLib', ''));
  finally
    Ini.Free;
  end;

  if Result.Password = '' then
    raise Exception.CreateFmt('Password database belum diisi. Lengkapi [%s] Password di %s',
      [DB_SECTION, DbIniFileName]);
end;

procedure DbLog(const Msg: string);
var
  F: TextFile;
begin
  try
    AssignFile(F, ExtractFilePath(ParamStr(0)) + 'dbconfig.log');
    if FileExists(ExtractFilePath(ParamStr(0)) + 'dbconfig.log') then
      Append(F)
    else
      Rewrite(F);
    try
      WriteLn(F, FormatDateTime('yyyy-mm-dd hh:nn:ss', Now), ' ', Msg);
    finally
      CloseFile(F);
    end;
  except
    // logging must never break the app
  end;
end;

procedure ApplyDbConfig(const AConfig: TDbConfig; AConnection: TFDConnection);
begin
  DbLog(Format('ApplyDbConfig conn=%p name=%s', [Pointer(AConnection), AConnection.Name]));
  AConnection.Close;
  AConnection.LoginPrompt := False;
  AConnection.DriverName := 'PG';
  AConnection.Params.Clear;
  AConnection.Params.Add('DriverID=PG');
  AConnection.Params.Add('Host=' + AConfig.Host);
  AConnection.Params.Add('Port=' + IntToStr(AConfig.Port));
  AConnection.Params.Add('Database=' + AConfig.DatabaseName);
  AConnection.Params.Add('User_Name=' + AConfig.UserName);
  AConnection.Params.Add('Password=' + AConfig.Password);
  DbLog(Format('Params after apply: count=%d driverID=%s host=%s',
    [AConnection.Params.Count, AConnection.Params.Values['DriverID'],
     AConnection.Params.Values['Host']]));

  // PG returns varchar/text as ftWideString; persistent TStringField definitions
  // (inherited from the MySQL build) require ftString. Timestamps must map to
  // TDateTimeField, not TSQLTimeStampField. Note: a dtWideMemo -> dtAnsiString
  // rule makes FireDAC reject the whole rule set ("Data type conversion is not
  // supported"), so memo columns are cast to varchar in the affected queries.
  AConnection.FormatOptions.OwnMapRules := True;
  AConnection.FormatOptions.MapRules.Clear;
  with AConnection.FormatOptions.MapRules.Add do
  begin
    SourceDataType := dtWideString;
    TargetDataType := dtAnsiString;
  end;
  with AConnection.FormatOptions.MapRules.Add do
  begin
    SourceDataType := dtDateTimeStamp;
    TargetDataType := dtDateTime;
  end;
end;

end.
