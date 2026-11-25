object frmUserAdd: TfrmUserAdd
  Left = 0
  Top = 0
  ClientHeight = 273
  ClientWidth = 354
  Caption = 'User'
  BorderStyle = bsDialog
  OldCreateOrder = False
  MonitoredKeys.Keys = <>
  Font.Height = -13
  Font.Name = 'Roboto'
  OnBeforeShow = UniFormBeforeShow
  OnAfterShow = UniFormAfterShow
  PixelsPerInch = 96
  TextHeight = 15
  object edAkun: TUniEdit
    Left = 32
    Top = 24
    Width = 185
    Hint = ''
    Text = ''
    TabOrder = 0
    FieldLabel = 'Akun'
  end
  object edNama: TUniEdit
    Left = 32
    Top = 52
    Width = 297
    Hint = ''
    Text = ''
    TabOrder = 1
    FieldLabel = 'Nama'
  end
  object edPassword: TUniEdit
    Left = 32
    Top = 80
    Width = 297
    Hint = ''
    PasswordChar = '*'
    Text = ''
    TabOrder = 2
    FieldLabel = 'Password'
    OnChange = edPasswordChange
  end
  object edKonfimPass: TUniEdit
    Left = 32
    Top = 108
    Width = 297
    Hint = ''
    PasswordChar = '*'
    Text = ''
    TabOrder = 3
    FieldLabel = 'Password konfirm'
    OnChange = edPasswordChange
  end
  object edEmail: TUniEdit
    Left = 32
    Top = 136
    Width = 297
    Hint = ''
    Text = ''
    TabOrder = 4
    FieldLabel = 'Email'
  end
  object cbProfil: TUniDBLookupComboBox
    Left = 32
    Top = 164
    Width = 297
    Height = 27
    Hint = ''
    ListSource = dsProfil
    KeyField = 'nama'
    ListFieldIndex = 0
    DataField = 'id'
    TabOrder = 5
    Color = clWindow
    FieldLabel = 'Profil'
  end
  object btnTambah: TUniSpeedButton
    Left = 260
    Top = 239
    Width = 94
    Height = 26
    Hint = ''
    Caption = 'Simpan'
    ParentColor = False
    Color = clWindow
    TabOrder = 6
    OnClick = btnTambahClick
    Images = UniMainModule.NativeIcons
    ImageIndex = 0
  end
  object cbLokasi: TUniDBLookupComboBox
    Left = 32
    Top = 197
    Width = 297
    Height = 27
    Hint = ''
    ListSource = dsLokasi
    KeyField = 'nama'
    ListFieldIndex = 0
    DataField = 'id'
    TabOrder = 7
    Color = clWindow
    FieldLabel = 'Lokasi'
  end
  object QProfil: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT id,nama'
      'FROM'
      'user_profile'
      'ORDER BY id')
    Left = 318
    Top = 120
  end
  object dsProfil: TDataSource
    DataSet = QProfil
    Left = 318
    Top = 160
  end
  object cmdExec: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 304
    Top = 200
  end
  object QUser: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 264
    Top = 8
  end
  object QLokasi: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT id,nama'
      'FROM'
      'lokasi'
      'where'
      'organisasi_id = :organisasi_id'
      'ORDER BY id')
    Left = 254
    Top = 112
    ParamData = <
      item
        Name = 'ORGANISASI_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 0
      end>
  end
  object dsLokasi: TDataSource
    DataSet = QLokasi
    Left = 254
    Top = 152
  end
  object QGet: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 304
    Top = 8
  end
  object cmdIn: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 176
    Top = 224
  end
end
