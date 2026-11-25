unit UnitDBHelper;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics, Data.DB,
  uniGUIForm, uniGUIFrame, MainModule, uniGUIApplication, FireDAC.Comp.Client;

function GetLastInsertId(Comp: TComponent = nil): Integer;
procedure RefreshDataSet(ADataSet: TDataSet);

implementation

function GetLastInsertId(Comp: TComponent): Integer;
var
  Q: TFDQuery;
begin
  Q := TFDQuery.Create(nil);
  try
    Q.Connection := UniMainModule.FDConnection1;
    Q.SQL.Text := 'SELECT lastval() AS last_id';
    Q.Open;
    Result := Q.FieldByName('last_id').AsInteger;
  finally
    Q.Free;
  end;
end;

procedure RefreshDataSet(ADataSet: TDataSet);
begin
  if ADataSet = nil then
    Exit;
  if ADataSet.Active then
    ADataSet.Active := False;
  ADataSet.Active := True;
end;

end.
