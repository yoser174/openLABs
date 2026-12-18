unit UnitSelTest;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniLabel, uniButton, uniGUIBaseClasses,
  uniMultiItem, uniComboBox, uniDBComboBox, uniDBLookupComboBox,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Error, FireDAC.DatS, FireDAC.Phys.Intf, FireDAC.DApt.Intf,
  FireDAC.Stan.Async, FireDAC.DApt, Data.DB, FireDAC.Comp.DataSet,
  FireDAC.Comp.Client;

type
  TfrmSelTest = class(TUniForm)
    cbTest: TUniDBLookupComboBox;
    UniButton1: TUniButton;
    UniLabel1: TUniLabel;
    QTest: TFDQuery;
    dsTest: TDataSource;
    cmdTambah: TFDCommand;
    procedure UniFormBeforeShow(Sender: TObject);
    procedure UniButton1Click(Sender: TObject);
  private
    { Private declarations }
  public
    { Public declarations }
  var
    exclude: string;
    parent_test_id: string;
  end;

function frmSelTest: TfrmSelTest;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitAdmTest;

function frmSelTest: TfrmSelTest;
begin
  Result := TfrmSelTest(UniMainModule.GetFormInstance(TfrmSelTest));
end;

procedure TfrmSelTest.UniButton1Click(Sender: TObject);
var
  parentId, childId: Integer;
begin
  if cbTest.Text <> '' then
  begin
    if (not TryStrToInt(parent_test_id, parentId)) or
      (not TryStrToInt(QTest.FieldByName('id').AsString, childId)) then
    begin
      ShowMessage('Concurrent test hanya mendukung test dengan ID numerik.');
      exit;
    end;
    if cmdTambah.Active then
      cmdTambah.Active := false;
    cmdTambah.CommandText.Text :=
      'delete from test_concurrents where parent_test_id = :parent_test_id and child_test_id = :child_test_id';
    cmdTambah.ParamByName('parent_test_id').AsInteger := parentId;
    cmdTambah.ParamByName('child_test_id').AsInteger := childId;
    cmdTambah.Execute();

    cmdTambah.CommandText.Text :=
      'insert into test_concurrents (parent_test_id,child_test_id) values (:parent_test_id,:child_test_id)';
    cmdTambah.ParamByName('parent_test_id').AsInteger := parentId;
    cmdTambah.ParamByName('child_test_id').AsInteger := childId;
    cmdTambah.Execute();

    if frmAdmTest.QConTest.Active then
      frmAdmTest.QConTest.Active := false;
    frmAdmTest.QConTest.Active := True;

    Close;

  end;
end;

procedure TfrmSelTest.UniFormBeforeShow(Sender: TObject);
begin
  if QTest.Active then
    QTest.Active := false;
  QTest.ParamByName('exclude_id').Value := exclude;
  QTest.ParamByName('organisasi_id').Value := UniMainModule.OrganisasiId;
  QTest.Active := True;
end;

end.
