object frmGantiPassword: TfrmGantiPassword
  Left = 0
  Top = 0
  ClientHeight = 212
  ClientWidth = 384
  Caption = 'Ganti password'
  BorderStyle = bsDialog
  Color = 15325635
  OldCreateOrder = False
  Position = poScreenCenter
  MonitoredKeys.Keys = <>
  Font.Height = -11
  Font.Name = 'Tahoma'
  OnAfterShow = UniFormAfterShow
  PixelsPerInch = 96
  TextHeight = 13
  object pnlCaption: TUniPanel
    Left = 0
    Top = 0
    Width = 384
    Height = 38
    Hint = ''
    Align = alTop
    BorderStyle = ubsNone
    Caption = ''
    Color = 15325635
    TabOrder = 0
    object lblCaption: TUniLabel
      Left = 16
      Top = 12
      Width = 240
      Height = 13
      Hint = ''
      Caption = 'Ubah password pengguna aktif.'
      ParentFont = False
      Font.Color = 2890502
      Font.Height = -11
      Font.Name = 'Tahoma'
      Font.Style = [fsBold]
    end
  end
  object pnlFields: TUniPanel
    Left = 0
    Top = 38
    Width = 384
    Height = 126
    Hint = ''
    Align = alTop
    BorderStyle = ubsNone
    Caption = ''
    Color = 15325635
    TabOrder = 1
    object UniLabel1: TUniLabel
      Left = 24
      Top = 8
      Width = 120
      Height = 13
      Hint = ''
      Caption = 'User:'
      ParentFont = False
      Font.Color = 2890502
      Font.Height = -11
      Font.Name = 'Tahoma'
    end
    object edUser: TUniEdit
      Left = 160
      Top = 5
      Width = 200
      Height = 22
      Hint = ''
      Text = ''
      TabOrder = 3
      TabStop = False
      Color = 16512238
      ReadOnly = True
    end
    object UniLabel3: TUniLabel
      Left = 24
      Top = 38
      Width = 120
      Height = 13
      Hint = ''
      Caption = 'Password lama:'
      ParentFont = False
      Font.Color = 2890502
      Font.Height = -11
      Font.Name = 'Tahoma'
    end
    object edPassLama: TUniEdit
      Left = 160
      Top = 35
      Width = 200
      Height = 22
      Hint = ''
      PasswordChar = #9679
      Text = ''
      TabOrder = 0
    end
    object UniLabel4: TUniLabel
      Left = 24
      Top = 68
      Width = 120
      Height = 13
      Hint = ''
      Caption = 'Password baru:'
      ParentFont = False
      Font.Color = 2890502
      Font.Height = -11
      Font.Name = 'Tahoma'
    end
    object edPassBaru: TUniEdit
      Left = 160
      Top = 65
      Width = 200
      Height = 22
      Hint = ''
      PasswordChar = #9679
      Text = ''
      TabOrder = 1
    end
    object UniLabel5: TUniLabel
      Left = 24
      Top = 98
      Width = 120
      Height = 13
      Hint = ''
      Caption = 'Konfirmasi password:'
      ParentFont = False
      Font.Color = 2890502
      Font.Height = -11
      Font.Name = 'Tahoma'
    end
    object edPassKonfirm: TUniEdit
      Left = 160
      Top = 95
      Width = 200
      Height = 22
      Hint = ''
      PasswordChar = #9679
      Text = ''
      TabOrder = 2
    end
  end
  object UniButton1: TUniButton
    Left = 190
    Top = 174
    Width = 86
    Height = 27
    Hint = ''
    Caption = 'Simpan'
    IconCls = 'x-fas fa-save'
    Default = True
    TabOrder = 2
    OnClick = UniButton1Click
  end
  object UniButton2: TUniButton
    Left = 284
    Top = 174
    Width = 82
    Height = 27
    Hint = ''
    Caption = 'Batal'
    IconCls = 'x-fas fa-times'
    Cancel = True
    ModalResult = 2
    TabOrder = 3
    OnClick = UniButton2Click
  end
  object updQuery: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'update aguser set password = ''*'' || upper(encode(digest(digest(cast(:pass_baru as text),''sha1''),''sha1''),''hex'')) where password = ''*'' || upper(encode(digest(digest(cast(:pass_lama as text),''sha1''),''sha1''),''hex'')) and id = :user_id')
    Left = 16
    Top = 168
    ParamData = <
      item
        Name = 'PASS_BARU'
        ParamType = ptInput
        Value = Null
      end
      item
        Name = 'PASS_LAMA'
        ParamType = ptInput
      end
      item
        Name = 'USER_ID'
        ParamType = ptInput
      end>
  end
end
