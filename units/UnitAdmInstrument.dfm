object UniAdmInstrument: TUniAdmInstrument
  Left = 0
  Top = 0
  Width = 1160
  Height = 680
  OnCreate = UniFrameCreate
  OnDestroy = UniFrameDestroy
  OnReady = UniFrameReady
  Font.Height = -13
  Font.Name = 'Roboto'
  TabOrder = 0
  ParentFont = False
  object pnlTop: TUniContainerPanel
    Left = 0
    Top = 0
    Width = 1160
    Height = 46
    Hint = ''
    ParentColor = False
    Color = 15397618
    Align = alTop
    TabOrder = 0
    object btnSyncRecap: TUniButton
      Left = 10
      Top = 9
      Width = 155
      Height = 28
      Hint = ''
      Caption = 'Sync dari Recap'
      TabOrder = 0
      OnClick = btnSyncRecapClick
    end
    object btnRefresh: TUniButton
      Left = 173
      Top = 9
      Width = 90
      Height = 28
      Hint = ''
      Caption = 'Refresh'
      TabOrder = 1
      OnClick = btnRefreshClick
    end
  end
  object pnlLeft: TUniContainerPanel
    Left = 0
    Top = 46
    Width = 480
    Height = 634
    Hint = ''
    ParentColor = False
    Align = alLeft
    TabOrder = 1
    object pnlLeftFilter: TUniContainerPanel
      Left = 0
      Top = 0
      Width = 480
      Height = 74
      Hint = ''
      ParentColor = False
      Align = alTop
      TabOrder = 0
      object lblCariInst: TUniLabel
        Left = 10
        Top = 12
        Width = 78
        Height = 15
        Hint = ''
        Caption = 'Cari Alat:'
        TabOrder = 0
      end
      object edCariInst: TUniEdit
        Left = 96
        Top = 8
        Width = 286
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 1
        OnKeyPress = edCariInstKeyPress
      end
      object btnCariInst: TUniButton
        Left = 390
        Top = 7
        Width = 80
        Height = 26
        Hint = ''
        Caption = 'Cari'
        TabOrder = 2
        OnClick = btnCariInstClick
      end
      object lblFilterGroup: TUniLabel
        Left = 10
        Top = 43
        Width = 78
        Height = 15
        Hint = ''
        Caption = 'Filter Group:'
        TabOrder = 3
      end
      object cbFilterGroup: TUniComboBox
        Left = 96
        Top = 39
        Width = 286
        Height = 24
        Hint = ''
        Style = csDropDownList
        Text = ''
        TabOrder = 4
        OnChange = cbFilterGroupChange
      end
    end
    object pnlInstEditor: TUniContainerPanel
      Left = 0
      Top = 506
      Width = 480
      Height = 128
      Hint = ''
      ParentColor = False
      Color = 15922682
      Align = alBottom
      TabOrder = 1
      object lblInstId: TUniLabel
        Left = 10
        Top = 12
        Width = 80
        Height = 15
        Hint = ''
        Caption = 'Instrument ID:'
        TabOrder = 0
      end
      object edInstId: TUniEdit
        Left = 96
        Top = 8
        Width = 115
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 1
      end
      object lblInstName: TUniLabel
        Left = 220
        Top = 12
        Width = 60
        Height = 15
        Hint = ''
        Caption = 'Nama Alat:'
        TabOrder = 2
      end
      object edInstName: TUniEdit
        Left = 286
        Top = 8
        Width = 184
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 3
      end
      object lblInstGroup: TUniLabel
        Left = 10
        Top = 46
        Width = 78
        Height = 15
        Hint = ''
        Caption = 'Group/Vendor:'
        TabOrder = 4
      end
      object cbInstGroup: TUniComboBox
        Left = 96
        Top = 42
        Width = 286
        Height = 24
        Hint = ''
        Style = csDropDownList
        Text = ''
        TabOrder = 5
      end
      object cbInstActive: TUniCheckBox
        Left = 394
        Top = 45
        Width = 72
        Height = 17
        Hint = ''
        Checked = True
        Caption = 'Aktif'
        TabOrder = 6
      end
      object btnInstNew: TUniButton
        Left = 96
        Top = 84
        Width = 85
        Height = 28
        Hint = ''
        Caption = 'Baru'
        TabOrder = 7
        OnClick = btnInstNewClick
      end
      object btnInstSave: TUniButton
        Left = 189
        Top = 84
        Width = 130
        Height = 28
        Hint = ''
        Caption = 'Simpan Instrument'
        TabOrder = 8
        OnClick = btnInstSaveClick
      end
      object btnInstDelete: TUniButton
        Left = 327
        Top = 84
        Width = 110
        Height = 28
        Hint = ''
        Caption = 'Hapus'
        TabOrder = 9
        OnClick = btnInstDeleteClick
      end
    end
    object grdInst: TUniDBGrid
      Left = 0
      Top = 74
      Width = 480
      Height = 432
      Hint = ''
      DataSource = dsInst
      Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
      ReadOnly = True
      WebOptions.Paged = False
      WebOptions.FetchAll = True
      LoadMask.Message = 'Loading data...'
      EnableColumnHide = False
      Align = alClient
      TabOrder = 2
      Columns = <
        item
          FieldName = 'instrument_id'
          Title.Caption = 'Instrument ID'
          Width = 95
        end
        item
          FieldName = 'instrument_name'
          Title.Caption = 'Nama Instrumen'
          Width = 165
        end
        item
          FieldName = 'group_label'
          Title.Caption = 'Group / Vendor'
          Width = 125
        end
        item
          FieldName = 'test_cnt'
          Title.Caption = 'Test'
          Width = 42
        end
        item
          FieldName = 'is_active'
          Title.Caption = 'Aktif'
          Width = 42
        end>
    end
  end
  object splMain: TUniSplitter
    Left = 480
    Top = 46
    Width = 6
    Height = 634
    Cursor = crHSplit
    Hint = ''
    Align = alLeft
    ParentColor = False
    Color = 15787740
  end
  object pnlRight: TUniContainerPanel
    Left = 486
    Top = 46
    Width = 674
    Height = 634
    Hint = ''
    ParentColor = False
    Align = alClient
    TabOrder = 2
    object pnlRightHeader: TUniContainerPanel
      Left = 0
      Top = 0
      Width = 674
      Height = 36
      Hint = ''
      ParentColor = False
      Color = 15527135
      Align = alTop
      TabOrder = 0
      object lblSelectedInst: TUniLabel
        Left = 12
        Top = 10
        Width = 350
        Height = 16
        Hint = ''
        Caption = 'Pilih Instrumen di panel kiri'
        ParentFont = False
        Font.Color = 3351578
        Font.Height = -13
        Font.Name = 'Roboto'
        Font.Style = [fsBold]
        TabOrder = 0
      end
    end
    object pnlAddTest: TUniContainerPanel
      Left = 0
      Top = 36
      Width = 674
      Height = 64
      Hint = ''
      ParentColor = False
      Align = alTop
      TabOrder = 1
      object lblMapRTests: TUniLabel
        Left = 12
        Top = 12
        Width = 130
        Height = 15
        Hint = ''
        Caption = 'Kode Infinity (r_tests):'
        TabOrder = 0
      end
      object edMapRTests: TUniEdit
        Left = 148
        Top = 8
        Width = 120
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 1
        OnKeyPress = edMapInputKeyPress
      end
      object lblMapTestName: TUniLabel
        Left = 276
        Top = 12
        Width = 115
        Height = 15
        Hint = ''
        Caption = 'Nama Test (opsional):'
        TabOrder = 2
      end
      object edMapTestName: TUniEdit
        Left = 398
        Top = 8
        Width = 165
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 3
        OnKeyPress = edMapInputKeyPress
      end
      object btnAddTest: TUniButton
        Left = 571
        Top = 7
        Width = 90
        Height = 26
        Hint = ''
        Caption = '+ Tambah'
        TabOrder = 4
        OnClick = btnAddTestClick
      end
      object lblAddHint: TUniLabel
        Left = 12
        Top = 40
        Width = 620
        Height = 15
        Hint = ''
        Caption = 'Tambahkan kode test Infinity (r_tests) yang dijalankan pada instrumen ini, atau double-click dari daftar di bawah.'
        ParentFont = False
        Font.Color = 8092237
        Font.Height = -12
        Font.Name = 'Roboto'
        TabOrder = 5
      end
    end
    object pnlMapped: TUniContainerPanel
      Left = 0
      Top = 100
      Width = 674
      Height = 313
      Hint = ''
      ParentColor = False
      Align = alClient
      TabOrder = 2
      object pnlMappedHdr: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 674
        Height = 26
        Hint = ''
        ParentColor = False
        Align = alTop
        TabOrder = 0
        object lblMappedTitle: TUniLabel
          Left = 12
          Top = 5
          Width = 340
          Height = 15
          Hint = ''
          Caption = 'Daftar Test Infinity (r_tests) pada Instrumen Ini:'
          ParentFont = False
          Font.Height = -13
          Font.Name = 'Roboto'
          Font.Style = [fsBold]
          TabOrder = 0
        end
      end
      object pnlMapActions: TUniContainerPanel
        Left = 0
        Top = 271
        Width = 674
        Height = 42
        Hint = ''
        ParentColor = False
        Align = alBottom
        TabOrder = 1
        object btnDeleteTest: TUniButton
          Left = 12
          Top = 7
          Width = 145
          Height = 28
          Hint = ''
          Caption = 'Hapus Test dari Alat'
          TabOrder = 0
          OnClick = btnDeleteTestClick
        end
      end
      object grdInstTests: TUniDBGrid
        Left = 0
        Top = 26
        Width = 674
        Height = 245
        Hint = ''
        DataSource = dsInstTests
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = False
        WebOptions.FetchAll = True
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 2
        Columns = <
          item
            FieldName = 'r_tests'
            Title.Caption = 'Kode Infinity (r_tests)'
            Width = 140
          end
          item
            FieldName = 'test_name'
            Title.Caption = 'Nama Test Infinity'
            Width = 370
          end
          item
            FieldName = 'source'
            Title.Caption = 'Sumber'
            Width = 110
          end>
      end
    end
    object splRight: TUniSplitter
      Left = 0
      Top = 413
      Width = 674
      Height = 6
      Cursor = crVSplit
      Hint = ''
      Align = alBottom
      ParentColor = False
      Color = 15787740
    end
    object pnlPicker: TUniContainerPanel
      Left = 0
      Top = 419
      Width = 674
      Height = 215
      Hint = ''
      ParentColor = False
      Align = alBottom
      TabOrder = 3
      object pnlPickerTop: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 674
        Height = 36
        Hint = ''
        ParentColor = False
        Color = 15397618
        Align = alTop
        TabOrder = 0
        object lblPickerTitle: TUniLabel
          Left = 12
          Top = 10
          Width = 210
          Height = 15
          Hint = ''
          Caption = 'Master Test Infinity (Belum Di-map):'
          ParentFont = False
          Font.Height = -13
          Font.Name = 'Roboto'
          Font.Style = [fsBold]
          TabOrder = 0
        end
        object edCariPicker: TUniEdit
          Left = 228
          Top = 6
          Width = 195
          Height = 24
          Hint = ''
          Text = ''
          TabOrder = 1
          OnKeyPress = edCariPickerKeyPress
        end
        object btnCariPicker: TUniButton
          Left = 429
          Top = 5
          Width = 65
          Height = 26
          Hint = ''
          Caption = 'Cari'
          TabOrder = 2
          OnClick = btnCariPickerClick
        end
        object btnAddPicked: TUniButton
          Left = 502
          Top = 5
          Width = 160
          Height = 26
          Hint = ''
          Caption = '+ Tambahkan ke Alat'
          TabOrder = 3
          OnClick = btnAddPickedClick
        end
      end
      object grdTestPicker: TUniDBGrid
        Left = 0
        Top = 36
        Width = 674
        Height = 179
        Hint = ''
        DataSource = dsTestPicker
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = False
        WebOptions.FetchAll = True
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 1
        OnDblClick = grdTestPickerDblClick
        Columns = <
          item
            FieldName = 'r_tests'
            Title.Caption = 'Kode Infinity (r_tests)'
            Width = 165
          end
          item
            FieldName = 'test_name'
            Title.Caption = 'Nama Test Infinity'
            Width = 465
          end>
      end
    end
  end
  object QMeta: TFDQuery
    Left = 24
    Top = 180
  end
  object QInst: TFDQuery
    Left = 24
    Top = 236
  end
  object dsInst: TDataSource
    DataSet = QInst
    Left = 88
    Top = 236
  end
  object QInstTests: TFDQuery
    Left = 24
    Top = 292
  end
  object dsInstTests: TDataSource
    DataSet = QInstTests
    Left = 88
    Top = 292
  end
  object QTestPicker: TFDQuery
    Left = 24
    Top = 348
  end
  object dsTestPicker: TDataSource
    DataSet = QTestPicker
    Left = 88
    Top = 348
  end
  object QExec: TFDQuery
    Left = 24
    Top = 404
  end
end
