unit UnitKuitansi;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniGUIBaseClasses, uniBasicGrid, uniDBGrid,
  uniPanel, uniButton, uniCheckBox, uniEdit, uniLabel, FireDAC.Stan.Intf,
  FireDAC.Stan.Option, FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS,
  FireDAC.Phys.Intf, FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt,
  Data.DB, FireDAC.Comp.DataSet, FireDAC.Comp.Client;

type
  TfrmKuitansi = class(TUniForm)
    UniContainerPanel1: TUniContainerPanel;
    UniContainerPanel2: TUniContainerPanel;
    UniDBGrid1: TUniDBGrid;
    UniButton1: TUniButton;
    UniLabel1: TUniLabel;
    edNama: TUniEdit;
    cbCopy: TUniCheckBox;
    UniButton2: TUniButton;
    qKuintansiRows: TFDQuery;
    DataSource1: TDataSource;
    qKuintansi: TFDQuery;
    qKuintansinomor: TStringField;
    qKuintansinoreg: TStringField;
    qKuintansinama: TStringField;
    qKuintansijumlah: TBCDField;
    qKuintansitipe_bayar: TStringField;
    qKuintansiuser: TStringField;
    qKuintansitanggal: TDateTimeField;
    qKuintansino_kuitansi: TStringField;
    qKuintansitipe_pasien: TStringField;
    qKuintansidokter: TStringField;
    qKuintansialamat: TStringField;
    qKuintansitelepon: TStringField;
    qKuintansitagihan: TBCDField;
    qKuintansihp: TStringField;
    qKuintansiperujuk: TStringField;
    qKuintansicatatan_pasien: TStringField;
    procedure UniButton1Click(Sender: TObject);
    procedure UniButton2Click(Sender: TObject);
    procedure frxRepKuitansiGetValue(const VarName: string; var Value: Variant);
  private
    { Private declarations }
  public
    { Public declarations }
    procedure OpenForOrder(const AHeaderId, ANamaPasien: string);
  end;

function frmKuitansi: TfrmKuitansi;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, ServerModule, UnitReportDisplay, UnitQz,
  UnitReportJasper, UnitUtils;

function frmKuitansi: TfrmKuitansi;
begin
  Result := TfrmKuitansi(UniMainModule.GetFormInstance(TfrmKuitansi));
end;

procedure TfrmKuitansi.OpenForOrder(const AHeaderId, ANamaPasien: string);
begin
  if qKuintansiRows.Active then
    qKuintansiRows.Active := False;
  qKuintansiRows.ParamByName('header_id').Value := AHeaderId;
  qKuintansiRows.Active := True;
  edNama.Text := ANamaPasien;
  ShowModal();
end;

procedure TfrmKuitansi.frxRepKuitansiGetValue(const VarName: string;
  var Value: Variant);
begin
  if CompareText(VarName, 'terbilang') = 0 then
    Value := terbilang(qKuintansi.FieldByName('jumlah').AsCurrency);

  if CompareText(VarName, 'nama') = 0 then
    Value := edNama.Text;
end;

procedure TfrmKuitansi.UniButton1Click(Sender: TObject);
var
  filename, sCopy, ErrMsg: string;
  status: boolean;
begin
  ErrMsg := '';
  sCopy := '';
  if cbCopy.Checked then
    sCopy := '1';

  ShowMask('Loading');
  try
    try
      UniSession.Synchronize();
      filename := reportExecReqFileParams('pdf', 'print_kuitansi_pembayaran',
        qKuintansiRows.FieldByName('id').AsString, edNama.Text, sCopy, status);
      if status then
        UniSession.AddJS(printKuitansi(filename))
      else
        ErrMsg := filename;
    except
      on E: Exception do
        ErrMsg := E.ClassName + ' error raised, with message : ' + E.Message;
    end;
  finally
    HideMask;
  end;
  if ErrMsg <> '' then
    ShowMessageN(ErrMsg);
end;

procedure TfrmKuitansi.UniButton2Click(Sender: TObject);
begin
  Close;
end;

end.
