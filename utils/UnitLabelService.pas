unit UnitLabelService;

interface

uses
  SysUtils, FireDAC.Comp.Client;

procedure PrintOrderAndTubeLabels(AHeaderId: Integer;
  AQOrder, AQTubes: TFDQuery);

implementation

uses
  FireDAC.Stan.Param, uniGUIApplication, UnitParameters, UnitQz;

procedure PrintOrderAndTubeLabels(AHeaderId: Integer;
  AQOrder, AQTubes: TFDQuery);
var
  Js, ZplOrder, ZplSampel: string;
begin
  if AQOrder.Active then
    AQOrder.Active := False;
  AQOrder.ParamByName('header_id').AsInteger := AHeaderId;
  AQOrder.Active := True;

  ZplOrder := GetGlobalParamText('ZPL_LABEL_ORDER');
  Js := printLabel(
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
  UniSession.AddJS(Js);
  Sleep(100);

  ZplSampel := GetGlobalParamText('ZPL_LABEL_SAMPEL');
  if AQTubes.Active then
    AQTubes.Active := False;
  AQTubes.ParamByName('header_id').Value := AHeaderId;
  AQTubes.Active := True;

  AQTubes.First;
  while not AQTubes.Eof do
  begin
    Js := printTubeLabel(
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
    UniSession.AddJS(Js);
    Sleep(100);
    AQTubes.Next;
  end;
end;

end.
