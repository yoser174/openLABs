object UniAdmInstrumentGroup: TUniAdmInstrumentGroup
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
    object lblTitle: TUniLabel
      Left = 12
      Top = 14
      Width = 360
      Height = 17
      Hint = ''
      Caption = 'Master Group Instrument & Vendor / Penyedia KSO'
      ParentFont = False
      Font.Color = 3351578
      Font.Height = -14
      Font.Name = 'Roboto'
      Font.Style = [fsBold]
      TabOrder = 0
    end
    object btnSyncWorkUnit: TUniButton
      Left = 816
      Top = 9
      Width = 124
      Height = 28
      Hint = ''
      Caption = 'Sync WorkUnit'
      TabOrder = 1
      OnClick = btnSyncWorkUnitClick
    end
    object btnNew: TUniButton
      Left = 948
      Top = 9
      Width = 100
      Height = 28
      Hint = ''
      Caption = '+ Group Baru'
      TabOrder = 2
      OnClick = btnNewClick
    end
    object btnRefresh: TUniButton
      Left = 1056
      Top = 9
      Width = 92
      Height = 28
      Hint = ''
      Caption = 'Refresh'
      TabOrder = 3
      OnClick = btnRefreshClick
    end
  end
  object pnlLeft: TUniContainerPanel
    Left = 0
    Top = 46
    Width = 620
    Height = 634
    Hint = ''
    ParentColor = False
    Align = alLeft
    TabOrder = 1
    object pnlSearch: TUniContainerPanel
      Left = 0
      Top = 0
      Width = 620
      Height = 44
      Hint = ''
      ParentColor = False
      Align = alTop
      TabOrder = 0
      object lblCari: TUniLabel
        Left = 12
        Top = 14
        Width = 96
        Height = 15
        Hint = ''
        Caption = 'Cari Group/Vendor:'
        TabOrder = 0
      end
      object edCari: TUniEdit
        Left = 126
        Top = 10
        Width = 280
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 1
        OnKeyPress = edCariKeyPress
      end
      object btnCari: TUniButton
        Left = 414
        Top = 9
        Width = 80
        Height = 26
        Hint = ''
        Caption = 'Cari'
        TabOrder = 2
        OnClick = btnCariClick
      end
    end
    object pnlEditor: TUniContainerPanel
      Left = 0
      Top = 414
      Width = 620
      Height = 220
      Hint = ''
      ParentColor = False
      Color = 15922682
      Align = alBottom
      TabOrder = 1
      object lblGroupCode: TUniLabel
        Left = 12
        Top = 14
        Width = 72
        Height = 15
        Hint = ''
        Caption = 'Kode Group:'
        TabOrder = 0
      end
      object edGroupCode: TUniEdit
        Left = 92
        Top = 10
        Width = 135
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 1
      end
      object lblGroupName: TUniLabel
        Left = 236
        Top = 14
        Width = 76
        Height = 15
        Hint = ''
        Caption = 'Nama Group:'
        TabOrder = 2
      end
      object edGroupName: TUniEdit
        Left = 318
        Top = 10
        Width = 195
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 3
      end
      object lblSortOrder: TUniLabel
        Left = 522
        Top = 14
        Width = 42
        Height = 15
        Hint = ''
        Caption = 'Urutan:'
        TabOrder = 4
      end
      object edSortOrder: TUniEdit
        Left = 568
        Top = 10
        Width = 42
        Height = 24
        Hint = ''
        Text = '10'
        TabOrder = 5
      end
      object lblVendorName: TUniLabel
        Left = 12
        Top = 48
        Width = 74
        Height = 15
        Hint = ''
        Caption = 'Nama Vendor:'
        TabOrder = 6
      end
      object edVendorName: TUniEdit
        Left = 92
        Top = 44
        Width = 215
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 7
      end
      object lblNotes: TUniLabel
        Left = 316
        Top = 48
        Width = 50
        Height = 15
        Hint = ''
        Caption = 'Catatan:'
        TabOrder = 8
      end
      object edNotes: TUniEdit
        Left = 370
        Top = 44
        Width = 168
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 9
      end
      object cbActive: TUniCheckBox
        Left = 548
        Top = 47
        Width = 62
        Height = 17
        Hint = ''
        Checked = True
        Caption = 'Aktif'
        TabOrder = 10
      end
      object lblRerunThreshold: TUniLabel
        Left = 12
        Top = 82
        Width = 96
        Height = 15
        Hint = ''
        Caption = 'Batas Rerun (%):'
        TabOrder = 11
      end
      object edRerunThreshold: TUniEdit
        Left = 112
        Top = 78
        Width = 66
        Height = 24
        Hint = 'Batas toleransi rerun bebas tagihan sesuai PKS (default 5.00%)'
        Text = '5.00'
        TabOrder = 12
      end
      object lblQcWarnPct: TUniLabel
        Left = 192
        Top = 82
        Width = 92
        Height = 15
        Hint = ''
        Caption = 'Batas QC/Cal (%):'
        TabOrder = 13
      end
      object edQcWarnPct: TUniEdit
        Left = 290
        Top = 78
        Width = 66
        Height = 24
        Hint = 'Ambang peringatan rasio pemakaian QC & Kalibrasi terhadap reportable'
        Text = '15.00'
        TabOrder = 14
      end
      object lblMinVolume: TUniLabel
        Left = 368
        Top = 82
        Width = 74
        Height = 15
        Hint = ''
        Caption = 'Vol Min/Bln:'
        TabOrder = 15
      end
      object edMinVolume: TUniEdit
        Left = 446
        Top = 78
        Width = 68
        Height = 24
        Hint = 'Komitmen volume tes minimum per bulan sesuai kontrak (0 = tanpa minimum)'
        Text = '0'
        TabOrder = 16
      end
      object lblPpnMode: TUniLabel
        Left = 12
        Top = 114
        Width = 72
        Height = 15
        Hint = ''
        Caption = 'Skema PPN:'
        TabOrder = 17
      end
      object cbPpnMode: TUniComboBox
        Left = 92
        Top = 110
        Width = 148
        Height = 24
        Hint = 'Perlakuan PPN pada nilai estimasi tagihan BAR'
        Style = csDropDownList
        Text = ''
        Items.Strings = (
          'EXCLUDE_PPN'
          'INCLUDE_PPN'
          'EXEMPT_PPN')
        ItemIndex = 0
        TabOrder = 18
      end
      object lblPpnPct: TUniLabel
        Left = 250
        Top = 114
        Width = 44
        Height = 15
        Hint = ''
        Caption = 'PPN %:'
        TabOrder = 19
      end
      object edPpnPct: TUniEdit
        Left = 298
        Top = 110
        Width = 58
        Height = 24
        Hint = 'Persentase PPN (default 11.00%)'
        Text = '11.00'
        TabOrder = 20
      end
      object lblContractNo: TUniLabel
        Left = 12
        Top = 146
        Width = 74
        Height = 15
        Hint = ''
        Caption = 'No. PKS/KSO:'
        TabOrder = 21
      end
      object edContractNo: TUniEdit
        Left = 92
        Top = 142
        Width = 215
        Height = 24
        Hint = 'Nomor Perjanjian Kerja Sama (PKS) untuk dicetak pada BAR'
        Text = ''
        TabOrder = 22
      end
      object lblContractPeriod: TUniLabel
        Left = 316
        Top = 146
        Width = 74
        Height = 15
        Hint = ''
        Caption = 'Masa Berlaku:'
        TabOrder = 23
      end
      object edContractPeriod: TUniEdit
        Left = 394
        Top = 142
        Width = 216
        Height = 24
        Hint = 'Periode masa berlaku PKS/Kontrak KSO'
        Text = ''
        TabOrder = 24
      end
      object btnSave: TUniButton
        Left = 92
        Top = 178
        Width = 128
        Height = 28
        Hint = ''
        Caption = 'Simpan Group'
        TabOrder = 25
        OnClick = btnSaveClick
      end
      object btnDelete: TUniButton
        Left = 228
        Top = 178
        Width = 118
        Height = 28
        Hint = ''
        Caption = 'Hapus Group'
        TabOrder = 26
        OnClick = btnDeleteClick
      end
    end
    object grdGroup: TUniDBGrid
      Left = 0
      Top = 44
      Width = 620
      Height = 370
      Hint = ''
      DataSource = dsGroup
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
          FieldName = 'group_code'
          Title.Caption = 'Kode Group'
          Width = 105
        end
        item
          FieldName = 'group_name'
          Title.Caption = 'Nama Group'
          Width = 150
        end
        item
          FieldName = 'vendor_name'
          Title.Caption = 'Vendor / Penyedia'
          Width = 145
        end
        item
          FieldName = 'wu_cnt'
          Title.Caption = 'Unit'
          Width = 48
        end
        item
          FieldName = 'inst_cnt'
          Title.Caption = 'Alat'
          Width = 48
        end
        item
          FieldName = 'rerun_threshold_pct'
          Title.Caption = 'Batas %'
          Width = 58
        end
        item
          FieldName = 'qc_overhead_warn_pct'
          Title.Caption = 'QC %'
          Width = 54
        end
        item
          FieldName = 'monthly_min_volume'
          Title.Caption = 'Min Vol'
          Width = 62
        end
        item
          FieldName = 'contract_no'
          Title.Caption = 'No. PKS'
          Width = 110
        end
        item
          FieldName = 'sort_order'
          Title.Caption = 'Urutan'
          Width = 54
        end
        item
          FieldName = 'is_active'
          Title.Caption = 'Aktif'
          Width = 48
        end>
    end
  end
  object splMain: TUniSplitter
    Left = 620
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
    Left = 626
    Top = 46
    Width = 534
    Height = 634
    Hint = ''
    ParentColor = False
    Align = alClient
    TabOrder = 2
    object pnlRightHdr: TUniContainerPanel
      Left = 0
      Top = 0
      Width = 534
      Height = 44
      Hint = ''
      ParentColor = False
      Color = 15527135
      Align = alTop
      TabOrder = 0
      object lblGroupInstHdr: TUniLabel
        Left = 12
        Top = 14
        Width = 420
        Height = 16
        Hint = ''
        Caption = 'Pilih Group di panel kiri'
        ParentFont = False
        Font.Color = 3351578
        Font.Height = -13
        Font.Name = 'Roboto'
        Font.Style = [fsBold]
        TabOrder = 0
      end
    end
    object pcRight: TUniPageControl
      Left = 0
      Top = 44
      Width = 534
      Height = 590
      Hint = ''
      ActivePage = tsWorkUnit
      Align = alClient
      TabOrder = 1
      object tsWorkUnit: TUniTabSheet
        Hint = ''
        Caption = 'WorkUnit dalam Group'
        object pnlWuAdd: TUniContainerPanel
          Left = 0
          Top = 0
          Width = 526
          Height = 62
          Hint = ''
          ParentColor = False
          Align = alTop
          TabOrder = 0
          object lblWuInput: TUniLabel
            Left = 10
            Top = 12
            Width = 58
            Height = 15
            Hint = ''
            Caption = 'WorkUnit:'
            TabOrder = 0
          end
          object edWorkUnit: TUniEdit
            Left = 76
            Top = 8
            Width = 336
            Height = 24
            Hint = ''
            Text = ''
            TabOrder = 1
            OnKeyPress = edWorkUnitKeyPress
          end
          object btnAddWu: TUniButton
            Left = 420
            Top = 7
            Width = 96
            Height = 26
            Hint = ''
            Caption = '+ Tambah'
            TabOrder = 2
            OnClick = btnAddWuClick
          end
          object lblWuHint: TUniLabel
            Left = 10
            Top = 38
            Width = 506
            Height = 14
            Hint = ''
            Caption = 'Kelompokkan WorkUnit spesifik ke Group ini (ketik manual atau pilih dari daftar di bawah).'
            ParentFont = False
            Font.Color = 8092237
            Font.Height = -11
            Font.Name = 'Roboto'
            TabOrder = 3
          end
        end
        object pnlWuAssigned: TUniContainerPanel
          Left = 0
          Top = 62
          Width = 526
          Height = 269
          Hint = ''
          ParentColor = False
          Align = alClient
          TabOrder = 1
          object pnlWuActions: TUniContainerPanel
            Left = 0
            Top = 229
            Width = 526
            Height = 40
            Hint = ''
            ParentColor = False
            Align = alBottom
            TabOrder = 0
            object btnRemoveWu: TUniButton
              Left = 10
              Top = 6
              Width = 165
              Height = 28
              Hint = ''
              Caption = 'Keluarkan dari Group'
              TabOrder = 0
              OnClick = btnRemoveWuClick
            end
          end
          object grdGroupWu: TUniDBGrid
            Left = 0
            Top = 0
            Width = 526
            Height = 229
            Hint = ''
            DataSource = dsGroupWu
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
                FieldName = 'work_unit'
                Title.Caption = 'WorkUnit'
                Width = 275
              end
              item
                FieldName = 'instrument_name'
                Title.Caption = 'Alat'
                Width = 165
              end
              item
                FieldName = 'is_active'
                Title.Caption = 'Aktif'
                Width = 48
              end>
          end
        end
        object splWu: TUniSplitter
          Left = 0
          Top = 331
          Width = 526
          Height = 6
          Cursor = crVSplit
          Hint = ''
          Align = alBottom
          ParentColor = False
          Color = 15787740
        end
        object pnlWuPicker: TUniContainerPanel
          Left = 0
          Top = 337
          Width = 526
          Height = 225
          Hint = ''
          ParentColor = False
          Align = alBottom
          TabOrder = 2
          object pnlWuPickerTop: TUniContainerPanel
            Left = 0
            Top = 0
            Width = 526
            Height = 36
            Hint = ''
            ParentColor = False
            Color = 15397618
            Align = alTop
            TabOrder = 0
            object lblWuPickerTitle: TUniLabel
              Left = 10
              Top = 10
              Width = 110
              Height = 15
              Hint = ''
              Caption = 'WorkUnit Tersedia:'
              ParentFont = False
              Font.Height = -12
              Font.Name = 'Roboto'
              Font.Style = [fsBold]
              TabOrder = 0
            end
            object edCariWu: TUniEdit
              Left = 126
              Top = 6
              Width = 175
              Height = 24
              Hint = ''
              Text = ''
              TabOrder = 1
              OnKeyPress = edCariWuKeyPress
            end
            object btnCariWu: TUniButton
              Left = 307
              Top = 5
              Width = 56
              Height = 26
              Hint = ''
              Caption = 'Cari'
              TabOrder = 2
              OnClick = btnCariWuClick
            end
            object btnAssignWu: TUniButton
              Left = 369
              Top = 5
              Width = 148
              Height = 26
              Hint = ''
              Caption = '+ Masukkan ke Group'
              TabOrder = 3
              OnClick = btnAssignWuClick
            end
          end
          object grdWuPicker: TUniDBGrid
            Left = 0
            Top = 36
            Width = 526
            Height = 189
            Hint = ''
            DataSource = dsWuPicker
            Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection]
            ReadOnly = True
            WebOptions.Paged = False
            WebOptions.FetchAll = True
            LoadMask.Message = 'Loading data...'
            EnableColumnHide = False
            Align = alClient
            TabOrder = 1
            OnDblClick = grdWuPickerDblClick
            Columns = <
              item
                FieldName = 'work_unit'
                Title.Caption = 'WorkUnit'
                Width = 225
              end
              item
                FieldName = 'instrument_name'
                Title.Caption = 'Alat'
                Width = 140
              end
              item
                FieldName = 'current_group'
                Title.Caption = 'Group Saat Ini'
                Width = 130
              end>
          end
        end
      end
      object tsInst: TUniTabSheet
        Hint = ''
        Caption = 'Instrumen dalam Group'
        object grdGroupInst: TUniDBGrid
          Left = 0
          Top = 0
          Width = 526
          Height = 562
          Hint = ''
          DataSource = dsGroupInst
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
              FieldName = 'instrument_id'
              Title.Caption = 'Instrument ID'
              Width = 105
            end
            item
              FieldName = 'instrument_name'
              Title.Caption = 'Nama Instrumen'
              Width = 250
            end
            item
              FieldName = 'test_cnt'
              Title.Caption = 'Jml Test'
              Width = 68
            end
            item
              FieldName = 'is_active'
              Title.Caption = 'Aktif'
              Width = 55
            end>
        end
      end
    end
  end
  object QGroup: TFDQuery
    Left = 24
    Top = 200
  end
  object dsGroup: TDataSource
    DataSet = QGroup
    Left = 88
    Top = 200
  end
  object QGroupInst: TFDQuery
    Left = 24
    Top = 256
  end
  object dsGroupInst: TDataSource
    DataSet = QGroupInst
    Left = 88
    Top = 256
  end
  object QGroupWu: TFDQuery
    Left = 24
    Top = 312
  end
  object dsGroupWu: TDataSource
    DataSet = QGroupWu
    Left = 88
    Top = 312
  end
  object QWuPicker: TFDQuery
    Left = 24
    Top = 368
  end
  object dsWuPicker: TDataSource
    DataSet = QWuPicker
    Left = 88
    Top = 368
  end
  object QExec: TFDQuery
    Left = 24
    Top = 424
  end
end
