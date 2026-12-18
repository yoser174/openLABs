unit UnitLabelService;

interface

uses
  SysUtils, FireDAC.Comp.Client;

procedure PrintOrderAndTubeLabels(AHeaderId: Integer;
  AQOrder, AQTubes: TFDQuery);

implementation

uses
  Classes, FireDAC.Stan.Param, uniGUIApplication, UnitParameters, UnitQz;

procedure PrintOrderAndTubeLabels(AHeaderId: Integer;
  AQOrder, AQTubes: TFDQuery);
var
  ZplOrder, ZplSampel: string;
  Lbl: TStringList;
  I, Qty: Integer;
begin
  Lbl := TStringList.Create;
  try
    if AQOrder.Active then
      AQOrder.Active := False;
    AQOrder.ParamByName('header_id').AsInteger := AHeaderId;
    AQOrder.Active := True;

    ZplOrder := GetGlobalParamText('ZPL_LABEL_ORDER');
    addOrderLabelData(Lbl,
      AQOrder.FieldByName('nomor').AsString,
      AQOrder.FieldByName('prefix').AsString + AQOrder.FieldByName('nama').AsString,
      AQOrder.FieldByName('usia').AsString,
      AQOrder.FieldByName('tanggal_lahir').AsString,
      AQOrder.FieldByName('alamat').AsString,
      AQOrder.FieldByName('tanggal').AsString,
      AQOrder.FieldByName('hp').AsString,
      AQOrder.FieldByName('dokter').AsString,
      AQOrder.FieldByName('jenis_kelamin').AsString,
      ZplOrder);

    ZplSampel := GetGlobalParamText('ZPL_LABEL_SAMPEL');
    if AQTubes.Active then
      AQTubes.Active := False;
    AQTubes.ParamByName('header_id').Value := AHeaderId;
    AQTubes.Active := True;

    AQTubes.First;
    while not AQTubes.Eof do
    begin
      Qty := AQTubes.FieldByName('print_qty').AsInteger;
      if Qty < 1 then
        Qty := 1;
      for I := 1 to Qty do
        addTubeLabelData(Lbl,
          AQTubes.FieldByName('nomor').AsString,
          AQTubes.FieldByName('suffix').AsString,
          AQTubes.FieldByName('nama').AsString,
          AQTubes.FieldByName('tanggal_lahir').AsString,
          AQTubes.FieldByName('asal_pasien').AsString,
          AQTubes.FieldByName('tube').AsString,
          AQTubes.FieldByName('noreg').AsString,
          AQTubes.FieldByName('nomor_mr').AsString,
          AQTubes.FieldByName('tests').AsString,
          AQTubes.FieldByName('jenis_kelamin').AsString,
          ZplSampel);
      AQTubes.Next;
    end;

    if Lbl.Count > 0 then
      UniSession.AddJS(printDataBatch('LABELPRINTER', Lbl));
  finally
    Lbl.Free;
  end;
end;

end.
