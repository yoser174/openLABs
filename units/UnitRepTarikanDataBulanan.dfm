object UniRepTarikanDataBulanan: TUniRepTarikanDataBulanan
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
      Width = 118
      Height = 26
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 1
      OnChange = cbPeriodeChange
    end
    object lblDari: TUniLabel
      Left = 198
      Top = 15
      Width = 30
      Height = 15
      Hint = ''
      Caption = 'Dari:'
      TabOrder = 2
    end
    object dtDari: TUniDateTimePicker
      Left = 232
      Top = 10
      Width = 118
      Hint = ''
      DateTime = 45999.0
      DateFormat = 'dd/MM/yyyy'
      TabOrder = 3
    end
    object lblSampai: TUniLabel
      Left = 360
      Top = 15
      Width = 46
      Height = 15
      Hint = ''
      Caption = 'Sampai:'
      TabOrder = 4
    end
    object dtSampai: TUniDateTimePicker
      Left = 410
      Top = 10
      Width = 118
      Hint = ''
      DateTime = 45999.0
      DateFormat = 'dd/MM/yyyy'
      TabOrder = 5
    end
    object lblDivisi: TUniLabel
      Left = 542
      Top = 15
      Width = 38
      Height = 15
      Hint = ''
      Caption = 'Divisi:'
      TabOrder = 6
    end
    object cbDivisi: TUniComboBox
      Left = 586
      Top = 10
      Width = 176
      Height = 26
      Hint = ''
      Style = csDropDownList
      Text = ''
      TabOrder = 7
    end
    object lblDokter: TUniLabel
      Left = 776
      Top = 15
      Width = 44
      Height = 15
      Hint = ''
      Caption = 'Dokter:'
      TabOrder = 8
    end
    object cbDokter: TUniComboBox
      Left = 826
      Top = 10
      Width = 318
      Height = 26
      Hint = ''
      EmptyText = 'Cari nama dokter...'
      Text = ''
      TabOrder = 9
    end
    object btnTampilkan: TUniButton
      Left = 14
      Top = 50
      Width = 104
      Height = 30
      Hint = 'Muat ulang tarikan sesuai filter'
      Caption = 'Tampilkan'
      IconCls = 'x-fas fa-sync-alt'
      TabOrder = 10
      OnClick = btnTampilkanClick
    end
    object btnReset: TUniButton
      Left = 126
      Top = 50
      Width = 78
      Height = 30
      Hint = 'Kembalikan filter ke bulan ini dan semua divisi/dokter'
      Caption = 'Reset'
      IconCls = 'x-fas fa-undo'
      TabOrder = 11
      OnClick = btnResetClick
    end
    object btnCsv: TUniButton
      Left = 212
      Top = 50
      Width = 104
      Height = 30
      Hint = 'Export seluruh baris sesuai filter ke CSV'
      Caption = 'Export CSV'
      IconCls = 'x-fas fa-file-csv'
      TabOrder = 12
      OnClick = btnCsvClick
    end
    object btnPdf: TUniButton
      Left = 324
      Top = 50
      Width = 64
      Height = 30
      Hint = 'Preview PDF dari JasperReports Server'
      Caption = 'PDF'
      TabOrder = 13
      OnClick = btnPdfClick
    end
    object btnExcel: TUniButton
      Left = 396
      Top = 50
      Width = 64
      Height = 30
      Hint = 'Unduh Excel (.xlsx) dari JasperReports Server'
      Caption = 'Excel'
      TabOrder = 14
      OnClick = btnExcelClick
    end
    object lblScopeHint: TUniLabel
      Left = 480
      Top = 57
      Width = 660
      Height = 15
      Hint = ''
      Caption = 'Sumber: lis.tlyn_hsl_lab (send_status_2 = 1) - PostgreSQL, hanya baris tervalidasi'
      TabOrder = 15
    end
  end
  object htmlKpi: TUniHTMLFrame
    Left = 0
    Top = 96
    Width = 1160
    Height = 150
    Hint = ''
    Align = alTop
  end
  object pcMain: TUniPageControl
    Left = 0
    Top = 246
    Width = 1160
    Height = 454
    Hint = ''
    ActivePage = tsRingkasan
    Align = alClient
    TabOrder = 2
    OnChange = pcMainChange
    object tsRingkasan: TUniTabSheet
      Caption = 'Ringkasan Periode'
      object pnlChart: TUniContainerPanel
        AlignWithMargins = True
        Left = 10
        Top = 10
        Width = 1132
        Height = 250
        Hint = ''
        ParentColor = False
        Color = 16777215
        Align = alTop
        TabOrder = 0
        object chtTrend: TUniChart
          Left = 0
          Top = 0
          Width = 1132
          Height = 250
          Hint = ''
          Animate = False
          Align = alClient
          object seriTrend: TUniAreaSeries
            Title = 'Total tarikan'
          end
        end
      end
      object htmlMonthly: TUniHTMLFrame
        Left = 0
        Top = 270
        Width = 1152
        Height = 182
        Hint = ''
        Align = alClient
      end
    end
    object tsDetail: TUniTabSheet
      Caption = 'Detail Tarikan'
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
          Width = 280
          Height = 15
          Hint = ''
          Caption = 'Detail dimuat saat tab dibuka'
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
        Height = 402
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
            FieldName = 'id'
            Visible = False
          end
          item
            FieldName = 'tgl_hasil_cursor'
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
            Width = 150
          end
          item
            FieldName = 'norm'
            Title.Caption = 'No. RM'
            Width = 80
          end
          item
            FieldName = 'ruangan'
            Title.Caption = 'Ruangan'
            Width = 110
          end
          item
            FieldName = 'asal'
            Title.Caption = 'Rujukan/Asal'
            Width = 120
          end
          item
            FieldName = 'cara_bayar'
            Title.Caption = 'Cara Bayar'
            Width = 95
          end
          item
            FieldName = 'kd_tindakan'
            Title.Caption = 'Kode'
            Width = 78
          end
          item
            FieldName = 'nm_tindakan'
            Title.Caption = 'Tindakan'
            Width = 180
          end
          item
            FieldName = 'nm_pelaksana'
            Title.Caption = 'Dokter'
            Width = 220
          end
          item
            FieldName = 'tgl_tindakan'
            Title.Caption = 'Tgl Tindakan'
            Width = 130
          end
          item
            FieldName = 'tgl_hasil'
            Title.Caption = 'Tgl Hasil'
            Width = 130
          end
          item
            FieldName = 'send_status'
            Title.Caption = 'Send'
            Width = 55
          end>
      end
    end
    object tsPdf: TUniTabSheet
      Caption = 'Preview PDF'
      object urlPdf: TUniURLFrame
        Left = 0
        Top = 0
        Width = 1152
        Height = 442
        Hint = ''
        Align = alClient
        TabOrder = 0
      end
    end
  end
  object dsDetail: TDataSource
    DataSet = QDetail
    Left = 120
    Top = 600
  end
  object QSummary: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 16
    Top = 600
  end
  object QDetail: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 192
    Top = 600
  end
  object QExport: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 264
    Top = 600
  end
  object QOptions: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 336
    Top = 600
  end
  object tmKeepAlive: TUniTimer
    Enabled = True
    Interval = 25000
    OnTimer = tmKeepAliveTimer
    Left = 408
    Top = 600
  end
end