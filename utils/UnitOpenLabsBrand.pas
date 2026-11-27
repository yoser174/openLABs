unit UnitOpenLabsBrand;

{ Identitas visual, palet warna, dan SVG native OpenLABs agar konsisten
  penuh dengan build OpenLABs di simpleflow-lis-1. }

interface

uses
  SysUtils, Graphics;

const
  OL_PRODUCT_NAME        = 'OpenLABs';
  OL_COMPANY_NAME        = 'OpenLABs';
  OL_COPYRIGHT_TEXT      = 'Copyright '#169' 2026. OpenLABs';
  OL_FAVICON_VERSION     = 'v=ol1';

  OL_PRIMARY_HEX         = '#4D7A7B';
  OL_PRIMARY_HOVER_HEX   = '#3C6364';
  OL_PRIMARY_BORDER_HEX  = '#355859';
  OL_PRIMARY_BORDER_HOV  = '#2B494A';
  OL_PRIMARY_DARK_HEX    = '#2B3958';
  OL_ACCENT_HEX          = '#D94E3B';
  OL_DARK_INK_HEX        = '#1A2433';
  OL_DARK_INK_COLOR      = TColor($0033241A);
  OL_PRIMARY_COLOR       = TColor($007B7A4D);

  OL_PAGE_BG_HEX         = '#F3F7F7';
  OL_CARD_BORDER_HEX     = '#D3E2E2';
  OL_SPINNER_TRACK_HEX   = '#DDEAEA';
  OL_WAVE_TINT_HEX       = '#EFF5F5';
  OL_TOPBAR_BG_CSS       = 'linear-gradient(180deg, #FFFFFF 0%, #F2F7F7 100%)';
  OL_TOPBAR_BORDER_CSS   = 'linear-gradient(90deg, #2B3958 0%, #4D7A7B 58%, #6E9596 82%, #D94E3B 100%) 1';
  OL_PANEL_HEADER_CSS    = 'linear-gradient(90deg, #2B3958 0%, #4D7A7B 100%)';
  OL_TOOLBAR_BG_HEX      = '#EAF2F2';
  OL_TOOLBAR_BORDER_HEX  = '#C2D6D6';
  OL_WINDOW_BORDER_HEX   = '#8FB0B1';
  OL_WINDOW_HDR_CSS      = 'linear-gradient(180deg, #EBF3F3 0%, #D5E5E5 100%)';
  OL_WINDOW_HDR_BG_HEX   = '#DFECEC';
  OL_MENU_ACTIVE_BG_HEX  = '#E5F0F0';
  OL_MENU_ACTIVE_BRD_HEX = '#C6DEDE';
  OL_BTN_GRAD_CSS        = 'linear-gradient(180deg, #F3F8F8 0%, #DFECEC 100%)';
  OL_BTN_BG_HEX          = '#DFECEC';
  OL_BTN_BORDER_HEX      = '#8BAFAF';
  OL_READONLY_BG_HEX     = '#EEF4F4';
  OL_TAB_BAR_BG_HEX      = '#DDEAEA';
  OL_TAB_HOVER_BG_HEX    = '#CFE2E2';
  OL_GROUPBOX_BG_HEX     = '#D8E8E8';
  OL_GROUPBOX_BRD_HEX    = '#95B3B4';
  OL_COL_HDR_BG_HEX      = '#E2EEEE';
  OL_COL_HDR_OVER_HEX    = '#CFE2E2';
  OL_COL_HDR_DARK_HEX    = '#6F9091';
  OL_GRID_CELL_BRD_HEX   = '#CFE0E0';
  OL_GROUP_ROW_BG_HEX    = '#DDEBEB';
  OL_GROUP_ROW_BRD_HEX   = '#9AB5B6';
  OL_HOME_TILE_BORDER    = '#E8F0F0';

function BuildBeforeInitHtmlJs(const AHtml: string;
  AFullWidth: Boolean = False): string;
function BuildOpenLabsTopWaveSvg(const AGradId: string;
  AWidth: Integer = 592; AHeight: Integer = 66): string;
