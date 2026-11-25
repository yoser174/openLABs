object frmProfilAsalBaru: TfrmProfilAsalBaru
  Left = 0
  Top = 0
  ClientHeight = 98
  ClientWidth = 420
  Caption = 'Profil Asal'
  BorderStyle = bsDialog
  OldCreateOrder = False
  MonitoredKeys.Keys = <>
  Font.Name = 'Roboto'
  OnBeforeShow = UniFormBeforeShow
  PixelsPerInch = 96
  TextHeight = 13
  object UniLabel1: TUniLabel
    Left = 30
    Top = 24
    Width = 22
    Height = 13
    Hint = ''
    Caption = 'Asal'
    TabOrder = 0
  end
  object cbAsal: TUniDBLookupComboBox
    Left = 76
    Top = 18
    Width = 317
    Height = 27
    Hint = ''
    ListField = 'nama'
    ListSource = dsAsal
    KeyField = 'id'
    ListFieldIndex = 0
    DataField = 'id'
    ParentFont = False
    Font.Height = -13
    Font.Name = 'Roboto'
    AnyMatch = True
    TabOrder = 1
    Color = clWindow
    Style = csDropDown
  end
  object btnSimpan: TUniSpeedButton
    Left = 312
    Top = 65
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
  object QAsal: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id,nama from asal_pasien')
    Left = 128
    Top = 48
  end
  object dsAsal: TDataSource
    DataSet = QAsal
    Left = 184
    Top = 48
  end
end
