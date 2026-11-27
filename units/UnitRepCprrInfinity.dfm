object UniRepCprrInfinity: TUniRepCprrInfinity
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
    Height = 78
    Hint = ''
    ParentColor = False
    Color = 15397618
    Align = alTop
    TabOrder = 0
    object lblPeriode: TUniLabel
      Left = 10
      Top = 12
      Width = 52
      Height = 15
      Hint = ''
      Caption = 'Periode:'
      TabOrder = 0
    end
    object cbPeriode: TUniComboBox
      Left = 66
      Top = 8
      Width = 86
      Height = 24
      Hint = ''
      Text = ''
      TabOrder = 1
    end
    object lblGroup: TUniLabel
      Left = 162
      Top = 12
      Width = 84
      Height = 15
      Hint = ''
      Caption = 'Group / Vendor:'
      TabOrder = 2
    end
    object cbGroup: TUniComboBox
      Left = 252
      Top = 8
      Width = 225
      Height = 24
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 3
      OnChange = cbGroupChange
    end
    object lblInstrument: TUniLabel
      Left = 488
      Top = 12
      Width = 30
      Height = 15
      Hint = ''
      Caption = 'Alat:'
      TabOrder = 4
    end
    object cbInstrument: TUniComboBox
      Left = 524
      Top = 8
      Width = 185
      Height = 24
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 5
    end
    object lblReagent: TUniLabel
      Left = 720
      Top = 12
      Width = 46
      Height = 15
      Hint = ''
      Caption = 'Reagen:'
      TabOrder = 6
    end
    object cbReagent: TUniComboBox
      Left = 772
      Top = 8
      Width = 175
      Height = 24
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 7
    end
    object lblStatus: TUniLabel
      Left = 958
      Top = 12
      Width = 40
      Height = 15
      Hint = ''
      Caption = 'Status:'
      TabOrder = 8
    end
    object cbStatus: TUniComboBox
      Left = 1004
      Top = 8
      Width = 138
      Height = 24
      Hint = ''
      Style = csDropDownList
      Text = ''
      Items.Strings = (
        'Semua Status'
        'Cocok'
        'Belum Di-map'
        'Order Berbeda'
        'Tanpa Order SIMRS')
      ItemIndex = 0
      TabOrder = 9
    end
    object btnTampilkan: TUniButton
      Left = 10
      Top = 41
      Width = 96
      Height = 28
      Hint = ''
      Caption = 'Tampilkan'
      TabOrder = 10
      OnClick = btnTampilkanClick
    end
    object btnPdf: TUniButton
      Left = 114
      Top = 41
      Width = 140
      Height = 28
      Hint = ''
      Caption = 'Preview PDF (Jasper)'
      TabOrder = 11
      OnClick = btnPdfClick
    end
    object btnExcel: TUniButton
      Left = 262
      Top = 41
      Width = 115
      Height = 28
      Hint = ''
      Caption = 'Excel (Jasper)'
      TabOrder = 12
      OnClick = btnExcelClick
    end
    object btnCsv: TUniButton
      Left = 385
      Top = 41
      Width = 96
      Height = 28
      Hint = ''
      Caption = 'Export CSV'
      TabOrder = 13
      OnClick = btnCsvClick
    end
    object lblScopeHint: TUniLabel
      Left = 496
      Top = 47
      Width = 620
      Height = 15
      Hint = ''
      Caption = 'Filter Group / Vendor memfokuskan perhitungan Order SIMRS & pemakaian CPRR per vendor.'
      ParentFont = False
      Font.Color = 8092237
      Font.Height = -12
      Font.Name = 'Roboto'
      TabOrder = 14
    end
  end
  object htmlKpi: TUniHTMLFrame
    Left = 0
    Top = 78
    Width = 1160
    Height = 98
    Hint = ''
    Align = alTop
  end
  object pcMain: TUniPageControl
    Left = 0
    Top = 176
    Width = 1160
    Height = 504
    Hint = ''
    ActivePage = tsReagent
    Align = alClient
    TabOrder = 2
    object tsReagent: TUniTabSheet
      Hint = ''
      Caption = 'Ringkasan per Reagen (CPRR)'
      object grdReagent: TUniDBGrid
        Left = 0
        Top = 0
        Width = 1152
        Height = 506
        Hint = ''
        DataSource = dsReagent
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = False
        WebOptions.FetchAll = True
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 0
        Columns = <
          item
            FieldName = 'reagent_code'
            Title.Caption = 'Kode Reagen'
            Width = 95
          end
          item
            FieldName = 'reagent_name'
            Title.Caption = 'Nama Reagen / Grup'
            Width = 215
          end
          item
            FieldName = 'test_variety_cnt'
            Title.Caption = 'Jns Test'
            Width = 68
          end
          item
            FieldName = 'simrs_order_cnt'
            Title.Caption = 'Order SIMRS'
            Width = 95
          end
          item
            FieldName = 'simrs_matched_orders'
            Title.Caption = 'Order Cocok'
            Width = 95
          end
          item
            FieldName = 'reportable_tests'
            Title.Caption = 'Reportable Inf'
            Width = 98
          end
          item
            FieldName = 'total_runs'
            Title.Caption = 'Test Terpakai'
            Width = 98
          end
          item
            FieldName = 'reagent_used'
            Title.Caption = 'Konsumsi Reagen'
            Width = 110
          end
          item
            FieldName = 'rerun_count'
            Title.Caption = 'Pengulangan'
            Width = 90
          end
          item
            FieldName = 'rerun_pct'
            Title.Caption = '% Ulang'
            Width = 78
          end
          item
            FieldName = 'matched_pct'
            Title.Caption = '% Cocok SIMRS'
            Width = 98
          end>
      end
    end
    object tsDetail: TUniTabSheet
      Hint = ''
      Caption = 'Perbandingan SIMRS vs Infinity'
      object grdDetail: TUniDBGrid
        Left = 0
        Top = 0
        Width = 1152
        Height = 506
        Hint = ''
        DataSource = dsDetail
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = False
        WebOptions.FetchAll = True
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 0
        Columns = <
          item
            FieldName = 'reagent_name'
            Title.Caption = 'Reagen'
            Width = 145
          end
          item
            FieldName = 'r_tests'
            Title.Caption = 'Kode Inf'
            Width = 75
          end
          item
            FieldName = 'test_name'
            Title.Caption = 'Nama Test Infinity'
            Width = 165
          end
          item
            FieldName = 'kd_tindakan'
            Title.Caption = 'Kode SIMRS'
            Width = 85
          end
          item
            FieldName = 'nm_tindakan'
            Title.Caption = 'Nama Tindakan SIMRS'
            Width = 180
          end
          item
            FieldName = 'reconcile_status'
            Title.Caption = 'Status'
            Width = 115
          end
          item
            FieldName = 'simrs_order_cnt'
            Title.Caption = 'Order SIMRS'
            Width = 88
          end
          item
            FieldName = 'reportable_tests'
            Title.Caption = 'Reportable'
            Width = 82
          end
          item
            FieldName = 'total_runs'
            Title.Caption = 'Terpakai'
            Width = 75
          end
          item
            FieldName = 'reagent_used'
            Title.Caption = 'Reagen'
            Width = 75
          end
          item
            FieldName = 'rerun_count'
            Title.Caption = 'Ulang'
            Width = 65
          end
          item
            FieldName = 'rerun_pct'
            Title.Caption = '% Ulang'
            Width = 70
          end
          item
            FieldName = 'simrs_gap'
            Title.Caption = 'Selisih'
            Width = 72
          end>
      end
    end
    object tsAudit: TUniTabSheet
      Hint = ''
      Caption = 'Audit Selisih / Unmatched'
      object grdAudit: TUniDBGrid
        Left = 0
        Top = 0
        Width = 1152
        Height = 506
        Hint = ''
        DataSource = dsAudit
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = False
        WebOptions.FetchAll = True
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 0
        Columns = <
          item
            FieldName = 'reconcile_status'
            Title.Caption = 'Status'
            Width = 125
          end
          item
            FieldName = 'group_name'
            Title.Caption = 'Group / Vendor'
            Width = 150
          end
          item
            FieldName = 'instrument_name'
            Title.Caption = 'Alat / Instrumen'
            Width = 155
          end
          item
            FieldName = 'ext_sample_id'
            Title.Caption = 'No Pendaftaran'
            Width = 140
          end
          item
            FieldName = 'r_tests'
            Title.Caption = 'Kode Infinity (r_tests)'
            Width = 130
          end
          item
            FieldName = 'test_name'
            Title.Caption = 'Nama Test Infinity'
            Width = 240
          end
          item
            FieldName = 'jum'
            Title.Caption = 'Terpakai'
            Width = 85
          end
          item
            FieldName = 'rerun_count'
            Title.Caption = 'Pengulangan'
            Width = 90
          end>
      end
    end
    object tsPdf: TUniTabSheet
      Hint = ''
      Caption = 'Preview PDF (Jasper)'
      object urlPdf: TUniURLFrame
        Left = 0
        Top = 0
        Width = 1152
        Height = 506
        Hint = ''
        Align = alClient
        TabOrder = 0
      end
    end
  end
  object QMeta: TFDQuery
    Left = 24
    Top = 200
  end
  object QKpi: TFDQuery
    Left = 80
    Top = 200
  end
  object QReagent: TFDQuery
    Left = 24
    Top = 256
  end
  object dsReagent: TDataSource
    DataSet = QReagent
    Left = 80
    Top = 256
  end
  object QDetail: TFDQuery
    Left = 24
    Top = 312
  end
  object dsDetail: TDataSource
    DataSet = QDetail
    Left = 80
    Top = 312
  end
  object QAudit: TFDQuery
    Left = 24
    Top = 368
  end
  object dsAudit: TDataSource
    DataSet = QAudit
    Left = 80
    Top = 368
  end
end
