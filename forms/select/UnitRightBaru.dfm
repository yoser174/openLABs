object frmRightBaru: TfrmRightBaru
  Left = 0
  Top = 0
  ClientHeight = 91
  ClientWidth = 369
  Caption = 'Tambah Right'
  BorderStyle = bsDialog
  OldCreateOrder = False
  MonitoredKeys.Keys = <>
  Font.Height = -13
  Font.Name = 'Roboto'
  PixelsPerInch = 96
  TextHeight = 15
  object cbRight: TUniComboBox
    Left = 72
    Top = 16
    Width = 233
    Height = 23
    Hint = ''
    Text = ''
    Items.Strings = (
      'ROLE_RESULT_PDF_VIEW'
      'ROLE_RESULT_PDF_EMAIL'
      'ROLE_VIEW_CONFIDENTIAL_RESULT'
      'ROLE_RUTINE'
      'ROLE_CITO')
    TabOrder = 0
    IconItems = <>
  end
  object btnSimpan: TUniSpeedButton
    Left = 248
    Top = 57
    Width = 113
    Height = 26
    Hint = ''
    Caption = 'Simpan'
    ParentColor = False
    Color = clWindow
    TabOrder = 1
    OnClick = btnSimpanClick
    Images = UniMainModule.NativeIcons
    ImageIndex = 0
  end
  object UniLabel1: TUniLabel
    Left = 24
    Top = 20
    Width = 29
    Height = 15
    Hint = ''
    Caption = 'Right'
    TabOrder = 2
  end
  object cmd: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 72
    Top = 48
  end
end