function BuildOpenLabsLogoSvg(const AGradId: string;
  AWidth: Integer = 154; AHeight: Integer = 41;
  const AClassName: string = ''): string;
function BuildOpenLabsTopLogoSvg(const AGradId: string;
  AWidth: Integer = 140; AHeight: Integer = 36): string;
function BuildOpenLabsTreeCubeSvg: string;
function BuildOpenLabsTreeCubeCssUrl: string;
function BuildOpenLabsManufacturerSvg: string;
function BuildOpenLabsInformationSvg: string;
function BuildOpenLabsFaviconDataUrl: string;
function BuildOpenLabsInfoIconSvg(const AKind: string;
  ASelected: Boolean = False): string;
function BuildOpenLabsWarningIconSvg(ASize: Integer = 18): string;

implementation

function BuildBeforeInitHtmlJs(const AHtml: string;
  AFullWidth: Boolean): string;
var
  Esc, WidthJs: string;
begin
  Esc := StringReplace(AHtml, '\', '\\', [rfReplaceAll]);
  Esc := StringReplace(Esc, '"', '\"', [rfReplaceAll]);
  Esc := StringReplace(Esc, #13, '', [rfReplaceAll]);
  Esc := StringReplace(Esc, #10, '', [rfReplaceAll]);
  if AFullWidth then
    WidthJs := 'delete config.width; config.anchor = "100%"; config.style = "background: none; clip: auto;"; '
  else
    WidthJs := '';
  Result := 'function beforeInit(sender, config) { ' + WidthJs + 'config.html = "' + Esc + '"; }';
end;

function OpenLabsInnerSvg(const AGradId: string): string;
begin
  Result :=
    '<defs>' +
    '<linearGradient id="' + AGradId + '" x1="0%" y1="0%" x2="0%" y2="100%">' +
    '<stop offset="0%" stop-color="#769D9E"/>' +
    '<stop offset="100%" stop-color="#5B8587"/>' +
    '</linearGradient>' +
    '</defs>' +
    '<circle cx="48" cy="48" r="42" fill="url(#' + AGradId + ')"/>' +
    '<path d="M37,22 H59 A2.2,2.2 0 0 1 59,26.4 H54.5 V38.5 L75,69.5 Q77,73.5 72.5,73.5 H23.5 Q19,73.5 21,69.5 L41.5,38.5 V26.4 H37 A2.2,2.2 0 0 1 37,22 Z" fill="#F5EFE4"/>' +
    '<polygon points="45.2,45.5 50.8,45.5 69.5,69.2 26.5,69.2" fill="#34405E"/>' +
    '<circle cx="48" cy="43.5" r="2.1" fill="#E56B54"/>' +
    '<circle cx="43.5" cy="52" r="2.2" fill="#D94E3B"/>' +
    '<circle cx="52" cy="54.8" r="2.0" fill="#E56B54"/>' +
    '<circle cx="39.5" cy="60.5" r="2.4" fill="#D94E3B"/>' +
    '<circle cx="47.5" cy="63" r="2.5" fill="#D94E3B"/>' +
    '<circle cx="56" cy="61.5" r="2.3" fill="#E56B54"/>' +
    '<circle cx="35.5" cy="65.8" r="1.9" fill="#E56B54"/>' +
    '<circle cx="52.5" cy="66.2" r="2.0" fill="#D94E3B"/>' +
    '<text x="106" y="65" font-family="Segoe UI, Arial, Helvetica, sans-serif" ' +
    'font-size="52" font-weight="400" letter-spacing="-0.5" fill="#1A2433">OpenLABs</text>';
end;

function BuildOpenLabsTopWaveSvg(const AGradId: string;
  AWidth: Integer; AHeight: Integer): string;
begin
  Result :=
    '<svg width="100%" height="' + IntToStr(AHeight) + '" ' +
    'viewBox="0 0 592 66" preserveAspectRatio="none" ' +
    'style="display:block;width:100%;height:100%;" aria-hidden="true">' +
    '<defs>' +
    '<linearGradient id="' + AGradId + '" x1="0%" y1="0%" x2="100%" y2="0%">' +
    '<stop offset="0%" stop-color="#4D7A7B"/>' +
    '<stop offset="48%" stop-color="#5F888A"/>' +
    '<stop offset="100%" stop-color="#739B9D"/>' +
    '</linearGradient>' +
    '</defs>' +
    '<rect width="592" height="66" fill="#FFFFFF"/>' +
    '<path fill="' + OL_WAVE_TINT_HEX + '" d="M0,0 H592 V42.4 C395,60.6 155,61.8 0,44.0 Z"/>' +
    '<path fill="url(#' + AGradId + ')" ' +
    'd="M0,43.5 C155,61.5 395,60.2 592,41.8 L592,43.6 C410,65.8 165,69.8 0,56.2 Z"/>' +
    '</svg>';
end;

function BuildOpenLabsLogoSvg(const AGradId: string;
  AWidth: Integer; AHeight: Integer; const AClassName: string): string;
var
  ClsAttr: string;
begin
  if AClassName <> '' then
    ClsAttr := 'class="' + AClassName + '" '
  else
    ClsAttr := '';
  Result :=
    '<svg ' + ClsAttr + 'width="' + IntToStr(AWidth) + '" height="' + IntToStr(AHeight) + '" ' +
    'viewBox="0 0 360 96" style="overflow:visible;" role="img" aria-label="OpenLABs">' +
    OpenLabsInnerSvg(AGradId) +
    '</svg>';
end;

function BuildOpenLabsTopLogoSvg(const AGradId: string;
  AWidth: Integer; AHeight: Integer): string;
begin
  Result :=
    '<div style="display:flex;align-items:center;justify-content:flex-end;' +
    'width:' + IntToStr(AWidth) + 'px;height:' + IntToStr(AHeight) + 'px;" ' +
    'role="img" aria-label="OpenLABs">' +
    '<svg width="135" height="36" viewBox="0 0 360 96" style="display:block;overflow:visible;">' +
    OpenLabsInnerSvg(AGradId) +
    '</svg>' +
    '</div>';
end;

function BuildOpenLabsTreeCubeSvg: string;
begin
  Result :=
    '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">' +
    '<defs>' +
    '<linearGradient id="tcTop" x1="0%" y1="0%" x2="100%" y2="100%">' +
    '<stop offset="0%" stop-color="#C4DCDA"/>' +
    '<stop offset="100%" stop-color="#9AC0C1"/>' +
    '</linearGradient>' +
    '<linearGradient id="tcLeft" x1="0%" y1="0%" x2="100%" y2="100%">' +
    '<stop offset="0%" stop-color="#334663"/>' +
    '<stop offset="100%" stop-color="#202D46"/>' +
    '</linearGradient>' +
    '<linearGradient id="tcRight" x1="0%" y1="0%" x2="100%" y2="100%">' +
    '<stop offset="0%" stop-color="#6E9596"/>' +
    '<stop offset="100%" stop-color="#4D7A7B"/>' +
    '</linearGradient>' +
    '</defs>' +
    '<path d="M8 2.5L12.8 5.2L8 7.9L3.2 5.2Z" fill="url(#tcTop)"/>' +
    '<path d="M3.2 5.2L8 7.9L8 13.5L3.2 10.8Z" fill="url(#tcLeft)"/>' +
    '<path d="M8 7.9L12.8 5.2L12.8 10.8L8 13.5Z" fill="url(#tcRight)"/>' +
    '<path d="M3.5 5.35L8 7.9L12.5 5.35" fill="none" stroke="#D2DDF9" stroke-width="0.55" stroke-opacity="0.7"/>' +
    '<path d="M8 7.9L8 13.3" fill="none" stroke="#9EB3EE" stroke-width="0.6" stroke-opacity="0.75"/>' +
    '<path d="M8 2.5L12.8 5.2L12.8 10.8L8 13.5L3.2 10.8L3.2 5.2Z" fill="none" stroke="#2B3958" stroke-width="0.45" stroke-opacity="0.45" stroke-linejoin="round"/>' +
    '</svg>';
end;

function BuildOpenLabsTreeCubeCssUrl: string;
var
  S: string;
begin
  S := BuildOpenLabsTreeCubeSvg;
  S := StringReplace(S, '%', '%25', [rfReplaceAll]);
  S := StringReplace(S, '#', '%23', [rfReplaceAll]);
  S := StringReplace(S, '"', '''', [rfReplaceAll]);
  S := StringReplace(S, '<', '%3C', [rfReplaceAll]);
  S := StringReplace(S, '>', '%3E', [rfReplaceAll]);
  Result := 'url("data:image/svg+xml;utf8,' + S + '")';
end;

function BuildOpenLabsManufacturerSvg: string;
begin
  Result :=
    '<svg width="58" height="58" viewBox="0 0 93 93" ' +
    'style="margin-left:12px;flex:0 0 58px;display:block;" ' +
    'role="img" aria-label="Manufacturer">' +
    '<path fill="#000000" ' +
    'd="M13,76 V52 L21,37 L29,52 L37,37 L45,52 L53,37 L61,52 V15 H78 V76 Z"/>' +
    '</svg>';
end;

function BuildOpenLabsInformationSvg: string;
begin
  Result :=
    '<svg width="48" height="44" viewBox="0 0 79 74" ' +
    'style="margin-left:12px;flex:0 0 48px;display:block;" ' +
    'role="img" aria-label="Consult instructions for use">' +
    '<path fill="#FFFFFF" stroke="#000000" stroke-width="3.2" stroke-linejoin="miter" ' +
    'd="M39.5,15 C31,10.8 23.5,19.8 6.5,16.5 V64.5 C23.5,67.8 31,58.2 39.5,62 Z"/>' +
    '<path fill="#FFFFFF" stroke="#000000" stroke-width="3.2" stroke-linejoin="miter" ' +
    'd="M39.5,15 C48,10.8 55.5,19.8 72.5,16.5 V64.5 C55.5,67.8 48,58.2 39.5,62 Z"/>' +
    '<line x1="39.5" y1="14.5" x2="39.5" y2="62.5" stroke="#000000" stroke-width="3.2"/>' +
    '<circle cx="57" cy="29" r="4.3" fill="#000000"/>' +
    '<path fill="#000000" d="M50,36 H61.5 V50 H65 V54 H49.5 V50 H53 V40 H50 Z"/>' +
    '</svg>';
end;

function BuildOpenLabsFaviconDataUrl: string;
var
  S: string;
begin
  S :=
    '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 96 96">' +
    '<defs>' +
    '<linearGradient id="olFav" x1="0%" y1="0%" x2="0%" y2="100%">' +
    '<stop offset="0%" stop-color="#769D9E"/>' +
    '<stop offset="100%" stop-color="#5B8587"/>' +
    '</linearGradient>' +
    '</defs>' +
    '<circle cx="48" cy="48" r="42" fill="url(#olFav)"/>' +
    '<path d="M37,22 H59 A2.2,2.2 0 0 1 59,26.4 H54.5 V38.5 L75,69.5 Q77,73.5 72.5,73.5 H23.5 Q19,73.5 21,69.5 L41.5,38.5 V26.4 H37 A2.2,2.2 0 0 1 37,22 Z" fill="#F5EFE4"/>' +
    '<polygon points="45.2,45.5 50.8,45.5 69.5,69.2 26.5,69.2" fill="#34405E"/>' +
    '<circle cx="48" cy="43.5" r="2.1" fill="#E56B54"/>' +
    '<circle cx="43.5" cy="52" r="2.2" fill="#D94E3B"/>' +
    '<circle cx="52" cy="54.8" r="2.0" fill="#E56B54"/>' +
    '<circle cx="39.5" cy="60.5" r="2.4" fill="#D94E3B"/>' +
    '<circle cx="47.5" cy="63" r="2.5" fill="#D94E3B"/>' +
    '<circle cx="56" cy="61.5" r="2.3" fill="#E56B54"/>' +
    '<circle cx="35.5" cy="65.8" r="1.9" fill="#E56B54"/>' +
    '<circle cx="52.5" cy="66.2" r="2.0" fill="#D94E3B"/>' +
    '</svg>';
  S := StringReplace(S, '%', '%25', [rfReplaceAll]);
  S := StringReplace(S, '#', '%23', [rfReplaceAll]);
  S := StringReplace(S, '"', '''', [rfReplaceAll]);
  S := StringReplace(S, '<', '%3C', [rfReplaceAll]);
  S := StringReplace(S, '>', '%3E', [rfReplaceAll]);
  Result := 'data:image/svg+xml;utf8,' + S;
end;

function BuildOpenLabsInfoIconSvg(const AKind: string;
  ASelected: Boolean): string;
var
  GradId, Stop0, Stop1, Stop2, Stop3, RingStroke, TriStroke, SheenOpacity: string;
begin
  if SameText(AKind, 'green') or SameText(AKind, 'blue') or
    SameText(AKind, 'session') or SameText(AKind, 'notif_on') then
  begin
    GradId := 'olSysPlayBlue';
    Stop0 := '#92C5F8';
    Stop1 := '#5998E0';
    Stop2 := '#1F5B9E';
    Stop3 := '#073162';
    RingStroke := '#0E2E54';
    TriStroke := '#0E3B6E';
    SheenOpacity := '0.26';
  end
  else if SameText(AKind, 'yellow') or SameText(AKind, 'register') or
    SameText(AKind, 'status') then
  begin
    GradId := 'olSysPlayYellow';
    Stop0 := '#FFFDF2';
    Stop1 := '#FFF2C2';
    Stop2 := '#FFD26B';
    Stop3 := '#F4B436';
    RingStroke := '#C89124';
    TriStroke := '#C89124';
    SheenOpacity := '0.32';
  end
  else
  begin
    GradId := 'olSysPlayRed';
    Stop0 := '#FFC2C7';
    Stop1 := '#F9848C';
    Stop2 := '#C8222E';
    Stop3 := '#8B0812';
    RingStroke := '#7D0A12';
    TriStroke := '#8E1019';
    SheenOpacity := '0.26';
  end;

  if ASelected then
    ;

  Result :=
    '<svg width="28" height="28" viewBox="0 0 32 32" ' +
    'style="display:block;flex:0 0 28px;" aria-hidden="true">' +
    '<defs>' +
    '<radialGradient id="' + GradId + '" cx="34%" cy="28%" r="72%" fx="30%" fy="24%">' +
    '<stop offset="0%" stop-color="' + Stop0 + '"/>' +
    '<stop offset="28%" stop-color="' + Stop1 + '"/>' +
    '<stop offset="68%" stop-color="' + Stop2 + '"/>' +
    '<stop offset="100%" stop-color="' + Stop3 + '"/>' +
    '</radialGradient>' +
    '</defs>' +
    '<circle cx="16" cy="16" r="14.2" fill="url(#' + GradId + ')" ' +
    'stroke="' + RingStroke + '" stroke-width="1.35"/>' +
    '<ellipse cx="12.5" cy="9.5" rx="7.5" ry="4.2" transform="rotate(-22 12.5 9.5)" ' +
    'fill="#FFFFFF" fill-opacity="' + SheenOpacity + '"/>' +
    '<path d="M11.6,8.0 H14.8 L23.2,16.0 L14.8,24.0 H11.6 Z" ' +
    'fill="#FFFFFF" stroke="' + TriStroke + '" stroke-width="1.65" stroke-linejoin="round"/>' +
    '</svg>';
end;

function BuildOpenLabsWarningIconSvg(ASize: Integer): string;
begin
  if ASize <= 0 then
    ASize := 18;
  Result :=
    '<svg width="' + IntToStr(ASize) + '" height="' + IntToStr(ASize) + '" ' +
    'viewBox="0 0 20 20" style="display:block;" aria-hidden="true">' +
    '<circle cx="10" cy="10" r="9.2" fill="#E44061"/>' +
    '<path d="M6.0,6.0 L14.0,14.0 M14.0,6.0 L6.0,14.0" ' +
    'fill="none" stroke="#FFFFFF" stroke-width="2.6" stroke-linecap="butt"/>' +
    '</svg>';
end;

end.
