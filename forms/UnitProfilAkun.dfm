object frmProfilAkun: TfrmProfilAkun
  Left = 0
  Top = 0
  ClientHeight = 511
  ClientWidth = 837
  Caption = 'Profil Akun'
  BorderStyle = bsDialog
  OldCreateOrder = False
  MonitoredKeys.Keys = <>
  Font.Height = -13
  Font.Name = 'Roboto'
  OnBeforeShow = UniFormBeforeShow
  PixelsPerInch = 96
  TextHeight = 15
  object UniContainerPanel1: TUniContainerPanel
    Left = 0
    Top = 0
    Width = 200
    Height = 511
    Hint = ''
    ParentColor = False
    Align = alLeft
    TabOrder = 0
    object UniContainerPanel6: TUniContainerPanel
      Left = 0
      Top = 480
      Width = 200
      Height = 31
      Hint = ''
      ParentColor = False
      Align = alBottom
      TabOrder = 1
      object UniSpeedButton1: TUniSpeedButton
        Left = 3
        Top = 2
        Width = 80
        Height = 26
        Hint = ''
        Caption = 'Tambah'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        ParentColor = False
        Color = clWindow
        TabOrder = 1
        OnClick = UniSpeedButton1Click
        Images = UniMainModule.NativeIcons
        ImageIndex = 1
      end
    end
    object UniDBGrid1: TUniDBGrid
      Left = 0
      Top = 0
      Width = 200
      Height = 480
      Hint = ''
      DataSource = DSUserProfile
      Options = [dgEditing, dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
      WebOptions.Paged = False
      WebOptions.FetchAll = True
      LoadMask.Message = 'Loading data...'
      Align = alClient
      TabOrder = 2
      Columns = <
        item
          FieldName = 'nama'
          Title.Caption = 'Nama Profil'
          Title.Font.Name = 'Roboto'
          Width = 152
          Font.Name = 'Roboto'
        end>
    end
  end
  object UniContainerPanel2: TUniContainerPanel
    Left = 200
    Top = 0
    Width = 200
    Height = 511
    Hint = ''
    ParentColor = False
    Align = alLeft
    TabOrder = 1
    object UniContainerPanel5: TUniContainerPanel
      Left = 0
      Top = 480
      Width = 200
      Height = 31
      Hint = ''
      ParentColor = False
      Align = alBottom
      TabOrder = 1
      object UniSpeedButton2: TUniSpeedButton
        Left = 6
        Top = 3
        Width = 80
        Height = 26
        Hint = ''
        Caption = 'Tambah'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        ParentColor = False
        Color = clWindow
        TabOrder = 1
        OnClick = UniSpeedButton2Click
        Images = UniMainModule.NativeIcons
        ImageIndex = 1
      end
      object UniSpeedButton4: TUniSpeedButton
        Left = 114
        Top = 3
        Width = 80
        Height = 26
        Hint = ''
        Caption = 'Hapus'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        ParentColor = False
        Color = clWindow
        TabOrder = 2
        OnClick = UniSpeedButton4Click
        Images = UniMainModule.NativeIcons
        ImageIndex = 3
      end
    end
    object UniDBGrid2: TUniDBGrid
      Left = 0
      Top = 0
      Width = 200
      Height = 480
      Hint = ''
      DataSource = dsRight
      WebOptions.Paged = False
      LoadMask.Message = 'Loading data...'
      Align = alClient
      TabOrder = 2
      Columns = <
        item
          FieldName = 'value'
          Title.Caption = 'Right'
          Title.Font.Name = 'Roboto'
          Width = 160
          Font.Name = 'Roboto'
        end>
    end
  end
  object UniContainerPanel3: TUniContainerPanel
    Left = 400
    Top = 0
    Width = 200
    Height = 511
    Hint = ''
    ParentColor = False
    Align = alLeft
    TabOrder = 2
    object UniContainerPanel7: TUniContainerPanel
      Left = 0
      Top = 480
      Width = 200
      Height = 31
      Hint = ''
      ParentColor = False
      Align = alBottom
      TabOrder = 1
      object UniSpeedButton3: TUniSpeedButton
        Left = 6
        Top = 2
        Width = 80
        Height = 26
        Hint = ''
        Caption = 'Tambah'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        ParentColor = False
        Color = clWindow
        TabOrder = 1
        OnClick = UniSpeedButton3Click
        Images = UniMainModule.NativeIcons
        ImageIndex = 1
      end
      object UniSpeedButton5: TUniSpeedButton
        Left = 114
        Top = 2
        Width = 80
        Height = 26
        Hint = ''
        Caption = 'Hapus'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        ParentColor = False
        Color = clWindow
        TabOrder = 2
        OnClick = UniSpeedButton5Click
        Images = UniMainModule.NativeIcons
        ImageIndex = 3
      end
    end
    object UniDBGrid3: TUniDBGrid
      Left = 0
      Top = 0
      Width = 200
      Height = 480
      Hint = ''
      DataSource = dsMenu
      Options = [dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
      WebOptions.Paged = False
      LoadMask.Message = 'Loading data...'
      Align = alClient
      TabOrder = 2
      Columns = <
        item
          FieldName = 'description'
          Title.Caption = 'Menu'
          Title.Font.Name = 'Roboto'
          Width = 180
          Font.Name = 'Roboto'
        end>
    end
  end
  object UniContainerPanel4: TUniContainerPanel
    Left = 600
    Top = 0
    Width = 237
    Height = 511
    Hint = ''
    ParentColor = False
    Align = alClient
    TabOrder = 3
    object UniContainerPanel8: TUniContainerPanel
      Left = 0
      Top = 480
      Width = 237
      Height = 31
      Hint = ''
      ParentColor = False
      Align = alBottom
      TabOrder = 1
      object UniSpeedButton6: TUniSpeedButton
        Left = 6
        Top = 3
        Width = 80
        Height = 26
        Hint = ''
        Caption = 'Tambah'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        ParentColor = False
        Color = clWindow
        TabOrder = 1
        OnClick = UniSpeedButton6Click
        Images = UniMainModule.NativeIcons
        ImageIndex = 1
      end
      object UniSpeedButton7: TUniSpeedButton
        Left = 154
        Top = 2
        Width = 80
        Height = 26
        Hint = ''
        Caption = 'Hapus'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        ParentColor = False
        Color = clWindow
        TabOrder = 2
        OnClick = UniSpeedButton7Click
        Images = UniMainModule.NativeIcons
        ImageIndex = 3
      end
    end
    object UniDBGrid4: TUniDBGrid
      Left = 0
      Top = 0
      Width = 237
      Height = 480
      Hint = ''
      DataSource = dsAsal
      Options = [dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
      WebOptions.Paged = False
      LoadMask.Message = 'Loading data...'
      Align = alClient
      TabOrder = 2
      Columns = <
        item
          FieldName = 'asal_pasien'
          Title.Caption = 'Asal'
          Title.Font.Name = 'Roboto'
          Width = 190
          Font.Name = 'Roboto'
          ReadOnly = True
        end>
    end
  end
  object TblUserProfile: TFDTable
    IndexFieldNames = 'id'
    Connection = UniMainModule.FDConnection1
    UpdateOptions.UpdateTableName = 'openlab.user_profile'
    TableName = 'openlab.user_profile'
    Left = 137
    Top = 320
  end
  object DSUserProfile: TDataSource
    DataSet = QProfil
    Left = 137
    Top = 368
  end
  object QRights: TFDQuery
    IndexFieldNames = 'user_profile_id'
    MasterSource = DSUserProfile
    MasterFields = 'id'
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select * from user_profile_rights')
    Left = 232
    Top = 328
  end
  object dsRight: TDataSource
    DataSet = QRights
    Left = 232
    Top = 376
  end
  object cmd: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 272
    Top = 400
  end
  object QMenus: TFDQuery
    IndexFieldNames = 'user_profile_id'
    MasterSource = DSUserProfile
    MasterFields = 'id'
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'select user_profile_menus.id, user_profile_menus.user_profile_id' +
        ' ,menu_child.description'
      'from'
      'user_profile_menus'
      
        'left join menu_child on user_profile_menus.menu_child_id = menu_' +
        'child.id')
    Left = 440
    Top = 312
  end
  object dsMenu: TDataSource
    DataSet = QMenus
    Left = 440
    Top = 368
  end
  object QAsal: TFDQuery
    IndexFieldNames = 'user_profile_id'
    MasterSource = DSUserProfile
    MasterFields = 'id'
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'select user_profile_asal.id,user_profile_asal.user_profile_id, a' +
        'sal_pasien.nama asal_pasien'
      'from'
      'user_profile_asal'
      
        'left join asal_pasien on user_profile_asal.asal_pasien_id = asal' +
        '_pasien.id'
      'order by asal_pasien.nama')
    Left = 640
    Top = 320
  end
  object dsAsal: TDataSource
    DataSet = QAsal
    Left = 640
    Top = 368
  end
  object QProfil: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select * from'
      'user_profile'
      'where'
      'organisasi_id = :organisasi_id'
      'order by nama')
    Left = 120
    Top = 264
    ParamData = <
      item
        Name = 'ORGANISASI_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 0
      end>
  end
end
