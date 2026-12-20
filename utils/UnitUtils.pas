unit UnitUtils;

interface

uses
  Classes, SysUtils, Graphics, Data.DB, uniTreeView, uniGUIAbstractClasses,
  uniImage, uniDBGrid, Vcl.Imaging.jpeg;

type
  TSArray = array of String;
  TIArray = array of Integer;

function FindRootNode(ACaption: String; ATreeView: TUniTreeView): TUniTreeNode;
procedure LoadBitmapFromBlob(Bitmap: TBitmap; Blob: TBlobField);
function LoadJpegBlobToImage(APhotoField: TField; ADataSet: TDataSet;
  ATarget: TUniImage): Boolean;
procedure DeleteS(var A: TSArray; const Index: Cardinal);
procedure InsertS(var A: TSArray; const Index: Cardinal; const Value: String);
procedure DeleteI(var A: TIArray; const Index: Cardinal);
procedure InsertI(var A: TIArray; const Index: Cardinal; const Value: Integer);
function terbilang(dNumber: Extended): string;
function ParseCurrencyText(const AText: string): Currency;
procedure ApplyThousandSeparators(ADataSet: TDataSet);
procedure AttachGridThousandSeparators(AGrid: TUniDBGrid);

implementation

procedure DeleteS(var A: TSArray; const Index: Cardinal);
var
  ALength: Cardinal;
  TailElements: Cardinal;
begin
  ALength := Length(A);
  Assert(ALength > 0);
  Assert(Index < ALength);
  Finalize(A[Index]);
  TailElements := ALength - Index;
  if TailElements > 0 then
    Move(A[Index + 1], A[Index], SizeOf(String) * TailElements);
  Initialize(A[ALength - 1]);
  SetLength(A, ALength - 1);
end;

procedure InsertS(var A: TSArray; const Index: Cardinal; const Value: String);
var
  ALength: Cardinal;
  TailElements: Cardinal;
begin
  ALength := Length(A);
  Assert(Index <= ALength);
  SetLength(A, ALength + 1);
  Finalize(A[ALength]);
  TailElements := ALength - Index;
  if TailElements > 0 then
  begin
    Move(A[Index], A[Index + 1], SizeOf(String) * TailElements);
    Initialize(A[Index]);
    A[Index] := Value;
  end;
end;

procedure DeleteI(var A: TIArray; const Index: Cardinal);
var
  ALength: Cardinal;
  TailElements: Cardinal;
begin
  ALength := Length(A);
  Assert(ALength > 0);
  Assert(Index < ALength);
  TailElements := ALength - Index;
  if TailElements > 0 then
    Move(A[Index + 1], A[Index], SizeOf(Integer) * TailElements);
  SetLength(A, ALength - 1);
end;

procedure InsertI(var A: TIArray; const Index: Cardinal; const Value: Integer);
var
  ALength: Cardinal;
  TailElements: Cardinal;
begin
  ALength := Length(A);
  Assert(Index <= ALength);
  SetLength(A, ALength + 1);
  TailElements := ALength - Index;
  if TailElements > 0 then
  begin
    Move(A[Index], A[Index + 1], SizeOf(Integer) * TailElements);
    A[Index] := Value;
  end;
end;

procedure LoadBitmapFromBlob(Bitmap: TBitmap; Blob: TBlobField);
var
  ms: TMemoryStream;
begin
  ms := TMemoryStream.Create;
  try
    Blob.SaveToStream(ms);
    ms.Position := 0;
    Bitmap.LoadFromStream(ms);
  finally
    ms.Free;
  end;
end;

function LoadJpegBlobToImage(APhotoField: TField; ADataSet: TDataSet;
  ATarget: TUniImage): Boolean;
var
  Blob: TStream;
  Bmp: TBitmap;
  Jpg: TJPEGImage;
begin
  Result := False;
  if (APhotoField = nil) or APhotoField.IsNull or (ADataSet = nil) or
    (ATarget = nil) then
    Exit;

  Bmp := TBitmap.Create;
  try
    Blob := ADataSet.CreateBlobStream(APhotoField, bmRead);
    try
      Jpg := TJPEGImage.Create;
      try
        Jpg.LoadFromStream(Blob);
        Bmp.Assign(Jpg);
        ATarget.Assign(Bmp);
        Result := True;
      finally
        Jpg.Free;
      end;
    finally
      Blob.Free;
    end;
  finally
    Bmp.Free;
  end;
end;

function FindRootNode(ACaption: String; ATreeView: TUniTreeView): TUniTreeNode;
var
  LCount: Integer;
begin
  Result := nil;
  LCount := 0;
  while (LCount < ATreeView.Items.Count) and (Result = nil) do
  begin
    if (ATreeView.Items.Item[LCount].Text = ACaption) and
      (ATreeView.Items.Item[LCount].Parent = nil) then
      Result := ATreeView.Items.Item[LCount];
    Inc(LCount);
  end;
end;

function terbilang(dNumber: Extended): string;
const
  aNum: array [1 .. 9] of String = ('satu', 'dua', 'tiga', 'empat', 'lima',
    'enam', 'tujuh', 'delapan', 'sembilan');
  aUnit: array [1 .. 5] of String = ('trilyun', 'milyar', 'juta', 'ribu', '');
var
  iCount, iDigit1, iDigit2, iDigit3: Integer;
  sNum2Str, s3Digit, sWord: string;
