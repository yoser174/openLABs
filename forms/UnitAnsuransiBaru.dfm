object frmAnsuransiBaru: TfrmAnsuransiBaru
  Left = 0
  Top = 0
  ClientHeight = 107
  ClientWidth = 341
  Caption = 'Insurance baru'
  BorderStyle = bsDialog
  OldCreateOrder = False
  MonitoredKeys.Keys = <>
  Font.Height = -13
  Font.Name = 'Roboto'
  PixelsPerInch = 96
  TextHeight = 15
  object edKode: TUniEdit
    Left = 54
    Top = 9
    Width = 121
    Hint = ''
    Text = ''
    TabOrder = 0
  end
  object UniLabel1: TUniLabel
    Left = 8
    Top = 13
    Width = 29
    Height = 15
    Hint = ''
    Caption = 'Kode'
    TabOrder = 1
  end
  object UniLabel2: TUniLabel
    Left = 8
    Top = 40
    Width = 34
    Height = 15
    Hint = ''
    Caption = 'Nama'
    TabOrder = 2
  end
  object edNama: TUniEdit
    Left = 54
    Top = 37
    Width = 259
    Hint = ''
    Text = ''
    TabOrder = 3
  end
  object UniSpeedButton1: TUniSpeedButton
    Left = 224
    Top = 72
    Width = 89
    Height = 25
    Hint = ''
    Caption = 'Simpan'
    ParentColor = False
    Color = clWindow
    TabOrder = 4
    OnClick = UniSpeedButton1Click
    Images = UniMainModule.NativeIcons
    ImageIndex = 0
  end
  object cmdInsert: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 72
    Top = 56
  end
end
