unit UnitOrderService;

interface

uses
  SysUtils, FireDAC.Comp.Client, uniStringGrid;

type
  TDeliveryOption = record
    Enabled: Boolean;
    Metode: string;
    Data: string;
    LogText: string;
  end;

procedure SaveOrderDeliveryOptions(ACmd: TFDCommand; AHeaderId: Integer;
  const AOptions: array of TDeliveryOption; AOnLog: TProc<string> = nil);
procedure SaveOrderInterviews(ACmd: TFDCommand; AHeaderId: Integer;
  AGrid: TUniStringGrid; const AUserId: string; AOnLog: TProc<string> = nil);
function NextPenomoranCode(AQry: TFDQuery; ACmd: TFDCommand;
  const APf1Col, APf2Col, ALenCol, AMaxCol, AResetCol, ALastCol,
  AOrgId: string; AEvalPf1AsSql: Boolean): string;

implementation

uses
  FireDAC.Stan.Param;

procedure SaveOrderDeliveryOptions(ACmd: TFDCommand; AHeaderId: Integer;
  const AOptions: array of TDeliveryOption; AOnLog: TProc<string>);
var
  I: Integer;
begin
  for I := Low(AOptions) to High(AOptions) do
  begin
    if not AOptions[I].Enabled then
      Continue;

    ACmd.Params.Clear;
    ACmd.Params.Add.Name := 'header_id';
    ACmd.ParamByName('header_id').Value := AHeaderId;
    ACmd.Params.Add.Name := 'metode';
    ACmd.Params.Add.Name := 'data';
    ACmd.CommandText.Text :=
      'INSERT INTO order_pengiriman_hasil (header_id,metode,data) VALUES (:header_id,:metode,:data)';
    ACmd.ParamByName('metode').Value := AOptions[I].Metode;
    ACmd.ParamByName('data').Value := AOptions[I].Data;
    ACmd.Execute();

    if Assigned(AOnLog) and (AOptions[I].LogText <> '') then
      AOnLog(AOptions[I].LogText);
  end;
end;

procedure SaveOrderInterviews(ACmd: TFDCommand; AHeaderId: Integer;
  AGrid: TUniStringGrid; const AUserId: string; AOnLog: TProc<string>);
var
  I: Integer;
  Pertanyaan, Jawaban: string;
begin
  for I := 1 to AGrid.RowCount - 1 do
  begin
    Pertanyaan := AGrid.Cells[0, I];
    if Pertanyaan = '' then
      Continue;

    Jawaban := AGrid.Cells[1, I];
    ACmd.Params.Clear;
    ACmd.Params.Add.Name := 'header_id';
    ACmd.ParamByName('header_id').Value := AHeaderId;
    ACmd.Params.Add.Name := 'pertanyaan';
    ACmd.Params.Add.Name := 'jawaban';
    ACmd.Params.Add.Name := 'user_id';
    ACmd.ParamByName('user_id').Value := StrToIntDef(AUserId, 0);
    ACmd.CommandText.Text :=
      'INSERT INTO order_interview (header_id,pertanyaan,jawaban,user_id) VALUES (:header_id,:pertanyaan,:jawaban,:user_id)';
    ACmd.ParamByName('pertanyaan').Value := Pertanyaan;
    ACmd.ParamByName('jawaban').Value := Jawaban;
    ACmd.Execute();

    if Assigned(AOnLog) then
      AOnLog('update interview [' + Pertanyaan + '] [' + Jawaban + ']');
  end;
end;

function PenomoranKindForMax(const AMaxCol: string): string;
begin
  if SameText(AMaxCol, 'nolab_max') then
    Result := 'nolab'
  else if SameText(AMaxCol, 'noreg_max') then
    Result := 'noreg'
  else if SameText(AMaxCol, 'nonota_max') then
    Result := 'nonota'
  else if SameText(AMaxCol, 'nodokter_max') then
    Result := 'nodokter'
  else if SameText(AMaxCol, 'kuitansi_max') then
    Result := 'kuitansi'
  else
    Result := '';
end;

function NextPenomoranCode(AQry: TFDQuery; ACmd: TFDCommand;
  const APf1Col, APf2Col, ALenCol, AMaxCol, AResetCol, ALastCol,
  AOrgId: string; AEvalPf1AsSql: Boolean): string;
var
  Kind, RawPf1, RawPf2, LenStr, MaxStr, LastStr, XNow, Pf1, Pf2,
  WhereClause: string;
begin
  Kind := PenomoranKindForMax(AMaxCol);
  if Kind <> '' then
  begin
    if AQry.Active then
      AQry.Active := False;
    AQry.Params.Clear;
    AQry.SQL.Text :=
      'select lis.fn_next_document_number(coalesce(nullif(:org_id, 0), ' +
      '(select min(organisasi_id) from lis.penomoran)), :kind) as nomor';
    AQry.ParamByName('org_id').Value := StrToIntDef(AOrgId, 0);
    AQry.ParamByName('kind').Value := Kind;
    AQry.Active := True;
    Result := AQry.FieldByName('nomor').AsString;
    Exit;
  end;

  if AOrgId <> '' then
    WhereClause := ' where organisasi_id = ' + AOrgId
  else
    WhereClause := '';

  if AQry.Active then
    AQry.Active := False;
  AQry.Params.Clear;
  AQry.SQL.Text := Format(
    'select %s,%s,%s,%s,%s,to_char(%s,'#39'YYYY-MM-DD'#39') as last_val,to_char(now(),'#39'YYYY-MM-DD'#39') as xnow from penomoran%s',
    [APf1Col, APf2Col, ALenCol, AMaxCol, AResetCol, ALastCol, WhereClause]);
  AQry.Active := True;

  RawPf1 := AQry.FieldByName(APf1Col).AsString;
  RawPf2 := AQry.FieldByName(APf2Col).AsString;
  LenStr := AQry.FieldByName(ALenCol).AsString;
  MaxStr := AQry.FieldByName(AMaxCol).AsString;
  LastStr := AQry.FieldByName('last_val').AsString;
  XNow := AQry.FieldByName('xnow').AsString;

  if LastStr <> XNow then
  begin
    ACmd.CommandText.Text := Format(
      'update penomoran set %s = 1,%s=now(),%s = %s%s',
      [AMaxCol, ALastCol, AResetCol, MaxStr, WhereClause]);
    ACmd.Execute();
    MaxStr := '1';
  end;

  Pf1 := '';
  if AEvalPf1AsSql and (RawPf1 <> '') then
  begin
    if AQry.Active then
      AQry.Active := False;
    AQry.SQL.Text := 'select ' + RawPf1 + ' as pf1';
    AQry.Active := True;
    Pf1 := AQry.FieldByName('pf1').AsString;
  end;

  if AQry.Active then
    AQry.Active := False;
  AQry.SQL.Text := 'select ' + RawPf2 + ' as pf2';
  AQry.Active := True;
  Pf2 := AQry.FieldByName('pf2').AsString;

  Result := Pf1 + Pf2 + Format('%.*d', [StrToInt(LenStr), StrToInt(MaxStr)]);

  ACmd.CommandText.Text := Format(
    'update penomoran set %s = %d,%s=now()%s',
    [AMaxCol, StrToInt(MaxStr) + 1, ALastCol, WhereClause]);
  ACmd.Execute();
end;

end.
