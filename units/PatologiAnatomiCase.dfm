object UniPatologiAnatomiCase: TUniPatologiAnatomiCase
  Left = 0
  Top = 0
  Width = 864
  Height = 598
  OnCreate = UniFrameCreate
  Font.Height = -13
  Font.Name = 'Roboto'
  TabOrder = 0
  ParentFont = False
  AutoScroll = True
  object UniToolBar1: TUniToolBar
    Left = 0
    Top = 0
    Width = 864
    Height = 29
    Hint = ''
    TabOrder = 0
    ParentColor = False
    Color = clBtnFace
    object UniSpeedButton3: TUniSpeedButton
      Left = 167
      Top = 3
      Width = 74
      Height = 22
      Hint = ''
      Enabled = False
      Caption = 'Hapus'
      ParentColor = False
      Color = clWindow
      TabOrder = 1
      Images = UniMainModule.NativeIcons
      ImageIndex = 3
    end
    object UniSpeedButton4: TUniSpeedButton
      Left = 247
      Top = 3
      Width = 66
      Height = 22
      Hint = ''
      Enabled = False
      Caption = 'Batal'
      ParentColor = False
      Color = clWindow
      TabOrder = 2
      Images = UniMainModule.NativeIcons
      ImageIndex = 4
    end
    object UniSpeedButton2: TUniSpeedButton
      Left = 87
      Top = 3
      Width = 74
      Height = 22
      Hint = ''
      Enabled = False
      Caption = 'Simpan'
      ParentColor = False
      Color = clWindow
      TabOrder = 3
      Images = UniMainModule.NativeIcons
      ImageIndex = 0
    end
    object UniSpeedButton1: TUniSpeedButton
      Left = 11
      Top = 3
      Width = 70
      Height = 22
      Hint = ''
      Caption = 'Baru'
      ParentColor = False
      Color = clWindow
      TabOrder = 4
      Images = UniMainModule.NativeIcons
      ImageIndex = 1
    end
    object UniSpeedButton6: TUniSpeedButton
      Left = 319
      Top = 3
      Width = 66
      Height = 22
      Hint = ''
      Enabled = False
      Caption = 'Print'
      ParentColor = False
      Color = clWindow
      TabOrder = 5
      Images = UniMainModule.NativeIcons
      ImageIndex = 6
    end
  end
  object UniSplitter1: TUniSplitter
    Left = 240
    Top = 29
    Width = 6
    Height = 569
    Hint = ''
    Align = alLeft
    ParentColor = False
    Color = 15787740
    ExplicitHeight = 553
  end
  object UniContainerPanel1: TUniContainerPanel
    Left = 246
    Top = 29
    Width = 618
    Height = 569
    Hint = ''
    ParentColor = False
    Align = alClient
    TabOrder = 2
    ExplicitHeight = 553
    object pcCase: TUniPageControl
      Left = 0
      Top = 0
      Width = 618
      Height = 569
      Hint = ''
      ActivePage = tsSpecimen
      Align = alClient
      TabOrder = 1
      ExplicitLeft = 17
      ExplicitTop = 51
      ExplicitWidth = 582
      ExplicitHeight = 586
      object tsOrder: TUniTabSheet
        Hint = ''
        Caption = 'Case Demografik'
        ExplicitLeft = 0
        ExplicitTop = 0
        ExplicitWidth = 289
        ExplicitHeight = 193
        object UniGroupBox1: TUniGroupBox
          Left = 2
          Top = 6
          Width = 600
          Height = 158
          Hint = ''
          Caption = 'Info Case'
          TabOrder = 0
          object UniLabel1: TUniLabel
            Left = 25
            Top = 28
            Width = 38
            Height = 13
            Hint = ''
            Caption = 'Nomor :'
            TabOrder = 6
          end
          object UniLabel2: TUniLabel
            Left = 24
            Top = 56
            Width = 118
            Height = 13
            Hint = ''
            Caption = 'Tanggal Sampel Diambil :'
            TabOrder = 7
          end
          object UniLabel3: TUniLabel
            Left = 23
            Top = 84
            Width = 104
            Height = 13
            Hint = ''
            Caption = 'Tipe Jaringan Primer :'
            TabOrder = 8
          end
          object lblEdocaseExt: TUniLabel
            Left = 23
            Top = 112
            Width = 108
            Height = 13
            Hint = ''
            Caption = 'Nomor Case External :'
            TabOrder = 9
          end
          object UniLabel5: TUniLabel
            Left = 368
            Top = 28
            Width = 56
            Height = 13
            Hint = ''
            Caption = 'Lokasi Lab :'
            TabOrder = 10
          end
          object edNomor: TUniEdit
            Left = 175
            Top = 28
            Width = 187
            Hint = ''
            Text = ''
            TabOrder = 1
          end
          object dtAmbilSampel: TUniDateTimePicker
            Left = 175
            Top = 56
            Width = 186
            Hint = ''
            DateTime = 44135.000000000000000000
            DateFormat = 'dd/MM/yyyy'
            TimeFormat = 'HH:mm:ss'
            Kind = tUniDateTime
            TabOrder = 3
            DateMode = dtmDateTime
          end
          object edJaringanPrimer: TUniEdit
            Left = 175
            Top = 84
            Width = 186
            Hint = ''
            Text = ''
            TabOrder = 4
          end
          object edNoCaseExt: TUniEdit
            Left = 175
            Top = 112
            Width = 186
            Hint = ''
            Text = ''
            TabOrder = 5
          end
          object edLokasiLab: TUniEdit
            Left = 442
            Top = 25
            Width = 143
            Hint = ''
            Text = ''
            TabOrder = 2
          end
          object UniLabel6: TUniLabel
            Left = 79
            Top = 25
            Width = 6
            Height = 15
            Hint = ''
            Caption = '*'
            ParentFont = False
            Font.Color = clRed
            Font.Height = -13
            Font.Name = 'Roboto'
            TabOrder = 11
          end
          object UniLabel7: TUniLabel
            Left = 156
            Top = 84
            Width = 6
            Height = 15
            Hint = ''
            Caption = '*'
            ParentFont = False
            Font.Color = clRed
            Font.Height = -13
            Font.Name = 'Roboto'
            TabOrder = 12
          end
        end
        object UniGroupBox2: TUniGroupBox
          Left = 2
          Top = 170
          Width = 600
          Height = 178
          Hint = ''
          Caption = 'Info Pasien'
          TabOrder = 1
          object UniLabel8: TUniLabel
            Left = 24
            Top = 23
            Width = 34
            Height = 13
            Hint = ''
            Caption = 'Nama :'
            TabOrder = 1
          end
          object UniLabel9: TUniLabel
            Left = 72
            Top = 23
            Width = 6
            Height = 15
            Hint = ''
            Caption = '*'
            ParentFont = False
            Font.Color = clRed
            Font.Height = -13
            Font.Name = 'Roboto'
            TabOrder = 2
          end
          object UniSpeedButton5: TUniSpeedButton
            Left = 482
            Top = 20
            Width = 23
            Height = 22
            Hint = ''
            Caption = ''
            ParentColor = False
            Color = clWindow
            TabOrder = 3
            OnClick = UniSpeedButton5Click
            Images = UniMainModule.NativeIcons
            ImageIndex = 5
          end
          object UniLabel10: TUniLabel
            Left = 24
            Top = 52
            Width = 52
            Height = 13
            Hint = ''
            Caption = 'Pasien ID :'
            TabOrder = 4
          end
          object edPasienId: TUniEdit
            Left = 151
            Top = 48
            Width = 210
            Hint = ''
            Text = ''
            TabOrder = 5
            TabStop = False
            ReadOnly = True
          end
          object UniLabel11: TUniLabel
            Left = 24
            Top = 80
            Width = 70
            Height = 13
            Hint = ''
            Caption = 'Jenis Kelamin :'
            TabOrder = 6
          end
          object edJK: TUniEdit
            Left = 151
            Top = 76
            Width = 130
            Hint = ''
            Text = ''
            TabOrder = 7
            TabStop = False
            ReadOnly = True
          end
          object UniLabel12: TUniLabel
            Left = 287
            Top = 80
            Width = 44
            Height = 13
            Hint = ''
            Caption = 'Tgl. Lahir'
            TabOrder = 8
          end
          object edDob: TUniEdit
            Left = 344
            Top = 76
            Width = 101
            Hint = ''
            Text = ''
            TabOrder = 9
            TabStop = False
            ReadOnly = True
          end
          object UniLabel13: TUniLabel
            Left = 451
            Top = 80
            Width = 27
            Height = 13
            Hint = ''
            Caption = 'Usia :'
            TabOrder = 10
          end
          object edUsia: TUniEdit
            Left = 488
            Top = 76
            Width = 93
            Hint = ''
            Text = ''
            TabOrder = 11
            TabStop = False
            ReadOnly = True
          end
          object UniLabel14: TUniLabel
            Left = 24
            Top = 104
            Width = 69
            Height = 13
            Hint = ''
            Caption = 'Indikasi Klinis :'
            TabOrder = 12
          end
          object mmKlinis: TUniMemo
            Left = 151
            Top = 104
            Width = 434
            Height = 65
            Hint = ''
            TabOrder = 13
          end
          object edNamaPasien: TUniEdit
            Left = 151
            Top = 20
            Width = 325
            Hint = ''
            Text = ''
            TabOrder = 14
            TabStop = False
            ReadOnly = True
          end
        end
        object UniGroupBox3: TUniGroupBox
          Left = 3
          Top = 354
          Width = 600
          Height = 175
          Hint = ''
          Caption = 'Informasi Alur Kerja'
          TabOrder = 2
          object UniLabel15: TUniLabel
            Left = 23
            Top = 33
            Width = 81
            Height = 13
            Hint = ''
            Caption = 'Alur Kerja Case :'
            TabOrder = 1
          end
          object UniLabel16: TUniLabel
            Left = 128
            Top = 31
            Width = 6
            Height = 15
            Hint = ''
            Caption = '*'
            ParentFont = False
            Font.Color = clRed
            Font.Height = -13
            Font.Name = 'Roboto'
            TabOrder = 2
          end
          object UniComboBox1: TUniComboBox
            Left = 151
            Top = 27
            Width = 426
            Height = 23
            Hint = ''
            Text = ''
            Items.Strings = (
              'Integrated View (Treating MD)'
              'Integrated View (Client)'
              'TechView361'
              'TechView342')
            TabOrder = 4
            IconItems = <>
          end
          object UniLabel17: TUniLabel
            Left = 24
            Top = 61
            Width = 59
            Height = 13
            Hint = ''
            Caption = 'Nama Klien :'
            TabOrder = 3
          end
          object UniLabel18: TUniLabel
            Left = 24
            Top = 88
            Width = 78
            Height = 13
            Hint = ''
            Caption = 'Dokter Perujuk :'
            TabOrder = 5
          end
          object UniSpeedButton7: TUniSpeedButton
            Left = 482
            Top = 84
            Width = 23
            Height = 22
            Hint = ''
            Caption = ''
            ParentColor = False
            Color = clWindow
            TabOrder = 6
            OnClick = UniSpeedButton7Click
            Images = UniMainModule.NativeIcons
            ImageIndex = 5
          end
          object UniLabel19: TUniLabel
            Left = 24
            Top = 115
            Width = 99
            Height = 13
            Hint = ''
            Caption = 'Dokter yg Merawat :'
            TabOrder = 7
          end
          object UniSpeedButton8: TUniSpeedButton
            Left = 482
            Top = 112
            Width = 23
            Height = 22
            Hint = ''
            Caption = ''
            ParentColor = False
            Color = clWindow
            TabOrder = 8
            OnClick = UniSpeedButton8Click
            Images = UniMainModule.NativeIcons
            ImageIndex = 5
          end
          object UniLabel20: TUniLabel
            Left = 24
            Top = 143
            Width = 87
            Height = 13
            Hint = ''
            Caption = 'Petugas Patologi :'
            TabOrder = 9
          end
          object UniSpeedButton9: TUniSpeedButton
            Left = 482
            Top = 140
            Width = 23
            Height = 22
            Hint = ''
            Caption = ''
            ParentColor = False
            Color = clWindow
            TabOrder = 10
            OnClick = UniSpeedButton9Click
            Images = UniMainModule.NativeIcons
            ImageIndex = 5
          end
          object cbAsal: TUniDBLookupComboBox
            Left = 151
            Top = 56
            Width = 330
            Height = 24
            Hint = ''
            ListSource = DSKlien
            KeyField = 'nama'
            ListFieldIndex = 0
            DataField = 'id'
            ParentFont = False
            Font.Height = -13
            Font.Name = 'Roboto'
            AnyMatch = True
            TabOrder = 11
            Color = clWindow
            Style = csDropDown
          end
          object cbDokterPerujuk: TUniDBLookupComboBox
            Left = 151
            Top = 84
            Width = 330
            Height = 24
            Hint = ''
            ListSource = dsDokterPerujuk
            KeyField = 'nama'
            ListFieldIndex = 0
            DataField = 'id'
            ParentFont = False
            Font.Height = -13
            Font.Name = 'Roboto'
            AnyMatch = True
            TabOrder = 12
            Color = clWindow
            Style = csDropDown
          end
          object cbDokterRawat: TUniDBLookupComboBox
            Left = 151
            Top = 112
            Width = 330
            Height = 24
            Hint = ''
            ListSource = dsDokRawat
            KeyField = 'nama'
            ListFieldIndex = 0
            DataField = 'id'
            ParentFont = False
            Font.Height = -13
            Font.Name = 'Roboto'
            AnyMatch = True
            TabOrder = 13
            Color = clWindow
            Style = csDropDown
          end
          object cbDokterPetugas: TUniDBLookupComboBox
            Left = 151
            Top = 140
            Width = 330
            Height = 24
            Hint = ''
            ListSource = dsDokRawat
            KeyField = 'nama'
            ListFieldIndex = 0
            DataField = 'id'
            ParentFont = False
            Font.Height = -13
            Font.Name = 'Roboto'
            AnyMatch = True
            TabOrder = 14
            Color = clWindow
            Style = csDropDown
          end
        end
      end
      object tsSpecimen: TUniTabSheet
        Hint = ''
        Caption = 'Informasi Spesimen'
        object UniContainerPanel3: TUniContainerPanel
          Left = 0
          Top = 0
          Width = 610
          Height = 201
          Hint = ''
          ParentColor = False
          Align = alTop
          TabOrder = 0
          object UniLabel21: TUniLabel
            Left = 13
            Top = 13
            Width = 38
            Height = 13
            Hint = ''
            Caption = 'Nomor :'
            TabOrder = 1
          end
          object UniLabel22: TUniLabel
            Left = 63
            Top = 10
            Width = 6
            Height = 15
            Hint = ''
            Caption = '*'
            ParentFont = False
            Font.Color = clRed
            Font.Height = -13
            Font.Name = 'Roboto'
            TabOrder = 2
          end
          object edNoSpec: TUniEdit
            Left = 75
            Top = 9
            Width = 126
            Hint = ''
            Text = ''
            TabOrder = 3
          end
          object UniLabel23: TUniLabel
            Left = 268
            Top = 13
            Width = 124
            Height = 13
            Hint = ''
            Caption = 'Tanggal Sampel Diterima :'
            TabOrder = 4
          end
          object UniDateTimePicker1: TUniDateTimePicker
            Left = 421
            Top = 9
            Width = 186
            Hint = ''
            DateTime = 44135.000000000000000000
            DateFormat = 'dd/MM/yyyy'
            TimeFormat = 'HH:mm:ss'
            Kind = tUniDateTime
            TabOrder = 5
            DateMode = dtmDateTime
          end
          object UniLabel24: TUniLabel
            Left = 12
            Top = 41
            Width = 108
            Height = 13
            Hint = ''
            Caption = 'Jenis Jaringan Primer :'
            TabOrder = 6
          end
          object edjarPri: TUniEdit
            Left = 154
            Top = 37
            Width = 119
            Hint = ''
            Text = ''
            TabOrder = 7
          end
          object UniLabel25: TUniLabel
            Left = 279
            Top = 41
            Width = 116
            Height = 13
            Hint = ''
            Caption = 'Deskripsi Tipe Jaringan :'
            TabOrder = 8
          end
          object TUniComboBox
            Left = 425
            Top = 37
            Width = 182
            Height = 23
            Hint = ''
            Text = ''
            TabOrder = 9
            IconItems = <>
          end
          object UniLabel26: TUniLabel
            Left = 13
            Top = 95
            Width = 46
            Height = 13
            Hint = ''
            Caption = 'Barcode :'
            TabOrder = 10
          end
          object edProsedur: TUniEdit
            Left = 405
            Top = 92
            Width = 196
            Hint = ''
            Text = ''
            TabOrder = 11
          end
          object UniLabel29: TUniLabel
            Left = 279
            Top = 97
            Width = 90
            Height = 13
            Hint = ''
            Caption = 'Prosedur Operasi :'
            TabOrder = 12
          end
          object edBarcode: TUniEdit
            Left = 154
            Top = 92
            Width = 119
            Hint = ''
            Text = ''
            TabOrder = 13
          end
          object mmDescSpec: TUniMemo
            Left = 155
            Top = 120
            Width = 446
            Height = 73
            Hint = ''
            TabOrder = 14
          end
          object UniLabel30: TUniLabel
            Left = 13
            Top = 118
            Width = 97
            Height = 13
            Hint = ''
            Caption = 'Deskripsi Spesimen :'
            TabOrder = 15
          end
          object UniLabel31: TUniLabel
            Left = 143
            Top = 40
            Width = 6
            Height = 15
            Hint = ''
            Caption = '*'
            ParentFont = False
            Font.Color = clRed
            Font.Height = -13
            Font.Name = 'Roboto'
            TabOrder = 16
          end
          object edSpeClient: TUniEdit
            Left = 154
            Top = 65
            Width = 119
            Hint = ''
            Text = ''
            TabOrder = 17
          end
          object edDesSpClient: TUniEdit
            Left = 405
            Top = 64
            Width = 196
            Hint = ''
            Text = ''
            TabOrder = 18
          end
          object UniLabel27: TUniLabel
            Left = 13
            Top = 69
            Width = 88
            Height = 13
            Hint = ''
            Caption = 'Spesimen Klien # :'
            TabOrder = 19
          end
          object UniLabel28: TUniLabel
            Left = 279
            Top = 69
            Width = 97
            Height = 13
            Hint = ''
            Caption = 'Deskripsi Spesimen :'
            TabOrder = 20
          end
        end
        object UniGroupBox4: TUniGroupBox
          Left = 0
          Top = 201
          Width = 610
          Height = 340
          Hint = ''
          Caption = 'Informasi Slide'
          Align = alClient
          TabOrder = 1
          ExplicitLeft = 104
          ExplicitTop = 392
          ExplicitWidth = 185
          ExplicitHeight = 105
          object UniToolBar3: TUniToolBar
            Left = 2
            Top = 17
            Width = 606
            Height = 29
            Hint = ''
            TabOrder = 1
            ParentColor = False
            Color = clBtnFace
            ExplicitLeft = -5
            ExplicitTop = -2
            object UniSpeedButton14: TUniSpeedButton
              Left = 87
              Top = 1
              Width = 74
              Height = 22
              Hint = ''
              Enabled = False
              Caption = 'Hapus'
              ParentColor = False
              Color = clWindow
              TabOrder = 1
              Images = UniMainModule.NativeIcons
              ImageIndex = 3
            end
            object UniSpeedButton17: TUniSpeedButton
              Left = 11
              Top = 1
              Width = 70
              Height = 22
              Hint = ''
              Caption = 'Baru'
              ParentColor = False
              Color = clWindow
              TabOrder = 2
              Images = UniMainModule.NativeIcons
              ImageIndex = 1
            end
          end
          object UniDBGrid2: TUniDBGrid
            Left = 2
            Top = 46
            Width = 606
            Height = 290
            Hint = ''
            LoadMask.Message = 'Loading data...'
            Align = alClient
            TabOrder = 2
          end
        end
      end
      object tsInterpretasi: TUniTabSheet
        Hint = ''
        Caption = 'Interpretasi Pathology'
        object UniLabel4: TUniLabel
          Left = 3
          Top = 13
          Width = 89
          Height = 13
          Hint = ''
          Caption = 'Keterangan Klinis :'
          TabOrder = 0
        end
        object UniMemo1: TUniMemo
          Left = 124
          Top = 13
          Width = 477
          Height = 101
          Hint = ''
          TabOrder = 1
        end
        object UniLabel32: TUniLabel
          Left = 3
          Top = 120
          Width = 65
          Height = 13
          Hint = ''
          Caption = 'Makroskopis :'
          TabOrder = 2
        end
        object UniMemo3: TUniMemo
          Left = 124
          Top = 120
          Width = 477
          Height = 101
          Hint = ''
          TabOrder = 3
        end
        object UniLabel33: TUniLabel
          Left = 4
          Top = 227
          Width = 61
          Height = 13
          Hint = ''
          Caption = 'Mikroskopis :'
          TabOrder = 4
        end
        object UniMemo4: TUniMemo
          Left = 125
          Top = 227
          Width = 477
          Height = 101
          Hint = ''
          TabOrder = 5
        end
        object UniLabel34: TUniLabel
          Left = 3
          Top = 333
          Width = 60
          Height = 13
          Hint = ''
          Caption = 'Kesimpulan :'
          TabOrder = 6
        end
        object UniMemo5: TUniMemo
          Left = 124
          Top = 333
          Width = 477
          Height = 101
          Hint = ''
          TabOrder = 7
        end
      end
      object tsChytology: TUniTabSheet
        Hint = ''
        Caption = 'Interpretasi Chytology'
        object UniLabel35: TUniLabel
          Left = 4
          Top = 12
          Width = 91
          Height = 13
          Hint = ''
          Caption = 'Edukasi Spesimen :'
          TabOrder = 0
        end
        object UniMemo6: TUniMemo
          Left = 125
          Top = 12
          Width = 477
          Height = 101
          Hint = ''
          TabOrder = 1
        end
        object UniLabel36: TUniLabel
          Left = 4
          Top = 119
          Width = 79
          Height = 13
          Hint = ''
          Caption = 'Kategori Umum :'
          TabOrder = 2
        end
        object UniMemo7: TUniMemo
          Left = 125
          Top = 119
          Width = 477
          Height = 101
          Hint = ''
          TabOrder = 3
        end
        object UniLabel37: TUniLabel
          Left = 5
          Top = 226
          Width = 59
          Height = 13
          Hint = ''
          Caption = 'Penjelasan :'
          TabOrder = 4
        end
        object UniMemo8: TUniMemo
          Left = 126
          Top = 226
          Width = 477
          Height = 101
          Hint = ''
          TabOrder = 5
        end
        object UniLabel38: TUniLabel
          Left = 4
          Top = 332
          Width = 45
          Height = 13
          Hint = ''
          Caption = 'Anjuran :'
          TabOrder = 6
        end
        object UniMemo9: TUniMemo
          Left = 125
          Top = 332
          Width = 477
          Height = 101
          Hint = ''
          TabOrder = 7
        end
      end
    end
  end
  object UniPanel1: TUniPanel
    Left = 0
    Top = 29
    Width = 240
    Height = 569
    Hint = ''
    Constraints.MaxWidth = 300
    Align = alLeft
    TabOrder = 3
    TitleAlign = taCenter
    Title = 'Daftar Case'
    Caption = 'UniPanel1'
    Collapsible = True
    CollapseDirection = cdLeft
    ExplicitTop = 0
    ExplicitHeight = 967
    object UniContainerPanel2: TUniContainerPanel
      Left = 1
      Top = 1
      Width = 238
      Height = 24
      Hint = ''
      ParentColor = False
      Align = alTop
      TabOrder = 1
      object SearchEdit: TUniComboBox
        Left = 0
        Top = 0
        Width = 238
        Height = 23
        Hint = ''
        Text = ''
        Align = alTop
        TabOrder = 1
        MinQueryLength = 3
        CheckChangeDelay = 250
        ClearButton = True
        FieldLabelWidth = 250
        Triggers = <
          item
            ButtonId = 0
            IconCls = 'x-form-search-trigger'
            HandleClicks = True
          end>
        IconItems = <>
        OnChange = SearchEditChange
      end
    end
    object UniDBGrid1: TUniDBGrid
      Left = 1
      Top = 25
      Width = 238
      Height = 543
      Hint = ''
      DataSource = DSCase
      Options = [dgColumnResize, dgColLines, dgRowLines, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
      WebOptions.Paged = False
      LoadMask.Message = 'Loading data...'
      Align = alClient
      TabOrder = 2
      Columns = <
        item
          FieldName = 'number'
          Title.Caption = 'number'
          Width = 200
          Font.Name = 'Roboto'
        end>
    end
  end
  object QCase: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id, number from '
      'pa_orders '
      'where number like :number'
      'order '
      'by number desc limit 100')
    Left = 48
    Top = 536
    ParamData = <
      item
        Name = 'NUMBER'
        DataType = ftString
        ParamType = ptInput
        Value = '%'
      end>
  end
  object DSCase: TDataSource
    DataSet = QCase
    Left = 88
    Top = 536
  end
  object QKlien: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id,kode,nama'
      'from asal_pasien'
      'order by nama asc')
    Left = 48
    Top = 280
  end
  object DSKlien: TDataSource
    DataSet = QKlien
    Left = 88
    Top = 280
  end
  object QDokterPerujuk: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id,kode,nama'
      'from dokter'
      'order by nama asc')
    Left = 48
    Top = 328
  end
  object dsDokterPerujuk: TDataSource
    DataSet = QDokterPerujuk
    Left = 88
    Top = 328
  end
  object QDokterRawat: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id,kode,nama'
      'from dokter'
      'order by nama asc')
    Left = 48
    Top = 376
  end
  object dsDokRawat: TDataSource
    DataSet = QDokterRawat
    Left = 88
    Top = 376
  end
  object QPetugas: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id,kode,nama'
      'from dokter'
      'order by nama asc')
    Left = 48
    Top = 424
  end
  object dsPetugas: TDataSource
    DataSet = QPetugas
    Left = 88
    Top = 424
  end
end
