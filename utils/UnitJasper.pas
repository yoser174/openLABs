unit UnitJasper;

interface

uses
  Windows, SysUtils, Classes, IdHTTP, IdCookieManager, System.JSON,
  System.IniFiles;

type
  TJasperResponseMode = (
    jrmPdfUrlElsePath,
    jrmPdfOrHtmlUrlElsePath,
    jrmForceUrl,
    jrmForceFullPath,
    jrmCheckStatusField
  );

function ExecuteJasperPost(const ARoute, APayload, AFileType: string;
  AMode: TJasperResponseMode; out AStatus: Boolean;
  AAllowDirectUrl: Boolean = True): string;
function reportExecutionRequest(file_type: String; report_name: string;
  start_date: string; end_date: string; param1: string; param2: string;
  param3: string): string;
function reportExecutionRequestParam(file_type: String; report_name: string;
  start_date: string; end_date: string; param1: string; param2: string;
  param3: string): string;
function ExecReportParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string; param4: string;
  param5: string; param6: string): string;
function reportExecReqParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string; param4: string;
  param5: string; param6: string): string;
function reportExecReqFileParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string; param4: string;
  param5: string; param6: string; out status: boolean): string;
function reportExecutionRequestFilter(file_type: String; report_name: string;
  start_date: string; end_date: string; filter1: string; filter2: string;
  filter3: string): string;

implementation

uses
  ServerModule, IdURI, SyncObjs, System.NetEncoding, StrUtils,
  IdException, IdExceptionCore, IdStack;

const
  DEFAULT_JASPER_HOST = 'http://localhost';
  DEFAULT_JASPER_PORT = 7000;
  DEFAULT_JASPER_TOKEN = 'amFzcGVyYWRtaW46UEBzc3cwcmQ=';
  DEFAULT_REPORT_FOLDER = '/reports/OPENLAB/';
  DEFAULT_RESULT_FOLDER = '/reports/INFINITY/';

  // JasperReports sesekali lambat (Tomcat sibuk/generate report lain). Sesuai
  // kebutuhan operasional, tunggu tanpa batas selama server masih memproses:
  // ReadTimeout = 0 berarti tanpa timeout di Indy (IdTimeoutInfinite).
  JASPER_CHECK_CONNECT_TIMEOUT = 10000;
  JASPER_CHECK_READ_TIMEOUT = 0;
  JASPER_CHECK_RETRY_DELAY = 2000;
  JASPER_CHECK_MAX_TRIES = 5;
  JASPER_FETCH_CONNECT_TIMEOUT = 10000;
  JASPER_FETCH_READ_TIMEOUT = 0;
  JASPER_FETCH_RETRY_DELAY = 2000;
  JASPER_FETCH_MAX_TRIES = 5;

type
  TJasperConfig = record
    BaseUrl: string;
    Token: string;
    User: string;
    Password: string;
    ReportFolder: string;
    ResultFolder: string;
    RestMode: Boolean;
  end;

  TJasperErrorInfo = record
    ErrorCode: string;
    MessageText: string;
    Parameters: string;
    ErrorUid: string;
    RawSummary: string;
  end;

var
  GCacheLock: TCriticalSection = nil;
  GReportCache: TStringList = nil;

function JasperIniPath: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + 'OpenLab.ini';
end;

function JasperIniValue(const ASection, AKey, ADefault: string): string;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(JasperIniPath);
  try
    Result := Trim(Ini.ReadString(ASection, AKey, ADefault));
  finally
    Ini.Free;
  end;
end;

function ReadJasperConfig: TJasperConfig;
var
  Ini: TIniFile;
  Url, Mode, Host: string;
begin
  Ini := TIniFile.Create(JasperIniPath);
  try
    // [Settings] JasperUrl = alamat penuh. Untuk REST JasperReports Server isi
    // http://host:8080/jasperserver; untuk bridge isi http://host:7000.
    Url := Trim(Ini.ReadString('Settings', 'JasperUrl', ''));
    if Url = '' then
    begin
      Host := Trim(Ini.ReadString('Settings', 'JasperHost', DEFAULT_JASPER_HOST));
      if Host = '' then
        Host := DEFAULT_JASPER_HOST;
      Url := Host + ':' +
        IntToStr(Ini.ReadInteger('Settings', 'JasperPort', DEFAULT_JASPER_PORT));
    end;
    while (Length(Url) > 0) and (Url[Length(Url)] = '/') do
      SetLength(Url, Length(Url) - 1);
    Result.BaseUrl := Url;
    Result.Token := Trim(Ini.ReadString('Settings', 'JasperToken', DEFAULT_JASPER_TOKEN));
    if Result.Token = '' then
      Result.Token := DEFAULT_JASPER_TOKEN;
    Result.User := Trim(Ini.ReadString('Settings', 'JasperUser', ''));
    Result.Password := Ini.ReadString('Settings', 'JasperPassword', '');
    Result.ReportFolder := Trim(Ini.ReadString('Settings', 'JasperReportFolder',
      DEFAULT_REPORT_FOLDER));
    Result.ResultFolder := Trim(Ini.ReadString('Settings', 'JasperResultFolder',
      DEFAULT_RESULT_FOLDER));
    if (Result.ReportFolder <> '') and
       (Result.ReportFolder[Length(Result.ReportFolder)] <> '/') then
      Result.ReportFolder := Result.ReportFolder + '/';
    if (Result.ResultFolder <> '') and
       (Result.ResultFolder[Length(Result.ResultFolder)] <> '/') then
      Result.ResultFolder := Result.ResultFolder + '/';
    Mode := LowerCase(Trim(Ini.ReadString('Settings', 'JasperMode', '')));
    if Mode = 'rest' then
      Result.RestMode := True
    else if Mode = 'bridge' then
      Result.RestMode := False
    else
      Result.RestMode := (Result.User <> '') and
        (Pos('/jasperserver', LowerCase(Result.BaseUrl)) > 0);
  finally
    Ini.Free;
  end;
end;

function GetJsonString(AObj: TJSONObject; const AName: string): string;
var
  Val: TJSONValue;
begin
  Result := '';
  if AObj = nil then
    Exit;
  Val := AObj.GetValue(AName);
  if Val <> nil then
    Result := Val.Value;
end;

function BasicAuthHeader(const AUser, APassword: string): string;
begin
  Result := 'Basic ' + TNetEncoding.Base64.EncodeBytesToString(
    TEncoding.UTF8.GetBytes(AUser + ':' + APassword));
end;

function DecodeStreamToUtf8(AStream: TMemoryStream;
  AMaxBytes: Integer = 65536): string;
var
  Bytes: TBytes;
  ReadCount: Integer;
