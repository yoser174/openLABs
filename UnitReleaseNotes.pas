unit UnitReleaseNotes;

interface

uses
  Windows, Messages, SysUtils, Variants, Classes, Graphics,
  Controls, Forms, uniGUITypes, uniGUIAbstractClasses,
  uniGUIClasses, uniGUIForm, uniButton, uniMemo, uniGUIBaseClasses, uniPanel,
  uniPageControl, uniImage, uniLabel;

type
  TfrmReleaseNote = class(TUniForm)
    imgTop: TUniImage;
    lblProductHtml: TUniLabel;
    PageControl1: TUniPageControl;
    tsAbout: TUniTabSheet;
    lblAboutHtml: TUniLabel;
    tsReleaseNotes: TUniTabSheet;
    UniMemo1: TUniMemo;
    lblCopyright: TUniLabel;
    UniButton1: TUniButton;
    procedure UniFormCreate(Sender: TObject);
    procedure UniFormAfterShow(Sender: TObject);
    procedure UniButton1Click(Sender: TObject);
    procedure lblCopyrightClick(Sender: TObject);
  private
    { Private declarations }
  public
    { Public declarations }
    procedure ShowAbout(AAboutTab: Boolean);
  end;

function frmReleaseNote: TfrmReleaseNote;

implementation

{$R *.dfm}

uses
  MainModule, uniGUIApplication, UnitOpenLabsBrand;

function frmReleaseNote: TfrmReleaseNote;
begin
  Result := TfrmReleaseNote(UniMainModule.GetFormInstance(TfrmReleaseNote));
end;

procedure TfrmReleaseNote.ShowAbout(AAboutTab: Boolean);
begin
  if AAboutTab then
  begin
    Caption := 'About OpenLABs';
    PageControl1.ActivePage := tsAbout;
  end
  else
  begin
    Caption := 'Release Notes - OpenLABs';
    PageControl1.ActivePage := tsReleaseNotes;
  end;
  ShowModal;
end;

procedure TfrmReleaseNote.UniFormCreate(Sender: TObject);
begin
  imgTop.ClientEvents.UniEvents.Values['beforeInit'] :=
    BuildBeforeInitHtmlJs(BuildOpenLabsTopWaveSvg('olAboutTopWave', imgTop.Width, imgTop.Height), True);
  lblProductHtml.Caption :=
    '<div style="display:flex;align-items:center;justify-content:space-between;' +
    'padding:6px 20px 4px 20px;box-sizing:border-box;">' +
    '<div>' +
    '<div style="font-family:Arial,Helvetica,sans-serif;font-size:20px;font-weight:bold;' +
    'color:' + OL_DARK_INK_HEX + ';line-height:1.2;">' +
    OL_PRODUCT_NAME + '</div>' +
    '<div style="font-family:''Times New Roman'',Georgia,serif;font-style:italic;' +
    'font-size:16px;color:' + OL_DARK_INK_HEX + ';margin-top:2px;">' +
    'Version 0.1.19</div>' +
    '</div>' +
    BuildOpenLabsLogoSvg('olAboutProdLogo', 132, 36) +
    '</div>';

  lblCopyright.Caption := OL_COPYRIGHT_TEXT;
  lblCopyright.Cursor := crDefault;
  lblCopyright.Font.Color := clGray;
  lblCopyright.Font.Style := [];

  lblAboutHtml.Caption :=
    '<div style="width:100%;height:244px;overflow-y:auto;overflow-x:hidden;' +
    'box-sizing:border-box;padding:10px 18px;background:#ffffff;color:' + OL_DARK_INK_HEX + ';' +
    'font-family:Tahoma,Arial,sans-serif;font-size:12px;line-height:1.45;">' +
    '<div style="display:flex;justify-content:space-between;align-items:flex-start;padding-bottom:8px;border-bottom:1px solid ' + OL_CARD_BORDER_HEX + ';">' +
      '<div>' +
        '<div style="font-weight:bold;margin-bottom:4px;">Manufacturer</div>' +
        '<div>' + OL_COMPANY_NAME + '</div>' +
        '<div>Version 0.1.19</div>' +
      '</div>' +
      BuildOpenLabsManufacturerSvg +
    '</div>' +
    '<div style="padding:8px 0;border-bottom:1px solid ' + OL_CARD_BORDER_HEX + ';">' +
      '<div style="font-weight:bold;margin-bottom:3px;">Country of Origin:</div>' +
      '<div>Indonesia</div>' +
    '</div>' +
    '<div style="padding:8px 0;border-bottom:1px solid ' + OL_CARD_BORDER_HEX + ';">' +
      '<div style="font-weight:bold;margin-bottom:3px;">Intended Use:</div>' +
      '<div>' + OL_PRODUCT_NAME + ' is a software solution to manage sample workflow, clinical laboratory testing, and reporting in professional laboratories.</div>' +
    '</div>' +
    '<div style="display:flex;justify-content:space-between;align-items:center;padding-top:8px;">' +
      '<div>' +
        '<div style="font-weight:bold;margin-bottom:3px;">Consult instructions for use</div>' +
        '<div>Silakan lihat catatan rilis pada tab Release notes untuk riwayat pembaruan.</div>' +
      '</div>' +
      BuildOpenLabsInformationSvg +
    '</div>' +
    '</div>';
end;

procedure TfrmReleaseNote.UniFormAfterShow(Sender: TObject);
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

procedure TfrmReleaseNote.lblCopyrightClick(Sender: TObject);
begin
  // Full white-label OpenLABs: tidak membuka tautan eksternal
end;

procedure TfrmReleaseNote.UniButton1Click(Sender: TObject);
begin
  Close;
end;

end.
