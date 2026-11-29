object UniMapTindakanInfinity: TUniMapTindakanInfinity
  Left = 0
  Top = 0
  Width = 1160
  Height = 680
  OnCreate = UniFrameCreate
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
    object btnSyncMaster: TUniButton
      Left = 10
      Top = 9
      Width = 165
      Height = 28
      Hint = ''
      Caption = 'Sync Test Infinity'
      TabOrder = 0
      OnClick = btnSyncMasterClick
    end
    object btnAutoSuggest: TUniButton
      Left = 183
      Top = 9
      Width = 125
      Height = 28
      Hint = ''
      Caption = 'Auto-Suggest'
      TabOrder = 1
      OnClick = btnAutoSuggestClick
    end
    object btnRefresh: TUniButton
      Left = 316
      Top = 9
      Width = 90
      Height = 28
      Hint = ''
      Caption = 'Refresh'
      TabOrder = 2
      OnClick = btnRefreshClick
    end
  end
  object pcMain: TUniPageControl
    Left = 0
    Top = 46
    Width = 1160
    Height = 634
    Hint = ''
    ActivePage = tsMap
    Align = alClient
    TabOrder = 1
    OnChange = pcMainChange
    object tsMap: TUniTabSheet
      Hint = ''
      Caption = 'Mapping Test SIMRS (lis.test) <-> Infinity'
      object pnlLeft: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 440
        Height = 606
        Hint = ''
        ParentColor = False
        Align = alLeft
        TabOrder = 0
        object pnlLeftFilter: TUniContainerPanel
          Left = 0
          Top = 0
          Width = 440
          Height = 74
          Hint = ''
          ParentColor = False
          Align = alTop
          TabOrder = 0
          object lblCariTindakan: TUniLabel
            Left = 10
            Top = 12
            Width = 68
            Height = 15
            Hint = ''
            Caption = 'Cari Test:'
            TabOrder = 0
          end
          object edCariTindakan: TUniEdit
            Left = 92
            Top = 8
            Width = 250
            Height = 24
            Hint = ''
            Text = ''
            TabOrder = 1
            OnKeyPress = edCariTindakanKeyPress
          end
          object btnCariTindakan: TUniButton
            Left = 350
            Top = 7
            Width = 80
            Height = 26
            Hint = ''
            Caption = 'Cari'
            TabOrder = 2
            OnClick = btnCariTindakanClick
          end
          object lblFilterTindakan: TUniLabel
            Left = 10
            Top = 43
            Width = 74
            Height = 15
            Hint = ''
            Caption = 'Filter Status:'
            TabOrder = 3
          end
          object cbFilterTindakan: TUniComboBox
            Left = 92
            Top = 39
            Width = 250
            Height = 24
            Hint = ''
            Style = csDropDownList
            Text = ''
            Items.Strings = (
              'Semua Test (lis.test)'
              'Belum Di-map'
              'Sudah Di-map'
              'Ada Draft')
            ItemIndex = 0
            TabOrder = 4
            OnChange = cbFilterTindakanChange
          end
        end
        object grdTindakan: TUniDBGrid
          Left = 0
          Top = 74
          Width = 440
          Height = 532
          Hint = ''
          DataSource = dsTindakan
          Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
          ReadOnly = True
          WebOptions.Paged = False
          WebOptions.FetchAll = True
          LoadMask.Message = 'Loading data...'
          EnableColumnHide = False
          Align = alClient
          TabOrder = 1
          Columns = <
            item
              FieldName = 'kode'
              Title.Caption = 'Kode SIMRS'
              Width = 92
            end
            item
              FieldName = 'nama'
              Title.Caption = 'Nama Pemeriksaan (lis.test)'
              Width = 232
            end
            item
              FieldName = 'active_map_cnt'
              Title.Caption = 'Aktif'
              Width = 50
            end
            item
              FieldName = 'draft_map_cnt'
              Title.Caption = 'Draft'
              Width = 50
            end>
        end
      end
      object splMain: TUniSplitter
        Left = 440
        Top = 0
        Width = 6
        Height = 606
        Cursor = crHSplit
        Hint = ''
        Align = alLeft
        ParentColor = False
        Color = 15787740
      end
      object pnlRight: TUniContainerPanel
        Left = 446
        Top = 0
        Width = 706
        Height = 606
        Hint = ''
        ParentColor = False
        Align = alClient
        TabOrder = 1
        object pnlRightHeader: TUniContainerPanel
          Left = 0
          Top = 0
          Width = 706
          Height = 36
          Hint = ''
          ParentColor = False
          Color = 15527135
          Align = alTop
          TabOrder = 0
          object lblSelectedTindakan: TUniLabel
            Left = 12
            Top = 10
            Width = 240
            Height = 16
            Hint = ''
            Caption = 'Pilih pemeriksaan (lis.test) di panel kiri'
            ParentFont = False
            Font.Color = 3351578
            Font.Height = -13
            Font.Name = 'Roboto'
            Font.Style = [fsBold]
            TabOrder = 0
          end
        end
        object pnlAddMap: TUniContainerPanel
          Left = 0
          Top = 36
          Width = 706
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
            Left = 150
            Top = 8
            Width = 125
            Height = 24
            Hint = ''
            Text = ''
            TabOrder = 1
            OnKeyPress = edMapInputKeyPress
          end
          object lblMapTestName: TUniLabel
            Left = 284
            Top = 12
            Width = 122
            Height = 15
            Hint = ''
            Caption = 'Nama Test (opsional):'
            TabOrder = 2
          end
          object edMapTestName: TUniEdit
            Left = 412
            Top = 8
            Width = 180
            Height = 24
            Hint = ''
            Text = ''
            TabOrder = 3
            OnKeyPress = edMapInputKeyPress
          end
          object btnSimpanMap: TUniButton
            Left = 600
            Top = 7
            Width = 94
            Height = 26
            Hint = ''
            Caption = '+ Tambah'
            TabOrder = 4
            OnClick = btnSimpanMapClick
          end
          object lblAddHint: TUniLabel
            Left = 12
            Top = 40
            Width = 650
            Height = 15
            Hint = ''
            Caption = '1 item lis.test bisa memiliki banyak r_tests. Tekan Enter atau double-click daftar test di bawah.'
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
          Width = 706
          Height = 275
          Hint = ''
          ParentColor = False
          Align = alClient
          TabOrder = 2
          object pnlMappedHdr: TUniContainerPanel
            Left = 0
            Top = 0
            Width = 706
            Height = 26
            Hint = ''
            ParentColor = False
            Align = alTop
            TabOrder = 0
            object lblMappedTitle: TUniLabel
              Left = 12
              Top = 5
              Width = 370
              Height = 15
              Hint = ''
              Caption = 'Kode Infinity (r_tests) yang Terhubung ke Test SIMRS Ini:'
              ParentFont = False
              Font.Height = -13
              Font.Name = 'Roboto'
              Font.Style = [fsBold]
              TabOrder = 0
            end
          end
          object pnlMapActions: TUniContainerPanel
            Left = 0
            Top = 233
            Width = 706
            Height = 42
            Hint = ''
            ParentColor = False
            Align = alBottom
            TabOrder = 1
            object btnApproveOne: TUniButton
              Left = 12
              Top = 7
              Width = 120
              Height = 28
              Hint = ''
              Caption = 'Approve Draft'
              TabOrder = 0
              OnClick = btnApproveOneClick
            end
            object btnApproveAll: TUniButton
              Left = 140
              Top = 7
              Width = 135
              Height = 28
              Hint = ''
              Caption = 'Approve Semua'
              TabOrder = 1
              OnClick = btnApproveAllClick
            end
            object btnDeleteMap: TUniButton
              Left = 283
              Top = 7
              Width = 115
              Height = 28
              Hint = ''
              Caption = 'Hapus Mapping'
              TabOrder = 2
              OnClick = btnDeleteMapClick
            end
          end
          object grdMapping: TUniDBGrid
            Left = 0
            Top = 26
            Width = 706
            Height = 207
            Hint = ''
            DataSource = dsMapping
            Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
            ReadOnly = True
            WebOptions.Paged = False
            WebOptions.FetchAll = True
            LoadMask.Message = 'Loading data...'
            EnableColumnHide = False
            Align = alClient
            TabOrder = 2
            OnCellClick = grdMappingCellClick
            Columns = <
              item
                FieldName = 'r_tests'
                Title.Caption = 'Kode Infinity (r_tests)'
                Width = 140
              end
              item
                FieldName = 'test_name'
                Title.Caption = 'Nama Test Infinity'
                Width = 315
              end
              item
                FieldName = 'status'
                Title.Caption = 'Status'
                Width = 90
              end
              item
                FieldName = 'mapping_source'
                Title.Caption = 'Sumber'
                Width = 120
              end>
          end
        end
        object splRight: TUniSplitter
          Left = 0
          Top = 375
          Width = 706
          Height = 6
          Cursor = crVSplit
          Hint = ''
          Align = alBottom
          ParentColor = False
          Color = 15787740
        end
        object pnlPicker: TUniContainerPanel
          Left = 0
          Top = 381
          Width = 706
          Height = 225
          Hint = ''
          ParentColor = False
          Align = alBottom
          TabOrder = 3
          object pnlPickerTop: TUniContainerPanel
            Left = 0
            Top = 0
            Width = 706
            Height = 36
            Hint = ''
            ParentColor = False
            Color = 15397618
            Align = alTop
            TabOrder = 0
            object lblPickerTitle: TUniLabel
              Left = 12
              Top = 10
              Width = 220
              Height = 15
              Hint = ''
              Caption = 'Daftar Test Infinity (Belum Ter-map):'
              ParentFont = False
              Font.Height = -13
              Font.Name = 'Roboto'
              Font.Style = [fsBold]
              TabOrder = 0
            end
            object edCariPicker: TUniEdit
              Left = 240
              Top = 6
              Width = 200
              Height = 24
              Hint = ''
              Text = ''
              TabOrder = 1
              OnKeyPress = edCariPickerKeyPress
            end
            object btnCariPicker: TUniButton
              Left = 446
              Top = 5
              Width = 68
              Height = 26
              Hint = ''
              Caption = 'Cari'
              TabOrder = 2
              OnClick = btnCariPickerClick
            end
            object btnAddPicked: TUniButton
              Left = 522
              Top = 5
              Width = 170
              Height = 26
              Hint = ''
              Caption = '+ Tambahkan Terpilih'
              TabOrder = 3
              OnClick = btnAddPickedClick
            end
          end
          object grdInfPicker: TUniDBGrid
            Left = 0
            Top = 36
            Width = 706
            Height = 189
            Hint = ''
            DataSource = dsInfPicker
            Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
            ReadOnly = True
            WebOptions.Paged = False
            WebOptions.FetchAll = True
            LoadMask.Message = 'Loading data...'
            EnableColumnHide = False
            Align = alClient
            TabOrder = 1
            OnDblClick = grdInfPickerDblClick
            Columns = <
              item
                FieldName = 'r_tests'
                Title.Caption = 'Kode Infinity (r_tests)'
                Width = 175
              end
              item
                FieldName = 'test_name'
                Title.Caption = 'Nama Test Infinity'
                Width = 490
              end>
          end
        end
      end
    end
    object tsInfMaster: TUniTabSheet
      Hint = ''
      Caption = 'Master Test & Reagen Infinity'
      object pnlInfTop: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 1152
        Height = 44
        Hint = ''
        ParentColor = False
        Align = alTop
        TabOrder = 0
        object lblCariInf: TUniLabel
          Left = 12
          Top = 13
          Width = 105
          Height = 15
          Hint = ''
          Caption = 'Cari Test Infinity:'
          TabOrder = 0
        end
        object edCariInf: TUniEdit
          Left = 125
          Top = 9
          Width = 320
          Height = 24
          Hint = ''
          Text = ''
          TabOrder = 1
          OnKeyPress = edCariInfKeyPress
        end
        object btnCariInf: TUniButton
          Left = 453
          Top = 8
          Width = 90
          Height = 27
          Hint = ''
          Caption = 'Cari'
          TabOrder = 2
          OnClick = btnCariInfClick
        end
      end
      object pnlInfEditor: TUniContainerPanel
        Left = 0
        Top = 448
        Width = 1152
        Height = 158
        Hint = ''
        ParentColor = False
        Align = alBottom
        TabOrder = 1
        object lblInfRTests: TUniLabel
          Left = 12
          Top = 14
          Width = 130
          Height = 15
          Hint = ''
          Caption = 'Kode Infinity (r_tests):'
          TabOrder = 0
        end
        object edInfRTests: TUniEdit
          Left = 150
          Top = 10
          Width = 160
          Height = 24
          Hint = ''
          Text = ''
          TabOrder = 1
        end
        object lblInfTestName: TUniLabel
          Left = 324
          Top = 14
          Width = 64
          Height = 15
          Hint = ''
          Caption = 'Nama Test:'
          TabOrder = 2
        end
        object edInfTestName: TUniEdit
          Left = 398
          Top = 10
          Width = 320
          Height = 24
          Hint = ''
          Text = ''
          TabOrder = 3
        end
        object cbInfActive: TUniCheckBox
          Left = 735
          Top = 13
          Width = 80
          Height = 17
          Hint = ''
          Checked = True
          Caption = 'Aktif'
          TabOrder = 4
        end
        object lblInfReagentCode: TUniLabel
          Left = 12
          Top = 48
          Width = 78
          Height = 15
          Hint = ''
          Caption = 'Kode Reagen:'
          TabOrder = 5
        end
        object edInfReagentCode: TUniEdit
          Left = 150
          Top = 44
          Width = 160
          Height = 24
          Hint = ''
          Text = ''
          TabOrder = 6
        end
        object lblInfReagentName: TUniLabel
          Left = 324
          Top = 48
          Width = 82
          Height = 15
          Hint = ''
          Caption = 'Nama Reagen:'
          TabOrder = 7
        end
        object edInfReagentName: TUniEdit
          Left = 414
          Top = 44
          Width = 240
          Height = 24
          Hint = ''
          Text = ''
          TabOrder = 8
        end
        object lblInfReagentPerTest: TUniLabel
          Left = 668
          Top = 48
          Width = 54
          Height = 15
          Hint = ''
          Caption = 'Qty/Test:'
          TabOrder = 9
        end
        object edInfReagentPerTest: TUniEdit
          Left = 728
          Top = 44
          Width = 62
          Height = 24
          Hint = 'Konsumsi reagen per eksekusi (0 untuk tes kalkulasi)'
          Text = '1'
          TabOrder = 10
        end
        object lblInfUnitCost: TUniLabel
          Left = 12
          Top = 84
          Width = 100
          Height = 15
          Hint = ''
          Caption = 'Tarif CPRR (Rp):'
          TabOrder = 11
        end
        object edInfUnitCost: TUniEdit
          Left = 150
          Top = 80
          Width = 160
          Height = 24
          Hint = 'Harga CPRR per reportable result (untuk estimasi biaya tagihan)'
          Text = '0'
          TabOrder = 12
        end
        object cbInfCalculated: TUniCheckBox
          Left = 324
          Top = 83
          Width = 190
          Height = 17
          Hint = 'Centang jika hasil merupakan kalkulasi LIS (eGFR, Globulin, HIL) tanpa reagen'
          Caption = 'Tes Kalkulasi / Non-Reagen'
          TabOrder = 13
          OnClick = cbInfCalculatedClick
        end
        object cbInfBillable: TUniCheckBox
          Left = 524
          Top = 83
          Width = 140
          Height = 17
          Hint = 'Centang jika test ini ditagihkan dalam skema CPRR'
          Checked = True
          Caption = 'Ditagihkan CPRR'
          TabOrder = 14
        end
        object lblInfPanelMode: TUniLabel
          Left = 12
          Top = 118
          Width = 90
          Height = 15
          Hint = ''
          Caption = 'Mode Billing:'
          TabOrder = 15
        end
        object cbInfPanelMode: TUniComboBox
          Left = 150
          Top = 114
          Width = 160
          Height = 24
          Hint = 'PER_TEST = biasa | PANEL_ANCHOR = penanda tagih paket | PANEL_MEMBER_INCLUDED = anggota paket gratis'
          Style = csDropDownList
          Text = ''
          Items.Strings = (
            'PER_TEST'
            'PANEL_ANCHOR'
            'PANEL_MEMBER_INCLUDED')
          ItemIndex = 0
          TabOrder = 16
        end
        object lblInfPanelGroup: TUniLabel
          Left = 324
          Top = 118
          Width = 72
          Height = 15
          Hint = ''
          Caption = 'Kode Paket:'
          TabOrder = 17
        end
        object edInfPanelGroup: TUniEdit
          Left = 404
          Top = 114
          Width = 108
          Height = 24
          Hint = 'Kode paket panel (mis. CBC_DL, ELEKTROLIT)'
          Text = ''
          TabOrder = 18
        end
        object lblInfTestsPerBottle: TUniLabel
          Left = 524
          Top = 118
          Width = 66
          Height = 15
          Hint = ''
          Caption = 'Tes/Botol:'
          TabOrder = 19
        end
        object edInfTestsPerBottle: TUniEdit
          Left = 594
          Top = 114
          Width = 58
          Height = 24
          Hint = 'Kapasitas tes per botol/kaset reagen (untuk perhitungan Yield %)'
          Text = '0'
          TabOrder = 20
        end
        object cbInfManualKit: TUniCheckBox
          Left = 664
          Top = 117
          Width = 132
          Height = 17
          Hint = 'Centang jika merupakan kit manual berbayar resmi vendor (bukan input manual gratis)'
          Caption = 'Kit Manual Vendor'
          TabOrder = 21
        end
        object btnInfNew: TUniButton
          Left = 804
          Top = 112
          Width = 78
          Height = 28
          Hint = ''
          Caption = 'Baru'
          TabOrder = 22
          OnClick = btnInfNewClick
        end
        object btnInfSave: TUniButton
          Left = 890
          Top = 112
          Width = 105
          Height = 28
          Hint = ''
          Caption = 'Simpan'
          TabOrder = 23
          OnClick = btnInfSaveClick
        end
        object btnInfDelete: TUniButton
          Left = 1003
          Top = 112
          Width = 95
          Height = 28
          Hint = ''
          Caption = 'Hapus'
          TabOrder = 24
          OnClick = btnInfDeleteClick
        end
      end
      object grdInfMaster: TUniDBGrid
        Left = 0
        Top = 44
        Width = 1152
        Height = 404
        Hint = ''
        DataSource = dsInfMaster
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
            Width = 135
          end
          item
            FieldName = 'test_name'
            Title.Caption = 'Nama Test Infinity'
            Width = 270
          end
          item
            FieldName = 'reagent_code'
            Title.Caption = 'Kode Reagen'
            Width = 115
          end
          item
            FieldName = 'reagent_name'
            Title.Caption = 'Nama Reagen'
            Width = 250
          end
          item
            FieldName = 'reagent_per_test'
            Title.Caption = 'Qty/Test'
            Width = 70
          end
          item
            FieldName = 'unit_cost'
            Title.Alignment = taRightJustify
            Title.Caption = 'Tarif CPRR (Rp)'
            Width = 105
            Alignment = taRightJustify
          end
          item
            FieldName = 'is_calculated'
            Title.Caption = 'Kalkulasi'
            Width = 68
          end
          item
            FieldName = 'is_billable'
            Title.Caption = 'Billable'
            Width = 62
          end
          item
            FieldName = 'panel_billing_mode'
            Title.Caption = 'Mode Billing'
            Width = 115
          end
          item
            FieldName = 'tests_per_bottle'
            Title.Alignment = taRightJustify
            Title.Caption = 'Tes/Btl'
            Width = 60
            Alignment = taRightJustify
          end
          item
            FieldName = 'mapped_cnt'
            Title.Caption = 'Jml Map'
            Width = 70
          end
          item
            FieldName = 'is_active'
            Title.Caption = 'Aktif'
            Width = 55
          end>
      end
    end
  end
  object QTindakan: TFDQuery
    Left = 24
    Top = 200
  end
  object dsTindakan: TDataSource
    DataSet = QTindakan
    Left = 88
    Top = 200
  end
  object QMapping: TFDQuery
    Left = 24
    Top = 256
  end
  object dsMapping: TDataSource
    DataSet = QMapping
    Left = 88
    Top = 256
  end
  object QInfPicker: TFDQuery
    Left = 24
    Top = 312
  end
  object dsInfPicker: TDataSource
    DataSet = QInfPicker
    Left = 88
    Top = 312
  end
  object QInfMaster: TFDQuery
    Left = 24
    Top = 368
  end
  object dsInfMaster: TDataSource
    DataSet = QInfMaster
    Left = 88
    Top = 368
  end
  object QExec: TFDQuery
    Left = 24
    Top = 424
  end
end
