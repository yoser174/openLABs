unit UnitQz;

interface

uses Classes;

function printKuitansi(file_name: String): string;
function printLabel(no_lab: string; nama: string; usia: string;
  tgl_lahir: string; alamat: string; tgl: string; hp: string; dokter: string;
  gender: string; zpl: string): string;
function printBarcode(sid: string; pid: string; nama: string;
  specimen: string): string;
function printTubeLabel(no_lab: string; suffix_tube: string;
  nama_pasien: string; tanggal_lahir: string; asal_pasien: string;
  nama_tube: string; no_rm: string; no_rm1: string; test: string;
  gender: string; zpl: string): string;
function printKePrinter(printer: string; file_name: String): string;
function printKePrinterESCPOS(printer: string; header: String; grup: string;
  detail: string): string;
function printKePrinterLabel(printer: string; no_pedaftaran: string;
  kode: string; sid_desc: string; nama: string; tgl: string;
  usia: string): string;

procedure addWorklistLabelData(list: TStrings; no_pedaftaran: string;
  kode: string; sid_desc: string; nama: string; tgl: string; usia: string);
procedure addOrderLabelData(list: TStrings; no_lab: string; nama: string;
  usia: string; tgl_lahir: string; alamat: string; tgl: string; hp: string;
  dokter: string; gender: string; zpl: string);
procedure addTubeLabelData(list: TStrings; no_lab: string;
  suffix_tube: string; nama_pasien: string; tanggal_lahir: string;
  asal_pasien: string; nama_tube: string; no_rm: string; no_rm1: string;
  test: string; gender: string; zpl: string);
function printDataBatch(printer: string; list: TStrings): string;

implementation

uses SysUtils, NetEncoding, StrUtils, FireDAC.Stan.Intf,
  FireDAC.Stan.Option, FireDAC.Stan.Param, FireDAC.Stan.Error, FireDAC.DatS,
  FireDAC.Phys.Intf, FireDAC.DApt.Intf, FireDAC.Stan.Async, FireDAC.DApt,
  uniDBLookupComboBox, Data.DB, FireDAC.Comp.DataSet, FireDAC.Comp.Client,
  MainModule;

function EncodeFile(const FileName: string): AnsiString;
var
  stream: TMemoryStream;
begin
  stream := TMemoryStream.Create;
  try
    stream.LoadFromFile(FileName);
    result := TNetEncoding.Base64.EncodeBytesToString(stream.Memory,
      stream.Size);
  finally
    stream.Free;
  end;
end;

function printTubeLabel(no_lab: string; suffix_tube: string;
  nama_pasien: string; tanggal_lahir: string; asal_pasien: string;
  nama_tube: string; no_rm: string; no_rm1: string; test: string;
  gender: string; zpl: string): string;
var
  js: string;
  zpl2: string;
