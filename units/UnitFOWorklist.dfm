object UniFOWorklist: TUniFOWorklist
  Left = 0
  Top = 0
  Width = 988
  Height = 569
  OnBeforeReady = UniFrameBeforeReady
  Font.Height = -13
  Font.Name = 'Roboto'
  TabOrder = 0
  ParentFont = False
  object UniContainerPanel1: TUniContainerPanel
    Left = 0
    Top = 0
    Width = 988
    Height = 140
    Hint = ''
    ParentColor = False
    Align = alTop
    TabOrder = 0
    object UniLabel1: TUniLabel
      Left = 16
      Top = 16
      Width = 75
      Height = 15
      Hint = ''
      Caption = 'Nama printer'
      TabOrder = 1
    end
    object edNamaPrinter: TUniEdit
      Left = 107
      Top = 16
      Width = 262
      Hint = ''
      Text = ''
      TabOrder = 2
    end
    object btnSimpan: TUniSpeedButton
      Left = 375
      Top = 16
      Width = 82
      Height = 26
      Hint = ''
      Caption = 'Simpan'
      ParentColor = False
      Color = clWindow
      TabOrder = 3
      OnClick = btnSimpanClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 0
    end
    object btnStar: TUniSpeedButton
      Left = 495
      Top = 16
      Width = 82
      Height = 26
      Hint = ''
      Caption = 'Start'
      ParentColor = False
      Color = clWindow
      TabOrder = 4
      OnClick = btnStarClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 11
    end
    object btnStop: TUniSpeedButton
      Left = 583
      Top = 16
      Width = 82
      Height = 26
      Hint = ''
      Enabled = False
      Caption = 'Stop'
      ParentColor = False
      Color = clWindow
      TabOrder = 5
      OnClick = btnStopClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 12
    end
    object UniLabel3: TUniLabel
      Left = 16
      Top = 72
      Width = 46
      Height = 15
      Hint = ''
      Caption = 'Rujukan'
      TabOrder = 6
    end
    object cbESCPOS: TUniCheckBox
      Left = 527
      Top = 59
      Width = 97
      Height = 17
      Hint = ''
      Caption = 'ESCPOS'
      TabOrder = 7
    end
    object UniLabel4: TUniLabel
      Left = 16
      Top = 114
      Width = 86
      Height = 15
      Hint = ''
      Caption = 'Last Transaksi'
      TabOrder = 8
    end
    object UniSpeedButton2: TUniSpeedButton
      Left = 82
      Top = 66
      Width = 23
      Height = 22
      Hint = ''
      Caption = ''
      ParentColor = False
      Color = clWindow
      TabOrder = 9
      OnClick = UniSpeedButton2Click
      Images = UniMainModule.NativeIcons
      ImageIndex = 5
    end
    object lblRjk: TUniLabel
      Left = 107
      Top = 69
      Width = 881
      Height = 15
      Hint = ''
      AutoSize = False
      Caption = '<empty>'
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      Font.Style = [fsBold]
      TabOrder = 10
    end
    object edLastNo: TUniEdit
      Left = 107
      Top = 112
      Width = 262
      Hint = ''
      Text = ''
      TabOrder = 11
    end
    object Like: TUniCheckBox
      Left = 107
      Top = 91
      Width = 106
      Height = 17
      Hint = ''
      Caption = 'No Urut like'
      TabOrder = 12
      OnChange = LikeChange
    end
    object edLike: TUniEdit
      Left = 212
      Top = 87
      Width = 57
      Hint = ''
      Enabled = False
      Text = '%'
      TabOrder = 13
    end
    object cbPrintLabel: TUniCheckBox
      Left = 527
      Top = 82
      Width = 97
      Height = 17
      Hint = ''
      Caption = 'Print Label'
      TabOrder = 14
    end
    object grpTipeSampel: TUniGroupBox
      Left = 680
      Top = 8
      Width = 296
      Height = 124
      Hint = ''
      Caption = 'Tipe Barcode'
      TabOrder = 15
      object btnTubeAll: TUniSpeedButton
        Left = 12
        Top = 18
        Width = 128
        Height = 22
        Hint = ''
        Caption = 'Select All'
        ParentColor = False
        Color = clWindow
        TabOrder = 1
        OnClick = btnTubeAllClick
      end
      object btnTubeNone: TUniSpeedButton
        Left = 148
        Top = 18
        Width = 128
        Height = 22
        Hint = ''
        Caption = 'Deselect All'
        ParentColor = False
        Color = clWindow
        TabOrder = 2
        OnClick = btnTubeNoneClick
      end
    end
  end
  object UniContainerPanel2: TUniContainerPanel
    Left = 0
    Top = 140
    Width = 988
    Height = 56
    Hint = ''
    ParentColor = False
    Align = alTop
    TabOrder = 1
    object UniLabel2: TUniLabel
      Left = 16
      Top = 20
      Width = 80
      Height = 15
      Hint = ''
      Caption = 'No. Transaksi'
      TabOrder = 1
    end
    object edNoTrans: TUniEdit
      Left = 106
      Top = 16
      Width = 262
      Hint = ''
      Text = ''
      TabOrder = 2
    end
    object btnPreview: TUniSpeedButton
      Left = 374
      Top = 16
      Width = 82
      Height = 26
      Hint = ''
      Caption = 'Perview'
      ParentColor = False
      Color = clWindow
      TabOrder = 3
      OnClick = btnPreviewClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 15
    end
    object btnCetak: TUniSpeedButton
      Left = 462
      Top = 16
      Width = 82
      Height = 26
      Hint = ''
      Caption = 'Cetak'
      ParentColor = False
      Color = clWindow
      TabOrder = 4
      OnClick = btnCetakClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 6
    end
    object UniSpeedButton1: TUniSpeedButton
      Left = 661
      Top = 16
      Width = 163
      Height = 26
      Hint = ''
      Caption = 'Kirim ulang ke LIS'
      ParentColor = False
      Color = clWindow
      TabOrder = 5
      OnClick = UniSpeedButton1Click
      Images = UniMainModule.NativeIcons
      ImageIndex = 13
    end
    object btnLabel: TUniSpeedButton
      Left = 550
      Top = 16
      Width = 105
      Height = 26
      Hint = ''
      Caption = 'Print Label'
      ParentColor = False
      Color = clWindow
      TabOrder = 6
      OnClick = btnLabelClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 7
    end
  end
  object UniURLFrame1: TUniURLFrame
    Left = 0
    Top = 196
    Width = 988
    Height = 373
    Hint = ''
    Align = alClient
    TabOrder = 2
    ParentColor = False
    Color = clBtnFace
    object stBar: TUniStatusBar
      Left = 0
      Top = 351
      Width = 988
      Hint = ''
      Panels = <
        item
          Width = 50
        end>
      SizeGrip = False
      Align = alBottom
      ParentColor = False
      Color = clWindow
    end
  end
  object UniLabel5: TUniLabel
    Left = 16
    Top = 43
    Width = 72
    Height = 15
    Hint = ''
    Caption = 'Label printer'
    TabOrder = 3
  end
  object edPrinterLabel: TUniEdit
    Left = 107
    Top = 41
    Width = 262
    Hint = ''
    Text = ''
    TabOrder = 4
  end
  object QData: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 848
    Top = 65
  end
  object cmdExe: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 904
    Top = 73
  end
  object QHdr: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT no_pendaftaran,nama '
      'FROM worklist_header '
      'WHERE '
      'print_status = 0'
      'and rujukan in (:rujukan)'
      '')
    Left = 688
    Top = 16
    ParamData = <
      item
        Name = 'RUJUKAN'
        ParamType = ptInput
        Value = Null
      end>
  end
  object UniTimer1: TUniTimer
    Interval = 3000
    Enabled = False
    ClientEvent.Strings = (
      'function(sender)'
      '{'
      ' '
      '}')
    OnTimer = UniTimer1Timer
    Left = 752
    Top = 17
  end
  object QRec: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT no_pendaftaran '
      'FROM worklist_header '
      'WHERE print_status = 0 '
      ''
      'and  (case when tanggal_terima like ''%/%'' then to_timestamp(tanggal_terima, ''DD/MM/YYYY HH24:MI:SS'') when tanggal_terima ~ ''^[0-9]{4}-[0-9]{2}-[0-9]{2}'' then tanggal_terima::timestamp end)  >= now()')
    Left = 816
    Top = 24
  end
  object QGrup: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 792
    Top = 95
  end
  object QDtl: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select nama grup,nm_tindakan'
      'from'
      'worklist_tindakan'
      
        'left join test_grup on worklist_tindakan.kd_tindakan = test_grup' +
        '.kode'
      'left join grup on  test_grup.grup_id = grup.id'
      'where'
      'no_pendaftaran = :no_pendaftaran '
      'and test_grup.grup_id = :grup_id ')
    Left = 712
    Top = 63
    ParamData = <
      item
        Name = 'NO_PENDAFTARAN'
        ParamType = ptInput
        Value = Null
      end
      item
        Name = 'GRUP_ID'
        ParamType = ptInput
      end>
  end
  object QLabel: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select d.no_pendaftaran, tb.kode,'
      '(d.no_pendaftaran || '#39'-'#39' || tb.kode || '#39' '#39' || tb.nama)::varchar(255) as sid_desc,'
      'h.nama,'
      'coalesce(left(h.tanggal_terima,10) || '#39' - '#39' || h.rujukan, left(h.tanggal_terima,10))::varchar(255) as tanggal_terima,'
      '(to_char(h.tanggal_lahir,'#39'DD/MM/YYYY'#39') || '#39' - '#39' || extract(year from age(current_date,h.tanggal_lahir))::int || '#39'th '#39' || (extract(month from age(current_date,h.tanggal_lahir))::int % 12) || '#39'bln '#39')::varchar(100) as usia,'
      'max(m.qty)::int as print_qty, h.tanggal_terima'
      'from worklist_tindakan d'
      'join v_test_label_tube m on m.test_kode = fn_label_kode(d.kd_tindakan)'
      'join tubes tb on tb.id = m.tube_id'
      'left join worklist_header h on d.no_pendaftaran = h.no_pendaftaran'
      'where d.no_pendaftaran = :no_pendaftaran'
      'group by d.no_pendaftaran, tb.kode, tb.nama, h.nama, h.tanggal_terima, h.rujukan, h.tanggal_lahir'
      'order by tb.kode')
    Left = 760
    Top = 316
    ParamData = <
      item
        Name = 'NO_PENDAFTARAN'
        DataType = ftString
        ParamType = ptInput
        Value = '202111020436'
      end>
  end
end
