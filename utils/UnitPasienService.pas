unit UnitPasienService;

interface

uses
  SysUtils, uniTreeView;

procedure LoadPatientHistoryTree(const APasienId: string; ATree: TUniTreeView);

implementation

uses
  FireDAC.Comp.Client, FireDAC.Stan.Param, uniGUIAbstractClasses,
  MainModule, UnitUtils;

procedure LoadPatientHistoryTree(const APasienId: string; ATree: TUniTreeView);
var
  Q: TFDQuery;
  TglHistori, Hasil: string;
  DestNode: TUniTreeNode;
begin
  if ATree = nil then
    Exit;

  ATree.Items.Clear;
  if Trim(APasienId) = '' then
    Exit;

  Q := TFDQuery.Create(nil);
  try
    Q.Connection := UniMainModule.FDConnection1;
    Q.Params.Add.Name := 'pasien_id';
    Q.ParamByName('pasien_id').Value := APasienId;
    Q.SQL.Text :=
      'select oh.id,od.id as detail_id,t.nama, od.hasil, od.flg_valid,left(oh.tanggal,16) tanggal,oh.catatan '
      + 'from order_header oh, order_detail od, test t '
      + 'where t.ada_hasil=''Y'' and oh.id = od.header_id and od.test_id = t.id '
      + 'and oh.flgBatal=''N'' and oh.pasien_id = :pasien_id '
      + 'and cast(oh.tanggal as date) < cast(now() as date) order by oh.tanggal desc';
    Q.Active := True;

    Q.First;
    TglHistori := '';
    while not Q.Eof do
    begin
      if TglHistori <> Q.FieldByName('tanggal').AsString then
      begin
        ATree.Items.Add(nil, Q.FieldByName('tanggal').AsString);
        TglHistori := Q.FieldByName('tanggal').AsString;
      end;
      Q.Next;
    end;

    Q.First;
    while not Q.Eof do
    begin
      DestNode := FindRootNode(Q.FieldByName('tanggal').AsString, ATree);
      if DestNode <> nil then
      begin
        if Q.FieldByName('flg_valid').AsString = 'Y' then
          Hasil := Q.FieldByName('hasil').AsString
        else
          Hasil := 'Validasi';
        ATree.Items.AddChild(DestNode,
          Q.FieldByName('nama').AsString + ' : ' + Hasil);
      end;
      Q.Next;
    end;
  finally
    Q.Free;
  end;
end;

end.
