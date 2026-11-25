object frmProfileBaru: TfrmProfileBaru
  Left = 0
  Top = 0
  ClientHeight = 102
  ClientWidth = 368
  Caption = 'Profil baru'
  BorderStyle = bsDialog
  OldCreateOrder = False
  MonitoredKeys.Keys = <>
  Font.Height = -13
  Font.Name = 'Roboto'
  PixelsPerInch = 96
  TextHeight = 15
  object UniLabel1: TUniLabel
    Left = 24
    Top = 24
    Width = 66
    Height = 15
    Hint = ''
    Caption = 'Nama Profil'
    TabOrder = 0
  end
  object edProfil: TUniEdit
    Left = 104
    Top = 20
    Width = 201
    Hint = ''
    Text = ''
    TabOrder = 1
  end
  object btnSimpan: TUniSpeedButton
    Left = 263
    Top = 68
    Width = 97
    Height = 26
    Hint = ''
    Caption = 'Simpan'
    ParentColor = False
    Color = clWindow
    TabOrder = 2
    OnClick = btnSimpanClick
    Images = UniMainModule.NativeIcons
    ImageIndex = 0
  end
  object cmd: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 56
    Top = 48
  end
end