begin
  Result := '';
  if (dNumber = 0) then
    Exit;
  sNum2Str := Copy(Format('%18.2f', [dNumber]), 1, 15);
  for iCount := 1 to 5 do
  begin
    s3Digit := Copy(sNum2Str, iCount * 3 - 2, 3);
    if (StrToIntDef(s3Digit, 0) <> 0) then
    begin
      sWord := '';
      iDigit1 := StrToIntDef(Copy(s3Digit, 1, 1), 0);
      iDigit2 := StrToIntDef(Copy(s3Digit, 2, 1), 0);
      iDigit3 := StrToIntDef(Copy(s3Digit, 3, 1), 0);
      case iDigit1 of
        2 .. 9:
          sWord := sWord + aNum[iDigit1] + ' ratus ';
        1:
          sWord := sWord + 'seratus ';
      end;

      case iDigit2 of
        2 .. 9:
          sWord := sWord + aNum[iDigit2] + ' puluh ';
        1:
          case iDigit3 of
            2 .. 9:
              sWord := sWord + aNum[iDigit3] + ' belas ';
            1:
              sWord := sWord + 'sebelas ';
            0:
              sWord := sWord + 'sepuluh ';
          end;
      end;

      if (iDigit2 <> 1) then
        case iDigit3 of
          2 .. 9:
            sWord := sWord + aNum[iDigit3] + ' ';
          1:
            if (iCount = 4) and ((iDigit1 + iDigit2) = 0) then
              sWord := sWord + 'se'
            else
              sWord := sWord + 'satu ';
        end;
      Result := Result + sWord + aUnit[iCount] + ' ';
    end;
  end;
  while (Length(Result) > 0) and (Result[Length(Result)] = ' ') do
    SetLength(Result, Length(Result) - 1);
end;

function ParseCurrencyText(const AText: string): Currency;
begin
  Result := StrToCurrDef(StringReplace(Trim(AText), ',', '', [rfReplaceAll]), 0);
end;

procedure ApplyThousandSeparators(ADataSet: TDataSet);
var
  I: Integer;
  F: TField;
  NameL: string;
begin
  if (ADataSet = nil) or (not ADataSet.Active) then
    Exit;
  for I := 0 to ADataSet.FieldCount - 1 do
  begin
    F := ADataSet.Fields[I];
    if not (F is TNumericField) then
      Continue;
    NameL := LowerCase(F.FieldName);
    if (Pos('kode', NameL) > 0) or (Pos('code', NameL) > 0) or
       (NameL = 'periode') or (NameL = 'id') or (NameL = 'tahun') or
       (NameL = 'bulan') or (NameL = 'sort_order') or
       (NameL = 'urutan') or (NameL = 'infinity_test_use') or
       ((Length(NameL) >= 3) and (Copy(NameL, Length(NameL) - 2, 3) = '_id')) or
       ((Length(NameL) >= 3) and (Copy(NameL, 1, 3) = 'no_')) then
      Continue;

    if (F is TIntegerField) or (F is TLargeintField) or (F is TSmallintField) then
      TNumericField(F).DisplayFormat := '#,##0'
    else if (Pos('pct', NameL) > 0) then
      TNumericField(F).DisplayFormat := '#,##0.00'
    else if (Pos('reagent_used', NameL) > 0) or (Pos('reagent_per_test', NameL) > 0) then
      TNumericField(F).DisplayFormat := '#,##0.###'
    else if (Pos('cost', NameL) > 0) or (Pos('harga', NameL) > 0) or (Pos('ppn', NameL) > 0) or
            (Pos('tarif', NameL) > 0) or (Pos('total', NameL) > 0) then
      TNumericField(F).DisplayFormat := '#,##0.##'
    else
      TNumericField(F).DisplayFormat := '#,##0.##';
  end;
end;

procedure AttachGridThousandSeparators(AGrid: TUniDBGrid);
begin
  if AGrid = nil then
    Exit;
  AGrid.ClientEvents.ExtEvents.Values['reconfigure'] :=
    'function reconfigure(sender, store, columns, oldStore, oldColumns, eOpts){' +
    '  for (var i = 0; i < columns.length; i++){' +
    '    var col = columns[i];' +
    '    if (!col || !col.dataIndex) continue;' +
    '    var fld = store && store.getModel ? store.getModel().getField(col.dataIndex) : null;' +
    '    var ftype = fld && fld.type ? ("" + fld.type).toLowerCase() : "";' +
    '    var isNum = (ftype === "int" || ftype === "float" || ftype === "number") || (col.align === "right");' +
    '    if (!isNum) continue;' +
    '    var t = (col.text || "").toLowerCase();' +
    '    if (t.indexOf("kode") >= 0 || t.indexOf("code") >= 0 || t.indexOf("periode") >= 0 || t.indexOf("tahun") >= 0) continue;' +
    '    var isPct = (t.indexOf("%") >= 0 || t.indexOf("persen") >= 0);' +
    '    var isReag = (t.indexOf("konsumsi") >= 0 || t.indexOf("reagen") >= 0);' +
    '    col.renderer = (function(pct, reag){' +
    '      return function(v){' +
    '        if (v === null || v === undefined || v === "") return v;' +
    '        var n = Number(v);' +
    '        if (isNaN(n)) return v;' +
    '        if (pct) return Ext.util.Format.number(n, "0,000.00");' +
    '        if (reag && Math.floor(n) !== n) return Ext.util.Format.number(n, "0,000.000");' +
    '        if (Math.floor(n) !== n) return Ext.util.Format.number(n, "0,000.00");' +
    '        return Ext.util.Format.number(n, "0,000");' +
    '      };' +
    '    })(isPct, isReag);' +
    '  }' +
    '}';
end;

end.
