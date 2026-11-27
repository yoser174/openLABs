unit ServerModule;

interface

uses
  Classes, SysUtils, uniGUIServer, uniGUIMainModule, uniGUIApplication,
  uIdCustomHTTPServer,
  uniGUITypes, FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Error,
  FireDAC.UI.Intf, FireDAC.Phys.Intf, FireDAC.Stan.Def, FireDAC.Phys,
  FireDAC.Comp.Client, System.IniFiles;

type
  TUniServerModule = class(TUniGUIServerModule)
    FDManager1: TFDManager;
    procedure UniGUIServerModuleCreate(Sender: TObject);
    procedure UniGUIServerModuleDestroy(Sender: TObject);
    procedure UniGUIServerModuleBeforeInit(Sender: TObject);
  private
    { Private declarations }
  protected
    procedure FirstInit; override;
  public
    { Public declarations }
    procedure UniServerModuleException(Sender: TUniGUIMainModule;
      AException: Exception; var Handled: Boolean);
  end;

function UniServerModule: TUniServerModule;

implementation

{$R *.dfm}

uses
  UniGUIVars, uniGUIForm, uniGUIFrame, UnitOpenLabsBrand;

function UniServerModule: TUniServerModule;
begin
  Result := TUniServerModule(UniGUIServerInstance);
end;

function BuildOpenLabsSessionPage(const ATitle, ASubtitle,
  AAccentHex: string): string;
begin
  Result :=
    '<!DOCTYPE html>'#13#10 +
    '<html>'#13#10 +
    '<head>'#13#10 +
    '  <meta charset="utf-8">'#13#10 +
    '  <title>' + ATitle + '</title>'#13#10 +
    '  <link rel="icon" type="image/svg+xml" href="' + BuildOpenLabsFaviconDataUrl + '">'#13#10 +
    '  <style>'#13#10 +
    '    html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: ' + OL_PAGE_BG_HEX + '; ' +
    'font-family: Tahoma, "Segoe UI", Arial, sans-serif; display: flex; align-items: center; justify-content: center; }'#13#10 +
    '    .sf-card { width: 360px; background: #FFFFFF; border: 1px solid ' + OL_CARD_BORDER_HEX + '; ' +
    'border-top: 3px solid ' + AAccentHex + '; border-radius: 6px; ' +
    'box-shadow: 0 4px 16px rgba(6, 27, 44, 0.08); padding: 26px 28px 24px 28px; text-align: center; }'#13#10 +
    '    .sf-logo { height: 38px; width: auto; display: inline-block; margin-bottom: 14px; }'#13#10 +
    '    .sf-msg { font-size: 13px; font-weight: bold; color: ' + OL_DARK_INK_HEX + '; margin: 0 0 6px 0; line-height: 1.4; }'#13#10 +
    '    .sf-sub { font-size: 12px; color: #64748B; margin: 0 0 20px 0; line-height: 1.4; }'#13#10 +
    '    .sf-btn { display: inline-block; background: ' + OL_PRIMARY_HEX + '; border: none; ' +
    'color: #FFFFFF !important; text-decoration: none; font-size: 12px; font-weight: bold; ' +
    'padding: 8px 22px; border-radius: 4px; cursor: pointer; }'#13#10 +
    '    .sf-btn:hover { background: ' + OL_PRIMARY_HOVER_HEX + '; }'#13#10 +
    '  </style>'#13#10 +
    '</head>'#13#10 +
    '<body>'#13#10 +
    '  <div class="sf-card">'#13#10 +
    '    ' + BuildOpenLabsLogoSvg('olSessionLogo', 154, 41, 'sf-logo') + #13#10 +
    '    <p class="sf-msg">[###message###]</p>'#13#10 +
    '    <p class="sf-sub">' + ASubtitle + '</p>'#13#10 +
    '    <a class="sf-btn" href="[###url###]" onclick="window.location.href=''[###url###]'';return false;">Muat Ulang Aplikasi</a>'#13#10 +
    '  </div>'#13#10 +
    '</body>'#13#10 +
    '</html>';
end;

procedure TUniServerModule.FirstInit;
var
  FavPath: string;
