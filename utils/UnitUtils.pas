unit UnitUtils;

interface

uses
  Classes, SysUtils, Graphics, Data.DB, uniTreeView, uniGUIAbstractClasses,
  uniImage, Vcl.Imaging.jpeg;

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

end.