begin
  Result := '';
  if (AStream = nil) or (AStream.Size <= 0) then
    Exit;
  if (AMaxBytes > 0) and (AStream.Size > AMaxBytes) then
    ReadCount := AMaxBytes
  else
    ReadCount := Integer(AStream.Size);
  SetLength(Bytes, ReadCount);
  AStream.Position := 0;
  ReadCount := AStream.Read(Bytes[0], ReadCount);
  SetLength(Bytes, ReadCount);
  AStream.Position := 0;
  if ReadCount = 0 then
    Exit;
  try
    Result := TEncoding.UTF8.GetString(Bytes);
  except
    Result := TEncoding.Default.GetString(Bytes);
  end;
  if (Length(Result) > 0) and (Result[1] = #$FEFF) then
    Delete(Result, 1, 1);
end;

function CollapseWhitespace(const S: string; AMaxLen: Integer = 400): string;
var
  SB: TStringBuilder;
  I: Integer;
  Ch: Char;
  InSpace: Boolean;
begin
  Result := '';
  if S = '' then
    Exit;
  SB := TStringBuilder.Create(Length(S));
  try
    InSpace := True;
    for I := 1 to Length(S) do
    begin
      Ch := S[I];
      if (Ch = #13) or (Ch = #10) or (Ch = #9) or (Ch = ' ') or
         (Ch = #$00A0) then
      begin
        if not InSpace then
        begin
          SB.Append(' ');
          InSpace := True;
        end;
      end
      else
      begin
        SB.Append(Ch);
        InSpace := False;
      end;
    end;
    Result := Trim(SB.ToString);
  finally
    SB.Free;
  end;
  if (AMaxLen > 3) and (Length(Result) > AMaxLen) then
    Result := TrimRight(Copy(Result, 1, AMaxLen - 3)) + '...';
end;

function DecodeXmlHtmlEntities(const S: string): string;
begin
  Result := S;
  if Result = '' then
    Exit;
  Result := StringReplace(Result, '<![CDATA[', '', [rfReplaceAll]);
  Result := StringReplace(Result, ']]>', '', [rfReplaceAll]);
  Result := StringReplace(Result, '&apos;', '''', [rfReplaceAll, rfIgnoreCase]);
  Result := StringReplace(Result, '&nbsp;', ' ', [rfReplaceAll, rfIgnoreCase]);
  try
    Result := TNetEncoding.HTML.Decode(Result);
  except
    // keep partially decoded string if entity decoder hits malformed input
  end;
end;

procedure AppendUniquePart(var ATarget: string; const APart: string;
  const ASep: string = '; ');
var
  Clean: string;
begin
  Clean := Trim(APart);
  if Clean = '' then
    Exit;
  if ATarget = '' then
    ATarget := Clean
  else if Pos(LowerCase(Clean), LowerCase(ATarget)) = 0 then
    ATarget := ATarget + ASep + Clean;
end;

function JsonScalarToString(AVal: TJSONValue): string;
begin
  Result := '';
  if (AVal = nil) or (AVal is TJSONNull) or
     (AVal is TJSONObject) or (AVal is TJSONArray) then
    Exit;
  Result := AVal.Value;
end;

function ExtractXmlTagContent(const AXml, ATag: string; AStartPos: Integer;
  out AContent: string; out ANextPos: Integer): Boolean;
var
  Len, TagLen, SearchPos, OpenPos, AfterNamePos, GtPos: Integer;
  CloseSearch, ClosePos, CloseAfterPos: Integer;
begin
  Result := False;
  AContent := '';
  ANextPos := AStartPos;
  Len := Length(AXml);
  TagLen := Length(ATag);
  if (TagLen = 0) or (Len = 0) then
    Exit;

  SearchPos := AStartPos;
  if SearchPos < 1 then
    SearchPos := 1;

  while SearchPos <= Len do
  begin
    OpenPos := PosEx('<', AXml, SearchPos);
    if OpenPos = 0 then
      Exit;
    AfterNamePos := OpenPos + 1 + TagLen;
    if (AfterNamePos <= Len) and
       SameText(Copy(AXml, OpenPos + 1, TagLen), ATag) and
       CharInSet(AXml[AfterNamePos], ['>', '/', ' ', #9, #13, #10]) then
    begin
      GtPos := PosEx('>', AXml, AfterNamePos);
      if GtPos = 0 then
        Exit;
      if AXml[GtPos - 1] = '/' then
      begin
        AContent := '';
        ANextPos := GtPos + 1;
        Exit(True);
      end;

      CloseSearch := GtPos + 1;
      while CloseSearch <= Len do
      begin
        ClosePos := PosEx('</', AXml, CloseSearch);
        if ClosePos = 0 then
          Break;
        CloseAfterPos := ClosePos + 2 + TagLen;
        if (CloseAfterPos <= Len) and
           SameText(Copy(AXml, ClosePos + 2, TagLen), ATag) then
        begin
          while (CloseAfterPos <= Len) and
                CharInSet(AXml[CloseAfterPos], [' ', #9, #13, #10]) do
            Inc(CloseAfterPos);
          if (CloseAfterPos <= Len) and (AXml[CloseAfterPos] = '>') then
          begin
            AContent := Copy(AXml, GtPos + 1, ClosePos - GtPos - 1);
            ANextPos := CloseAfterPos + 1;
            Exit(True);
          end;
        end;
        CloseSearch := ClosePos + 2;
      end;
      SearchPos := GtPos + 1;
    end
    else
      SearchPos := OpenPos + 1;
  end;
end;

function ExtractFirstXmlTag(const AXml, ATag: string): string;
var
  Content: string;
  NextPos: Integer;
begin
  Result := '';
  if ExtractXmlTagContent(AXml, ATag, 1, Content, NextPos) then
    Result := Trim(DecodeXmlHtmlEntities(Content));
end;

function ExtractAllXmlTags(const AXml, ATag: string;
  const ASep: string = '; '): string;
var
  StartPos, NextPos: Integer;
  Content: string;
begin
  Result := '';
  StartPos := 1;
  while ExtractXmlTagContent(AXml, ATag, StartPos, Content, NextPos) do
  begin
    AppendUniquePart(Result, DecodeXmlHtmlEntities(Content), ASep);
    if NextPos <= StartPos then
      Break;
    StartPos := NextPos;
  end;
end;

function StripHtmlBlock(const AHtml, ATag: string): string;
var
  Work: string;
  TagLen, SearchPos, OpenPos, AfterPos, GtPos: Integer;
  CloseSearch, ClosePos, CloseAfter: Integer;
begin
  Work := AHtml;
  TagLen := Length(ATag);
  if (Work = '') or (TagLen = 0) then
    Exit(Work);

  SearchPos := 1;
  while SearchPos <= Length(Work) do
  begin
    OpenPos := PosEx('<', Work, SearchPos);
    if OpenPos = 0 then
      Break;
    AfterPos := OpenPos + 1 + TagLen;
    if (AfterPos <= Length(Work)) and
       SameText(Copy(Work, OpenPos + 1, TagLen), ATag) and
       CharInSet(Work[AfterPos], ['>', '/', ' ', #9, #13, #10]) then
    begin
      GtPos := PosEx('>', Work, AfterPos);
      if GtPos = 0 then
      begin
        Delete(Work, OpenPos, MaxInt);
        Break;
      end;
      if Work[GtPos - 1] = '/' then
      begin
        Delete(Work, OpenPos, GtPos - OpenPos + 1);
        SearchPos := OpenPos;
        Continue;
      end;
      CloseSearch := GtPos + 1;
      ClosePos := 0;
      CloseAfter := 0;
      while CloseSearch <= Length(Work) do
      begin
        ClosePos := PosEx('</', Work, CloseSearch);
        if ClosePos = 0 then
          Break;
        CloseAfter := ClosePos + 2 + TagLen;
        if (CloseAfter <= Length(Work)) and
           SameText(Copy(Work, ClosePos + 2, TagLen), ATag) then
        begin
          while (CloseAfter <= Length(Work)) and
                CharInSet(Work[CloseAfter], [' ', #9, #13, #10]) do
            Inc(CloseAfter);
          if (CloseAfter <= Length(Work)) and (Work[CloseAfter] = '>') then
            Break;
        end;
        CloseSearch := ClosePos + 2;
        ClosePos := 0;
      end;
      if ClosePos > 0 then
      begin
        Delete(Work, OpenPos, CloseAfter - OpenPos + 1);
        SearchPos := OpenPos;
        Continue;
      end
      else
      begin
        Delete(Work, OpenPos, MaxInt);
        Break;
      end;
    end;
    SearchPos := OpenPos + 1;
  end;
  Result := Work;
end;

function StripHtmlTags(const S: string): string;
var
  SB: TStringBuilder;
  I: Integer;
  InTag: Boolean;
  Ch: Char;
begin
  Result := '';
  if S = '' then
    Exit;
  SB := TStringBuilder.Create(Length(S));
  try
    InTag := False;
    for I := 1 to Length(S) do
    begin
      Ch := S[I];
      if InTag then
      begin
        if Ch = '>' then
        begin
          InTag := False;
          SB.Append(' ');
        end;
      end
      else if Ch = '<' then
        InTag := True
      else
        SB.Append(Ch);
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

procedure CollectHtmlTagSummaries(const AHtml, ATag: string;
  var ATarget: string);
var
  StartPos, NextPos: Integer;
  Content, Piece: string;
begin
  StartPos := 1;
  while ExtractXmlTagContent(AHtml, ATag, StartPos, Content, NextPos) do
  begin
    Piece := CollapseWhitespace(DecodeXmlHtmlEntities(StripHtmlTags(Content)), 220);
    AppendUniquePart(ATarget, Piece, '; ');
    if NextPos <= StartPos then
      Break;
    StartPos := NextPos;
  end;
end;

function ExtractHtmlErrorSummary(const AHtml: string): string;
var
  CleanHtml, Title, LowerTitle, LowerHtml, BodyContent, Piece: string;
  NextPos: Integer;
begin
  Result := '';
  if Trim(AHtml) = '' then
    Exit;

  CleanHtml := StripHtmlBlock(StripHtmlBlock(AHtml, 'script'), 'style');

  Title := '';
  if ExtractXmlTagContent(CleanHtml, 'title', 1, BodyContent, NextPos) then
    Title := CollapseWhitespace(
      DecodeXmlHtmlEntities(StripHtmlTags(BodyContent)), 200);

  LowerTitle := LowerCase(Title);
  LowerHtml := LowerCase(CleanHtml);
  if (Pos('login', LowerTitle) > 0) and
     ((Pos('jasper', LowerTitle) > 0) or
      (Pos('j_spring_security_check', LowerHtml) > 0) or
      (Pos('jaspersoft', LowerHtml) > 0)) then
  begin
    Result := 'Halaman login JasperReports Server dikembalikan (autentikasi/sesi tidak valid)';
    Exit;
  end;

  AppendUniquePart(Result, Title, '; ');
  CollectHtmlTagSummaries(CleanHtml, 'h1', Result);
  CollectHtmlTagSummaries(CleanHtml, 'p', Result);

  if (Result = '') or SameText(Result, Title) then
  begin
    if ExtractXmlTagContent(CleanHtml, 'body', 1, BodyContent, NextPos) then
      Piece := CollapseWhitespace(
        DecodeXmlHtmlEntities(StripHtmlTags(BodyContent)), 300)
    else
      Piece := CollapseWhitespace(
        DecodeXmlHtmlEntities(StripHtmlTags(CleanHtml)), 300);
    AppendUniquePart(Result, Piece, '; ');
  end;

  Result := CollapseWhitespace(Result, 300);
end;

procedure ExtractJsonInputControlItem(AItem: TJSONObject;
  var AInfo: TJasperErrorInfo);
var
  CtrlId, CtrlErr: string;
begin
  if AItem = nil then
    Exit;
  CtrlId := CollapseWhitespace(JsonScalarToString(AItem.GetValue('id')), 80);
  if CtrlId = '' then
    CtrlId := CollapseWhitespace(JsonScalarToString(AItem.GetValue('label')), 80);
  CtrlErr := CollapseWhitespace(JsonScalarToString(AItem.GetValue('error')), 200);
  if CtrlErr = '' then
    CtrlErr := CollapseWhitespace(
      JsonScalarToString(AItem.GetValue('validationError')), 200);
  if CtrlErr <> '' then
  begin
    if CtrlId <> '' then
      AppendUniquePart(AInfo.Parameters, CtrlId + ': ' + CtrlErr, '; ')
    else
      AppendUniquePart(AInfo.Parameters, CtrlErr, '; ');
    if AInfo.ErrorCode = '' then
      AInfo.ErrorCode := 'input.controls.validation.error';
  end;
end;

procedure ExtractJsonParametersValue(AParamVal: TJSONValue;
  var AInfo: TJasperErrorInfo);
var
  Arr: TJSONArray;
  Obj: TJSONObject;
  I: Integer;
  Item: TJSONValue;
  S, MsgVal: string;
begin
  if (AParamVal = nil) or (AParamVal is TJSONNull) then
    Exit;
  if AParamVal is TJSONArray then
  begin
    Arr := TJSONArray(AParamVal);
    for I := 0 to Arr.Count - 1 do
    begin
      Item := Arr.Items[I];
      if Item is TJSONObject then
      begin
        Obj := TJSONObject(Item);
        if (Obj.GetValue('error') <> nil) or
           (Obj.GetValue('validationError') <> nil) then
          ExtractJsonInputControlItem(Obj, AInfo)
        else
        begin
          MsgVal := CollapseWhitespace(
            JsonScalarToString(Obj.GetValue('message')), 250);
          if MsgVal <> '' then
            AppendUniquePart(AInfo.Parameters, MsgVal, '; ')
          else
            AppendUniquePart(AInfo.Parameters,
              CollapseWhitespace(Obj.ToString, 250), '; ');
        end;
      end
      else
      begin
        S := CollapseWhitespace(JsonScalarToString(Item), 250);
        AppendUniquePart(AInfo.Parameters, S, '; ');
      end;
    end;
  end
  else if AParamVal is TJSONObject then
  begin
    Obj := TJSONObject(AParamVal);
    if Obj.GetValue('parameter') <> nil then
      ExtractJsonParametersValue(Obj.GetValue('parameter'), AInfo)
    else
      ExtractJsonInputControlItem(Obj, AInfo);
  end
  else
    AppendUniquePart(AInfo.Parameters,
      CollapseWhitespace(JsonScalarToString(AParamVal), 250), '; ');
end;

procedure ExtractJsonErrorObject(AObj: TJSONObject;
  var AInfo: TJasperErrorInfo);
var
  Nested, ICVal: TJSONValue;
  ICArr: TJSONArray;
  I: Integer;
  CodeVal, MsgVal, UidVal, ErrVal, DescVal, DetailVal, TitleVal: string;
begin
  if AObj = nil then
    Exit;

  Nested := AObj.GetValue('errorDescriptor');
  if Nested is TJSONObject then
  begin
    ExtractJsonErrorObject(TJSONObject(Nested), AInfo);
    Exit;
  end;

  CodeVal := CollapseWhitespace(
    JsonScalarToString(AObj.GetValue('errorCode')), 120);
  MsgVal := CollapseWhitespace(
    JsonScalarToString(AObj.GetValue('message')), 300);
  UidVal := CollapseWhitespace(
    JsonScalarToString(AObj.GetValue('errorUid')), 100);

  if CodeVal <> '' then
  begin
    if AInfo.ErrorCode = '' then
      AInfo.ErrorCode := CodeVal
    else
      AppendUniquePart(AInfo.ErrorCode, CodeVal, ', ');
  end;
  AppendUniquePart(AInfo.MessageText, MsgVal, '; ');
  if (AInfo.ErrorUid = '') and (UidVal <> '') then
    AInfo.ErrorUid := UidVal;

  ExtractJsonParametersValue(AObj.GetValue('parameters'), AInfo);

  ICVal := AObj.GetValue('inputControlState');
  if ICVal is TJSONArray then
  begin
    ICArr := TJSONArray(ICVal);
    for I := 0 to ICArr.Count - 1 do
      if ICArr.Items[I] is TJSONObject then
        ExtractJsonInputControlItem(TJSONObject(ICArr.Items[I]), AInfo);
  end
  else if ICVal is TJSONObject then
    ExtractJsonInputControlItem(TJSONObject(ICVal), AInfo);

  if (AInfo.ErrorCode = '') and (AInfo.MessageText = '') and
     (AInfo.Parameters = '') and (AInfo.ErrorUid = '') then
  begin
    if (AObj.GetValue('id') <> nil) or (AObj.GetValue('label') <> nil) or
       (AObj.GetValue('validationError') <> nil) then
      ExtractJsonInputControlItem(AObj, AInfo);

    if AInfo.Parameters = '' then
    begin
      ErrVal := CollapseWhitespace(
        JsonScalarToString(AObj.GetValue('error')), 200);
      DescVal := CollapseWhitespace(
        JsonScalarToString(AObj.GetValue('error_description')), 300);
      DetailVal := CollapseWhitespace(
        JsonScalarToString(AObj.GetValue('detail')), 300);
      TitleVal := CollapseWhitespace(
        JsonScalarToString(AObj.GetValue('title')), 200);
      if (ErrVal <> '') and (DescVal <> '') then
      begin
        AInfo.ErrorCode := ErrVal;
        AppendUniquePart(AInfo.MessageText, DescVal, '; ');
      end
      else
      begin
        AppendUniquePart(AInfo.MessageText, DescVal, '; ');
        AppendUniquePart(AInfo.MessageText, DetailVal, '; ');
        AppendUniquePart(AInfo.MessageText, ErrVal, '; ');
        AppendUniquePart(AInfo.MessageText, TitleVal, '; ');
      end;
    end;
  end;
end;

function TryParseJasperJsonError(const ABody: string;
  var AInfo: TJasperErrorInfo): Boolean;
var
  Parsed: TJSONValue;
  Arr: TJSONArray;
  I: Integer;
begin
  Parsed := nil;
  try
    try
      Parsed := TJSONObject.ParseJSONValue(ABody);
    except
      Exit(False);
    end;
    if Parsed = nil then
      Exit(False);

    if Parsed is TJSONObject then
      ExtractJsonErrorObject(TJSONObject(Parsed), AInfo)
    else if Parsed is TJSONArray then
    begin
      Arr := TJSONArray(Parsed);
      for I := 0 to Arr.Count - 1 do
        if Arr.Items[I] is TJSONObject then
          ExtractJsonErrorObject(TJSONObject(Arr.Items[I]), AInfo);
    end;
  finally
    Parsed.Free;
  end;

  Result := (AInfo.ErrorCode <> '') or (AInfo.MessageText <> '') or
    (AInfo.Parameters <> '') or (AInfo.ErrorUid <> '');
end;

function TryParseJasperXmlError(const ABody: string;
  var AInfo: TJasperErrorInfo): Boolean;
var
  LowerBody: string;
  StartPos, NextPos: Integer;
  Block, CodeVal, MsgVal, ParamVal, UidVal, CtrlId, CtrlErr: string;
begin
  Result := False;
  LowerBody := LowerCase(ABody);
  if (Pos('<errordescriptor', LowerBody) = 0) and
     (Pos('<errorcode', LowerBody) = 0) and
     (Pos('<inputcontrolstate', LowerBody) = 0) then
    Exit;

  StartPos := 1;
  while ExtractXmlTagContent(ABody, 'errorDescriptor', StartPos, Block, NextPos) do
  begin
    CodeVal := CollapseWhitespace(ExtractFirstXmlTag(Block, 'errorCode'), 120);
    MsgVal := CollapseWhitespace(ExtractFirstXmlTag(Block, 'message'), 300);
    ParamVal := CollapseWhitespace(ExtractAllXmlTags(Block, 'parameter'), 300);
    UidVal := CollapseWhitespace(ExtractFirstXmlTag(Block, 'errorUid'), 100);
    if CodeVal <> '' then
    begin
      if AInfo.ErrorCode = '' then
        AInfo.ErrorCode := CodeVal
      else
        AppendUniquePart(AInfo.ErrorCode, CodeVal, ', ');
    end;
    AppendUniquePart(AInfo.MessageText, MsgVal, '; ');
    AppendUniquePart(AInfo.Parameters, ParamVal, '; ');
    if (AInfo.ErrorUid = '') and (UidVal <> '') then
      AInfo.ErrorUid := UidVal;
    if NextPos <= StartPos then
      Break;
    StartPos := NextPos;
  end;

  if (AInfo.ErrorCode = '') and (AInfo.MessageText = '') and
     (AInfo.Parameters = '') and (AInfo.ErrorUid = '') then
  begin
    AInfo.ErrorCode := CollapseWhitespace(
      ExtractFirstXmlTag(ABody, 'errorCode'), 120);
    AInfo.MessageText := CollapseWhitespace(
      ExtractFirstXmlTag(ABody, 'message'), 300);
    AInfo.Parameters := CollapseWhitespace(
      ExtractAllXmlTags(ABody, 'parameter'), 300);
    AInfo.ErrorUid := CollapseWhitespace(
      ExtractFirstXmlTag(ABody, 'errorUid'), 100);
  end;

  StartPos := 1;
  while ExtractXmlTagContent(ABody, 'inputControlState', StartPos, Block,
    NextPos) do
  begin
    CtrlId := CollapseWhitespace(ExtractFirstXmlTag(Block, 'id'), 80);
    if CtrlId = '' then
      CtrlId := CollapseWhitespace(ExtractFirstXmlTag(Block, 'label'), 80);
    CtrlErr := CollapseWhitespace(ExtractFirstXmlTag(Block, 'error'), 200);
    if CtrlErr <> '' then
    begin
      if CtrlId <> '' then
        AppendUniquePart(AInfo.Parameters, CtrlId + ': ' + CtrlErr, '; ')
      else
        AppendUniquePart(AInfo.Parameters, CtrlErr, '; ');
      if AInfo.ErrorCode = '' then
        AInfo.ErrorCode := 'input.controls.validation.error';
    end;
    if NextPos <= StartPos then
      Break;
    StartPos := NextPos;
  end;

  Result := (AInfo.ErrorCode <> '') or (AInfo.MessageText <> '') or
    (AInfo.Parameters <> '') or (AInfo.ErrorUid <> '');
end;

function JasperErrorHint(AStatusCode: Integer;
  const AErrorCode: string): string;
var
  Code: string;
begin
  Result := '';
  Code := LowerCase(Trim(AErrorCode));

  if (Code = 'input.controls.validation.error') or
     (Code = 'illegal.parameter.value.error') or
     (Code = 'mandatory.parameter.error') or
     (Code = 'invalid.parameter') then
    Exit('Parameter report tidak valid atau parameter wajib belum sesuai');

  if Code = 'resource.not.found' then
    Exit('Report atau resource tidak ditemukan di JasperReports Server');

  if (Code = 'access.denied') or
     (Code = 'authentication.error') or
     (Code = 'unauthorized') then
    Exit('Akses ditolak atau kredensial JasperReports Server tidak valid');

  if (Code = 'export.execution.rejected') or
     (Code = 'report.execution.failed') or
     (Code = 'fill.error') then
    Exit('Eksekusi atau pembuatan output report gagal di JasperReports Server');

  if (Code = 'unsupported.format') or
     (Code = 'output.format.not.supported') then
    Exit('Format output report tidak didukung oleh JasperReports Server');

  if (Code = 'generic.error') or
     (Code = 'unexpected.error') or
     (Code = 'internal.server.error') then
    Exit('Terjadi kesalahan internal pada JasperReports Server');

  case AStatusCode of
    204:
      Result := 'Report tidak menghasilkan data (respons kosong)';
    301, 302, 303, 307, 308:
      Result := 'Server mengalihkan permintaan (kemungkinan URL salah atau sesi/autentikasi gagal)';
    400:
      Result := 'Permintaan tidak valid (kemungkinan nama, tipe, atau nilai parameter report tidak sesuai)';
    401:
      Result := 'Autentikasi gagal (periksa JasperUser dan JasperPassword di OpenLab.ini)';
    403:
      Result := 'Akses ditolak (user Jasper tidak memiliki izin untuk report ini)';
    404:
      Result := 'Report atau endpoint REST tidak ditemukan di JasperReports Server';
    405:
      Result := 'Metode HTTP tidak didukung oleh JasperReports Server';
    406:
      Result := 'Format respons tidak diterima oleh JasperReports Server';
    500:
      Result := 'Terjadi kesalahan internal pada JasperReports Server';
    502, 503, 504:
      Result := 'JasperReports Server sedang tidak tersedia atau kelebihan beban';
  end;
end;

function FormatJasperHttpError(const AAction, ATarget: string;
  AStatusCode: Integer; const AContentType, ABody: string): string;
var
  Info: TJasperErrorInfo;
  Trimmed, LowerCT, LowerTrim, Hint, Detail, Line: string;
  Parsed: Boolean;
begin
  Info.ErrorCode := '';
  Info.MessageText := '';
  Info.Parameters := '';
  Info.ErrorUid := '';
  Info.RawSummary := '';

  Trimmed := Trim(ABody);
  LowerCT := LowerCase(AContentType);
  LowerTrim := LowerCase(Trimmed);
  Parsed := False;

  if Trimmed <> '' then
  begin
    if (Pos('json', LowerCT) > 0) or
       (Trimmed[1] = '{') or (Trimmed[1] = '[') then
      Parsed := TryParseJasperJsonError(Trimmed, Info);

    if (not Parsed) and
       ((Pos('xml', LowerCT) > 0) or
        (Pos('<errordescriptor', LowerTrim) > 0) or
        (Pos('<errorcode', LowerTrim) > 0) or
        (Pos('<inputcontrolstate', LowerTrim) > 0)) then
      Parsed := TryParseJasperXmlError(Trimmed, Info);

    if (not Parsed) and
       ((Pos('html', LowerCT) > 0) or
        (Pos('<html', LowerTrim) > 0) or
        (Pos('<!doctype html', LowerTrim) > 0)) then
      Info.RawSummary := ExtractHtmlErrorSummary(Trimmed);

    if (not Parsed) and (Info.RawSummary = '') then
      Info.RawSummary := CollapseWhitespace(Trimmed, 350);
  end;

  if AStatusCode > 0 then
    Result := Format('%s %s (HTTP %d).', [AAction, ATarget, AStatusCode])
  else
    Result := Format('%s %s.', [AAction, ATarget]);

  Hint := JasperErrorHint(AStatusCode, Info.ErrorCode);
  if Hint <> '' then
    Result := Result + sLineBreak + 'Penyebab: ' + Hint + '.';

  Detail := Info.MessageText;
  if Info.Parameters <> '' then
  begin
    if Detail = '' then
      Detail := Info.Parameters
    else if Pos(LowerCase(Info.Parameters), LowerCase(Detail)) = 0 then
      Detail := Detail + ' (' + Info.Parameters + ')';
  end;
  if Detail = '' then
    Detail := Info.RawSummary;

  if Detail <> '' then
  begin
    if Info.ErrorCode <> '' then
      Line := Format('Detail server [%s]: %s', [Info.ErrorCode, Detail])
    else
      Line := Format('Detail server: %s', [Detail]);
    Result := Result + sLineBreak + Line;
  end
  else if Info.ErrorCode <> '' then
    Result := Result + sLineBreak + 'Kode error server: ' + Info.ErrorCode;

  if (Info.ErrorUid <> '') and
     (Pos(LowerCase(Info.ErrorUid), LowerCase(Detail)) = 0) then
    Result := Result + sLineBreak +
      Format('Error UID: %s (cek jasperserver.log untuk detail stack trace)',
        [Info.ErrorUid]);
end;

function FormatJasperNetworkError(const AAction, ATarget: string;
  E: Exception): string;
var
  ProtoEx: EIdHTTPProtocolException;
  SockEx: EIdSocketError;
begin
  if E is EIdHTTPProtocolException then
  begin
    ProtoEx := EIdHTTPProtocolException(E);
    Result := FormatJasperHttpError(AAction, ATarget, ProtoEx.ErrorCode, '',
      ProtoEx.ErrorMessage);
    Exit;
  end;
  if E is EIdConnectTimeout then
    Result := Format('%s %s.' + sLineBreak +
      'Penyebab: Koneksi ke JasperReports Server timeout (server tidak merespons atau port salah).',
      [AAction, ATarget])
  else if E is EIdReadTimeout then
    Result := Format('%s %s.' + sLineBreak +
      'Penyebab: Waktu tunggu respons JasperReports Server habis (report terlalu lama diproses).',
      [AAction, ATarget])
  else if E is EIdSocketError then
  begin
    SockEx := EIdSocketError(E);
    Result := Format('%s %s.' + sLineBreak +
      'Penyebab: Gagal terhubung ke JasperReports Server (periksa layanan Tomcat/Jasper dan JasperUrl di OpenLab.ini).' +
      sLineBreak + 'Detail koneksi [%d]: %s',
      [AAction, ATarget, SockEx.LastError,
       CollapseWhitespace(SockEx.Message, 250)]);
  end
  else
    Result := Format('%s %s: %s',
      [AAction, ATarget, CollapseWhitespace(E.Message, 300)]);
end;

function JasperTransientNetError(E: Exception): Boolean;
begin
  Result := (E is EIdReadTimeout) or (E is EIdConnClosedGracefully);
end;

function JasperReportExists(const AConfig: TJasperConfig; const AUri: string;
  out AStatusCode: Integer; out AError: string): Boolean;
var
  HTTP: TIdHTTP;
  MS: TMemoryStream;
  CheckUrl: string;
  Tries: Integer;
begin
  AError := '';
  AStatusCode := 0;
  GCacheLock.Enter;
  try
    Result := GReportCache.IndexOf(AUri) >= 0;
  finally
    GCacheLock.Leave;
  end;
  if Result then
  begin
    AStatusCode := 200;
    Exit;
  end;

  CheckUrl := AConfig.BaseUrl + '/rest_v2/resources' + AUri;
  MS := TMemoryStream.Create;
  HTTP := TIdHTTP.Create(nil);
  try
    HTTP.ConnectTimeout := JASPER_CHECK_CONNECT_TIMEOUT;
    HTTP.ReadTimeout := JASPER_CHECK_READ_TIMEOUT;
    HTTP.HTTPOptions := HTTP.HTTPOptions +
      [hoNoProtocolErrorException, hoWantProtocolErrorContent];
    HTTP.Request.CustomHeaders.AddValue('Authorization',
      BasicAuthHeader(AConfig.User, AConfig.Password));
    Tries := JASPER_CHECK_MAX_TRIES;
    while True do
    begin
      try
        HTTP.Get(CheckUrl, MS);
        Break;
      except
        on E: Exception do
        begin
          if JasperTransientNetError(E) then
          begin
            // Server masih memproses/putus sementara: tunggu dan ulangi.
            Dec(Tries);
            if Tries > 0 then
            begin
              MS.Size := 0;
              MS.Position := 0;
              Sleep(JASPER_CHECK_RETRY_DELAY);
              Continue;
            end;
          end;
          if E is EIdHTTPProtocolException then
            AStatusCode := EIdHTTPProtocolException(E).ErrorCode
          else
            AStatusCode := 0;
          AError := FormatJasperNetworkError('Gagal memeriksa report di',
            CheckUrl, E);
          Result := False;
          Exit;
        end;
      end;
    end;
    AStatusCode := HTTP.ResponseCode;
    if AStatusCode = 200 then
    begin
      if Pos('text/html', LowerCase(HTTP.Response.ContentType)) > 0 then
      begin
        AError := FormatJasperHttpError('Gagal memeriksa report di', CheckUrl,
          AStatusCode, HTTP.Response.ContentType, DecodeStreamToUtf8(MS));
        Result := False;
        Exit;
      end;
      Result := True;
    end
    else
    begin
      AError := FormatJasperHttpError('Gagal memeriksa report di', CheckUrl,
        AStatusCode, HTTP.Response.ContentType, DecodeStreamToUtf8(MS));
      Result := False;
    end;
  finally
    HTTP.Free;
    MS.Free;
  end;

  if Result then
  begin
    GCacheLock.Enter;
    try
      if GReportCache.IndexOf(AUri) < 0 then
        GReportCache.Add(AUri);
    finally
      GCacheLock.Leave;
    end;
  end;
end;

function LooksLikeReportKode(const AName: string): Boolean;
var
  I: Integer;
begin
  Result := Length(AName) >= 15;
  if not Result then
    Exit;
  for I := 1 to 14 do
    if not CharInSet(AName[I], ['0'..'9']) then
      Exit(False);
  Result := AName[15] = '_';
end;

function ResolveJasperUri(const AConfig: TJasperConfig; const AName: string;
  out AUri, AError: string): Boolean;
var
  Override, PrimaryUri, AltUri, Err1, Err2: string;
  Code1, Code2: Integer;
begin
  AUri := '';
  AError := '';
  Override := JasperIniValue('JasperReports', AName, '');
  if Override <> '' then
  begin
    AUri := Override;
    Result := True;
    Exit;
  end;
  if LooksLikeReportKode(AName) then
  begin
    PrimaryUri := AConfig.ResultFolder + AName;
    AltUri := AConfig.ReportFolder + AName;
  end
  else
  begin
    PrimaryUri := AConfig.ReportFolder + AName;
    AltUri := AConfig.ResultFolder + AName;
  end;

  if JasperReportExists(AConfig, PrimaryUri, Code1, Err1) then
  begin
    AUri := PrimaryUri;
    Exit(True);
  end;

  if Code1 <> 404 then
  begin
    AError := Err1;
    Exit(False);
  end;

  if JasperReportExists(AConfig, AltUri, Code2, Err2) then
  begin
    AUri := AltUri;
    Exit(True);
  end;

  if Code2 <> 404 then
  begin
    AError := Err2;
    Exit(False);
  end;

  AError := Format(
    'Report "%s" tidak ditemukan di JasperReports Server (%s maupun %s).' +
    sLineBreak + '%s',
    [AName, PrimaryUri, AltUri, Err1]);
  Result := False;
end;

function JasperParamName(const AUri, AKey, AMap: string;
  APosition: Integer): string;
var
  Parts: TStringList;
  Key, N: string;
  I, Code: Integer;
begin
  if AMap <> '' then
  begin
    Parts := TStringList.Create;
    try
      Parts.Delimiter := ',';
      Parts.DelimitedText := AMap;
      if (APosition >= 0) and (APosition < Parts.Count) then
        Result := Trim(Parts[APosition])
      else
        Result := '';
    finally
      Parts.Free;
    end;
    if Result <> '' then
      Exit;
  end;
  if SameText(AKey, 'startDate') then
    Exit('START_DATE');
  if SameText(AKey, 'endDate') then
    Exit('END_DATE');

  Key := LowerCase(AKey);
  N := '';
  if Copy(Key, 1, 5) = 'param' then
    N := Copy(Key, 6, MaxInt)
  else if Copy(Key, 1, 6) = 'filter' then
    N := Copy(Key, 7, MaxInt);
  if N = '' then
    N := IntToStr(APosition + 1)
  else
  begin
    I := StrToIntDef(N, 0);
    if I > 0 then
      N := IntToStr(I)
    else
      N := IntToStr(APosition + 1);
  end;
  if Pos('/INFINITY/', UpperCase(AUri)) > 0 then
    Result := 'Parameter' + N
  else
    Result := 'PARAM' + N;
end;

// Simpan hasil report ke cache sesi uniGUI. REST Jasper selalu mengirim
// Content-Disposition: attachment, jadi URL REST tidak bisa tampil di iframe;
// file di cache ini yang dipakai (sementara, ikut terhapus bersama sesi).
function JasperFetchToCache(const AConfig: TJasperConfig; const ARestUrl,
  AExt: string; const AWantUrl: Boolean; out AValue, AError: string): Boolean;
var
  HTTP: TIdHTTP;
  MS: TMemoryStream;
  LocalPath, Url, Body, LowerCT: string;
  Tries: Integer;
begin
  Result := False;
  AValue := '';
  AError := '';
  MS := TMemoryStream.Create;
  HTTP := TIdHTTP.Create(nil);
  try
    HTTP.ConnectTimeout := JASPER_FETCH_CONNECT_TIMEOUT;
    HTTP.ReadTimeout := JASPER_FETCH_READ_TIMEOUT;
    HTTP.HTTPOptions := HTTP.HTTPOptions +
      [hoNoProtocolErrorException, hoWantProtocolErrorContent];
    HTTP.Request.CustomHeaders.AddValue('Authorization',
      BasicAuthHeader(AConfig.User, AConfig.Password));
    Tries := JASPER_FETCH_MAX_TRIES;
    while True do
    begin
      try
        HTTP.Get(ARestUrl, MS);
        Break;
      except
        on E: Exception do
        begin
          if JasperTransientNetError(E) then
          begin
            // Report masih digenerate/putus sementara: tunggu dan ulangi.
            Dec(Tries);
            if Tries > 0 then
            begin
              MS.Size := 0;
              MS.Position := 0;
              Sleep(JASPER_FETCH_RETRY_DELAY);
              Continue;
            end;
          end;
          AError := FormatJasperNetworkError('Gagal mengambil report dari',
            ARestUrl, E);
          Exit;
        end;
      end;
    end;
    if HTTP.ResponseCode <> 200 then
    begin
      Body := DecodeStreamToUtf8(MS);
      AError := FormatJasperHttpError('Gagal mengambil report dari', ARestUrl,
        HTTP.ResponseCode, HTTP.Response.ContentType, Body);
      Exit;
    end;
    if MS.Size = 0 then
    begin
      AError := Format(
        'JasperReports Server mengembalikan respons kosong (HTTP %d) untuk %s.',
        [HTTP.ResponseCode, ARestUrl]);
      Exit;
    end;
    LowerCT := LowerCase(HTTP.Response.ContentType);
    if (not SameText(AExt, 'html')) and (Pos('text/html', LowerCT) > 0) then
    begin
      Body := DecodeStreamToUtf8(MS);
      AError := FormatJasperHttpError('Gagal mengambil report dari', ARestUrl,
        HTTP.ResponseCode, HTTP.Response.ContentType, Body);
      Exit;
    end;
    if (not SameText(AExt, 'xml')) and (Pos('xml', LowerCT) > 0) then
    begin
      Body := DecodeStreamToUtf8(MS);
      if Pos('<errordescriptor', LowerCase(Body)) > 0 then
      begin
        AError := FormatJasperHttpError('Gagal mengambil report dari', ARestUrl,
          HTTP.ResponseCode, HTTP.Response.ContentType, Body);
        Exit;
      end;
    end;
    MS.Position := 0;
    LocalPath := UniServerModule.NewCacheFileUrl(False, AExt, '', 'jasper', Url);
    MS.SaveToFile(LocalPath);
    if AWantUrl then
      AValue := Url
    else
      AValue := LocalPath;
    Result := True;
  finally
    HTTP.Free;
    MS.Free;
  end;
end;

// Jalur REST JasperReports Server: tidak lewat bridge. AWantUrl=True untuk
// preview (dikembalikan URL cache untuk iframe), False untuk file/path lokal.
function TryJasperRestValue(const ACfg: TJasperConfig; const APayload,
  AFileType: string; const AWantUrl: Boolean;
  out AValue, AError: string): Boolean;
var
  Parsed: TJSONValue;
  Root, Req: TJSONObject;
  Pair: TJSONPair;
  ReportName, Uri, Query, PName, PVal, PMap, RestUrl: string;
  I, Position: Integer;
begin
  Result := False;
  AValue := '';
  AError := '';
  if (not ACfg.RestMode) then
  begin
    AError := 'JasperMode REST tidak aktif.';
    Exit;
  end;
  if (ACfg.BaseUrl = '') or (ACfg.User = '') then
  begin
    AError := 'Konfigurasi JasperUrl atau JasperUser di OpenLab.ini masih kosong.';
    Exit;
  end;
  if AFileType = '' then
  begin
    AError := 'Tipe file report tidak boleh kosong.';
    Exit;
  end;

  Parsed := TJSONObject.ParseJSONValue(APayload);
  try
    if not (Parsed is TJSONObject) then
    begin
      AError := 'Payload permintaan report bukan JSON yang valid.';
      Exit;
    end;
    Root := TJSONObject(Parsed);
    if (Root.Count <> 1) or (not (Root.Pairs[0].JsonValue is TJSONObject)) then
    begin
      AError := 'Struktur payload permintaan report tidak valid.';
      Exit;
    end;
    Req := TJSONObject(Root.Pairs[0].JsonValue);
    ReportName := GetJsonString(Req, 'reportName');
    if ReportName = '' then
    begin
      AError := 'Nama report masih kosong.';
      Exit;
    end;
    if not ResolveJasperUri(ACfg, ReportName, Uri, AError) then
      Exit;

    PMap := JasperIniValue('JasperParams', ReportName, '');
    Query := '';
    Position := 0;
    for I := 0 to Req.Count - 1 do
    begin
      Pair := Req.Pairs[I];
      if SameText(Pair.JsonString.Value, 'reportName') or
         SameText(Pair.JsonString.Value, 'fileType') then
        Continue;
      PVal := Pair.JsonValue.Value;
      if PVal <> '' then
      begin
        PName := JasperParamName(Uri, Pair.JsonString.Value, PMap, Position);
        if Query <> '' then
          Query := Query + '&';
        Query := Query + TIdURI.ParamsEncode(PName) + '=' +
          TIdURI.ParamsEncode(PVal);
      end;
      Inc(Position);
    end;

    RestUrl := ACfg.BaseUrl + '/rest_v2/reports' + Uri + '.' + LowerCase(AFileType);
    if Query <> '' then
      RestUrl := RestUrl + '?' + Query;
    Result := JasperFetchToCache(ACfg, RestUrl, LowerCase(AFileType), AWantUrl,
      AValue, AError);
  finally
    Parsed.Free;
  end;
end;

function ExecuteJasperPost(const ARoute, APayload, AFileType: string;
  AMode: TJasperResponseMode; out AStatus: Boolean;
  AAllowDirectUrl: Boolean = True): string;
var
  S: TStringList;
  HTTP: TIdHTTP;
  cookie: TIdCookieManager;
  JSON: TJSONObject;
  Cfg: TJasperConfig;
  FUrl, ResponseBody, FileName, FullPath, OkFlag, DirectUrl, RestErr: string;
  WantUrl: Boolean;
begin
  Result := '';
  AStatus := False;

  Cfg := ReadJasperConfig;
  if Cfg.RestMode then
  begin
    WantUrl := SameText(AFileType, 'pdf') or SameText(AFileType, 'html');
    WantUrl := AAllowDirectUrl and WantUrl;
    if TryJasperRestValue(Cfg, APayload, AFileType, WantUrl, DirectUrl, RestErr) then
    begin
      Result := DirectUrl;
      AStatus := True;
      Exit;
    end;
    if RestErr = '' then
      RestErr := 'Gagal mengambil report dari JasperReports Server di ' +
        Cfg.BaseUrl;
    if AMode = jrmCheckStatusField then
    begin
      Result := RestErr;
      AStatus := False;
      Exit;
    end;
    raise Exception.Create(RestErr);
  end;

  S := TStringList.Create;
  HTTP := TIdHTTP.Create(nil);
  cookie := TIdCookieManager.Create(nil);
  JSON := nil;
  try
    S.Add(APayload);

    HTTP.Request.Accept := 'application/json';
    HTTP.AllowCookies := True;
    HTTP.HandleRedirects := True;
    HTTP.CookieManager := cookie;
    HTTP.Request.ContentType := 'text/xml';
    HTTP.HTTPOptions := [hoWaitForUnexpectedData, hoTreat302Like303];
    HTTP.Request.CustomHeaders.AddValue('Authorization', 'Basic ' + Cfg.Token);

    OutputDebugString(PChar(Cfg.BaseUrl));
    ResponseBody := HTTP.Post(Cfg.BaseUrl + '/' + ARoute + '/', S);

    FUrl := UniServerModule.FilesFolderURL + 'jasper/';
    JSON := TJSONObject.ParseJSONValue(ResponseBody) as TJSONObject;
    if JSON = nil then
    begin
      Result := ResponseBody;
      Exit;
    end;

    FileName := GetJsonString(JSON, 'filename');
    FullPath := GetJsonString(JSON, 'fullpath');

    case AMode of
      jrmPdfUrlElsePath:
        begin
          if SameText(AFileType, 'pdf') then
            Result := FUrl + FileName
          else
            Result := FullPath;
          AStatus := Result <> '';
        end;
      jrmPdfOrHtmlUrlElsePath:
        begin
          if SameText(AFileType, 'pdf') or SameText(AFileType, 'html') then
            Result := FUrl + FileName
          else
            Result := FullPath;
          AStatus := Result <> '';
        end;
      jrmForceUrl:
        begin
          Result := FUrl + FileName;
          AStatus := Result <> '';
        end;
      jrmForceFullPath:
        begin
          Result := FullPath;
          AStatus := Result <> '';
        end;
      jrmCheckStatusField:
        begin
          OkFlag := GetJsonString(JSON, 'status');
          if SameText(OkFlag, 'true') then
          begin
            Result := FullPath;
            AStatus := True;
          end
          else
          begin
            Result := GetJsonString(JSON, 'content');
            AStatus := False;
          end;
        end;
    end;
  finally
    JSON.Free;
    HTTP.Free;
    cookie.Free;
    S.Free;
  end;
end;

function BuildExecReq6Payload(const ARoot, AFileType, AReportName,
  AParam1, AParam2, AParam3, AParam4, AParam5, AParam6: string): string;
begin
  Result := '{"' + ARoot + '": {"fileType": "' + AFileType +
    '","reportName": "' + AReportName + '","param1": "' + AParam1 +
    '","param2": "' + AParam2 + '","param3": "' + AParam3 + '","param4": "' +
    AParam4 + '","param5": "' + AParam5 + '","param6": "' + AParam6 + '"}}';
end;

function BuildExecutionRequestPayload(const AFileType, AReportName,
  AStartDate, AEndDate, AK1, AV1, AK2, AV2, AK3, AV3: string): string;
begin
  Result := '{"reportExecutionRequest": {"fileType": "' + AFileType +
    '","reportName": "' + AReportName + '","startDate": "' + AStartDate +
    '","endDate": "' + AEndDate + '","' + AK1 + '": "' + AV1 + '","' + AK2 +
    '": "' + AV2 + '","' + AK3 + '": "' + AV3 + '"}}';
end;

function reportExecutionRequestFilter(file_type: String; report_name: string;
  start_date: string; end_date: string; filter1: string; filter2: string;
  filter3: string): string;
var
  DummyStatus: Boolean;
begin
  Result := ExecuteJasperPost('reportExecutions',
    BuildExecutionRequestPayload(file_type, report_name, start_date, end_date,
    'filter1', filter1, 'filter2', filter2, 'filter3', filter3),
    file_type, jrmPdfUrlElsePath, DummyStatus);
end;

function reportExecutionRequest(file_type: String; report_name: string;
  start_date: string; end_date: string; param1: string; param2: string;
  param3: string): string;
var
  DummyStatus: Boolean;
begin
  Result := ExecuteJasperPost('reportExecutions',
    BuildExecutionRequestPayload(file_type, report_name, start_date, end_date,
    'param1', param1, 'param2', param2, 'param3', param3),
    file_type, jrmPdfUrlElsePath, DummyStatus);
end;

function reportExecutionRequestParam(file_type: String; report_name: string;
  start_date: string; end_date: string; param1: string; param2: string;
  param3: string): string;
var
  DummyStatus: Boolean;
begin
  Result := ExecuteJasperPost('reportExecutions',
    BuildExecutionRequestPayload(file_type, report_name, start_date, end_date,
    'param1', param1, 'param2', param2, 'param3', param3),
    file_type, jrmPdfUrlElsePath, DummyStatus);
end;

function ExecReportParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string; param4: string;
  param5: string; param6: string): string;
var
  DummyStatus: Boolean;
begin
  Result := ExecuteJasperPost('reportExecParams',
    BuildExecReq6Payload('reportExecReqParams', file_type, report_name,
    param1, param2, param3, param4, param5, param6),
    file_type, jrmPdfUrlElsePath, DummyStatus);
end;

function reportExecReqParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string; param4: string;
  param5: string; param6: string): string;
var
  DummyStatus: Boolean;
begin
  Result := ExecuteJasperPost('reportExecParams',
    BuildExecReq6Payload('reportExecReqParams', file_type, report_name,
    param1, param2, param3, param4, param5, param6),
    file_type, jrmPdfUrlElsePath, DummyStatus);
end;

function reportExecReqFileParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string; param4: string;
  param5: string; param6: string; out status: boolean): string;
begin
  // Dipakai untuk mencetak (QZ membaca file dari disk), jadi wajib path lokal.
  Result := ExecuteJasperPost('reportExecParams',
    BuildExecReq6Payload('reportExecReqParams', file_type, report_name,
    param1, param2, param3, param4, param5, param6),
    file_type, jrmPdfUrlElsePath, status, False);
end;

initialization
  GCacheLock := TCriticalSection.Create;
  GReportCache := TStringList.Create;
  GReportCache.Sorted := True;
  GReportCache.Duplicates := dupIgnore;

finalization
  FreeAndNil(GReportCache);
  FreeAndNil(GCacheLock);

end.