begin
  FaviconOptions := [];
  FavPath := ExtractFilePath(ParamStr(0)) + 'files\img\favicon.ico';
  if FileExists(FavPath) then
  begin
    try
      Favicon.LoadFromFile(FavPath);
    except
    end;
  end;
  InitServerModule(Self);
  FaviconOptions := [];
  Title := OL_PRODUCT_NAME;
  ConnectionFailureRecovery.TextColor := OL_DARK_INK_COLOR;

  ServerMessages.TerminateTemplate.Text := BuildOpenLabsSessionPage(
    OL_PRODUCT_NAME,
    'Sesi aplikasi telah berakhir.', OL_PRIMARY_HEX);
  ServerMessages.InvalidSessionTemplate.Text := BuildOpenLabsSessionPage(
    OL_PRODUCT_NAME,
    'Sesi kedaluwarsa atau sudah tidak aktif.', OL_PRIMARY_HEX);
  ServerMessages.ExceptionTemplate.Text := BuildOpenLabsSessionPage(
    OL_PRODUCT_NAME,
    'Silakan muat ulang aplikasi untuk melanjutkan.', OL_ACCENT_HEX);

  CustomMeta.Add(
    '<link rel="icon" type="image/svg+xml" href="' + BuildOpenLabsFaviconDataUrl + '">' +
    '<script>' +
    '(function(){' +
    '  function escHtml(s) {' +
    '    return String(s == null ? "" : s)' +
    '      .replace(/&/g, "&amp;")' +
    '      .replace(/</g, "&lt;")' +
    '      .replace(/>/g, "&gt;")' +
    '      .replace(/"/g, "&quot;");' +
    '  }' +
    '  function isVisibleEl(el) {' +
    '    if (!el || !el.getBoundingClientRect) return false;' +
    '    var r = el.getBoundingClientRect();' +
    '    return (r.width > 0 && r.height > 0 && window.getComputedStyle(el).visibility !== "hidden");' +
    '  }' +
    '  function getTopVisibleMenu() {' +
    '    var menus = document.querySelectorAll(".x-menu");' +
    '    var best = null, bestZ = -1;' +
    '    for (var i = 0; i < menus.length; i++) {' +
    '      var m = menus[i];' +
    '      if (!isVisibleEl(m) || m.classList.contains("x-hide-display") || m.classList.contains("x-hide-offsets")) continue;' +
    '      var z = parseInt(window.getComputedStyle(m).zIndex, 10) || 0;' +
    '      if (z >= bestZ) { bestZ = z; best = m; }' +
    '    }' +
    '    return best;' +
    '  }' +
    '  function hideAllMenus() {' +
    '    if (window.Ext && Ext.menu && Ext.menu.Manager && Ext.menu.Manager.hideAll) {' +
    '      try { Ext.menu.Manager.hideAll(); } catch(e) {}' +
    '    }' +
    '  }' +
    '  function clickExtMenuItem(itemEl) {' +
    '    if (!itemEl || itemEl.classList.contains("x-menu-item-disabled")) return false;' +
    '    var cmp = (window.Ext && Ext.getCmp) ? Ext.getCmp(itemEl.id) : null;' +
    '    if (cmp) {' +
    '      if (cmp.disabled) return false;' +
    '      if (cmp.menu && cmp.expandMenu) { cmp.expandMenu(0); return true; }' +
    '    }' +
    '    var link = itemEl.querySelector("a.x-menu-item-link") || itemEl;' +
    '    link.click();' +
    '    hideAllMenus();' +
    '    return true;' +
    '  }' +
    '  function openTopBarMenuByKey(ch) {' +
    '    var map = { "A": "Application", "M": "Modules", "L": "Locations", "W": "Window", "V": "View", "H": "Help" };' +
    '    var targetTxt = map[ch];' +
    '    if (!targetTxt) return false;' +
    '    var btns = document.querySelectorAll(".x-toolbar .x-btn");' +
    '    for (var i = 0; i < btns.length; i++) {' +
    '      var b = btns[i];' +
    '      if (!isVisibleEl(b)) continue;' +
    '      var txt = (b.textContent || "").trim();' +
    '      if (txt.toLowerCase() === targetTxt.toLowerCase()) {' +
    '        var cmp = (window.Ext && Ext.getCmp) ? Ext.getCmp(b.id) : null;' +
    '        hideAllMenus();' +
    '        if (cmp && cmp.showMenu) {' +
    '          cmp.showMenu();' +
    '          if (cmp.menu && cmp.menu.focus) { try { cmp.menu.focus(); } catch(e) {} }' +
    '        } else {' +
    '          b.click();' +
    '        }' +
    '        return true;' +
    '      }' +
    '    }' +
    '    return false;' +
    '  }' +
    '  function decorateTopMenuBar() {' +
    '    var map = { "Application": "A", "Modules": "M", "Locations": "L", "Window": "W", "View": "V", "Help": "H" };' +
    '    var btns = document.querySelectorAll(".x-toolbar .x-btn");' +
    '    for (var i = 0; i < btns.length; i++) {' +
    '      var b = btns[i];' +
    '      if (b._sfMnemDone) continue;' +
    '      var inner = b.querySelector(".x-btn-inner");' +
    '      if (!inner) continue;' +
    '      var txt = (inner.textContent || "").trim();' +
    '      var ch = map[txt];' +
    '      if (ch) {' +
    '        b._sfMnemDone = true;' +
    '        b.setAttribute("title", "Shortcut: Alt+" + ch);' +
    '        var idx = txt.toUpperCase().indexOf(ch.toUpperCase());' +
    '        if (idx >= 0) {' +
    '          inner.innerHTML = escHtml(txt.substring(0, idx)) + "<u>" + escHtml(txt.substring(idx, idx + 1)) + "</u>" + escHtml(txt.substring(idx + 1));' +
    '        }' +
    '      }' +
    '    }' +
    '  }' +
    '  function getTopVisibleModalWindow() {' +
    '    var wins = document.querySelectorAll(".x-window");' +
    '    var best = null, bestZ = -1;' +
    '    for (var i = 0; i < wins.length; i++) {' +
    '      var w = wins[i];' +
    '      if (!isVisibleEl(w) || w.classList.contains("x-hide-display") || w.classList.contains("x-hide-offsets") || w.classList.contains("x-toast")) continue;' +
    '      var z = parseInt(window.getComputedStyle(w).zIndex, 10) || 0;' +
    '      if (z >= bestZ) { bestZ = z; best = w; }' +
    '    }' +
    '    return best;' +
    '  }' +
    '  setInterval(decorateTopMenuBar, 800);' +
    '  window.addEventListener("keydown", function(e) {' +
    '    if (!window.Ext) return;' +
    '    var k = e.keyCode || e.which;' +
    '    var openMenu = getTopVisibleMenu();' +
    '    if (openMenu) {' +
    '      if (k === 27) {' +
    '        e.preventDefault(); e.stopPropagation();' +
    '        hideAllMenus();' +
    '        return;' +
    '      }' +
    '      if (!e.ctrlKey && ((k >= 65 && k <= 90) || (k >= 48 && k <= 57))) {' +
    '        var ch = String.fromCharCode(k).toUpperCase();' +
    '        var items = openMenu.querySelectorAll(".x-menu-item");' +
    '        for (var mi = 0; mi < items.length; mi++) {' +
    '          var it = items[mi];' +
    '          if (!isVisibleEl(it) || it.classList.contains("x-menu-item-disabled")) continue;' +
    '          var uEl = it.querySelector("u");' +
    '          var mCh = uEl ? (uEl.textContent || "").trim().toUpperCase() : (it.textContent || "").trim().toUpperCase().charAt(0);' +
    '          if (mCh === ch) {' +
    '            e.preventDefault(); e.stopPropagation();' +
    '            clickExtMenuItem(it);' +
    '            return;' +
    '          }' +
    '        }' +
    '      }' +
    '    }' +
    '    if (e.altKey && !e.ctrlKey && !e.shiftKey && k >= 65 && k <= 90) {' +
    '      var altCh = String.fromCharCode(k).toUpperCase();' +
    '      if (openTopBarMenuByKey(altCh)) {' +
    '        e.preventDefault(); e.stopPropagation();' +
    '        return;' +
    '      }' +
    '    }' +
    '    var boundOpen = document.querySelector(".x-boundlist-floating:not(.x-hide-display)");' +
    '    if (boundOpen && isVisibleEl(boundOpen) && k === 27) return;' +
    '    var topWin = getTopVisibleModalWindow();' +
    '    if (topWin && k === 27) {' +
    '      var btns = topWin.querySelectorAll(".x-btn");' +
    '      for (var bi = 0; bi < btns.length; bi++) {' +
    '        var btxt = (btns[bi].textContent || "").trim().toLowerCase();' +
    '        if (btxt === "batal" || btxt === "cancel" || btxt === "close" || btxt === "tutup" || btxt === "no") {' +
    '          e.preventDefault(); e.stopPropagation();' +
    '          btns[bi].click();' +
    '          return;' +
    '        }' +
    '      }' +
    '      var closeTool = topWin.querySelector(".x-tool-close");' +
    '      if (closeTool && isVisibleEl(closeTool)) {' +
    '        e.preventDefault(); e.stopPropagation();' +
    '        closeTool.click();' +
    '        return;' +
    '      }' +
    '    }' +
    '  }, true);' +
    '})();' +
    '</script>'
  );

  CustomCSS.Add(
    '/* OpenLABs Unified Theme */' +
    '@keyframes sf-spin { 0% { transform: rotate(0deg); } 100% { transform: rotate(360deg); } }' +
    'body.x-body { background-color: ' + OL_PAGE_BG_HEX + ' !important; color: ' + OL_DARK_INK_HEX + '; }' +
    '.x-body, .x-panel, .x-panel-body, .x-form-item-label, .x-form-field, ' +
    '.x-btn-inner, .x-tab-inner, .x-grid-cell-inner, .x-status-text, ' +
    '.x-menu-item-text, .x-window-header-title-default {' +
    '  font-family: Tahoma, "Segoe UI", Arial, sans-serif !important;' +
    '}' +
    '/* Native Font Awesome 5 Vector Icons */' +
    '.x-fa, .x-fas, .x-fa::before, .x-fas::before {' +
    '  font-family: "Font Awesome 5 Free" !important;' +
    '  font-weight: 900 !important;' +
    '  font-style: normal !important;' +
    '}' +
    '.x-far, .x-far::before {' +
    '  font-family: "Font Awesome 5 Free Regular" !important;' +
    '  font-weight: 400 !important;' +
    '  font-style: normal !important;' +
    '}' +
    '.x-fab, .x-fab::before {' +
    '  font-family: "Font Awesome 5 Brands" !important;' +
    '  font-weight: 400 !important;' +
    '  font-style: normal !important;' +
    '}' +
    '/* Navigation Tree Icons & Selection */' +
    '.x-tree-icon, .x-tree-icon-parent, .x-tree-icon-leaf,' +
    '.x-grid-tree-node-expanded .x-tree-icon-parent {' +
    '  background-image: ' + BuildOpenLabsTreeCubeCssUrl + ' !important;' +
    '  background-position: center center !important;' +
    '  background-repeat: no-repeat !important;' +
    '  background-size: 16px 16px !important;' +
    '}' +
    '.x-tree-panel .x-grid-cell-inner {' +
    '  font-size: 11px !important;' +
    '  color: ' + OL_DARK_INK_HEX + ';' +
    '}' +
    '.x-tree-panel .x-grid-item-over .x-grid-cell {' +
    '  background-color: ' + OL_TOOLBAR_BG_HEX + ' !important;' +
    '}' +
    '.x-tree-panel .x-grid-item-selected .x-grid-cell,' +
    '.x-tree-panel .x-grid-row-selected .x-grid-cell {' +
    '  background-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '  color: #FFFFFF !important;' +
    '}' +
    '.x-tree-panel .x-grid-item-selected .x-grid-cell-inner,' +
    '.x-tree-panel .x-grid-row-selected .x-grid-cell-inner,' +
    '.x-tree-panel .x-grid-item-selected .x-tree-node-text {' +
    '  color: #FFFFFF !important;' +
    '}' +
    '/* Loading Mask & Screen Overlay */' +
    '.x-mask-overlay {' +
    '  display: flex !important;' +
    '  align-items: center !important;' +
    '  justify-content: center !important;' +
    '  background-image: none !important;' +
    '  background-color: rgba(26, 36, 51, 0.28) !important;' +
    '}' +
    '.x-mask-overlay > table {' +
    '  width: 220px !important;' +
    '  height: auto !important;' +
    '  background: #FFFFFF !important;' +
    '  border: 1px solid ' + OL_CARD_BORDER_HEX + ' !important;' +
    '  border-radius: 6px !important;' +
    '  box-shadow: 0 4px 16px rgba(6, 27, 44, 0.14) !important;' +
    '  border-collapse: separate !important;' +
    '  padding: 18px 20px !important;' +
    '}' +
    '.x-mask-overlay td {' +
    '  display: flex !important;' +
    '  flex-direction: column !important;' +
    '  align-items: center !important;' +
    '  justify-content: center !important;' +
    '  font-family: Tahoma, "Segoe UI", Arial, sans-serif !important;' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '}' +
    '.x-mask-overlay td br { display: none !important; }' +
    '.x-mask-overlay td::before {' +
    '  content: "";' +
    '  width: 20px;' +
    '  height: 20px;' +
    '  margin-bottom: 10px;' +
    '  border-radius: 50%;' +
    '  border: 2.5px solid ' + OL_SPINNER_TRACK_HEX + ';' +
    '  border-top-color: ' + OL_PRIMARY_HEX + ';' +
    '  animation: sf-spin 0.8s linear infinite;' +
    '  box-sizing: border-box;' +
    '}' +
    '.x-mask-overlay td p {' +
    '  margin: 2px 0 !important;' +
    '  font-size: 12px !important;' +
    '  font-weight: bold !important;' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '}' +
    '.x-mask-overlay td p#OVLAY_ID_TXT {' +
    '  margin-top: 2px !important;' +
    '  font-size: 11px !important;' +
    '  font-weight: normal !important;' +
    '  color: #64748B !important;' +
    '}' +
    '#loading-mask { background-color: ' + OL_PAGE_BG_HEX + ' !important; }' +
    '#loading { margin: -40px 0 0 -80px !important; }' +
    '#loading .loading-indicator {' +
    '  width: 140px !important;' +
    '  background: #FFFFFF !important;' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font: bold 12px Tahoma, "Segoe UI", Arial, sans-serif !important;' +
    '  padding: 16px 20px !important;' +
    '  border: 1px solid ' + OL_CARD_BORDER_HEX + ' !important;' +
    '  border-radius: 6px !important;' +
    '  box-shadow: 0 4px 14px rgba(6, 27, 44, 0.10) !important;' +
    '}' +
    '#loading .loading-indicator::before {' +
    '  content: "";' +
    '  display: block;' +
    '  width: 20px;' +
    '  height: 20px;' +
    '  margin: 0 auto 8px auto;' +
    '  border-radius: 50%;' +
    '  border: 2.5px solid ' + OL_SPINNER_TRACK_HEX + ';' +
    '  border-top-color: ' + OL_PRIMARY_HEX + ';' +
    '  animation: sf-spin 0.8s linear infinite;' +
    '  box-sizing: border-box;' +
    '}' +
    '.x-mask-msg {' +
    '  background: #FFFFFF !important;' +
    '  border: 1px solid ' + OL_CARD_BORDER_HEX + ' !important;' +
    '  border-radius: 6px !important;' +
    '  box-shadow: 0 4px 14px rgba(6, 27, 44, 0.14) !important;' +
    '  padding: 6px 14px !important;' +
    '}' +
    '.x-mask-msg-text {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-weight: bold !important;' +
    '}' +
    '/* Windows, Dialogs & Message Boxes */' +
    '.x-window-default {' +
    '  border-color: ' + OL_WINDOW_BORDER_HEX + ' !important;' +
    '  box-shadow: 0 8px 24px rgba(6, 27, 44, 0.22) !important;' +
    '}' +
    '.x-window-header-default-top {' +
    '  background-image: ' + OL_WINDOW_HDR_CSS + ' !important;' +
    '  background-color: ' + OL_WINDOW_HDR_BG_HEX + ' !important;' +
    '  border-color: ' + OL_WINDOW_BORDER_HEX + ' !important;' +
    '}' +
    '.x-window-header-title-default {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-weight: bold !important;' +
    '}' +
    '.x-window-body-default {' +
    '  border-color: ' + OL_WINDOW_BORDER_HEX + ' !important;' +
    '}' +
    '.x-message-box .x-window-body {' +
    '  background-color: #FFFFFF !important;' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '}' +
    '/* Top Menu Bar & Toolbars */' +
    '.x-toolbar-default {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_TOOLBAR_BG_HEX + ' !important;' +
    '  border-bottom: 1px solid ' + OL_TOOLBAR_BORDER_HEX + ' !important;' +
    '  padding: 0 2px !important;' +
    '}' +
    '.x-toolbar-default .x-btn-default-toolbar-small {' +
    '  background-image: none !important;' +
    '  background-color: transparent !important;' +
    '  border: none !important;' +
    '  border-radius: 0 !important;' +
    '  box-shadow: none !important;' +
    '  padding: 2px 7px !important;' +
    '  margin: 0 !important;' +
    '}' +
    '.x-toolbar-default .x-btn-wrap-default-toolbar-small.x-btn-arrow-right {' +
    '  background-image: none !important;' +
    '  padding-right: 0 !important;' +
    '}' +
    '.x-toolbar-default .x-btn-wrap-default-toolbar-small.x-btn-arrow-right::after {' +
    '  display: none !important;' +
    '  content: none !important;' +
    '}' +
    '.x-toolbar-default .x-btn-inner {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-size: 11px !important;' +
    '  padding: 0 2px !important;' +
    '}' +
    '.x-toolbar-default .x-btn-default-toolbar-small.x-btn-over,' +
    '.x-toolbar-default .x-btn-default-toolbar-small.x-btn-menu-active,' +
    '.x-toolbar-default .x-btn-default-toolbar-small.x-btn-pressed {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '  border: none !important;' +
    '  border-radius: 0 !important;' +
    '}' +
    '.x-toolbar-default .x-btn-default-toolbar-small.x-btn-over .x-btn-inner,' +
    '.x-toolbar-default .x-btn-default-toolbar-small.x-btn-menu-active .x-btn-inner,' +
    '.x-toolbar-default .x-btn-default-toolbar-small.x-btn-pressed .x-btn-inner {' +
    '  color: #FFFFFF !important;' +
    '}' +
    '/* Dropdown & Context Menus */' +
    '.x-menu-default {' +
    '  background-color: #FFFFFF !important;' +
    '  border: 1px solid ' + OL_WINDOW_BORDER_HEX + ' !important;' +
    '  box-shadow: 0 4px 12px rgba(6, 27, 44, 0.16) !important;' +
    '}' +
    '.x-menu-body {' +
    '  background-color: #FFFFFF !important;' +
    '  padding: 2px !important;' +
    '}' +
    '.x-menu-icon-separator { display: none !important; }' +
    '.x-menu-item-text {' +
    '  font-size: 11px !important;' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '}' +
    '.x-menu-item-active {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_MENU_ACTIVE_BG_HEX + ' !important;' +
    '  border-color: ' + OL_MENU_ACTIVE_BRD_HEX + ' !important;' +
    '  border-radius: 0 !important;' +
    '}' +
    '.x-menu-item-unchecked .x-menu-item-icon { background-image: none !important; }' +
    '.x-menu-item-checked .x-menu-item-icon {' +
    '  background-repeat: no-repeat !important;' +
    '  background-position: center center !important;' +
    '  background-size: 12px 12px !important;' +
    '  background-image: url("data:image/svg+xml;utf8,' +
    '<svg xmlns=''http://www.w3.org/2000/svg'' width=''12'' height=''12'' viewBox=''0 0 12 12''>' +
    '<polyline points=''2,6.5 4.8,9.2 10,3'' fill=''none'' stroke=''%231A2433'' stroke-width=''1.8'' stroke-linecap=''square'' stroke-linejoin=''miter''/>' +
    '</svg>") !important;' +
    '}' +
    '/* Form & Dialog Buttons */' +
    '.x-btn-default-small, .x-btn-default-medium, .x-btn-default-large {' +
    '  background-image: ' + OL_BTN_GRAD_CSS + ' !important;' +
    '  background-color: ' + OL_BTN_BG_HEX + ' !important;' +
    '  border: 1px solid ' + OL_BTN_BORDER_HEX + ' !important;' +
    '  border-radius: 3px !important;' +
    '  box-shadow: none !important;' +
    '}' +
    '.x-btn-default-small .x-btn-inner, .x-btn-default-medium .x-btn-inner, .x-btn-default-large .x-btn-inner {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-weight: bold !important;' +
    '}' +
    '.x-btn-default-small .x-btn-icon-el, .x-btn-default-medium .x-btn-icon-el, .x-btn-default-large .x-btn-icon-el,' +
    '.x-btn-default-toolbar-small .x-btn-icon-el {' +
    '  color: ' + OL_PRIMARY_HEX + ' !important;' +
    '  font-size: 13px !important;' +
    '  line-height: 16px !important;' +
    '}' +
    '.x-btn-default-small.x-btn-over, .x-btn-default-medium.x-btn-over, .x-btn-default-large.x-btn-over,' +
    '.x-btn-default-small.x-btn-focus, .x-btn-default-medium.x-btn-focus, .x-btn-default-large.x-btn-focus,' +
    '.x-btn-default-small.x-btn-pressed, .x-btn-default-medium.x-btn-pressed, .x-btn-default-large.x-btn-pressed {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '  border-color: ' + OL_PRIMARY_BORDER_HEX + ' !important;' +
    '}' +
    '.x-btn-default-small.x-btn-over .x-btn-inner, .x-btn-default-medium.x-btn-over .x-btn-inner, .x-btn-default-large.x-btn-over .x-btn-inner,' +
    '.x-btn-default-small.x-btn-focus .x-btn-inner, .x-btn-default-medium.x-btn-focus .x-btn-inner, .x-btn-default-large.x-btn-focus .x-btn-inner,' +
    '.x-btn-default-small.x-btn-pressed .x-btn-inner, .x-btn-default-medium.x-btn-pressed .x-btn-inner, .x-btn-default-large.x-btn-pressed .x-btn-inner {' +
    '  color: #FFFFFF !important;' +
    '}' +
    '.x-btn-default-small.x-btn-over .x-btn-icon-el, .x-btn-default-medium.x-btn-over .x-btn-icon-el, .x-btn-default-large.x-btn-over .x-btn-icon-el,' +
    '.x-btn-default-small.x-btn-focus .x-btn-icon-el, .x-btn-default-medium.x-btn-focus .x-btn-icon-el, .x-btn-default-large.x-btn-focus .x-btn-icon-el,' +
    '.x-btn-default-small.x-btn-pressed .x-btn-icon-el, .x-btn-default-medium.x-btn-pressed .x-btn-icon-el, .x-btn-default-large.x-btn-pressed .x-btn-icon-el,' +
    '.x-toolbar-default .x-btn-default-toolbar-small.x-btn-over .x-btn-icon-el,' +
    '.x-toolbar-default .x-btn-default-toolbar-small.x-btn-pressed .x-btn-icon-el {' +
    '  color: #FFFFFF !important;' +
    '}' +
    '.sf-btn-primary, .x-message-box .x-btn-default-small {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '  border: 1px solid ' + OL_PRIMARY_BORDER_HEX + ' !important;' +
    '  border-radius: 3px !important;' +
    '}' +
    '.sf-btn-primary .x-btn-inner, .x-message-box .x-btn-default-small .x-btn-inner {' +
    '  color: #FFFFFF !important;' +
    '  font-weight: bold !important;' +
    '}' +
    '.sf-btn-primary .x-btn-icon-el, .x-message-box .x-btn-default-small .x-btn-icon-el {' +
    '  color: #FFFFFF !important;' +
    '  font-size: 13px !important;' +
    '  line-height: 16px !important;' +
    '}' +
    '.sf-btn-primary.x-btn-over, .x-message-box .x-btn-default-small.x-btn-over {' +
    '  background-color: ' + OL_PRIMARY_HOVER_HEX + ' !important;' +
    '  border-color: ' + OL_PRIMARY_BORDER_HOV + ' !important;' +
    '}' +
    '.ol-btn-primary {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '  border: 1px solid ' + OL_PRIMARY_BORDER_HEX + ' !important;' +
    '  border-radius: 4px !important;' +
    '  box-shadow: 0 1px 2px rgba(26, 36, 51, 0.12) !important;' +
    '  transition: background-color 120ms ease, transform 80ms ease !important;' +
    '}' +
    '.ol-btn-primary .x-btn-inner, .ol-btn-primary .x-btn-icon-el {' +
    '  color: #FFFFFF !important;' +
    '  font-weight: bold !important;' +
    '}' +
    '.ol-btn-primary.x-btn-over, .ol-btn-primary.x-btn-focus {' +
    '  background-color: ' + OL_PRIMARY_HOVER_HEX + ' !important;' +
    '  border-color: ' + OL_PRIMARY_BORDER_HOV + ' !important;' +
    '}' +
    '.ol-btn-primary.x-btn-pressed {' +
    '  transform: translateY(1px) !important;' +
    '  background-color: ' + OL_PRIMARY_BORDER_HOV + ' !important;' +
    '}' +
    '.ol-btn-secondary {' +
    '  background-image: none !important;' +
    '  background-color: #FFFFFF !important;' +
    '  border: 1px solid ' + OL_BTN_BORDER_HEX + ' !important;' +
    '  border-radius: 4px !important;' +
    '  box-shadow: 0 1px 2px rgba(26, 36, 51, 0.05) !important;' +
    '  transition: background-color 120ms ease, border-color 120ms ease, transform 80ms ease !important;' +
    '}' +
    '.ol-btn-secondary .x-btn-inner {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-weight: bold !important;' +
    '}' +
    '.ol-btn-secondary .x-btn-icon-el {' +
    '  color: ' + OL_PRIMARY_HEX + ' !important;' +
    '}' +
    '.ol-btn-secondary.x-btn-focus {' +
    '  background-color: #FFFFFF !important;' +
    '  border-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '}' +
    '.ol-btn-secondary.x-btn-focus .x-btn-inner {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '}' +
    '.ol-btn-secondary.x-btn-focus .x-btn-icon-el {' +
    '  color: ' + OL_PRIMARY_HEX + ' !important;' +
    '}' +
    '.ol-btn-secondary.x-btn-over {' +
    '  background-color: #E3EFEF !important;' +
    '  border-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '}' +
    '.ol-btn-secondary.x-btn-over .x-btn-inner {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '}' +
    '.ol-btn-secondary.x-btn-over .x-btn-icon-el {' +
    '  color: ' + OL_PRIMARY_HOVER_HEX + ' !important;' +
    '}' +
    '.ol-btn-secondary.x-btn-pressed {' +
    '  transform: translateY(1px) !important;' +
    '  background-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '  border-color: ' + OL_PRIMARY_BORDER_HEX + ' !important;' +
    '}' +
    '.ol-btn-secondary.x-btn-pressed .x-btn-inner, .ol-btn-secondary.x-btn-pressed .x-btn-icon-el {' +
    '  color: #FFFFFF !important;' +
    '}' +
    '.ol-btn-primary.x-btn-disabled, .ol-btn-secondary.x-btn-disabled {' +
    '  opacity: 0.55 !important;' +
    '}' +
    '/* Form Inputs, Focus Ring & Read-Only Surfaces */' +
    '.x-form-trigger-wrap-default {' +
    '  border-color: ' + OL_WINDOW_BORDER_HEX + ' !important;' +
    '  border-radius: 2px !important;' +
    '}' +
    '.x-form-trigger-wrap-default.x-form-trigger-wrap-focus {' +
    '  border-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '  box-shadow: 0 0 0 2px rgba(77, 122, 123, 0.16) !important;' +
    '}' +
    '.x-form-readonly .x-form-text, .x-item-disabled .x-form-text {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_READONLY_BG_HEX + ' !important;' +
    '  color: #1E293B !important;' +
    '}' +
    '/* PageControl Tabs */' +
    '.x-tab-bar-default {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_TAB_BAR_BG_HEX + ' !important;' +
    '  border-bottom: 1px solid ' + OL_TOOLBAR_BORDER_HEX + ' !important;' +
    '}' +
    '.x-tab-bar-strip-default {' +
    '  background-color: #FFFFFF !important;' +
    '  border-color: ' + OL_TOOLBAR_BORDER_HEX + ' !important;' +
    '}' +
    '.x-tab-default {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_BTN_BG_HEX + ' !important;' +
    '  border: 1px solid ' + OL_WINDOW_BORDER_HEX + ' !important;' +
    '  border-bottom: none !important;' +
    '  border-radius: 3px 3px 0 0 !important;' +
    '}' +
    '.x-tab-default .x-tab-inner {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-size: 11px !important;' +
    '  font-weight: normal !important;' +
    '}' +
    '.x-tab-default.x-tab-over { background-color: ' + OL_TAB_HOVER_BG_HEX + ' !important; }' +
    '.x-tab-default.x-tab-active {' +
    '  background-color: #FFFFFF !important;' +
    '  border-top: 2px solid ' + OL_PRIMARY_HEX + ' !important;' +
    '}' +
    '.x-tab-default.x-tab-active .x-tab-inner {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-weight: bold !important;' +
    '}' +
    '/* Data Grid Styling (preserving custom OnDrawColumnCell Attribs.Color) */' +
    '.x-grid:not(.x-tree-panel) .x-grid-header-ct {' +
    '  background: ' + OL_GROUPBOX_BG_HEX + ' !important;' +
    '  border-top: none !important;' +
    '  border-bottom: 1px solid ' + OL_GROUPBOX_BRD_HEX + ' !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-column-header {' +
    '  background-color: ' + OL_COL_HDR_BG_HEX + ' !important;' +
    '  background-image: none !important;' +
    '  border-top: 1px solid #F6FAFF !important;' +
    '  border-left: 1px solid #F6FAFF !important;' +
    '  border-right: 1px solid ' + OL_COL_HDR_DARK_HEX + ' !important;' +
    '  border-bottom: 1px solid ' + OL_COL_HDR_DARK_HEX + ' !important;' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-size: 11px !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-column-header-over,' +
    '.x-grid:not(.x-tree-panel) .x-column-header-open {' +
    '  background-color: ' + OL_COL_HDR_OVER_HEX + ' !important;' +
    '  background-image: none !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-column-header-text,' +
    '.x-grid:not(.x-tree-panel) .x-column-header-text-inner {' +
    '  font-size: 11px !important;' +
    '  font-weight: bold !important;' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-column-header-sort-ASC .x-column-header-text-inner,' +
    '.x-grid:not(.x-tree-panel) .x-column-header-sort-DESC .x-column-header-text-inner {' +
    '  background-image: none !important;' +
    '  padding-right: 14px !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-column-header-sort-ASC .x-column-header-inner::after {' +
    '  content: ""; position: absolute; right: 4px; top: 50%; margin-top: -4px; width: 9px; height: 8px; pointer-events: none;' +
    '  background-repeat: no-repeat;' +
    '  background-image: url("data:image/svg+xml;utf8,' +
    '<svg xmlns=''http://www.w3.org/2000/svg'' width=''9'' height=''8'' viewBox=''0 0 9 8''>' +
    '<polygon points=''4.5,1 1,7 8,7'' fill=''%23EBF1F8''/>' +
    '<polyline points=''4.5,1 1,7'' fill=''none'' stroke=''%237A8B9E'' stroke-width=''1''/>' +
    '<polyline points=''1,7 8,7 4.5,1'' fill=''none'' stroke=''%23FFFFFF'' stroke-width=''1''/>' +
    '</svg>");' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-column-header-sort-DESC .x-column-header-inner::after {' +
    '  content: ""; position: absolute; right: 4px; top: 50%; margin-top: -4px; width: 9px; height: 8px; pointer-events: none;' +
    '  background-repeat: no-repeat;' +
    '  background-image: url("data:image/svg+xml;utf8,' +
    '<svg xmlns=''http://www.w3.org/2000/svg'' width=''9'' height=''8'' viewBox=''0 0 9 8''>' +
    '<polygon points=''1,1 8,1 4.5,7'' fill=''%23EBF1F8''/>' +
    '<polyline points=''8,1 1,1 4.5,7'' fill=''none'' stroke=''%237A8B9E'' stroke-width=''1''/>' +
    '<line x1=''4.5'' y1=''7'' x2=''8'' y2=''1'' stroke=''%23FFFFFF'' stroke-width=''1''/>' +
    '</svg>");' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-grid-cell {' +
    '  border-color: ' + OL_GRID_CELL_BRD_HEX + ' !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-grid-item-selected .x-grid-cell,' +
    '.x-grid:not(.x-tree-panel) .x-grid-row-selected .x-grid-cell {' +
    '  background-color: ' + OL_PRIMARY_HEX + ' !important;' +
    '  background-image: none !important;' +
    '  color: #FFFFFF !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-grid-item-selected .x-grid-cell-inner,' +
    '.x-grid:not(.x-tree-panel) .x-grid-row-selected .x-grid-cell-inner {' +
    '  color: #FFFFFF !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-grid-group-hd {' +
    '  background-color: ' + OL_GROUP_ROW_BG_HEX + ' !important;' +
    '  border-bottom: 1px solid ' + OL_GROUP_ROW_BRD_HEX + ' !important;' +
    '  border-top: 1px solid #F4F8FC !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-grid-group-title {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-weight: bold !important;' +
    '  font-size: 11px !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-grid-checkcolumn::after {' +
    '  width: 13px !important;' +
    '  height: 13px !important;' +
    '  background-position: 0 0 !important;' +
    '  background-repeat: no-repeat !important;' +
    '  background-image: url("data:image/svg+xml;utf8,' +
    '<svg xmlns=''http://www.w3.org/2000/svg'' width=''13'' height=''13'' viewBox=''0 0 13 13''>' +
    '<rect x=''0'' y=''0'' width=''13'' height=''13'' fill=''%23FFFFFF''/>' +
    '<path d=''M0 0h12v1H1v11H0z'' fill=''%23808080''/>' +
    '<path d=''M1 1h10v1H2v9H1z'' fill=''%23404040''/>' +
    '<path d=''M1 11h10V1h1v11H1z'' fill=''%23D4D0C8''/>' +
    '<path d=''M0 12h12V0h1v13H0z'' fill=''%23FFFFFF''/>' +
    '</svg>") !important;' +
    '}' +
    '.x-grid:not(.x-tree-panel) .x-grid-checkcolumn.x-grid-checkcolumn-checked::after {' +
    '  background-position: 0 0 !important;' +
    '  background-repeat: no-repeat !important;' +
    '  background-image: url("data:image/svg+xml;utf8,' +
    '<svg xmlns=''http://www.w3.org/2000/svg'' width=''13'' height=''13'' viewBox=''0 0 13 13''>' +
    '<rect x=''0'' y=''0'' width=''13'' height=''13'' fill=''%23FFFFFF''/>' +
    '<path d=''M0 0h12v1H1v11H0z'' fill=''%23808080''/>' +
    '<path d=''M1 1h10v1H2v9H1z'' fill=''%23404040''/>' +
    '<path d=''M1 11h10V1h1v11H1z'' fill=''%23D4D0C8''/>' +
    '<path d=''M0 12h12V0h1v13H0z'' fill=''%23FFFFFF''/>' +
    '<path d=''M3 5h1v3H3zM4 6h1v3H4zM5 7h1v3H5zM6 6h1v3H6zM7 5h1v3H7zM8 4h1v3H8zM9 3h1v3H9z'' fill=''%23000000''/>' +
    '</svg>") !important;' +
    '}' +
    '/* Status Bar & Toasts */' +
    '.x-statusbar, .x-toolbar-footer {' +
    '  background-image: none !important;' +
    '  background-color: ' + OL_TOOLBAR_BG_HEX + ' !important;' +
    '  border-top: 1px solid ' + OL_TOOLBAR_BORDER_HEX + ' !important;' +
    '}' +
    '.x-statusbar .x-status-text, .x-statusbar .x-toolbar-text {' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '  font-size: 11px !important;' +
    '}' +
    '.x-toast {' +
    '  background: #FFFFFF !important;' +
    '  border: 1px solid ' + OL_WINDOW_BORDER_HEX + ' !important;' +
    '  border-left: 4px solid ' + OL_PRIMARY_HEX + ' !important;' +
    '  box-shadow: 0 4px 16px rgba(6, 27, 44, 0.16) !important;' +
    '  border-radius: 4px !important;' +
    '}' +
    '.x-toast .x-window-body {' +
    '  background: #FFFFFF !important;' +
    '  color: ' + OL_DARK_INK_HEX + ' !important;' +
    '}'
  );
end;

procedure TUniServerModule.UniGUIServerModuleBeforeInit(Sender: TObject);
var
  Ini: TIniFile;
begin
  MimeTable.AddMimeType('ttf', 'application/font', False);

  Ini := TIniFile.Create(ExtractFilePath(ParamStr(0)) + 'OpenLab.ini');
  try
    Port := Ini.ReadInteger('Settings', 'Port', 88);
  finally
    Ini.Free;
  end;
end;

procedure HideMaskRecursive(AComp: TComponent);
var
  I: Integer;
  C: TComponent;
begin
  for I := 0 to AComp.ComponentCount - 1 do
  begin
    C := AComp.Components[I];
    if C is TUniFrame then
      TUniFrame(C).HideMask
    else if C is TUniForm then
      TUniForm(C).HideMask;
    HideMaskRecursive(C);
  end;
end;

procedure TUniServerModule.UniServerModuleException(Sender: TUniGUIMainModule;
  AException: Exception; var Handled: Boolean);
begin
  // Any uncaught exception must clear the loading mask, otherwise the UI stays
  // blocked behind "Loading..." until the page is refreshed.
  try
    if Sender <> nil then
    begin
      if Sender.MainForm <> nil then
        HideMaskRecursive(Sender.MainForm);
      if (Sender.MainForm is TUniForm) and
         (TUniForm(Sender.MainForm).UniSession <> nil) then
        TUniForm(Sender.MainForm).UniSession.AddJS(
          'if(typeof uniMask!="undefined"){uniMask.hideMask();}' +
          'if(Ext.getBody().isMasked()){Ext.getBody().unmask();}');
    end;
  except
    // never let the cleanup raise inside the exception handler
  end;
end;

procedure TUniServerModule.UniGUIServerModuleCreate(Sender: TObject);
begin
  OnException := UniServerModuleException;
  // The UI and the SQL/code paths assume '.' as decimal separator (hard-coded
  // '0.00' defaults, BCD .AsString output); pin the RTL/session format settings
  // so StrToFloat works regardless of the Windows regional settings.
  SysUtils.FormatSettings := TFormatSettings.Create('en-US');
  MimeTable.AddMimeType('ttf', 'application/font', False);
  FDManager1.Active := True;
end;

procedure TUniServerModule.UniGUIServerModuleDestroy(Sender: TObject);
begin
  FDManager1.Active := False;
end;

initialization

RegisterServerModuleClass(TUniServerModule);

end.
