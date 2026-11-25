object frmReleaseNote: TfrmReleaseNote
  Left = 0
  Top = 0
  ClientHeight = 456
  ClientWidth = 592
  Caption = 'About OpenLABs'
  BorderStyle = bsDialog
  Color = clWhite
  OldCreateOrder = False
  Position = poScreenCenter
  MonitoredKeys.Keys = <>
  Font.Height = -11
  Font.Name = 'Tahoma'
  OnCreate = UniFormCreate
  OnAfterShow = UniFormAfterShow
  PixelsPerInch = 96
  TextHeight = 13
  object imgTop: TUniImage
    Left = 0
    Top = 0
    Width = 592
    Height = 66
    Hint = ''
    AutoSize = False
  end
  object lblProductHtml: TUniLabel
    Left = 0
    Top = 66
    Width = 592
    Height = 64
    Hint = ''
    AutoSize = False
    Caption = ''
    TextConversion = txtHTML
  end
  object PageControl1: TUniPageControl
    Left = 0
    Top = 132
    Width = 592
    Height = 278
    Hint = ''
    ActivePage = tsAbout
    TabOrder = 0
    object tsAbout: TUniTabSheet
      Hint = ''
      Caption = 'About'
      object lblAboutHtml: TUniLabel
        Left = 0
        Top = 0
        Width = 584
        Height = 250
        Hint = ''
        Align = alClient
        AutoSize = False
        Caption = ''
        TextConversion = txtHTML
      end
    end
    object tsReleaseNotes: TUniTabSheet
      Hint = ''
      Caption = 'Release notes'
      object UniMemo1: TUniMemo
        Left = 0
        Top = 0
        Width = 584
        Height = 250
        Hint = ''
        Lines.Strings = (
          '[ 0.1.19 ]'
          '20261118'
          
            '- Modernisasi UI/UX, warna, dan tipografi selaras dengan desain ' +
            'OpenLABs'
          
            '- Pembaruan dialog Logon, About, Ganti Password, dan Pratinjau L' +
            'aporan'
          
            '- Pembaruan Main Workspace: menu bar dengan shortcut Alt, direkt' +
            'ori modul pada tab Home, pencarian menu, dan Information window ' +
            'interaktif'
          
            '- Migrasi seluruh ikon gambar (bitmap) pada tombol ke ikon vek' +
            'tor native Font Awesome 5 Solid'
          
            '- Refaktorisasi service layer terpusat (Order, Label, Pasien, ' +
            'Parameter, Email, Jasper, QZ Tray) dan pembersihan duplikasi fo' +
            'rm/unit'
          
            '- Penambahan skrip migrasi skema database, penomoran per organ' +
            'isasi, dan kompatibilitas PostgreSQL'
          '20220716'
          
            '- Tambahkan pengaturan Nilai Normal pada Administrasi Master Tes' +
            't dan perbaikan form Pendaftaran Front Office'
          
            '- Tambahkan modul operasional lab: Sample Receive, Worklist & ki' +
            'rim ulang LIS, Day List, Medical Validation, dan Monitoring Nila' +
            'i Kritis dengan alarm audio'
          
            '- Tambahkan Viewer Hasil by MR, grafik Evolution Chart, dan antr' +
            'ian kirim hasil elektronik via Email PDF'
          
            '- Tambahkan modul Patologi Anatomi, Program TB, Permintaan Darah' +
            ', dan Registrasi Batch MCU'
          
            '- Tambahkan Master Specimen, Master Tube, manajemen Profil Akun ' +
            '& hak akses (RBAC), serta cetak label ZPL/ESC-POS via QZ Tray'
          ''
          '[ 0.0.0.2 ]'
          '20190615'
          '- Tambahkan menu Administrasi > User'
          '[  0.0.0.1 ]'
          '20190613'
          '- Grid cari pasien hilangkan page number'
          '- Grid cari dokter hilangkan page number'
          
            '- tambahkan menu status hasil tanggal dan catatan pada form pend' +
            'aftaran'
          '- fix tambah dokter baru error di program lama'
          '- fix total sub_total dan diskon pada nota'
          '- Grid tes pada menu pendaftaran tanpa page number'
          '- Tambahkan tombol edit pasien pada form pendaftaran'
          '- tambahkan tombol hasil sebelumnya pada form pendaftaran'
          '20190612'
          '- fix shortkey pada memu pembayaran'
          '20190522'
          '- Layout Nota Detail - Font kecil dan antar baris lebih rapat'
          '- Format LHKP (laporan harian) sesuai dengan system lama'
          '- Format laporan Home Service sesuai dengan contoh system lama'
          '- tambah menu baru front office > system log'
          '- tambah event logging saat register baru'
          '20190519'
          '- tambahkan fitur baru Home Service'
          '20190518'
          '- tambahkan status pembayaran dan ambil hasil'
          '- label tambahkan tanggal lahir dan telp ganti ke hp'
          '- nota di rapatkan'
          '20190517'
          '- nota font di kecilkan'
          
            '- barcde label di penuhkan ke kanan, tambahkan usia dan pindah n' +
            'omor ke atas'
          '- tambahkan menu ambil hasil'
          '- grid status hasil di buat all row tampil'
          '- tambahkan label tombol di monitoring'
          '20190516'
          '- daftar order menu monitoring urut berdasarkan nomor lab'
          '- pendaftaran pasien baru,jenis kelamin otomatis dari sufix'
          '- tambahkan barcode nomor lab pada label'
          '- fix bug, cari pasien field tidak ditemukan'
          '20190515'
          '- tambahkan print label'
          '- input diskon bisa dengan masukan amount'
          '- layout nota di turunkan'
          '- fix prefix dan kelamin tidak tersimpan'
          '20190513'
          '- kode wilayah dihilangkan karena tdk relevan lagi'
          '- tambahkan No. KTP di demografik pasien'
          '- Fix pencarian nomor lab tidak jalan'
          '20190512'
          
            '- Fix form pendaftaran tambahkan field: Form dan origin serta pe' +
            'njamin'
          '- form pembayaran tambahkan cetak nota dan kuitansi'
          '- form Status monitoring hasil tambahkan cetak kuitansi'
          '- form rekap harian, tambahkan export ke excel')
        ParentFont = False
        Font.Height = -12
        Font.Name = 'Tahoma'
        Align = alClient
        ReadOnly = True
        TabOrder = 0
      end
    end
  end
  object lblCopyright: TUniLabel
    Left = 18
    Top = 424
    Width = 260
    Height = 16
    Cursor = crHandPoint
    Hint = ''
    AutoSize = False
    Caption = 'Copyright '#169' 2026. OpenLABs'
    ParentFont = False
    Font.Color = 13068827
    Font.Height = -11
    Font.Name = 'Tahoma'
    Font.Style = [fsUnderline]
    OnClick = lblCopyrightClick
  end
  object UniButton1: TUniButton
    Left = 501
    Top = 419
    Width = 75
    Height = 26
    Hint = ''
    Caption = 'OK'
    IconCls = 'x-fas fa-check'
    Color = 13068827
    Default = True
    ParentFont = False
    Font.Color = clWhite
    Font.Height = -11
    Font.Name = 'Tahoma'
    Font.Style = [fsBold]
    TabOrder = 1
    OnClick = UniButton1Click
  end
end
