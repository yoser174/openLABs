object UniLapPenjualanFilter: TUniLapPenjualanFilter
  Left = 0
  Top = 0
  Width = 950
  Height = 478
  OnReady = UniFrameReady
  Font.Height = -13
  Font.Name = 'Roboto'
  TabOrder = 0
  ParentFont = False
  object UniContainerPanel1: TUniContainerPanel
    Left = 0
    Top = 0
    Width = 950
    Height = 161
    Hint = ''
    ParentColor = False
    Align = alTop
    TabOrder = 0
    object UniLabel1: TUniLabel
      Left = 24
      Top = 24
      Width = 58
      Height = 13
      Hint = ''
      Caption = 'Dari tanggal'
      TabOrder = 1
    end
    object dtDari: TUniDateTimePicker
      Left = 98
      Top = 17
      Width = 103
      Hint = ''
      DateTime = 44233.000000000000000000
      DateFormat = 'dd/MM/yyyy'
      TimeFormat = 'HH:mm:ss'
      TabOrder = 2
    end
    object UniLabel2: TUniLabel
      Left = 207
      Top = 24
      Width = 15
      Height = 13
      Hint = ''
      Caption = 's/d'
      TabOrder = 3
    end
    object dtSampai: TUniDateTimePicker
      Left = 232
      Top = 17
      Width = 103
      Hint = ''
      DateTime = 44233.000000000000000000
      DateFormat = 'dd/MM/yyyy'
      TimeFormat = 'HH:mm:ss'
      TabOrder = 4
    end
    object UniLabel3: TUniLabel
      Left = 24
      Top = 53
      Width = 28
      Height = 13
      Hint = ''
      Caption = 'Origin'
      TabOrder = 5
    end
    object cbOrigin: TUniDBLookupComboBox
      Left = 98
      Top = 45
      Width = 248
      Height = 23
      Hint = ''
      ListField = 'nama'
      ListSource = DSOrigin
      KeyField = 'nama'
      ListFieldIndex = 0
      DataField = 'id'
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      AnyMatch = True
      EmptyText = 'ALL'
      TabOrder = 6
      Color = clWindow
      Style = csDropDown
    end
    object UniSpeedButton1: TUniSpeedButton
      Left = 264
      Top = 132
      Width = 82
      Height = 26
      Hint = ''
      Caption = 'Filter'
      ParentColor = False
      Color = clWindow
      TabOrder = 7
      OnClick = UniSpeedButton1Click
      Images = UniMainModule.NativeIcons
      ImageIndex = 14
    end
    object UniLabel4: TUniLabel
      Left = 24
      Top = 82
      Width = 44
      Height = 13
      Hint = ''
      Caption = 'Physician'
      TabOrder = 8
    end
    object cbPhysician: TUniDBLookupComboBox
      Left = 98
      Top = 74
      Width = 248
      Height = 23
      Hint = ''
      ListField = 'nama'
      ListSource = DSPhysician
      KeyField = 'nama'
      ListFieldIndex = 0
      DataField = 'id'
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      AnyMatch = True
      EmptyText = 'ALL'
      TabOrder = 9
      Color = clWindow
      Style = csDropDown
    end
    object cbInsurance: TUniDBLookupComboBox
      Left = 98
      Top = 103
      Width = 248
      Height = 23
      Hint = ''
      ListField = 'nama'
      ListSource = DSInsurance
      KeyField = 'nama'
      ListFieldIndex = 0
      DataField = 'id'
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      AnyMatch = True
      EmptyText = 'ALL'
      TabOrder = 10
      Color = clWindow
      Style = csDropDown
    end
    object UniLabel5: TUniLabel
      Left = 24
      Top = 111
      Width = 48
      Height = 13
      Hint = ''
      Caption = 'Insurance'
      TabOrder = 11
    end
    object UniSpeedButton3: TUniSpeedButton
      Left = 98
      Top = 132
      Width = 82
      Height = 26
      Hint = ''
      Caption = 'Clear'
      ParentColor = False
      Color = clWindow
      TabOrder = 12
      OnClick = UniSpeedButton3Click
      Images = UniMainModule.NativeIcons
      ImageIndex = 4
    end
  end
  object cReport: TUniContainerPanel
    Left = 0
    Top = 161
    Width = 950
    Height = 317
    Hint = ''
    Visible = False
    ParentColor = False
    Align = alClient
    TabOrder = 1
    object UniContainerPanel3: TUniContainerPanel
      Left = 0
      Top = 291
      Width = 950
      Height = 26
      Hint = ''
      ParentColor = False
      Align = alBottom
      TabOrder = 1
      object UniSpeedButton2: TUniSpeedButton
        Left = 851
        Top = 0
        Width = 99
        Height = 26
        Hint = ''
        Caption = 'Export'
        Align = alRight
        ParentColor = False
        Color = clWindow
        TabOrder = 1
        OnClick = UniSpeedButton2Click
        Images = UniMainModule.NativeIcons
        ImageIndex = 9
      end
    end
    object UniURLFrame1: TUniURLFrame
      Left = 0
      Top = 0
      Width = 950
      Height = 291
      Hint = ''
      Align = alClient
      TabOrder = 2
      ParentColor = False
      Color = clBtnFace
    end
  end
  object QOrigin: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id,kode,nama'
      'from asal_pasien '
      'order by nama')
    Left = 424
    Top = 20
  end
  object DSOrigin: TDataSource
    DataSet = QOrigin
    Left = 456
    Top = 20
  end
  object QPhysician: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id,kode,nama'
      'from dokter'
      'order by nama')
    Left = 424
    Top = 60
  end
  object DSPhysician: TDataSource
    DataSet = QPhysician
    Left = 456
    Top = 60
  end
  object DSInsurance: TDataSource
    DataSet = QInsurance
    Left = 456
    Top = 100
  end
  object QInsurance: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id,kode,nama'
      'from ansuransi_pasien'
      'order by nama')
    Left = 424
    Top = 100
  end
end
