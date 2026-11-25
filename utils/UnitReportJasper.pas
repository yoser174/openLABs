unit UnitReportJasper;

interface

uses
  SysUtils;

function reportExecReqFileParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string; out status: boolean): string;
function reportExecReqParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string): string;
function reportExecReqParamsDownload(file_type: String; report_name: string;
  param1: string; param2: string; param3: string): string;

implementation

uses
  uniGUIApplication, UnitJasper;

function BuildPayload3(const AFileType, AReportName, AParam1, AParam2,
  AParam3: string): string;
begin
  Result := '{"reportExecReqParams": {"fileType": "' + AFileType +
    '","reportName": "' + AReportName + '","param1": "' + AParam1 +
    '","param2": "' + AParam2 + '","param3": "' + AParam3 + '"}}';
end;

function reportExecReqParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string): string;
var
  DummyStatus: Boolean;
begin
  UniSession.Synchronize();
  Result := ExecuteJasperPost('reportExecParams',
    BuildPayload3(file_type, report_name, param1, param2, param3),
    file_type, jrmPdfOrHtmlUrlElsePath, DummyStatus);
end;

function reportExecReqParamsDownload(file_type: String; report_name: string;
  param1: string; param2: string; param3: string): string;
var
  DummyStatus: Boolean;
begin
  UniSession.Synchronize();
  // Butuh path lokal (dipakai SendFile), bukan URL.
  Result := ExecuteJasperPost('reportExecParams',
    BuildPayload3(file_type, report_name, param1, param2, param3),
    file_type, jrmForceFullPath, DummyStatus, False);
end;

function reportExecReqFileParams(file_type: String; report_name: string;
  param1: string; param2: string; param3: string; out status: boolean): string;
begin
  status := False;
  UniSession.Synchronize();
  // Hasilnya dipakai sebagai path file untuk printing, bukan URL.
  Result := ExecuteJasperPost('reportExecParams',
    BuildPayload3(file_type, report_name, param1, param2, param3),
    file_type, jrmCheckStatusField, status, False);
end;

end.
