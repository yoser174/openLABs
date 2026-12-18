object frmAdmTest: TfrmAdmTest
  Left = 0
  Top = 0
  ClientHeight = 546
  ClientWidth = 964
  Caption = 'Test'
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
    Width = 465
    Height = 546
    Hint = ''
    ParentColor = False
    Align = alLeft
    TabOrder = 0
    object UniDBGrid1: TUniDBGrid
      Left = 0
      Top = 41
      Width = 465
      Height = 461
      Cursor = crHandPoint
      Hint = ''
      DataSource = DSTest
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
          Title.Caption = 'Kode'
          Width = 93
          Font.Name = 'Roboto'
        end
        item
          FieldName = 'nama'
          Title.Caption = 'Nama'
          Width = 246
          Font.Name = 'Roboto'
        end
        item
          FieldName = 'tube'
          Title.Caption = 'Tabung'
          Width = 84
          Font.Name = 'Roboto'
          ReadOnly = True
        end>
    end
    object UniContainerPanel3: TUniContainerPanel
      Left = 0
      Top = 0
      Width = 465
      Height = 41
      Hint = ''
      ParentColor = False
      Align = alTop
      TabOrder = 2
      ExplicitWidth = 473
    end
    object edCariNama: TUniEdit
      Left = 4
      Top = 8
      Width = 368
      Hint = ''
      Text = ''
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      TabOrder = 3
      OnChange = edCariNamaChange
    end
    object UniContainerPanel7: TUniContainerPanel
      Left = 0
      Top = 502
      Width = 465
      Height = 44
      Hint = ''
      ParentColor = False
      Align = alBottom
      TabOrder = 4
      ExplicitWidth = 473
      object btnHapus: TUniSpeedButton
        Left = 248
        Top = 15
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
        Left = 359
        Top = 15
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
    Left = 465
    Top = 0
    Width = 499
    Height = 546
    Hint = ''
    ParentColor = False
    Align = alClient
    TabOrder = 1
    ExplicitLeft = 521
    ExplicitWidth = 437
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
      TabOrder = 2
    end
    object edNama: TUniEdit
      Left = 88
      Top = 50
      Width = 335
      Hint = ''
      Text = ''
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      TabOrder = 1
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
      TabOrder = 3
    end
    object btnSave: TUniSpeedButton
      Left = 401
      Top = 517
      Width = 97
      Height = 26
      Hint = ''
      Caption = 'Simpan'
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      ParentColor = False
      Color = clWindow
      TabOrder = 4
      OnClick = btnSaveClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 0
    end
    object btnHarga: TUniSpeedButton
      Left = 6
      Top = 517
      Width = 97
      Height = 26
      Hint = ''
      Caption = 'Harga'
      ParentColor = False
      Color = clWindow
      TabOrder = 5
      OnClick = btnHargaClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 18
    end
    object pcAddConf: TUniPageControl
      Left = 6
      Top = 78
      Width = 490
      Height = 433
      Hint = ''
      ActivePage = tsGeneral
      TabOrder = 6
      object tsGeneral: TUniTabSheet
        Hint = ''
        Caption = 'General'
        ExplicitLeft = 0
        ExplicitTop = 0
        ExplicitWidth = 427
        ExplicitHeight = 218
        object UniLabel2: TUniLabel
          Left = 8
          Top = 8
          Width = 43
          Height = 15
          Hint = ''
          Caption = 'Tabung'
          ParentFont = False
          Font.Height = -13
          Font.Name = 'Roboto'
          TabOrder = 0
        end
        object cbTube: TUniDBLookupComboBox
          Left = 80
          Top = 3
          Width = 248
          Height = 23
          Hint = ''
          ListField = 'nama'
          ListSource = DSTubes
          KeyField = 'nama'
          ListFieldIndex = 0
          DataField = 'id'
          ParentFont = False
          Font.Height = -13
          Font.Name = 'Roboto'
          AnyMatch = True
          TabOrder = 1
          Color = clWindow
          Style = csDropDown
        end
        object UniLabel4: TUniLabel
          Left = 8
          Top = 32
          Width = 30
          Height = 15
          Hint = ''
          Caption = 'Abbr.'
          ParentFont = False
          Font.Height = -13
          Font.Name = 'Roboto'
          TabOrder = 2
        end
        object edAbbr: TUniEdit
          Left = 80
          Top = 32
          Width = 121
          Hint = ''
          Text = ''
          ParentFont = False
          Font.Height = -13
          Font.Name = 'Roboto'
          TabOrder = 3
        end
        object cbConfidential: TUniCheckBox
          Left = 80
          Top = 60
          Width = 97
          Height = 17
          Hint = ''
          Caption = 'Confindential'
          ParentFont = False
          Font.Height = -13
          Font.Name = 'Roboto'
          TabOrder = 4
        end
        object cbAdaHarga: TUniCheckBox
          Left = 80
          Top = 83
          Width = 97
          Height = 17
          Hint = ''
          Caption = 'Ada harga'
          ParentFont = False
          Font.Height = -13
          Font.Name = 'Roboto'
          TabOrder = 5
        end
      end
      object tsConTest: TUniTabSheet
        Hint = ''
        Caption = 'Conc. Test'
        ExplicitWidth = 420
        object UniGroupBox1: TUniGroupBox
          Left = 0
          Top = 0
          Width = 482
          Height = 405
          Hint = ''
          Caption = 'Concurrent tests'
          Align = alClient
          TabOrder = 0
          ExplicitWidth = 420
          object UniContainerPanel4: TUniContainerPanel
            Left = 2
            Top = 15
            Width = 478
            Height = 32
            Hint = ''
            ParentColor = False
            Align = alTop
            TabOrder = 1
            ExplicitWidth = 416
            object UniSpeedButton2: TUniSpeedButton
              Left = 16
              Top = 4
              Width = 23
              Height = 22
              Hint = ''
              Caption = ''
              ParentColor = False
              Color = clWindow
              TabOrder = 1
              OnClick = UniSpeedButton2Click
              Images = UniMainModule.NativeIcons
              ImageIndex = 1
            end
            object UniSpeedButton3: TUniSpeedButton
              Left = 352
              Top = 4
              Width = 23
              Height = 22
              Hint = ''
              Caption = ''
              ParentColor = False
              Color = clWindow
              TabOrder = 2
              Images = UniMainModule.NativeIcons
              ImageIndex = 17
            end
          end
          object UniDBGrid2: TUniDBGrid
            Left = 2
            Top = 47
            Width = 478
            Height = 356
            Hint = ''
            DataSource = dsCon
            Options = [dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
            WebOptions.Paged = False
            LoadMask.Message = 'Loading data...'
            Align = alClient
            TabOrder = 2
            Columns = <
              item
                FieldName = 'kode'
                Title.Caption = 'kode'
                Title.Font.Name = 'Roboto'
                Width = 74
                Font.Name = 'Roboto'
              end
              item
                FieldName = 'nama'
                Title.Caption = 'nama'
                Title.Font.Name = 'Roboto'
                Width = 303
                Font.Name = 'Roboto'
              end>
          end
        end
      end
      object UniTabSheet1: TUniTabSheet
        Hint = ''
        Caption = 'Nilai normal'
        ExplicitLeft = 0
        ExplicitTop = 0
        ExplicitWidth = 428
        ExplicitHeight = 433
        object UniContainerPanel5: TUniContainerPanel
          Left = 0
          Top = 0
          Width = 482
          Height = 41
          Hint = ''
          ParentColor = False
          Align = alTop
          TabOrder = 0
          ExplicitWidth = 420
          object UniButton1: TUniButton
            Left = 3
            Top = 10
            Width = 25
            Height = 25
            Hint = ''
            Caption = '^'
            TabOrder = 1
          end
          object UniButton2: TUniButton
            Left = 27
            Top = 10
            Width = 25
            Height = 25
            Hint = ''
            Caption = 'v'
            TabOrder = 2
          end
          object btnNNBaru: TUniButton
            Left = 430
            Top = 10
            Width = 49
            Height = 25
            Hint = ''
            Caption = 'Baru'
            TabOrder = 3
            OnClick = btnNNBaruClick
          end
          object UniButton4: TUniButton
            Left = 375
            Top = 10
            Width = 49
            Height = 25
            Hint = ''
            Caption = 'Hapus'
            TabOrder = 4
          end
        end
        object UniDBGrid3: TUniDBGrid
          Left = 0
          Top = 41
          Width = 482
          Height = 364
          Hint = ''
          DataSource = dsNilaiNormal
          Options = [dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
          WebOptions.Paged = False
          LoadMask.Message = 'Loading data...'
          Align = alClient
          TabOrder = 1
          Columns = <
            item
              FieldName = 'priority'
              Title.Caption = 'Priority'
              Width = 50
            end
            item
              FieldName = 'umur_awal'
              Title.Caption = 'umur_awal'
              Width = 64
            end
            item
              FieldName = 'umur_akhir'
              Title.Caption = 'umur_akhir'
              Width = 64
            end
            item
              FieldName = 'umur_satuan'
              Title.Caption = 'umur_satuan'
              Width = 64
            end
            item
              FieldName = 'jenis_kelamin'
              Title.Caption = 'jenis_kelamin'
              Width = 64
            end
            item
              FieldName = 'nilai_normal'
              Title.Caption = 'nilai_normal'
              Width = 64
            end
            item
              FieldName = 'nilai_kritis'
              Title.Caption = 'nilai_kritis'
              Width = 64
            end>
        end
      end
      object tsLabelTube: TUniTabSheet
        Hint = ''
        Caption = 'Label Tabung'
        object UniContainerPanel8: TUniContainerPanel
          Left = 0
          Top = 0
          Width = 482
          Height = 72
          Hint = ''
          ParentColor = False
          Align = alTop
          TabOrder = 0
          object UniLabel5: TUniLabel
            Left = 8
            Top = 10
            Width = 43
            Height = 15
            Hint = ''
            Caption = 'Tabung'
            ParentFont = False
            Font.Height = -13
            Font.Name = 'Roboto'
            TabOrder = 0
          end
          object cbLabelTube: TUniDBLookupComboBox
            Left = 60
            Top = 6
            Width = 300
            Height = 23
            Hint = ''
            ListField = 'nama'
            ListSource = dsLabelTubeList
            KeyField = 'id'
            ListFieldIndex = 0
            ParentFont = False
            Font.Height = -13
            Font.Name = 'Roboto'
            AnyMatch = True
            TabOrder = 1
            Color = clWindow
            Style = csDropDown
          end
          object UniLabel6: TUniLabel
            Left = 8
            Top = 40
            Width = 22
            Height = 15
            Hint = ''
            Caption = 'Qty'
            ParentFont = False
            Font.Height = -13
            Font.Name = 'Roboto'
            TabOrder = 2
          end
          object edLabelQty: TUniNumberEdit
            Left = 60
            Top = 36
            Width = 60
            Height = 23
            Hint = ''
            Alignment = taCenter
            TabOrder = 3
            DecimalSeparator = '.'
          end
          object btnLabelAdd: TUniButton
            Left = 128
            Top = 35
            Width = 80
            Height = 25
            Hint = ''
            Caption = 'Simpan'
            TabOrder = 4
            OnClick = btnLabelAddClick
          end
          object btnLabelDel: TUniButton
            Left = 216
            Top = 35
            Width = 60
            Height = 25
            Hint = ''
            Caption = 'Hapus'
            TabOrder = 5
            OnClick = btnLabelDelClick
          end
        end
        object UniDBGrid4: TUniDBGrid
          Left = 0
          Top = 72
          Width = 482
          Height = 333
          Hint = ''
          DataSource = dsLabelTube
          Options = [dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
          WebOptions.Paged = False
          LoadMask.Message = 'Loading data...'
          Align = alClient
          TabOrder = 1
          OnCellClick = UniDBGrid4CellClick
          Columns = <
            item
              FieldName = 'tube'
              Title.Caption = 'Tabung'
              Title.Font.Name = 'Roboto'
              Width = 320
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'qty'
              Title.Caption = 'Qty'
              Title.Font.Name = 'Roboto'
              Width = 60
              Font.Name = 'Roboto'
            end>
        end
      end
    end
    object edKode: TUniEdit
      Left = 88
      Top = 22
      Width = 121
      Hint = ''
      Text = ''
      TabOrder = 7
    end
  end
  object QTubes: TFDQuery
    Aggregates = <
      item
      end>
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select * from tubes'
      'where'
      'organisasi_id = :organisasi_id'
      'order by nama')
    Left = 88
    Top = 176
    ParamData = <
      item
        Name = 'ORGANISASI_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 1
      end>
  end
  object DSTubes: TDataSource
    DataSet = QTubes
    Left = 128
    Top = 176
  end
  object cmdExec: TFDCommand
    Connection = UniMainModule.FDConnection1
    CommandText.Strings = (
      
        'update test set tube_id = :tube_id, abbreviation = :abbreviation' +
        ', nama = :nama, flg_confidential = :flg_confidential where kode ' +
        '= :kode and organisasi_id = :organisasi_id')
    ParamData = <
      item
        Name = 'TUBE_ID'
        ParamType = ptInput
        Value = Null
      end
      item
        Name = 'ABBREVIATION'
        ParamType = ptInput
      end
      item
        Name = 'NAMA'
        ParamType = ptInput
      end
      item
        Name = 'FLG_CONFIDENTIAL'
        ParamType = ptInput
      end
      item
        Name = 'KODE'
        ParamType = ptInput
        Value = Null
      end
      item
        Name = 'ORGANISASI_ID'
        ParamType = ptInput
      end>
    Left = 280
    Top = 424
  end
  object QCek: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'select * from test where kode  = :kode and organisasi_id = :orga' +
        'nisasi_id')
    Left = 184
    Top = 432
    ParamData = <
      item
        Name = 'KODE'
        DataType = ftString
        ParamType = ptInput
        Value = '1'
      end
      item
        Name = 'ORGANISASI_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 0
      end>
  end
  object QTest: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select test.id,test.kode,test.nama,COALESCE(harga.harga,0) harga,'
      'test.tube_id, '
      'tubes.nama tube,'
      'test.abbreviation,'
      'test.flg_confidential,'
      'test.ada_harga'
      'from '
      'test'
      'left join harga on test.id = harga.test_id::text'
      'left join tubes ON test.tube_id = tubes.id'
      'where test.nama LIKE  :nama'
      'and test.organisasi_id = :organisasi_id'
      'order by test.kode')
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
        Value = 1
      end>
  end
  object DSTest: TDataSource
    DataSet = QTest
    Left = 121
    Top = 264
  end
  object QConTest: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT t.id,t.kode,t.nama'
      'FROM'
      'test_concurrents tc'
      'LEFT JOIN test t ON tc.child_test_id::text = t.id'
      'WHERE'
      'tc.parent_test_id::text = :test_id')
    Left = 353
    Top = 360
    ParamData = <
      item
        Name = 'TEST_ID'
        DataType = ftString
        ParamType = ptInput
        Value = '100'
      end>
  end
  object dsCon: TDataSource
    DataSet = QConTest
    Left = 353
    Top = 408
  end
  object QNilaiNormal: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select nn.id,nn.test_id,nn.id as priority,nn.umur_awal,nn.umur_akhir,'
      'su.nama as umur_satuan,jk.nama as jenis_kelamin,'
      '(case when nn.flg_text = '#39'Y'#39' then nn.rujukan else'
      'trim(to_char(nn.nilai_min,'#39'FM999999990.999'#39')) || '#39' - '#39' ||'
      'trim(to_char(nn.nilai_max,'#39'FM999999990.999'#39')) end)::varchar(255) as nilai_normal,'
      'nn.keterangan::varchar(255) as nilai_kritis'
      'from nilai_normal nn'
      'left join satuan_umur su on su.id = nn.umur_satuan_id'
      'left join jenis_kelamin jk on jk.id = nn.jenis_kelamin_id'
      'where nn.test_id::text = :test_id'
      'order by priority')
    Left = 393
    Top = 368
    ParamData = <
      item
        Name = 'TEST_ID'
        DataType = ftString
        ParamType = ptInput
        Value = '100'
      end>
  end
  object dsNilaiNormal: TDataSource
    DataSet = QNilaiNormal
    Left = 393
    Top = 416
  end
  object QLabelTube: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select lt.id, lt.tube_id, (tb.kode || '#39' - '#39' || tb.nama)::varchar(255) as tube, lt.qty'
      'from test_label_tube lt'
      'join tubes tb on tb.id = lt.tube_id'
      'where lt.test_kode = fn_label_kode(:test_kode)'
      'order by tb.kode')
    Left = 440
    Top = 288
    ParamData = <
      item
        Name = 'TEST_KODE'
        DataType = ftString
        ParamType = ptInput
        Value = ''
      end>
  end
  object dsLabelTube: TDataSource
    DataSet = QLabelTube
    Left = 472
    Top = 288
  end
  object QLabelTubeList: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id, (kode || '#39' - '#39' || nama)::varchar(255) as nama from tubes'
      'where organisasi_id = :organisasi_id'
      'order by kode')
    Left = 440
    Top = 336
    ParamData = <
      item
        Name = 'ORGANISASI_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 1
      end>
  end
  object dsLabelTubeList: TDataSource
    DataSet = QLabelTubeList
    Left = 472
    Top = 336
  end
end
