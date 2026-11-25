object UniRepAllRecord: TUniRepAllRecord
  Left = 0
  Top = 0
  Width = 648
  Height = 444
  OnCreate = UniFrameCreate
  OnReady = UniFrameReady
  Font.Height = -13
  Font.Name = 'Roboto'
  TabOrder = 0
  ParentFont = False
  object UniLabel1: TUniLabel
    Left = 32
    Top = 32
    Width = 45
    Height = 15
    Hint = ''
    Caption = 'Tanggal'
    TabOrder = 0
  end
  object UniLabel2: TUniLabel
    Left = 221
    Top = 32
    Width = 19
    Height = 15
    Hint = ''
    Caption = 's/d'
    TabOrder = 1
  end
  object dtDari: TUniDateTimePicker
    Left = 112
    Top = 29
    Width = 103
    Hint = ''
    DateTime = 44233.000000000000000000
    DateFormat = 'dd/MM/yyyy'
    TimeFormat = 'HH:mm:ss'
    TabOrder = 2
  end
  object dtSampai: TUniDateTimePicker
    Left = 246
    Top = 29
    Width = 103
    Hint = ''
    DateTime = 44233.000000000000000000
    DateFormat = 'dd/MM/yyyy'
    TimeFormat = 'HH:mm:ss'
    TabOrder = 3
  end
  object UniSpeedButton2: TUniSpeedButton
    Left = 56
    Top = 79
    Width = 99
    Height = 26
    Hint = ''
    Caption = 'Export'
    ParentColor = False
    Color = clWindow
    TabOrder = 4
    OnClick = UniSpeedButton2Click
    Images = UniMainModule.NativeIcons
    ImageIndex = 9
  end
  object UniSpeedButton1: TUniSpeedButton
    Left = 221
    Top = 79
    Width = 92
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
end