begin
  // clean linebreak
  no_lab := StringReplace(no_lab, sLineBreak, ' ', [rfReplaceAll]);
  suffix_tube := StringReplace(suffix_tube, sLineBreak, ' ', [rfReplaceAll]);
  nama_pasien := StringReplace(nama_pasien, sLineBreak, ' ', [rfReplaceAll]);
  tanggal_lahir := StringReplace(tanggal_lahir, sLineBreak, ' ',
    [rfReplaceAll]);
  asal_pasien := StringReplace(asal_pasien, sLineBreak, ' ', [rfReplaceAll]);
  nama_tube := StringReplace(nama_tube, sLineBreak, ' ', [rfReplaceAll]);
  test := StringReplace(test, sLineBreak, ' ', [rfReplaceAll]);
  no_rm := StringReplace(no_rm, sLineBreak, ' ', [rfReplaceAll]);
  no_rm1 := StringReplace(no_rm1, sLineBreak, ' ', [rfReplaceAll]);
  gender := StringReplace(gender, sLineBreak, ' ', [rfReplaceAll]);

  // clean quote
  no_lab := StringReplace(no_lab, '"', ' ', [rfReplaceAll]);
  suffix_tube := StringReplace(suffix_tube, '"', ' ', [rfReplaceAll]);
  nama_pasien := StringReplace(nama_pasien, '"', ' ', [rfReplaceAll]);
  tanggal_lahir := StringReplace(tanggal_lahir, '"', ' ', [rfReplaceAll]);
  asal_pasien := StringReplace(asal_pasien, '"', ' ', [rfReplaceAll]);
  nama_tube := StringReplace(nama_tube, '"', ' ', [rfReplaceAll]);
  test := StringReplace(test, '"', ' ', [rfReplaceAll]);
  no_rm := StringReplace(no_rm, '"', ' ', [rfReplaceAll]);
  no_rm1 := StringReplace(no_rm1, '"', ' ', [rfReplaceAll]);
  gender := StringReplace(gender, '"', ' ', [rfReplaceAll]);

  zpl2 := zpl;
  zpl2 := StringReplace(zpl2, '<no_lab>', no_lab, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<suffix_tube>', suffix_tube, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<asal_pasien>', asal_pasien, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<nama_pasien>', nama_pasien, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<nama_tube>', nama_tube, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<tanggal_lahir>', tanggal_lahir, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<test>', test, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<no_rm>', no_rm, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<no_rm1>', no_rm1, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<gender>', gender, [rfReplaceAll]);

  js := 'window.__qzConn = window.__qzConn || (qz.websocket.isActive() ? Promise.resolve() : qz.websocket.connect().catch(function(e){ window.__qzConn = null; throw e; })); ' +
    'window.__qzPrintChain = (window.__qzPrintChain || Promise.resolve()).then(function () { return window.__qzConn; }).then(function () { ' +
    ' var config = qz.configs.create("LABELPRINTER"); ' +
    ' var data = [' + zpl2 + ']; ' +
    ' return qz.print(config, data); ' +
    '}).catch(function(e) { console.error(e); }); ';

  result := js;
end;

function printTubeLabelOld(no_sampel: string; nama_pasien: string;
  tanggal_lahir: string; asal_pasien: string; nama_tube: string; test: string;
  zpl: string): string;
var
  js: string;
  zpl2: string;
begin
  // clean linebreak
  no_sampel := StringReplace(no_sampel, sLineBreak, ' ', [rfReplaceAll]);
  nama_pasien := StringReplace(nama_pasien, sLineBreak, ' ', [rfReplaceAll]);
  tanggal_lahir := StringReplace(tanggal_lahir, sLineBreak, ' ',
    [rfReplaceAll]);
  asal_pasien := StringReplace(tanggal_lahir, sLineBreak, ' ', [rfReplaceAll]);
  nama_tube := StringReplace(tanggal_lahir, sLineBreak, ' ', [rfReplaceAll]);
  test := StringReplace(test, sLineBreak, ' ', [rfReplaceAll]);

  // clean quote
  no_sampel := StringReplace(no_sampel, '"', ' ', [rfReplaceAll]);
  nama_pasien := StringReplace(nama_pasien, '"', ' ', [rfReplaceAll]);
  tanggal_lahir := StringReplace(tanggal_lahir, '"', ' ', [rfReplaceAll]);
  asal_pasien := StringReplace(asal_pasien, '"', ' ', [rfReplaceAll]);
  nama_tube := StringReplace(nama_tube, '"', ' ', [rfReplaceAll]);
  test := StringReplace(test, sLineBreak, ' ', [rfReplaceAll]);

  //
  {
    "^XA~TA000~JSN^LT0^MNW^MTT^PON^PMN^LH0,0^JMA^PR5,5~SD15^JUS^LRN^CI0^XZ\n",
    "^XA\n",
    "^MMT\n",
    "^PW400\n",
    "^LL0240\n",
    "^LS0\n",
    "^BY2,3,92^FT328,22^BCI,,Y,N\n",
    ^FD>;<nomor_lab>6<prefix_tube>^FS
    "^FT385,211^A0I,25,24^FH\^FD<no_lab>^FS\n",
    "^FT385,181^A0I,23,24^FH\^FD<no_rm>^FS\n",
    "^FT385,150^A0I,25,24^FH\^FD<nama_pasien>^FS\n",
    "^FT159,203^A0I,20,19^FH\^FD<gender>^FS\n",
    "^FT160,180^A0I,17,16^FH\^FD<tgl_lahir>^FS\n",
    "^FT385,129^A0I,14,14^FH\^FD<test>^FS\n",
    "^FT21,127^A0R,28,28^FH\^FD<nama_tube>^FS\n",
    "^PQ1,0,1,Y^XZ\n",

  }
  zpl2 := zpl;

  zpl2 := StringReplace(zpl2, '<no_sampel>', no_sampel, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<asal_pasien>', asal_pasien, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<nama_pasien>', nama_pasien, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<nama_tube>', nama_tube, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<tanggal_lahir>', tanggal_lahir, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<test>', test, [rfReplaceAll]);

  js := 'function print() { ' +
    ' var config = qz.configs.create("LABELPRINTER"); ' + ' var data = [' + zpl2
    + ']; ' + ' qz.print(config, data).catch(function(e) { console.error(e);}); '
    + ' } ' + '  if (qz.websocket.isActive()) {  print(); }  else { qz.websocket.connect().then(function() { print();});}  ';

  result := js;
end;

function printKePrinter(printer: string; file_name: String): string;
var
  tmp: AnsiString;
  js, Data: string;
  inStream: TStream;
  outStream: TStream;
begin
  tmp := StringReplace(EncodeFile(file_name), sLineBreak, '"+'#10 + '"',
    [rfReplaceAll]);
  // Form kertas = default driver dot matrix (continuous form terpasang), bukan size
  // custom: page size selain form fisik membuat feed meleset dari perforasi (kertas
  // ngegulung). Area cetak dipatok 7 x 9.92 in lewat pageWidth/pageHeight, yaitu
  // 120% A5 (148x210 mm) - ukuran yang sama dengan hasil cetak manual scale 120.
  // Nearest-neighbor mematikan anti-alias agar teks tajam di dot matrix 180 dpi.
  js := 'function print() { ' + ' var config = qz.configs.create("' + printer +
  // '", { size: {width: 148, height: 210 } , units: "mm" }); ' +
    '", { size: null, margins: null, units: "in", interpolation: "nearest-neighbor" }); ' +
    ' var data = [{ type: "pdf",format:"base64", data: "' + tmp + '", options: { pageWidth: 7, pageHeight: 9.92 } }]; ' +
    ' qz.print(config, data).catch(function(e) { console.error(e);}); ' + ' } '
    + '  if (qz.websocket.isActive()) {  print(); }  else { qz.websocket.connect().then(function() { print();});}  ';

  result := js;
end;

function printKePrinterESCPOS(printer: string; header: String; grup: string;
  detail: string): string;
var
  tmp: AnsiString;
  js, Data: string;
  inStream: TStream;
  outStream: TStream;
begin

  js := 'function print() { ' + ' var config = qz.configs.create("' + printer +
    '"); ' + ' var data = [ { options: { language: "ESCPOS", dotDensity: "double" } }, '
    + '"\x1B"+' + '"\x40",+' + // init
    '"\x1B"+' + '"\x4D"+' + '"\x30",+' + // normal text
  // set font and font size
    header + // Header
    grup + // Grup
    detail + '"\x0A"+' + '"\x0A",' + // line feed 2 times
    '"\x1D"+' + '"\x56"+' + '"\x30"' // full cut (new syntax)
    + ']; ' + ' qz.print(config, data).catch(function(e) { console.error(e);}); '
    + ' } ' + '  if (qz.websocket.isActive()) {  print(); }  else { qz.websocket.connect().then(function() { print();});}  ';

  result := js;
end;

function printKePrinterLabel(printer: string; no_pedaftaran: string;
  kode: string; sid_desc: string; nama: string; tgl: string;
  usia: string): string;
var
  js, sid, old_sid, fname: string;
begin
  old_sid := no_pedaftaran + kode;
  sid := no_pedaftaran + '>6' + kode;
  fname := old_sid + SysUtils.FormatDateTime('yyyymmddhhnnsszzz', now());

  js := 'window.__qzConn = window.__qzConn || (qz.websocket.isActive() ? Promise.resolve() : qz.websocket.connect().catch(function(e){ window.__qzConn = null; throw e; })); ' +
    'window.__qzPrintChain = (window.__qzPrintChain || Promise.resolve()).then(function () { return window.__qzConn; }).then(function () { ' +
    ' var config = qz.configs.create("' + printer + '"); ' +
    ' var printData = [ ' + '"CT~~CD,~CC^~CT~\n",' +
    '"^XA~TA000~JSN^LT0^MNW^MTT^PON^PMN^LH0,0^JMA^PR5,5~SD15^JUS^LRN^CI0^XZ\n",'
    + '"^XA\n",' + '"^MMT\n",' + '"^PW400\n",' + '"^LL0240\n",' + '"^LS0\n",' +
    '"^BY2,3,105^FT77,125^BCN,,N,N\n",' + '"^FD>;' + sid + '^FS\n",' +
    '"^FT113,173^A0N,25,24^FH\^FD' + nama + '^FS\n",' +
    '"^FT75,150^A0N,25,24^FH\^FD' + sid_desc + '^FS\n",' +
    '"^FT93,196^A0N,25,24^FH\^FD' + tgl + '^FS\n",' +
    '"^FT81,219^A0N,25,24^FH\^FD' + usia + '^FS\n",' +
    '"^PQ1,0,1,Y^XZ\n",' + ' ]; ' +
    ' return qz.print(config, printData); ' +
    '}).catch(function (e) { console.error(e); try { Ext.Msg.alert("Print Label", "Gagal print: " + e); } catch(_) {} }); ';
  result := js;
end;

function printKuitansi(file_name: String): string;
var
  tmp: AnsiString;
  js, Data: string;
  inStream: TStream;
  outStream: TStream;
begin
  tmp := StringReplace(EncodeFile(file_name), sLineBreak, '"+'#10 + '"',
    [rfReplaceAll]);
  js := 'function print() { ' +
    ' var config = qz.configs.create("KUITANSIPRINTER", { size: {width: 148, height: 210 } , units: "mm" }); '
    + ' var data = [{ type: "pdf",format:"base64", data: "' + tmp + '" }]; ' +
    ' qz.print(config, data).catch(function(e) { console.error(e);}); ' + ' } '
    + '  if (qz.websocket.isActive()) {  print(); }  else { qz.websocket.connect().then(function() { print();});}  ';

  result := js;
end;

function printLabel(no_lab: string; nama: string; usia: string;
  tgl_lahir: string; alamat: string; tgl: string; hp: string; dokter: string;
  gender: string; zpl: string): string;
var
  js: string;
  zpl2: string;
begin
  // clean linebreak
  no_lab := StringReplace(no_lab, sLineBreak, ' ', [rfReplaceAll]);
  nama := StringReplace(nama, sLineBreak, ' ', [rfReplaceAll]);
  usia := StringReplace(usia, sLineBreak, ' ', [rfReplaceAll]);
  tgl_lahir := StringReplace(tgl_lahir, sLineBreak, ' ', [rfReplaceAll]);
  alamat := StringReplace(alamat, sLineBreak, ' ', [rfReplaceAll]);
  tgl := StringReplace(tgl, sLineBreak, ' ', [rfReplaceAll]);
  hp := StringReplace(hp, sLineBreak, ' ', [rfReplaceAll]);
  dokter := StringReplace(dokter, sLineBreak, ' ', [rfReplaceAll]);
  gender := StringReplace(gender, sLineBreak, ' ', [rfReplaceAll]);

  // clean quote
  no_lab := StringReplace(no_lab, '"', ' ', [rfReplaceAll]);
  nama := StringReplace(nama, '"', ' ', [rfReplaceAll]);
  usia := StringReplace(usia, '"', ' ', [rfReplaceAll]);
  tgl_lahir := StringReplace(tgl_lahir, '"', ' ', [rfReplaceAll]);
  alamat := StringReplace(alamat, '"', ' ', [rfReplaceAll]);
  tgl := StringReplace(tgl, '"', ' ', [rfReplaceAll]);
  hp := StringReplace(hp, '"', ' ', [rfReplaceAll]);
  dokter := StringReplace(dokter, '"', ' ', [rfReplaceAll]);
  gender := StringReplace(gender, '"', ' ', [rfReplaceAll]);

  // clean no ascii character
  alamat := StringReplace(alamat, 'á', ' ', [rfReplaceAll]);
  // clean new line
  alamat := StringReplace(alamat, sLineBreak, ' ', [rfReplaceAll]);

  //
  zpl2 := zpl;

  zpl2 := StringReplace(zpl2, '<no_lab>', no_lab, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<hp>', hp, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<dokter>', dokter, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<tgl>', tgl, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<alamat>', alamat, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<tgl_lahir>', tgl_lahir, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<usia>', usia, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<nama_pasien>', nama, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<gender>', gender, [rfReplaceAll]);

  js := 'function print_' + no_lab + '() { ' +
    ' var config = qz.configs.create("LABELPRINTER"); ' + ' var data = [' + zpl2
    + ']; ' + ' qz.print(config, data).catch(function(e) { console.error(e);}); '
    + ' } ' + '  if (qz.websocket.isActive()) {  print_' + no_lab +
    '(); }  else { qz.websocket.connect().then(function() { print_' + no_lab +
    '();});}  ';

  result := js;
end;

function printBarcode(sid: string; pid: string; nama: string;
  specimen: string): string;
var
  js: string;
  zpl2: string;
begin
  // clean linebreak
  sid := StringReplace(sid, sLineBreak, ' ', [rfReplaceAll]);
  pid := StringReplace(pid, sLineBreak, ' ', [rfReplaceAll]);
  nama := LeftStr(nama, 25);
  nama := StringReplace(nama, sLineBreak, ' ', [rfReplaceAll]);

  // clean quoted "
  sid := StringReplace(sid, '"', ' ', [rfReplaceAll]);
  pid := StringReplace(pid, '"', ' ', [rfReplaceAll]);
  nama := StringReplace(nama, '"', ' ', [rfReplaceAll]);

  zpl2 := '"^XA~TA000~JSN^LT0^MNW^MTT^PON^PMN^LH0,0^JMA^PR5,5~SD15^JUS^LRN^CI0^XZ\n",';
  zpl2 := zpl2 + '"^XA\n",';
  zpl2 := zpl2 + '"^MMT\n",';
  zpl2 := zpl2 + '"^PW400\n",';
  zpl2 := zpl2 + '"^LL0240\n",';
  zpl2 := zpl2 + '"^LS0\n",';
  zpl2 := zpl2 + '"^FT385,162^A0I,28,28^FH\^FDPID : ' + pid + '^FS\n",';
  zpl2 := zpl2 + '"^FT385,201^A0I,28,28^FH\^FD' + nama + '^FS\n",';
  zpl2 := zpl2 + '"^BY2,3,125^FT385,27^BCI,,Y,N\n",';
  zpl2 := zpl2 + '"^FD>:' + sid + '^FS\n",';
  zpl2 := zpl2 + '"^FT9,39^A0R,28,28^FH\^FD' + specimen + '^FS\n",';
  zpl2 := zpl2 + '"^PQ1,0,1,Y^XZ\n",';

  js := 'function print() { ' +
    ' var config = qz.configs.create("LABELPRINTER"); ' + ' var data = [' + zpl2
    + ']; ' + ' qz.print(config, data).catch(function(e) { console.error(e);}); '
    + ' } ' + '  if (qz.websocket.isActive()) {  print(); }  else { qz.websocket.connect().then(function() { print();});}  ';

  result := js;
end;

function CleanLabelVal(const S: string): string;
begin
  result := StringReplace(S, '\', '', [rfReplaceAll]);
  result := StringReplace(result, '"', ' ', [rfReplaceAll]);
  result := StringReplace(result, sLineBreak, ' ', [rfReplaceAll]);
  result := StringReplace(result, #13, ' ', [rfReplaceAll]);
  result := StringReplace(result, #10, ' ', [rfReplaceAll]);
end;

procedure AppendZplLines(list: TStrings; const zpl: string);
var
  tmp: TStringList;
  I: Integer;
begin
  tmp := TStringList.Create;
  try
    tmp.Text := zpl;
    for I := 0 to tmp.Count - 1 do
      if Trim(tmp[I]) <> '' then
        list.Add(Trim(tmp[I]));
  finally
    tmp.Free;
  end;
end;

procedure addWorklistLabelData(list: TStrings; no_pedaftaran: string;
  kode: string; sid_desc: string; nama: string; tgl: string; usia: string);
var
  sid: string;
begin
  sid := CleanLabelVal(no_pedaftaran) + '>6' + CleanLabelVal(kode);
  sid_desc := CleanLabelVal(sid_desc);
  nama := CleanLabelVal(nama);
  tgl := CleanLabelVal(tgl);
  usia := CleanLabelVal(usia);

  list.Add('"^XA~TA000~JSN^LT0^MNW^MTT^PON^PMN^LH0,0^JMA^PR5,5~SD15^JUS^LRN^CI0^XZ\n",');
  list.Add('"^XA\n",');
  list.Add('"^MMT\n",');
  list.Add('"^PW400\n",');
  list.Add('"^LL0240\n",');
  list.Add('"^LS0\n",');
  list.Add('"^BY2,3,105^FT77,125^BCN,,N,N\n",');
  list.Add('"^FD>;' + sid + '^FS\n",');
  list.Add('"^FT113,173^A0N,25,24^FH\^FD' + nama + '^FS\n",');
  list.Add('"^FT75,150^A0N,25,24^FH\^FD' + sid_desc + '^FS\n",');
  list.Add('"^FT93,196^A0N,25,24^FH\^FD' + tgl + '^FS\n",');
  list.Add('"^FT81,219^A0N,25,24^FH\^FD' + usia + '^FS\n",');
  list.Add('"^PQ1,0,1,Y^XZ\n",');
end;

procedure addOrderLabelData(list: TStrings; no_lab: string; nama: string;
  usia: string; tgl_lahir: string; alamat: string; tgl: string; hp: string;
  dokter: string; gender: string; zpl: string);
var
  zpl2: string;
begin
  no_lab := CleanLabelVal(no_lab);
  nama := CleanLabelVal(nama);
  usia := CleanLabelVal(usia);
  tgl_lahir := CleanLabelVal(tgl_lahir);
  alamat := CleanLabelVal(alamat);
  tgl := CleanLabelVal(tgl);
  hp := CleanLabelVal(hp);
  dokter := CleanLabelVal(dokter);
  gender := CleanLabelVal(gender);

  zpl2 := zpl;
  zpl2 := StringReplace(zpl2, '<no_lab>', no_lab, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<hp>', hp, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<dokter>', dokter, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<tgl>', tgl, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<alamat>', alamat, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<tgl_lahir>', tgl_lahir, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<usia>', usia, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<nama_pasien>', nama, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<gender>', gender, [rfReplaceAll]);

  AppendZplLines(list, zpl2);
end;

procedure addTubeLabelData(list: TStrings; no_lab: string;
  suffix_tube: string; nama_pasien: string; tanggal_lahir: string;
  asal_pasien: string; nama_tube: string; no_rm: string; no_rm1: string;
  test: string; gender: string; zpl: string);
var
  zpl2: string;
begin
  no_lab := CleanLabelVal(no_lab);
  suffix_tube := CleanLabelVal(suffix_tube);
  nama_pasien := CleanLabelVal(nama_pasien);
  tanggal_lahir := CleanLabelVal(tanggal_lahir);
  asal_pasien := CleanLabelVal(asal_pasien);
  nama_tube := CleanLabelVal(nama_tube);
  no_rm := CleanLabelVal(no_rm);
  no_rm1 := CleanLabelVal(no_rm1);
  test := CleanLabelVal(test);
  gender := CleanLabelVal(gender);

  zpl2 := zpl;
  zpl2 := StringReplace(zpl2, '<no_lab>', no_lab, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<suffix_tube>', suffix_tube, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<asal_pasien>', asal_pasien, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<nama_pasien>', nama_pasien, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<nama_tube>', nama_tube, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<tanggal_lahir>', tanggal_lahir, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<test>', test, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<no_rm>', no_rm, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<no_rm1>', no_rm1, [rfReplaceAll]);
  zpl2 := StringReplace(zpl2, '<gender>', gender, [rfReplaceAll]);

  AppendZplLines(list, zpl2);
end;

function printDataBatch(printer: string; list: TStrings): string;
var
  js, data: string;
  I: Integer;
begin
  data := '';
  if list.Count > 0 then
  begin
    data := '"CT~~CD,~CC^~CT~\n",';
    for I := 0 to list.Count - 1 do
      data := data + list[I];
  end;

  js := 'window.__qzConn = window.__qzConn || (qz.websocket.isActive() ? Promise.resolve() : qz.websocket.connect().catch(function(e){ window.__qzConn = null; throw e; })); ' +
    'window.__qzPrintChain = (window.__qzPrintChain || Promise.resolve()).then(function () { return window.__qzConn; }).then(function () { ' +
    ' var config = qz.configs.create("' + printer + '"); ' +
    ' var data = [' + data + ']; ' +
    ' return qz.print(config, data); ' +
    '}).catch(function (e) { console.error(e); try { Ext.Msg.alert("Print Label", "Gagal print: " + e); } catch(_) {} }); ';

  result := js;
end;

end.
