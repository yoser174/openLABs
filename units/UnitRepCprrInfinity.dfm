object UniRepCprrInfinity: TUniRepCprrInfinity
  Left = 0
  Top = 0
  Width = 1160
  Height = 700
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
    Height = 92
    Hint = ''
    ParentColor = False
    Color = 15987699
    Align = alTop
    TabOrder = 0
    object lblPeriode: TUniLabel
      Left = 14
      Top = 15
      Width = 48
      Height = 15
      Hint = ''
      Caption = 'Periode:'
      TabOrder = 0
    end
    object cbPeriode: TUniComboBox
      Left = 68
      Top = 10
      Width = 84
      Height = 26
      Hint = 'Wajib pilih periode (default periode terbaru)'
      Style = csDropDownList
      Text = ''
      TabOrder = 1
      OnChange = cbPeriodeChange
      OnKeyPress = cbPeriodeKeyPress
    end
    object lblGroup: TUniLabel
      Left = 166
      Top = 15
      Width = 92
      Height = 15
      Hint = ''
      Caption = 'Group / Vendor:'
      TabOrder = 2
    end
    object cbGroup: TUniComboBox
      Left = 262
      Top = 10
      Width = 226
      Height = 26
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 3
      OnChange = cbGroupChange
    end
    object lblInstrument: TUniLabel
      Left = 502
      Top = 15
      Width = 30
      Height = 15
      Hint = ''
      Caption = 'Alat:'
      TabOrder = 4
    end
    object cbInstrument: TUniComboBox
      Left = 536
      Top = 10
      Width = 186
      Height = 26
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 5
      OnChange = OnFilterChanged
    end
    object lblReagent: TUniLabel
      Left = 736
      Top = 15
      Width = 48
      Height = 15
      Hint = ''
      Caption = 'Reagen:'
      TabOrder = 6
    end
    object cbReagent: TUniComboBox
      Left = 788
      Top = 10
      Width = 166
      Height = 26
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 7
      OnChange = OnFilterChanged
    end
    object lblStatus: TUniLabel
      Left = 968
      Top = 15
      Width = 40
      Height = 15
      Hint = ''
      Caption = 'Status:'
      TabOrder = 8
    end
    object cbStatus: TUniComboBox
      Left = 1012
      Top = 10
      Width = 134
      Height = 26
      Hint = ''
      Style = csDropDownList
      Text = ''
      Items.Strings = (
        'Semua Status'
        'Cocok'
        'Belum Di-map'
        'Order Berbeda'
        'Tanpa Order SIMRS'
        'Non-Pasien / QC'
        'Kalkulasi Non-Billable'
        'Hasil Belum Valid'
        'Duplikat Bulan Lalu'
        'Manual Tanpa Alat'
        'Termasuk Paket (Panel)'
        'Alat Tanpa Order & Pasien')
      ItemIndex = 0
      TabOrder = 9
      OnChange = OnFilterChanged
    end
    object btnTampilkan: TUniButton
      Left = 14
      Top = 48
      Width = 118
      Height = 30
      Hint = 'Muat ulang laporan CPRR sesuai filter'
      Caption = 'Tampilkan'
      IconCls = 'x-fas fa-sync-alt'
      TabOrder = 10
      OnClick = btnTampilkanClick
    end
    object btnReset: TUniButton
      Left = 140
      Top = 48
      Width = 90
      Height = 30
      Hint = 'Kembalikan filter ke pengaturan awal'
      Caption = 'Reset'
      IconCls = 'x-fas fa-undo'
      TabOrder = 11
      OnClick = btnResetClick
    end
    object btnPdf: TUniButton
      Left = 238
      Top = 48
      Width = 178
      Height = 30
      Hint = 'Tampilkan preview PDF BAR melalui JasperReports'
      Caption = 'Preview PDF (BAR)'
      IconCls = 'x-fas fa-file-pdf'
      TabOrder = 12
      OnClick = btnPdfClick
    end
    object btnExcel: TUniButton
      Left = 424
      Top = 48
      Width = 146
      Height = 30
      Hint = 'Unduh laporan Excel (.xlsx) dari JasperReports'
      Caption = 'Excel (Jasper)'
      IconCls = 'x-fas fa-file-excel'
      TabOrder = 13
      OnClick = btnExcelClick
    end
    object btnCsv: TUniButton
      Left = 578
      Top = 48
      Width = 126
      Height = 30
      Hint = 'Export tabel perbandingan ke file CSV'
      Caption = 'Export CSV'
      IconCls = 'x-fas fa-file-csv'
      TabOrder = 14
      OnClick = btnCsvClick
    end
    object btnLockPeriod: TUniButton
      Left = 712
      Top = 48
      Width = 192
      Height = 30
      Hint = 'Kunci / Buka Kunci snapshot Berita Acara Rekonsiliasi (BAR)'
      Caption = 'Kunci Periode (BAR)'
      IconCls = 'x-fas fa-lock'
      TabOrder = 15
      OnClick = btnLockPeriodClick
    end
    object lblScopeHint: TUniLabel
      Left = 914
      Top = 55
      Width = 232
      Height = 16
      Hint = ''
      Alignment = taRightJustify
      AutoSize = False
      Anchors = [akLeft, akTop, akRight]
      Caption = 'Standar CPRR adil: % Rerun = Chargeable Rerun / Reportable.'
      ParentFont = False
      Font.Color = 6576205
      Font.Height = -12
      Font.Name = 'Roboto'
      TabOrder = 16
    end
  end
  object htmlKpi: TUniHTMLFrame
    Left = 0
    Top = 92
    Width = 1160
    Height = 118
    Hint = ''
    Align = alTop
  end
  object pcMain: TUniPageControl
    Left = 0
    Top = 210
    Width = 1160
    Height = 490
    Hint = ''
    ActivePage = tsGroupBilling
    Align = alClient
    TabOrder = 2
    OnChange = pcMainChange
    object tsGroupBilling: TUniTabSheet
      Hint = ''
      Caption = 'Tagihan per Group / Vendor'
      object grdGroupBill: TUniDBGrid
        Left = 0
        Top = 0
        Width = 1152
        Height = 462
        Hint = ''
        DataSource = dsGroupBill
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
            FieldName = 'group_name'
            Title.Caption = 'Group Instrument'
            Width = 155
          end
          item
            FieldName = 'vendor_name'
            Title.Caption = 'Vendor / Penyedia'
            Width = 135
          end
          item
            FieldName = 'rerun_threshold_pct'
            Title.Alignment = taRightJustify
            Title.Caption = 'Batas %'
            Width = 65
            Alignment = taRightJustify
          end
          item
            FieldName = 'reportable_tests'
            Title.Alignment = taRightJustify
            Title.Caption = 'Reportable'
            Width = 82
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Runs Pasien'
            Width = 82
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_rerun_count'
            Title.Alignment = taRightJustify
            Title.Caption = 'Total Rerun'
            Width = 78
            Alignment = taRightJustify
          end
          item
            FieldName = 'vendor_fault_rerun'
            Title.Alignment = taRightJustify
            Title.Caption = 'Exempt Vendor'
            Width = 92
            Alignment = taRightJustify
          end
          item
            FieldName = 'chargeable_rerun'
            Title.Alignment = taRightJustify
            Title.Caption = 'Rerun Dihitung'
            Width = 92
            Alignment = taRightJustify
          end
          item
            FieldName = 'rerun_pct'
            Title.Alignment = taRightJustify
            Title.Caption = '% Rerun'
            Width = 70
            Alignment = taRightJustify
          end
          item
            FieldName = 'free_rerun_quota'
            Title.Alignment = taRightJustify
            Title.Caption = 'Kuota Bebas'
            Width = 82
            Alignment = taRightJustify
          end
          item
            FieldName = 'billable_excess_rerun'
            Title.Alignment = taRightJustify
            Title.Caption = 'Excess Ditagih'
            Width = 90
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_billable_tests'
            Title.Alignment = taRightJustify
            Title.Caption = 'Total Billable'
            Width = 88
            Alignment = taRightJustify
          end
          item
            FieldName = 'est_total_billable_cost'
            Title.Alignment = taRightJustify
            Title.Caption = 'Est. Tagihan (Rp)'
            Width = 115
            Alignment = taRightJustify
          end
          item
            FieldName = 'qc_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'QC'
            Width = 58
            Alignment = taRightJustify
          end
          item
            FieldName = 'cal_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Kalibrasi'
            Width = 64
            Alignment = taRightJustify
          end
          item
            FieldName = 'qc_cal_overhead_pct'
            Title.Alignment = taRightJustify
            Title.Caption = '% QC/Cal'
            Width = 70
            Alignment = taRightJustify
          end
          item
            FieldName = 'bottles_loaded'
            Title.Alignment = taRightJustify
            Title.Caption = 'Botol Pasang'
            Width = 76
            Alignment = taRightJustify
          end
          item
            FieldName = 'bottles_discarded'
            Title.Alignment = taRightJustify
            Title.Caption = 'Botol Habis'
            Width = 72
            Alignment = taRightJustify
          end
          item
            FieldName = 'non_billable_excluded_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Excluded'
            Width = 68
            Alignment = taRightJustify
          end
          item
            FieldName = 'lock_status'
            Title.Caption = 'Status BAR'
            Width = 80
          end
          item
            FieldName = 'bar_number'
            Title.Caption = 'No. BAR'
            Width = 155
          end
          item
            FieldName = 'monthly_min_volume'
            Title.Alignment = taRightJustify
            Title.Caption = 'Min. Vol'
            Width = 72
            Alignment = taRightJustify
          end
          item
            FieldName = 'min_volume_shortfall'
            Title.Alignment = taRightJustify
            Title.Caption = 'Shortfall'
            Width = 72
            Alignment = taRightJustify
          end
          item
            FieldName = 'est_grand_total_cost'
            Title.Alignment = taRightJustify
            Title.Caption = 'Total+PPN (Rp)'
            Width = 112
            Alignment = taRightJustify
          end>
      end
    end
    object tsReagent: TUniTabSheet
      Hint = ''
      Caption = 'Ringkasan per Reagen (CPRR)'
      object grdReagent: TUniDBGrid
        Left = 0
        Top = 0
        Width = 1152
        Height = 462
        Hint = ''
        DataSource = dsReagent
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = True
        WebOptions.PageSize = 50
        WebOptions.FetchAll = False
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 0
        Columns = <
          item
            FieldName = 'reagent_code'
            Title.Caption = 'Kode Reagen'
            Width = 88
          end
          item
            FieldName = 'reagent_name'
            Title.Caption = 'Nama Reagen / Grup'
            Width = 195
          end
          item
            FieldName = 'simrs_order_cnt'
            Title.Alignment = taRightJustify
            Title.Caption = 'Order SIMRS'
            Width = 84
            Alignment = taRightJustify
          end
          item
            FieldName = 'reportable_tests'
            Title.Alignment = taRightJustify
            Title.Caption = 'Reportable'
            Width = 82
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Test Terpakai'
            Width = 84
            Alignment = taRightJustify
          end
          item
            FieldName = 'reagent_used'
            Title.Alignment = taRightJustify
            Title.Caption = 'Konsumsi Reagen'
            Width = 96
            Alignment = taRightJustify
          end
          item
            FieldName = 'rerun_count'
            Title.Alignment = taRightJustify
            Title.Caption = 'Total Rerun'
            Width = 78
            Alignment = taRightJustify
          end
          item
            FieldName = 'vendor_fault_rerun'
            Title.Alignment = taRightJustify
            Title.Caption = 'Exempt Vendor'
            Width = 90
            Alignment = taRightJustify
          end
          item
            FieldName = 'chargeable_rerun'
            Title.Alignment = taRightJustify
            Title.Caption = 'Rerun Dihitung'
            Width = 90
            Alignment = taRightJustify
          end
          item
            FieldName = 'rerun_pct'
            Title.Alignment = taRightJustify
            Title.Caption = '% Rerun'
            Width = 70
            Alignment = taRightJustify
          end
          item
            FieldName = 'free_rerun_quota'
            Title.Alignment = taRightJustify
            Title.Caption = 'Kuota Bebas'
            Width = 80
            Alignment = taRightJustify
          end
          item
            FieldName = 'billable_excess_rerun'
            Title.Alignment = taRightJustify
            Title.Caption = 'Excess Ditagih'
            Width = 88
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_billable_tests'
            Title.Alignment = taRightJustify
            Title.Caption = 'Total Billable'
            Width = 86
            Alignment = taRightJustify
          end
          item
            FieldName = 'est_billable_cost'
            Title.Alignment = taRightJustify
            Title.Caption = 'Est. Tagihan (Rp)'
            Width = 108
            Alignment = taRightJustify
          end
          item
            FieldName = 'qc_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'QC'
            Width = 56
            Alignment = taRightJustify
          end
          item
            FieldName = 'cal_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Kalibrasi'
            Width = 62
            Alignment = taRightJustify
          end
          item
            FieldName = 'bottles_loaded'
            Title.Alignment = taRightJustify
            Title.Caption = 'Botol Pasang'
            Width = 76
            Alignment = taRightJustify
          end
          item
            FieldName = 'bottles_discarded'
            Title.Alignment = taRightJustify
            Title.Caption = 'Botol Habis'
            Width = 72
            Alignment = taRightJustify
          end
          item
            FieldName = 'matched_pct'
            Title.Alignment = taRightJustify
            Title.Caption = '% Cocok SIMRS'
            Width = 90
            Alignment = taRightJustify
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
        Height = 462
        Hint = ''
        DataSource = dsDetail
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = True
        WebOptions.PageSize = 50
        WebOptions.FetchAll = False
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 0
        Columns = <
          item
            FieldName = 'reagent_name'
            Title.Caption = 'Reagen'
            Width = 135
          end
          item
            FieldName = 'r_tests'
            Title.Caption = 'Kode Inf'
            Width = 72
          end
          item
            FieldName = 'test_name'
            Title.Caption = 'Nama Test Infinity'
            Width = 155
          end
          item
            FieldName = 'kd_tindakan'
            Title.Caption = 'Kode SIMRS'
            Width = 78
          end
          item
            FieldName = 'nm_tindakan'
            Title.Caption = 'Nama Tindakan SIMRS'
            Width = 165
          end
          item
            FieldName = 'reconcile_status'
            Title.Caption = 'Status'
            Width = 122
          end
          item
            FieldName = 'simrs_order_cnt'
            Title.Alignment = taRightJustify
            Title.Caption = 'Order SIMRS'
            Width = 80
            Alignment = taRightJustify
          end
          item
            FieldName = 'reportable_tests'
            Title.Alignment = taRightJustify
            Title.Caption = 'Reportable'
            Width = 78
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Terpakai'
            Width = 72
            Alignment = taRightJustify
          end
          item
            FieldName = 'reagent_used'
            Title.Alignment = taRightJustify
            Title.Caption = 'Reagen'
            Width = 70
            Alignment = taRightJustify
          end
          item
            FieldName = 'vendor_fault_rerun'
            Title.Alignment = taRightJustify
            Title.Caption = 'Exempt'
            Width = 65
            Alignment = taRightJustify
          end
          item
            FieldName = 'chargeable_rerun'
            Title.Alignment = taRightJustify
            Title.Caption = 'Rerun'
            Width = 62
            Alignment = taRightJustify
          end
          item
            FieldName = 'rerun_pct'
            Title.Alignment = taRightJustify
            Title.Caption = '% Ulang'
            Width = 66
            Alignment = taRightJustify
          end
          item
            FieldName = 'billable_excess_rerun'
            Title.Alignment = taRightJustify
            Title.Caption = 'Excess'
            Width = 64
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_billable_tests'
            Title.Alignment = taRightJustify
            Title.Caption = 'Billable'
            Width = 70
            Alignment = taRightJustify
          end
          item
            FieldName = 'est_billable_cost'
            Title.Alignment = taRightJustify
            Title.Caption = 'Est. Rp'
            Width = 96
            Alignment = taRightJustify
          end
          item
            FieldName = 'simrs_gap'
            Title.Alignment = taRightJustify
            Title.Caption = 'Selisih'
            Width = 68
            Alignment = taRightJustify
          end>
      end
    end
    object tsAudit: TUniTabSheet
      Hint = ''
      Caption = 'Audit Selisih, Rerun & Penyesuaian'
      object pnlAuditActions: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 1152
        Height = 76
        Hint = ''
        ParentColor = False
        Color = 15987699
        Align = alTop
        TabOrder = 0
        object lblAuditScope: TUniLabel
          Left = 12
          Top = 14
          Width = 66
          Height = 15
          Hint = ''
          Caption = 'Filter Audit:'
          TabOrder = 0
        end
        object cbAuditScope: TUniComboBox
          Left = 82
          Top = 9
          Width = 245
          Height = 25
          Hint = ''
          Style = csDropDownList
          Text = ''
          Items.Strings = (
            'Selisih SIMRS & Rerun (>1)'
            'Hanya Selisih SIMRS (Unmatched)'
            'Semua Order yang Di-Rerun'
            'Non-Billable / Kalkulasi / QC'
            'Alat Tanpa Order & Pasien (No-Patient)'
            'Jalan di Alat, Belum Valid (Unvalidated)')
          ItemIndex = 0
          TabOrder = 1
          OnChange = cbAuditScopeChange
        end
        object btnMarkVendorFault: TUniButton
          Left = 335
          Top = 8
          Width = 182
          Height = 27
          Hint = 'Kecualikan rerun karena error alat / lot reagen (wajib No. Tiket FSE)'
          Caption = 'Error Alat (Vendor)'
          IconCls = 'x-fas fa-tools'
          TabOrder = 2
          OnClick = btnMarkVendorFaultClick
        end
        object btnMarkAutoDilution: TUniButton
          Left = 525
          Top = 8
          Width = 162
          Height = 27
          Hint = 'Kecualikan rerun otomatis akibat pengenceran (Auto-Dilution alat)'
          Caption = 'Auto-Dilution'
          IconCls = 'x-fas fa-tint'
          TabOrder = 3
          OnClick = btnMarkAutoDilutionClick
        end
        object btnMarkCitoBillable: TUniButton
          Left = 695
          Top = 8
          Width = 212
          Height = 27
          Hint = 'Verifikasi order manual/CITO tanpa order SIMRS agar sah ditagihkan'
          Caption = 'Verifikasi CITO Billable'
          IconCls = 'x-fas fa-check-circle'
          TabOrder = 4
          OnClick = btnMarkCitoBillableClick
        end
        object btnMarkExclude: TUniButton
          Left = 310
          Top = 41
          Width = 214
          Height = 27
          Hint = 'Keluarkan item ini dari perhitungan reportable & tagihan CPRR'
          Caption = 'Kecualikan Non-Billable'
          IconCls = 'x-fas fa-ban'
          TabOrder = 5
          OnClick = btnMarkExcludeClick
        end
        object btnClearAdj: TUniButton
          Left = 532
          Top = 41
          Width = 184
          Height = 27
          Hint = 'Hapus penyesuaian manual pada baris terpilih'
          Caption = 'Reset Penyesuaian'
          IconCls = 'x-fas fa-eraser'
          TabOrder = 6
          OnClick = btnClearAdjClick
        end
      end
      object grdAudit: TUniDBGrid
        Left = 0
        Top = 76
        Width = 1152
        Height = 386
        Hint = ''
        DataSource = dsAudit
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = True
        WebOptions.PageSize = 50
        WebOptions.FetchAll = False
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 1
        Columns = <
          item
            FieldName = 'reconcile_status'
            Title.Caption = 'Status'
            Width = 128
          end
          item
            FieldName = 'group_name'
            Title.Caption = 'Group / Vendor'
            Width = 140
          end
          item
            FieldName = 'instrument_name'
            Title.Caption = 'Alat / Instrumen'
            Width = 140
          end
          item
            FieldName = 'module_id'
            Title.Caption = 'Modul'
            Width = 115
          end
          item
            FieldName = 'ext_sample_id'
            Title.Caption = 'No Pendaftaran'
            Width = 125
          end
          item
            FieldName = 'r_order_tests'
            Title.Caption = 'OrderTest ID'
            Width = 96
          end
          item
            FieldName = 'r_tests'
            Title.Caption = 'Kode Inf'
            Width = 82
          end
          item
            FieldName = 'test_name'
            Title.Caption = 'Nama Test Infinity'
            Width = 175
          end
          item
            FieldName = 'sample_class'
            Title.Caption = 'Kelas'
            Width = 76
          end
          item
            FieldName = 'has_validated'
            Title.Caption = 'Valid'
            Width = 48
          end
          item
            FieldName = 'flag_codes'
            Title.Caption = 'Flags'
            Width = 70
          end
          item
            FieldName = 'dilution_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Dilusi'
            Width = 54
            Alignment = taRightJustify
          end
          item
            FieldName = 'reagent_lot'
            Title.Caption = 'Lot Reagen'
            Width = 92
          end
          item
            FieldName = 'jum'
            Title.Alignment = taRightJustify
            Title.Caption = 'Terpakai'
            Width = 72
            Alignment = taRightJustify
          end
          item
            FieldName = 'rerun_count'
            Title.Alignment = taRightJustify
            Title.Caption = 'Pengulangan'
            Width = 82
            Alignment = taRightJustify
          end
          item
            FieldName = 'order_origin'
            Title.Caption = 'Asal'
            Width = 62
          end
          item
            FieldName = 'register_user'
            Title.Caption = 'User Inf'
            Width = 78
          end
          item
            FieldName = 'rack_info'
            Title.Caption = 'Rak:Pos'
            Width = 72
          end
          item
            FieldName = 'adjustment_type'
            Title.Caption = 'Penyesuaian'
            Width = 140
          end
          item
            FieldName = 'adjustment_reason'
            Title.Caption = 'Alasan Audit'
            Width = 180
          end>
      end
    end
    object tsQcCal: TUniTabSheet
      Hint = ''
      Caption = 'QC, Kalibrasi & Botol Reagen'
      object grdQcCal: TUniDBGrid
        Left = 0
        Top = 0
        Width = 1152
        Height = 462
        Hint = ''
        DataSource = dsQcCal
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = True
        WebOptions.PageSize = 50
        WebOptions.FetchAll = False
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 0
        Columns = <
          item
            FieldName = 'group_name'
            Title.Caption = 'Group / Vendor'
            Width = 145
          end
          item
            FieldName = 'instrument_name'
            Title.Caption = 'Alat / Instrumen'
            Width = 125
          end
          item
            FieldName = 'module_id'
            Title.Caption = 'Modul'
            Width = 115
          end
          item
            FieldName = 'r_tests'
            Title.Caption = 'Kode Inf'
            Width = 72
          end
          item
            FieldName = 'test_name'
            Title.Caption = 'Nama Test'
            Width = 145
          end
          item
            FieldName = 'reagent_name'
            Title.Caption = 'Reagen'
            Width = 140
          end
          item
            FieldName = 'qc_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'QC Runs'
            Width = 68
            Alignment = taRightJustify
          end
          item
            FieldName = 'cal_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Kalibrasi'
            Width = 68
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_qc_cal_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Total QC+Cal'
            Width = 82
            Alignment = taRightJustify
          end
          item
            FieldName = 'manual_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Manual'
            Width = 58
            Alignment = taRightJustify
          end
          item
            FieldName = 'alarm_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Alarm'
            Width = 56
            Alignment = taRightJustify
          end
          item
            FieldName = 'control_names'
            Title.Caption = 'Material Kontrol'
            Width = 135
          end
          item
            FieldName = 'bottles_loaded'
            Title.Alignment = taRightJustify
            Title.Caption = 'Botol Pasang'
            Width = 78
            Alignment = taRightJustify
          end
          item
            FieldName = 'bottles_discarded'
            Title.Alignment = taRightJustify
            Title.Caption = 'Botol Habis'
            Width = 74
            Alignment = taRightJustify
          end
          item
            FieldName = 'lot_numbers'
            Title.Caption = 'Lot Reagen'
            Width = 150
          end
          item
            FieldName = 'tests_per_bottle'
            Title.Alignment = taRightJustify
            Title.Caption = 'Tes/Btl'
            Width = 64
            Alignment = taRightJustify
          end
          item
            FieldName = 'patient_runs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Run Pasien'
            Width = 78
            Alignment = taRightJustify
          end
          item
            FieldName = 'reagent_yield_pct'
            Title.Alignment = taRightJustify
            Title.Caption = 'Yield %'
            Width = 68
            Alignment = taRightJustify
          end>
      end
    end
    object tsAuditLog: TUniTabSheet
      Hint = ''
      Caption = 'Log Audit CPRR (BPK/SPI)'
      object grdAuditLog: TUniDBGrid
        Left = 0
        Top = 0
        Width = 1152
        Height = 462
        Hint = ''
        DataSource = dsAuditLog
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
        ReadOnly = True
        WebOptions.Paged = True
        WebOptions.PageSize = 50
        WebOptions.FetchAll = False
        LoadMask.Message = 'Loading data...'
        EnableColumnHide = False
        Align = alClient
        TabOrder = 0
        Columns = <
          item
            FieldName = 'event_time'
            Title.Caption = 'Waktu'
            Width = 145
          end
          item
            FieldName = 'action_type'
            Title.Caption = 'Aksi'
            Width = 155
          end
          item
            FieldName = 'actor'
            Title.Caption = 'User'
            Width = 110
          end
          item
            FieldName = 'group_code'
            Title.Caption = 'Group'
            Width = 95
          end
          item
            FieldName = 'r_order_tests'
            Title.Caption = 'OrderTest ID'
            Width = 110
          end
          item
            FieldName = 'ticket_ref'
            Title.Caption = 'No. Tiket FSE'
            Width = 115
          end
          item
            FieldName = 'reason'
            Title.Caption = 'Alasan / Catatan'
            Width = 360
          end>
      end
    end
    object tsPdf: TUniTabSheet
      Hint = ''
      Caption = 'Preview PDF (BAR)'
      object urlPdf: TUniURLFrame
        Left = 0
        Top = 0
        Width = 1152
        Height = 462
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
  object QGroupBill: TFDQuery
    Left = 144
    Top = 200
  end
  object dsGroupBill: TDataSource
    DataSet = QGroupBill
    Left = 208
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
  object QQcCal: TFDQuery
    Left = 24
    Top = 424
  end
  object dsQcCal: TDataSource
    DataSet = QQcCal
    Left = 80
    Top = 424
  end
  object QAuditLog: TFDQuery
    Left = 144
    Top = 312
  end
  object dsAuditLog: TDataSource
    DataSet = QAuditLog
    Left = 208
    Top = 312
  end
  object QExec: TFDQuery
    Left = 144
    Top = 256
  end
end
