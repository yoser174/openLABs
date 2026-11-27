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
    object btnNew: TUniButton
      Left = 948
      Top = 9
      Width = 100
      Height = 28
      Hint = ''
      Caption = '+ Group Baru'
      TabOrder = 1
      OnClick = btnNewClick
    end
    object btnRefresh: TUniButton
      Left = 1056
      Top = 9
      Width = 92
      Height = 28
      Hint = ''
      Caption = 'Refresh'
      TabOrder = 2
      OnClick = btnRefreshClick
    end
  end
  object pnlLeft: TUniContainerPanel
    Left = 0
    Top = 46
    Width = 680
    Height = 634
    Hint = ''
    ParentColor = False
    Align = alLeft
    TabOrder = 1
    object pnlSearch: TUniContainerPanel
      Left = 0
      Top = 0
      Width = 680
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
      Top = 508
      Width = 680
      Height = 126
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
        Width = 145
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 1
      end
      object lblGroupName: TUniLabel
        Left = 248
        Top = 14
        Width = 76
        Height = 15
        Hint = ''
        Caption = 'Nama Group:'
        TabOrder = 2
      end
      object edGroupName: TUniEdit
        Left = 330
        Top = 10
        Width = 235
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 3
      end
      object lblSortOrder: TUniLabel
        Left = 574
        Top = 14
        Width = 42
        Height = 15
        Hint = ''
        Caption = 'Urutan:'
        TabOrder = 4
      end
      object edSortOrder: TUniEdit
        Left = 620
        Top = 10
        Width = 48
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
        Width = 235
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 7
      end
      object lblNotes: TUniLabel
        Left = 338
        Top = 48
        Width = 50
        Height = 15
        Hint = ''
        Caption = 'Catatan:'
        TabOrder = 8
      end
      object edNotes: TUniEdit
        Left = 394
        Top = 44
        Width = 195
        Height = 24
        Hint = ''
        Text = ''
        TabOrder = 9
      end
      object cbActive: TUniCheckBox
        Left = 602
        Top = 47
        Width = 68
        Height = 17
        Hint = ''
        Checked = True
        Caption = 'Aktif'
        TabOrder = 10
      end
      object btnSave: TUniButton
        Left = 92
        Top = 84
        Width = 120
        Height = 28
        Hint = ''
        Caption = 'Simpan Group'
        TabOrder = 11
        OnClick = btnSaveClick
      end
      object btnDelete: TUniButton
        Left = 220
        Top = 84
        Width = 110
        Height = 28
        Hint = ''
        Caption = 'Hapus Group'
        TabOrder = 12
        OnClick = btnDeleteClick
      end
    end
    object grdGroup: TUniDBGrid
      Left = 0
      Top = 44
      Width = 680
      Height = 464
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
          Width = 115
        end
        item
          FieldName = 'group_name'
          Title.Caption = 'Nama Group'
          Width = 175
        end
        item
          FieldName = 'vendor_name'
          Title.Caption = 'Vendor / Penyedia'
          Width = 170
        end
        item
          FieldName = 'inst_cnt'
          Title.Caption = 'Jml Alat'
          Width = 68
        end
        item
          FieldName = 'sort_order'
          Title.Caption = 'Urutan'
          Width = 60
        end
        item
          FieldName = 'is_active'
          Title.Caption = 'Aktif'
          Width = 55
        end>
    end
  end
  object splMain: TUniSplitter
    Left = 680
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
    Left = 686
    Top = 46
    Width = 474
    Height = 634
    Hint = ''
    ParentColor = False
    Align = alClient
    TabOrder = 2
    object pnlRightHdr: TUniContainerPanel
      Left = 0
      Top = 0
      Width = 474
      Height = 44
      Hint = ''
      ParentColor = False
      Color = 15527135
      Align = alTop
      TabOrder = 0
      object lblGroupInstHdr: TUniLabel
        Left = 12
        Top = 14
        Width = 380
        Height = 16
        Hint = ''
        Caption = 'Daftar Instrumen dalam Group Ini:'
        ParentFont = False
        Font.Color = 3351578
        Font.Height = -13
        Font.Name = 'Roboto'
        Font.Style = [fsBold]
        TabOrder = 0
      end
    end
    object grdGroupInst: TUniDBGrid
      Left = 0
      Top = 44
      Width = 474
      Height = 590
      Hint = ''
      DataSource = dsGroupInst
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
          FieldName = 'instrument_id'
          Title.Caption = 'Instrument ID'
          Width = 105
        end
        item
          FieldName = 'instrument_name'
          Title.Caption = 'Nama Instrumen'
          Width = 225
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
  object QExec: TFDQuery
    Left = 24
    Top = 312
  end
end
