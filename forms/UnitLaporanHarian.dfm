object frmLaporanHarian: TfrmLaporanHarian
  Left = 0
  Top = 0
  ClientHeight = 122
  ClientWidth = 342
  Caption = 'Laporan Harian'
  BorderStyle = bsDialog
  OldCreateOrder = False
  MonitoredKeys.Keys = <>
  Font.Height = -13
  Font.Name = 'Roboto'
  OnAfterShow = UniFormAfterShow
  PixelsPerInch = 96
  TextHeight = 15
  object UniLabel1: TUniLabel
    Left = 8
    Top = 16
    Width = 45
    Height = 15
    Hint = ''
    Caption = 'Tanggal'
    TabOrder = 0
  end
  object edTgl0: TUniEdit
    Left = 71
    Top = 16
    Width = 106
    Hint = ''
    Text = ''
    TabOrder = 1
  end
  object cbDgnTes: TUniCheckBox
    Left = 8
    Top = 44
    Width = 281
    Height = 17
    Hint = ''
    Caption = 'Dengan rincian pemeriksaan'
    TabOrder = 2
  end
  object UniLabel2: TUniLabel
    Left = 183
    Top = 16
    Width = 19
    Height = 15
    Hint = ''
    Caption = 's/d'
    TabOrder = 3
  end
  object edTgl1: TUniEdit
    Left = 211
    Top = 16
    Width = 110
    Hint = ''
    Text = ''
    TabOrder = 4
  end
  object UniSpeedButton1: TUniSpeedButton
    Left = 228
    Top = 79
    Width = 106
    Height = 26
    Hint = ''
    Caption = 'View'
    ParentColor = False
    Color = clWindow
    TabOrder = 5
    OnClick = UniSpeedButton1Click
    Images = UniMainModule.NativeIcons
    ImageIndex = 15
  end
  object UniSpeedButton2: TUniSpeedButton
    Left = 8
    Top = 79
    Width = 99
    Height = 26
    Hint = ''
    Caption = 'Export'
    ParentColor = False
    Color = clWindow
    TabOrder = 6
    OnClick = UniSpeedButton2Click
    Images = UniMainModule.NativeIcons
    ImageIndex = 9
  end
  object qHarian: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select distinct h.tanggal,h.nomor,p.nama,h.sub_total,'
      'case when pb.flg_first=''Y'' then h.disc_amount else 0 end as disc_amount,'
      'u.nama as user_nama,pb.tanggal as tgl_bayar,'
      'tp.nama as tp_nama,pb.jumlah * tp.biaya_pct * 0.01 as charge,'
      'pb.jumlah - pb.jumlah * tp.biaya_pct * 0.01 as jumlah,'
      'case when pb.flg_first=''Y'' then h.tagihan else 0 end as tagihan,'
      'cast(case when cast(h.tanggal as date)=cast(pb.tanggal as date) then ''Y'' else ''N'' end as varchar) as flg_same_day,'
      'u.user_name,dt.nama as dokter_nama,'
      'cast(case when cast(h.tanggal as date)=cast(:tanggal as date) then ''Y'' else ''N'' end as varchar) as flg_sales'
      ',pb.flg_first,'
      'h.disc_amount, (pb.jumlah - pb.jumlah * tp.biaya_pct) - h.disc_amount netto,'
      'pb.jumlah bayar,(pb.jumlah - pb.jumlah * tp.biaya_pct) - h.disc_amount - pb.jumlah piutang,'
      'cast('''' as varchar) tests,h.id header_id,pf.nama prefix'
      'From'
      'order_header h'
      'left join dokter dt on h.dokter_id = dt.id and h.flgBatal=''N'''
      'left join pasien p on h.pasien_id = p.id'
      'left join prefix pf on p.prefix_id = pf.id'
      'left join pembayaran pb on h.id = pb.order_header_id'
      'and cast(pb.tanggal as date) = cast(:tanggal as date)'
      'join aguser u on pb.user_id = u.id'
      'join tipe_pembayaran tp on pb.tipe_bayar_id = tp.id'
      'order by h.nomor'
    )
    Left = 240
    Top = 32
    ParamData = <
      item
        Name = 'TANGGAL'
        DataType = ftString
        ParamType = ptInput
        Value = '2019-06-18'
      end>
    object qHariantanggal: TDateTimeField
      AutoGenerateValue = arDefault
      FieldName = 'tanggal'
      Origin = 'tanggal'
    end
    object qHariannomor: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'nomor'
      Origin = 'nomor'
      Size = 30
    end
    object qHariannama: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'nama'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
    object qHariansub_total: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'sub_total'
      Origin = 'sub_total'
      Precision = 12
      Size = 2
    end
    object qHariandisc_amount: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'disc_amount'
      Origin = 'disc_amount'
      ProviderFlags = []
      ReadOnly = True
      Precision = 12
      Size = 2
    end
    object qHarianuser_nama: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'user_nama'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
    object qHariantgl_bayar: TDateTimeField
      AutoGenerateValue = arDefault
      FieldName = 'tgl_bayar'
      Origin = 'tanggal'
      ProviderFlags = []
      ReadOnly = True
    end
    object qHariantp_nama: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'tp_nama'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
    object qHariancharge: TFMTBCDField
      AutoGenerateValue = arDefault
      FieldName = 'charge'
      Origin = 'charge'
      ProviderFlags = []
      ReadOnly = True
      Precision = 18
      Size = 6
    end
    object qHarianjumlah: TFMTBCDField
      AutoGenerateValue = arDefault
      FieldName = 'jumlah'
      Origin = 'jumlah'
      ProviderFlags = []
      ReadOnly = True
      Precision = 19
      Size = 6
    end
    object qHariantagihan: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'tagihan'
      Origin = 'tagihan'
      ProviderFlags = []
      ReadOnly = True
      Precision = 12
      Size = 2
    end
    object qHarianflg_same_day: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'flg_same_day'
      Origin = 'flg_same_day'
      ProviderFlags = []
      ReadOnly = True
      Size = 1
    end
    object qHarianuser_name: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'user_name'
      Origin = 'user_name'
      ProviderFlags = []
      ReadOnly = True
      Size = 30
    end
    object qHariandokter_nama: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'dokter_nama'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
    object qHarianflg_sales: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'flg_sales'
      Origin = 'flg_sales'
      ProviderFlags = []
      ReadOnly = True
      Size = 1
    end
    object qHarianflg_first: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'flg_first'
      Origin = 'flg_first'
      ProviderFlags = []
      ReadOnly = True
      FixedChar = True
      Size = 1
    end
    object qHariandisc_amount_1: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'disc_amount_1'
      Origin = 'disc_amount'
      Precision = 12
      Size = 2
    end
    object qHariannetto: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'netto'
      Origin = 'netto'
      ProviderFlags = []
      ReadOnly = True
      Precision = 17
    end
    object qHarianbayar: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'bayar'
      Origin = 'jumlah'
      ProviderFlags = []
      ReadOnly = True
      Precision = 12
      Size = 2
    end
    object qHarianpiutang: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'piutang'
      Origin = 'piutang'
      ProviderFlags = []
      ReadOnly = True
      Precision = 18
    end
    object qHariantests: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'tests'
      Origin = 'tests'
      ProviderFlags = []
      ReadOnly = True
      Size = 1024
    end
    object qHarianheader_id: TIntegerField
      AutoGenerateValue = arDefault
      FieldName = 'header_id'
      Origin = 'header_id'
      ProviderFlags = []
      ReadOnly = True
    end
    object qHarianprefix: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'prefix'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
  end
  object qHarianDgnTes: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select distinct h.tanggal,h.nomor,p.nama,h.sub_total,'
      'case when pb.flg_first=''Y'' then h.disc_amount else 0 end as disc_amount,'
      'u.nama as user_nama,pb.tanggal as tgl_bayar,'
      'tp.nama as tp_nama,pb.jumlah * tp.biaya_pct * 0.01 as charge,'
      'pb.jumlah - pb.jumlah * tp.biaya_pct * 0.01 as jumlah,'
      'case when pb.flg_first=''Y'' then h.tagihan else 0 end as tagihan,'
      'cast(case when cast(h.tanggal as date)=cast(pb.tanggal as date) then ''Y'' else ''N'' end as varchar) as flg_same_day,'
      'u.user_name,dt.nama as dokter_nama,'
      'cast(case when cast(h.tanggal as date)=cast(:tanggal as date) then ''Y'' else ''N'' end as varchar) as flg_sales'
      ',pb.flg_first,'
      'h.disc_amount, (pb.jumlah - pb.jumlah * tp.biaya_pct) - h.disc_amount netto,'
      'pb.jumlah bayar,(pb.jumlah - pb.jumlah * tp.biaya_pct) - h.disc_amount - pb.jumlah piutang,'
      'cast(jns_tes.tests as varchar),jns_tes.header_id,pf.nama prefix'
      'From'
      'order_header h'
      'left join dokter dt on h.dokter_id = dt.id and h.flgBatal=''N'''
      'left join pasien p on h.pasien_id = p.id'
      'left join prefix pf on p.prefix_id = pf.id'
      'left join pembayaran pb on h.id = pb.order_header_id'
      'and cast(pb.tanggal as date) = cast(:tanggal as date)'
      'join aguser u on pb.user_id = u.id'
      'join tipe_pembayaran tp on pb.tipe_bayar_id = tp.id'
      'join ('
      'select  header_id,string_agg(nama_test, '','')  tests'
      'from'
      'order_detail'
      'where'
      'cetak_nota = ''Y'''
      'group by header_id'
      ') jns_tes on h.id = jns_tes.header_id'
      'order by h.nomor'
    )
    Left = 176
    Top = 32
    ParamData = <
      item
        Name = 'TANGGAL'
        DataType = ftString
        ParamType = ptInput
        Value = '2019-04-30'
      end>
    object DateTimeField1: TDateTimeField
      AutoGenerateValue = arDefault
      FieldName = 'tanggal'
      Origin = 'tanggal'
    end
    object StringField1: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'nomor'
      Origin = 'nomor'
      Size = 30
    end
    object StringField2: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'nama'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
    object BCDField1: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'sub_total'
      Origin = 'sub_total'
      Precision = 12
      Size = 2
    end
    object BCDField2: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'disc_amount'
      Origin = 'disc_amount'
      ProviderFlags = []
      ReadOnly = True
      Precision = 12
      Size = 2
    end
    object StringField3: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'user_nama'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
    object DateTimeField2: TDateTimeField
      AutoGenerateValue = arDefault
      FieldName = 'tgl_bayar'
      Origin = 'tanggal'
      ProviderFlags = []
      ReadOnly = True
    end
    object StringField4: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'tp_nama'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
    object FMTBCDField1: TFMTBCDField
      AutoGenerateValue = arDefault
      FieldName = 'charge'
      Origin = 'charge'
      ProviderFlags = []
      ReadOnly = True
      Precision = 18
      Size = 6
    end
    object FMTBCDField2: TFMTBCDField
      AutoGenerateValue = arDefault
      FieldName = 'jumlah'
      Origin = 'jumlah'
      ProviderFlags = []
      ReadOnly = True
      Precision = 19
      Size = 6
    end
    object BCDField3: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'tagihan'
      Origin = 'tagihan'
      ProviderFlags = []
      ReadOnly = True
      Precision = 12
      Size = 2
    end
    object StringField5: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'flg_same_day'
      Origin = 'flg_same_day'
      ProviderFlags = []
      ReadOnly = True
      Size = 1
    end
    object StringField6: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'user_name'
      Origin = 'user_name'
      ProviderFlags = []
      ReadOnly = True
      Size = 30
    end
    object StringField7: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'dokter_nama'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
    object StringField8: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'flg_sales'
      Origin = 'flg_sales'
      ProviderFlags = []
      ReadOnly = True
      Size = 1
    end
    object StringField9: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'flg_first'
      Origin = 'flg_first'
      ProviderFlags = []
      ReadOnly = True
      FixedChar = True
      Size = 1
    end
    object BCDField4: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'disc_amount_1'
      Origin = 'disc_amount'
      Precision = 12
      Size = 2
    end
    object BCDField5: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'netto'
      Origin = 'netto'
      ProviderFlags = []
      ReadOnly = True
      Precision = 17
    end
    object BCDField6: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'bayar'
      Origin = 'jumlah'
      ProviderFlags = []
      ReadOnly = True
      Precision = 12
      Size = 2
    end
    object BCDField7: TBCDField
      AutoGenerateValue = arDefault
      FieldName = 'piutang'
      Origin = 'piutang'
      ProviderFlags = []
      ReadOnly = True
      Precision = 18
    end
    object StringField10: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'tests'
      Origin = 'tests'
      ProviderFlags = []
      ReadOnly = True
      Size = 1024
    end
    object IntegerField1: TIntegerField
      AutoGenerateValue = arDefault
      FieldName = 'header_id'
      Origin = 'header_id'
      ProviderFlags = []
      ReadOnly = True
    end
    object StringField11: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'prefix'
      Origin = 'nama'
      ProviderFlags = []
      ReadOnly = True
      Size = 50
    end
  end
end
