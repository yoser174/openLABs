unit UnitParameters;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics, uniGUIForm,
  uniGUIFrame, MainModule, uniGUIApplication, FireDAC.Comp.Client;

function GetParamsValue(name: string; mode_num: Integer;
  Comp: TComponent): String;
procedure SetParamsValue(name: string; value: String; mode_num: Integer;
  Comp: TComponent);
function GetGlobalParamChar(const AName: string): string;
function GetGlobalParamNum(const AName: string; out AHasValue: Boolean): Integer;
function GetGlobalParamText(const AName: string): string;

implementation

function GetParamsValue(name: string; mode_num: Integer;
  Comp: TComponent): String;
var
  Q: TFDQuery;
begin
  Result := '';
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := UniMainModule.FDConnection1;
    Q.Params.Add.name := 'name';
    Q.Params.Add.name := 'organisasi_id';
    Q.ParamByName('name').value := name;
    Q.ParamByName('organisasi_id').AsInteger :=
      StrToIntDef(UniMainModule.OrganisasiId, 0);
    Q.SQL.Text :=
      'select * from parameters where name = :name and organisasi_id = :organisasi_id ';
    Q.Open;
    if Q.IsEmpty then
      Exit;
    if mode_num = 1 then
      Result := Q.FieldByName('value_num').AsString
    else if mode_num = 0 then
      Result := Q.FieldByName('value_char').AsString
    else
      Result := Q.FieldByName('value_text').AsString;
  finally
    Q.Free;
  end;
end;

procedure SetParamsValue(name: string; value: String; mode_num: Integer;
  Comp: TComponent);
var
  Q: TFDCommand;
begin
  Q := TFDCommand.Create(nil);
  try
    Q.Connection := UniMainModule.FDConnection1;
    Q.Params.Add.name := 'name';
    Q.Params.Add.name := 'value';
    Q.Params.Add.name := 'organisasi_id';
    Q.ParamByName('name').value := name;
    Q.ParamByName('organisasi_id').AsInteger :=
      StrToIntDef(UniMainModule.OrganisasiId, 0);
    if mode_num = 1 then
      Q.ParamByName('value').AsFloat := StrToFloatDef(value, 0)
    else
      Q.ParamByName('value').AsString := value;

    Q.CommandText.Text :=
      'delete from parameters where name = :name and organisasi_id = :organisasi_id ';
    Q.Execute;

    if mode_num = 1 then
      Q.CommandText.Text :=
        'insert parameters(name,value_num,organisasi_id) values (:name,:value,:organisasi_id)'
    else if mode_num = 0 then
      Q.CommandText.Text :=
        'insert parameters(name,value_char,organisasi_id) values (:name,:value,:organisasi_id)'
    else
      Q.CommandText.Text :=
        'insert parameters(name,value_text,organisasi_id) values (:name,:value,:organisasi_id)';
    Q.Execute;
  finally
    Q.Free;
  end;
end;

function QueryGlobalParam(const AName, AField: string; out AHasValue: Boolean): Variant;
var
  Q: TFDQuery;
begin
  AHasValue := False;
  Result := Unassigned;
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := UniMainModule.FDConnection1;
    Q.Params.Add.name := 'name';
    Q.ParamByName('name').value := AName;
    Q.SQL.Text := 'SELECT ' + AField + ' FROM parameters WHERE name = :name';
    Q.Open;
    if (not Q.IsEmpty) and (not Q.FieldByName(AField).IsNull) and
      (Q.FieldByName(AField).AsString <> '') then
    begin
      AHasValue := True;
      Result := Q.FieldByName(AField).Value;
    end;
  finally
    Q.Free;
  end;
end;

function GetGlobalParamChar(const AName: string): string;
var
  HasVal: Boolean;
  Val: Variant;
begin
  Result := '';
  Val := QueryGlobalParam(AName, 'value_char', HasVal);
  if HasVal then
    Result := VarToStr(Val);
end;

function GetGlobalParamNum(const AName: string; out AHasValue: Boolean): Integer;
var
  Val: Variant;
begin
  Result := 0;
  Val := QueryGlobalParam(AName, 'value_num', AHasValue);
  if AHasValue then
    Result := StrToIntDef(VarToStr(Val), 0);
end;

function GetGlobalParamText(const AName: string): string;
var
  HasVal: Boolean;
  Val: Variant;
begin
  Result := '';
  Val := QueryGlobalParam(AName, 'value_text', HasVal);
  if HasVal then
    Result := VarToStr(Val);
end;

end.
