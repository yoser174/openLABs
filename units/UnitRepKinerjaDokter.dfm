object UniRepKinerjaDokter: TUniRepKinerjaDokter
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
    Height = 96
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
      Width = 120
      Height = 26
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 1
      OnChange = cbPeriodeChange
    end
    object lblDari: TUniLabel
      Left = 202
      Top = 15
      Width = 30
      Height = 15
      Hint = ''
      Caption = 'Dari:'
      TabOrder = 2
    end
    object dtDari: TUniDateTimePicker
      Left = 238
      Top = 10
      Width = 120
      Hint = ''
      DateTime = 45999.0
      DateFormat = 'dd/MM/yyyy'
      TabOrder = 3
    end
    object lblSampai: TUniLabel
      Left = 372
      Top = 15
      Width = 48
      Height = 15
      Hint = ''
      Caption = 'Sampai:'
      TabOrder = 4
    end
    object dtSampai: TUniDateTimePicker
      Left = 426
      Top = 10
      Width = 120
      Hint = ''
      DateTime = 45999.0
      DateFormat = 'dd/MM/yyyy'
      TabOrder = 5
    end
    object lblDivisi: TUniLabel
      Left = 560
      Top = 15
      Width = 38
      Height = 15
      Hint = ''
      Caption = 'Divisi:'
      TabOrder = 6
    end
    object cbDivisi: TUniComboBox
      Left = 604
      Top = 10
      Width = 170
      Height = 26
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 7
    end
    object lblDokter: TUniLabel
      Left = 788
      Top = 15
      Width = 44
      Height = 15
      Hint = ''
      Caption = 'Dokter:'
      TabOrder = 8
    end
    object cbDokter: TUniComboBox
      Left = 838
      Top = 10
      Width = 306
      Height = 26
      Hint = ''
      EmptyText = 'Cari nama dokter...'
      Text = ''
      TabOrder = 9
    end
    object lblTindakan: TUniLabel
      Left = 14
      Top = 57
      Width = 54
      Height = 15
      Hint = ''
      Caption = 'Tindakan:'
      TabOrder = 10
    end
    object cbTindakan: TUniComboBox
      Left = 72
      Top = 52
      Width = 340
      Height = 26
      Hint = ''
      EmptyText = 'Cari kode / nama tindakan...'
      Text = ''
      TabOrder = 11
    end
    object btnTampilkan: TUniButton
      Left = 424
      Top = 50
      Width = 104
      Height = 30
      Hint = 'Muat ulang laporan sesuai filter'
      Caption = 'Tampilkan'
      IconCls = 'x-fas fa-sync-alt'
      TabOrder = 12
      OnClick = btnTampilkanClick
    end
    object btnReset: TUniButton
      Left = 536
      Top = 50
      Width = 78
      Height = 30
      Hint = 'Kembalikan filter ke bulan ini dan semua divisi/dokter'
      Caption = 'Reset'
      IconCls = 'x-fas fa-undo'
      TabOrder = 13
      OnClick = btnResetClick
    end
    object btnCsv: TUniButton
      Left = 622
      Top = 50
      Width = 104
      Height = 30
      Hint = 'Export data tab aktif ke CSV'
      Caption = 'Export CSV'
      IconCls = 'x-fas fa-file-csv'
      TabOrder = 14
      OnClick = btnCsvClick
    end
    object btnPdf: TUniButton
      Left = 734
      Top = 50
      Width = 64
      Height = 30
      Hint = 'Preview PDF dari JasperReports Server'
      Caption = 'PDF'
      TabOrder = 27
      OnClick = btnPdfClick
    end
    object btnExcel: TUniButton
      Left = 806
      Top = 50
      Width = 64
      Height = 30
      Hint = 'Unduh Excel (.xlsx) dari JasperReports Server'
      Caption = 'Excel'
      TabOrder = 28
      OnClick = btnExcelClick
    end
    object lblScopeHint: TUniLabel
      Left = 882
      Top = 57
      Width = 262
      Height = 15
      Hint = ''
      Caption = 'Sumber: validasi Infinity (PK + MK)'
      TabOrder = 15
    end
  end
  object htmlKpi: TUniHTMLFrame
    Left = 0
    Top = 96
    Width = 1160
    Height = 126
    Hint = ''
    Align = alTop
  end
  object pcMain: TUniPageControl
    Left = 0
    Top = 222
    Width = 1160
    Height = 478
    Hint = ''
    ActivePage = tsRingkasan
    Align = alClient
    TabOrder = 2
    OnChange = pcMainChange
    object tsRingkasan: TUniTabSheet
      Caption = 'Ringkasan Eksekutif'
      object pnlCharts: TUniContainerPanel
        Left = 0
        Top = 22
        Width = 1152
        Height = 466
        Hint = ''
        ParentColor = False
        Color = 16250867
        Align = alClient
        TabOrder = 0
        object pnlTrend: TUniContainerPanel
          AlignWithMargins = True
          Left = 10
          Top = 10
          Width = 1132
          Height = 229
          Hint = ''
          ParentColor = False
          Color = 16777215
          Align = alTop
          TabOrder = 0
          object chtTrend: TUniChart
            Left = 0
            Top = 0
            Width = 1132
            Height = 229
            Hint = ''
            Animate = False
            Align = alClient
            object seriTrend: TUniAreaSeries
              Title = 'Total validasi'
            end
          end
        end
        object pnlChartsBottom: TUniContainerPanel
          AlignWithMargins = True
          Left = 10
          Top = 249
          Width = 1132
          Height = 207
          Hint = ''
          ParentColor = False
          Color = 16250867
          Align = alClient
          TabOrder = 1
          object chtDoctor: TUniChart
            AlignWithMargins = True
            Left = 0
            Top = 0
            Width = 700
            Height = 207
            Hint = ''
            Animate = False
            Align = alLeft
            object seriDoctor: TUniHorizBarSeries
              Title = 'Validasi'
            end
          end
          object chtTat: TUniChart
            AlignWithMargins = True
            Left = 703
            Top = 0
            Width = 429
            Height = 207
            Hint = ''
            Animate = False
            Align = alClient
            object seriTat: TUniPieSeries
              Donut = 55
            end
          end
        end
      end
    end
    object tsPerDokter: TUniTabSheet
      Caption = 'Per Dokter'
      object grdDoctor: TUniDBGrid
        Left = 0
        Top = 0
        Width = 1152
        Height = 466
        Hint = ''
        DataSource = dsDoctor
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
            FieldName = 'nm_pelaksana'
            Title.Caption = 'Dokter'
            Width = 290
          end
          item
            FieldName = 'divisi'
            Title.Caption = 'Div'
            Width = 45
          end
          item
            FieldName = 'total'
            Title.Alignment = taRightJustify
            Title.Caption = 'Total'
            Width = 70
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_pk'
            Title.Alignment = taRightJustify
            Title.Caption = 'PK'
            Width = 55
            Alignment = taRightJustify
          end
          item
            FieldName = 'total_mk'
            Title.Alignment = taRightJustify
            Title.Caption = 'MK'
            Width = 55
            Alignment = taRightJustify
          end
          item
            FieldName = 'active_days'
            Title.Alignment = taRightJustify
            Title.Caption = 'Hari Aktif'
            Width = 70
            Alignment = taRightJustify
          end
          item
            FieldName = 'per_day'
            Title.Alignment = taRightJustify
            Title.Caption = 'Rata/hari'
            Width = 75
            Alignment = taRightJustify
          end
          item
            FieldName = 'median_tat'
            Title.Alignment = taRightJustify
            Title.Caption = 'Median TAT (mnt)'
            Width = 100
            Alignment = taRightJustify
          end
          item
            FieldName = 'p90_tat'
            Title.Alignment = taRightJustify
            Title.Caption = 'P90 TAT (mnt)'
            Width = 95
            Alignment = taRightJustify
          end
          item
            FieldName = 'on_time_pct'
            Title.Alignment = taRightJustify
            Title.Caption = '% <= 1 jam'
            Width = 80
            Alignment = taRightJustify
          end
          item
            FieldName = 'top_tindakan'
            Title.Caption = 'Tindakan Terbanyak'
            Width = 230
          end>
      end
    end
    object tsDetail: TUniTabSheet
      Caption = 'Detail Validasi'
      object pnlDetailBar: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 1152
        Height = 40
        Hint = ''
        ParentColor = False
        Color = 16250867
        Align = alTop
        TabOrder = 0
        object lblDetailPage: TUniLabel
          Left = 14
          Top = 13
          Width = 250
          Height = 15
          Hint = ''
          Caption = 'Halaman 1 dari 1'
          TabOrder = 0
        end
        object btnPrev: TUniButton
          Left = 900
          Top = 7
          Width = 100
          Height = 28
          Hint = '500 baris sebelumnya'
          Caption = 'Sebelumnya'
          TabOrder = 1
          OnClick = btnPrevClick
        end
        object btnNext: TUniButton
          Left = 1008
          Top = 7
          Width = 100
          Height = 28
          Hint = '500 baris berikutnya'
          Caption = 'Berikutnya'
          TabOrder = 2
          OnClick = btnNextClick
        end
      end
      object grdDetail: TUniDBGrid
        Left = 0
        Top = 40
        Width = 1152
        Height = 426
        Hint = ''
        DataSource = dsDetail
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
            FieldName = 'total_count'
            Visible = False
          end
          item
            FieldName = 'no_pendaftaran_lab'
            Title.Caption = 'No. Order Lab'
            Width = 115
          end
          item
            FieldName = 'nama_pasien'
            Title.Caption = 'Pasien'
            Width = 160
          end
          item
            FieldName = 'ruangan'
            Title.Caption = 'Ruangan'
            Width = 120
          end
          item
            FieldName = 'cara_bayar'
            Title.Caption = 'Cara Bayar'
            Width = 100
          end
          item
            FieldName = 'kd_tindakan'
            Title.Caption = 'Kode'
            Width = 80
          end
          item
            FieldName = 'nm_tindakan'
            Title.Caption = 'Tindakan'
            Width = 190
          end
          item
            FieldName = 'divisi'
            Title.Caption = 'Div'
            Width = 45
          end
          item
            FieldName = 'tgl_tindakan'
            Title.Caption = 'Tgl Tindakan'
            Width = 135
          end
          item
            FieldName = 'tgl_hasil'
            Title.Caption = 'Tgl Hasil'
            Width = 135
          end
          item
            FieldName = 'tat_menit'
            Title.Alignment = taRightJustify
            Title.Caption = 'TAT (mnt)'
            Width = 70
            Alignment = taRightJustify
          end
          item
            FieldName = 'nm_pelaksana'
            Title.Caption = 'Dokter'
            Width = 220
          end
          item
            FieldName = 'userid'
            Title.Caption = 'Input'
            Width = 80
          end>
      end
    end
    object tsOperasional: TUniTabSheet
      Caption = 'Operasional (Lab Tech)'
      object htmlOps: TUniHTMLFrame
        Left = 0
        Top = 0
        Width = 1152
        Height = 152
        Hint = ''
        Align = alTop
      end
      object grdSync: TUniDBGrid
        Left = 0
        Top = 152
        Width = 1152
        Height = 314
        Hint = 'Status sync stream PK/MK ke lis.tlyn_hsl_lab'
        DataSource = dsSync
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
            FieldName = 'stream_name'
            Title.Caption = 'Stream'
            Width = 180
          end
          item
            FieldName = 'watermark_ts'
            Title.Caption = 'Watermark'
            Width = 145
          end
          item
            FieldName = 'watermark_id'
            Title.Alignment = taRightJustify
            Title.Caption = 'ID'
            Width = 90
            Alignment = taRightJustify
          end
          item
            FieldName = 'rows_synced_total'
            Title.Alignment = taRightJustify
            Title.Caption = 'Rows Total'
            Width = 95
            Alignment = taRightJustify
          end
          item
            FieldName = 'last_batch_rows'
            Title.Alignment = taRightJustify
            Title.Caption = 'Batch'
            Width = 70
            Alignment = taRightJustify
          end
          item
            FieldName = 'last_skipped_simrs'
            Title.Alignment = taRightJustify
            Title.Caption = 'Skip SIMRS'
            Width = 85
            Alignment = taRightJustify
          end
          item
            FieldName = 'last_error'
            Title.Caption = 'Error'
            Width = 300
          end
          item
            FieldName = 'updated_at'
            Title.Caption = 'Update'
            Width = 145
          end>
      end
    end
    object tsPdf: TUniTabSheet
      Caption = 'Preview PDF'
      object urlPdf: TUniURLFrame
        Left = 0
        Top = 0
        Width = 1152
        Height = 466
        Hint = ''
        Align = alClient
        TabOrder = 0
      end
    end
  end
  object dsDoctor: TDataSource
    DataSet = QDoctor
    Left = 96
    Top = 600
  end
  object dsDetail: TDataSource
    DataSet = QDetail
    Left = 168
    Top = 600
  end
  object dsSync: TDataSource
    DataSet = QSync
    Left = 240
    Top = 600
  end
  object QKpi: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 16
    Top = 600
  end
  object QDaily: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 312
    Top = 600
  end
  object QBucket: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 376
    Top = 600
  end
  object QDoctor: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 440
    Top = 600
  end
  object QDetail: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 504
    Top = 600
  end
  object QOptions: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 568
    Top = 600
  end
  object QOps: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 632
    Top = 600
  end
  object QSync: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 696
    Top = 600
  end
end