unit UnitReportDisplay;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniPanel, uniButton, uniGUIBaseClasses,
  uniURLFrame;

type
  TfrmReportDisplay = class(TUniForm)
    UniURLFrame1: TUniURLFrame;
    pnlBottom: TUniPanel;
    UniButton1: TUniButton;
    procedure UniFormAfterShow(Sender: TObject);
    procedure UniButton1Click(Sender: TObject);
  private
    { Private declarations }
  public
    { Public declarations }
  end;

function frmReportDisplay: TfrmReportDisplay;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitOpenLabsBrand;

function frmReportDisplay: TfrmReportDisplay;
begin
  Result := TfrmReportDisplay(UniMainModule.GetFormInstance(TfrmReportDisplay));
end;

procedure TfrmReportDisplay.UniFormAfterShow(Sender: TObject);
begin
  UniSession.AddJS(
    'try {' +
    '  var b1 = document.getElementById("' + UniButton1.JSName + '_id");' +
    '  if (b1) { b1.classList.add("sf-btn-primary"); b1.style.backgroundImage="none"; b1.style.backgroundColor="' + OL_PRIMARY_HEX + '"; b1.style.borderColor="' + OL_PRIMARY_BORDER_HEX + '"; }' +
    '  var s1 = document.getElementById("' + UniButton1.JSName + '_id-btnInnerEl");' +
    '  if (s1) { s1.style.color="#ffffff"; }' +
    '} catch(e) {}'
  );
end;

procedure TfrmReportDisplay.UniButton1Click(Sender: TObject);
begin
  Close;
end;

end.
