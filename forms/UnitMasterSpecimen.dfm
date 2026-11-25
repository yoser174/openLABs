object frmMasterSpecimen: TfrmMasterSpecimen
  Left = 0
  Top = 0
  ClientHeight = 587
  ClientWidth = 623
  Caption = 'Master Specimen'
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
    Width = 305
    Height = 587
    Hint = ''
    ParentColor = False
    Align = alLeft
    TabOrder = 0
    object UniDBGrid1: TUniDBGrid
      Left = 0
      Top = 41
      Width = 305
      Height = 502
      Cursor = crHandPoint
      Hint = ''
      DataSource = DSSpecimen
      Options = [dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
      WebOptions.Paged = False
      WebOptions.FetchAll = True
      LoadMask.Message = 'Loading data...'
      Align = alClient
      Font.Height = -13
      Font.Name = 'Roboto'
      ParentFont = False
      TabOrder = 1
      OnCellClick = UniDBGrid1CellClick
      Columns = <
        item
          FieldName = 'kode'
          Title.Caption = 'kode'
          Width = 56
          Font.Name = 'Roboto'
        end
        item
          FieldName = 'nama'
          Title.Caption = 'nama'
          Width = 184
          Font.Name = 'Roboto'
        end>
    end
    object UniContainerPanel3: TUniContainerPanel
      Left = 0
      Top = 0
      Width = 305
      Height = 41
      Hint = ''
      ParentColor = False
      Align = alTop
      TabOrder = 2
    end
    object edCariNama: TUniEdit
      Left = 4
      Top = 8
      Width = 253
      Hint = ''
      Text = ''
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      TabOrder = 3
    end
    object UniContainerPanel7: TUniContainerPanel
      Left = 0
      Top = 543
      Width = 305
      Height = 44
      Hint = ''
      ParentColor = False
      Align = alBottom
      TabOrder = 4
      object btnHapus: TUniSpeedButton
        Left = 96
        Top = 6
        Width = 89
        Height = 26
        Hint = ''
        Caption = 'Hapus'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        ParentColor = False
        Color = clWindow
        TabOrder = 1
        OnClick = btnHapusClick
        Images = UniMainModule.NativeIcons
        ImageIndex = 3
      end
      object UniSpeedButton1: TUniSpeedButton
        Left = 191
        Top = 6
        Width = 91
        Height = 26
        Hint = ''
        Caption = 'Tambah'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        ParentColor = False
        Color = clWindow
        TabOrder = 2
        OnClick = UniSpeedButton1Click
        Images = UniMainModule.NativeIcons
        ImageIndex = 1
      end
    end
  end
  object UniContainerPanel2: TUniContainerPanel
    Left = 305
    Top = 0
    Width = 318
    Height = 587
    Hint = ''
    ParentColor = False
    Align = alClient
    TabOrder = 1
    object UniLabel1: TUniLabel
      Left = 16
      Top = 24
      Width = 29
      Height = 15
      Hint = ''
      Caption = 'Kode'
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      TabOrder = 3
    end
    object edNama: TUniEdit
      Left = 84
      Top = 50
      Width = 213
      Hint = ''
      Text = ''
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      TabOrder = 2
    end
    object UniLabel3: TUniLabel
      Left = 16
      Top = 52
      Width = 34
      Height = 15
      Hint = ''
      Caption = 'Nama'
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      TabOrder = 4
    end
    object btnSave: TUniSpeedButton
      Left = 200
      Top = 88
      Width = 97
      Height = 26
      Hint = ''
      Caption = 'Simpan'
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      ParentColor = False
      Color = clWindow
      TabOrder = 5
      OnClick = btnSaveClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 0
    end
    object edKode: TUniEdit
      Left = 84
      Top = 24
      Width = 121
      Hint = ''
      Text = ''
      TabOrder = 1
    end
  end
  object cmdExec: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 136
    Top = 352
  end
  object QCek: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select * from test where kode  = :kode')
    Left = 80
    Top = 352
    ParamData = <
      item
        Name = 'KODE'
        DataType = ftString
        ParamType = ptInput
        Value = '1'
      end>
  end
  object QSpecimen: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select *'
      'from'
      'specimen'
      'where'
      'nama like :nama'
      'and organisasi_id = :organisasi_id'
      'order by nama')
    Left = 89
    Top = 264
    ParamData = <
      item
        Name = 'NAMA'
        DataType = ftString
        ParamType = ptInput
        Value = '%'
      end
      item
        Name = 'ORGANISASI_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 0
      end>
  end
  object DSSpecimen: TDataSource
    DataSet = QSpecimen
    Left = 137
    Top = 264
  end
end
