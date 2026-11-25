object frmSetting: TfrmSetting
  Left = 0
  Top = 0
  ClientHeight = 537
  ClientWidth = 654
  Caption = 'Pengaturan'
  BorderStyle = bsDialog
  OldCreateOrder = False
  MonitoredKeys.Keys = <>
  Font.Height = -13
  Font.Name = 'Roboto'
  OnBeforeShow = UniFormBeforeShow
  OnAfterShow = UniFormAfterShow
  PixelsPerInch = 96
  TextHeight = 15
  object UniPageControl1: TUniPageControl
    Left = 0
    Top = 0
    Width = 654
    Height = 537
    Hint = ''
    ActivePage = UniTabSheet1
    Align = alClient
    TabOrder = 0
    object UniTabSheet1: TUniTabSheet
      Hint = ''
      Caption = 'Akun'
      object UniContainerPanel1: TUniContainerPanel
        Left = 0
        Top = 472
        Width = 646
        Height = 35
        Hint = ''
        ParentColor = False
        Align = alBottom
        TabOrder = 0
        object btnTambah: TUniSpeedButton
          Left = 3
          Top = 6
          Width = 94
          Height = 26
          Hint = ''
          Caption = 'Tambah'
          ParentColor = False
          Color = clWindow
          TabOrder = 1
          OnClick = btnTambahClick
          Images = UniMainModule.NativeIcons
          ImageIndex = 1
        end
        object btnEdit: TUniSpeedButton
          Left = 103
          Top = 6
          Width = 94
          Height = 26
          Hint = ''
          Caption = 'Edit'
          ParentColor = False
          Color = clWindow
          TabOrder = 2
          OnClick = btnEditClick
          Images = UniMainModule.NativeIcons
          ImageIndex = 2
        end
        object UniSpeedButton1: TUniSpeedButton
          Left = 203
          Top = 6
          Width = 94
          Height = 26
          Hint = ''
          Caption = 'Hapus'
          ParentColor = False
          Color = clWindow
          TabOrder = 3
          OnClick = UniSpeedButton1Click
          Images = UniMainModule.NativeIcons
          ImageIndex = 3
        end
      end
      object UniDBGrid1: TUniDBGrid
        Left = 0
        Top = 0
        Width = 646
        Height = 472
        Hint = ''
        DataSource = DSUser
        Options = [dgTitles, dgIndicator, dgColumnResize, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
        WebOptions.Paged = False
        LoadMask.Message = 'Loading data...'
        Align = alClient
        TabOrder = 1
        Columns = <
          item
            FieldName = 'user_name'
            Title.Caption = 'Akun'
            Width = 84
            Font.Name = 'Roboto'
          end
          item
            FieldName = 'nama'
            Title.Caption = 'Nama'
            Width = 180
            Font.Name = 'Roboto'
          end
          item
            FieldName = 'profile'
            Title.Caption = 'Profil'
            Width = 129
            Font.Name = 'Roboto'
            ReadOnly = True
          end
          item
            FieldName = 'email'
            Title.Caption = 'Email'
            Width = 217
            Font.Name = 'Roboto'
          end>
      end
    end
    object UniTabSheet2: TUniTabSheet
      Hint = ''
      Caption = 'Email'
      object UniGroupBox1: TUniGroupBox
        Left = 3
        Top = 3
        Width = 640
        Height = 154
        Hint = ''
        Caption = 'SMTP config'
        TabOrder = 0
        object UniLabel1: TUniLabel
          Left = 16
          Top = 24
          Width = 65
          Height = 15
          Hint = ''
          Caption = 'Mail server'
          TabOrder = 6
        end
        object edMailServer: TUniEdit
          Left = 84
          Top = 19
          Width = 237
          Hint = ''
          Text = ''
          TabOrder = 1
        end
        object UniLabel2: TUniLabel
          Left = 16
          Top = 52
          Width = 34
          Height = 15
          Hint = ''
          Caption = 'Name'
          TabOrder = 7
        end
        object UniLabel3: TUniLabel
          Left = 327
          Top = 24
          Width = 24
          Height = 15
          Hint = ''
          Caption = 'Port'
          TabOrder = 8
        end
        object edPort: TUniNumberEdit
          Left = 356
          Top = 19
          Width = 69
          Hint = ''
          Alignment = taCenter
          TabOrder = 2
          DecimalSeparator = '.'
        end
        object edName: TUniEdit
          Left = 84
          Top = 47
          Width = 133
          Hint = ''
          Text = ''
          TabOrder = 3
        end
        object UniSpeedButton2: TUniSpeedButton
          Left = 531
          Top = 113
          Width = 94
          Height = 26
          Hint = ''
          Caption = 'Simpan'
          ParentColor = False
          Color = clWindow
          TabOrder = 9
          OnClick = UniSpeedButton2Click
          Images = UniMainModule.NativeIcons
          ImageIndex = 0
        end
        object edPassword: TUniEdit
          Left = 84
          Top = 106
          Width = 133
          Hint = ''
          PasswordChar = '*'
          Text = ''
          TabOrder = 5
        end
        object edUsername: TUniEdit
          Left = 84
          Top = 75
          Width = 133
          Hint = ''
          Text = ''
          TabOrder = 4
        end
        object UniLabel4: TUniLabel
          Left = 16
          Top = 78
          Width = 60
          Height = 15
          Hint = ''
          Caption = 'Username'
          TabOrder = 10
        end
        object UniLabel5: TUniLabel
          Left = 16
          Top = 109
          Width = 58
          Height = 15
          Hint = ''
          Caption = 'Password'
          TabOrder = 11
        end
      end
      object UniGroupBox2: TUniGroupBox
        Left = 3
        Top = 160
        Width = 640
        Height = 344
        Hint = ''
        Caption = 'Message template'
        TabOrder = 1
        object UniLabel6: TUniLabel
          Left = 16
          Top = 21
          Width = 43
          Height = 15
          Hint = ''
          Caption = 'Subject'
          TabOrder = 1
        end
        object edSubject: TUniEdit
          Left = 84
          Top = 17
          Width = 541
          Hint = ''
          Text = ''
          TabOrder = 4
        end
        object mmBody: TUniHTMLMemo
          Left = 84
          Top = 45
          Width = 541
          Height = 252
          Hint = ''
          Color = clWindow
          TabOrder = 5
        end
        object UniSpeedButton3: TUniSpeedButton
          Left = 531
          Top = 303
          Width = 94
          Height = 26
          Hint = ''
          Caption = 'Simpan'
          ParentColor = False
          Color = clWindow
          TabOrder = 2
          OnClick = UniSpeedButton3Click
          Images = UniMainModule.NativeIcons
          ImageIndex = 0
        end
        object UniLabel7: TUniLabel
          Left = 16
          Top = 45
          Width = 29
          Height = 15
          Hint = ''
          Caption = 'Body'
          TabOrder = 3
        end
      end
    end
  end
  object QUser: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'select aguser.id,aguser.user_name, aguser.nama,user_profile.nama' +
        ' profile,jenis_kelamin.nama jenis_kelamin,aguser.email'
      'from'
      'aguser'
      
        'left join jenis_kelamin on aguser.jenis_kelamin_id = jenis_kelam' +
        'in.id'
      
        'left join user_profile on aguser.user_profile_id = user_profile.' +
        'id'
      'WHERE'
      'flg_aktif = '#39'Y'#39
      'and aguser.organisasi_id = :organisasi_id'
      'order by aguser.user_name')
    Left = 124
    Top = 474
    ParamData = <
      item
        Name = 'ORGANISASI_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 0
      end>
  end
  object DSUser: TDataSource
    DataSet = QUser
    Left = 84
    Top = 466
  end
  object cmdExec: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 44
    Top = 466
  end
  object QParams: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'select * from parameters where name = :name and organisasi_id = ' +
        ':organisasi_id ')
    Left = 279
    Top = 485
    ParamData = <
      item
        Name = 'NAME'
        DataType = ftString
        ParamType = ptInput
        Value = ''
      end
      item
        Name = 'ORGANISASI_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 0
      end>
  end
  object cmdUpdate: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 191
    Top = 485
  end
end
