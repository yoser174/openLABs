object UniProgramTB: TUniProgramTB
  Left = 0
  Top = 0
  Width = 887
  Height = 538
  OnBeforeReady = UniFrameBeforeReady
  Font.Height = -13
  Font.Name = 'Roboto'
  TabOrder = 0
  ParentFont = False
  object pcTB: TUniPageControl
    Left = 0
    Top = 0
    Width = 887
    Height = 538
    Hint = ''
    ActivePage = tsLihatData
    Align = alClient
    TabOrder = 0
    object tsDataPasien: TUniTabSheet
      Hint = ''
      Caption = 'Isi Data pasien TB'
      object UniLabel1: TUniLabel
        Left = 16
        Top = 11
        Width = 119
        Height = 15
        Hint = ''
        Caption = 'No. Lab / No. Sampel'
        TabOrder = 0
      end
      object edNomor: TUniEdit
        Left = 145
        Top = 8
        Width = 156
        Hint = ''
        Text = ''
        TabOrder = 1
        OnKeyPress = edNomorKeyPress
      end
      object UniGroupBox1: TUniGroupBox
        Left = 16
        Top = 34
        Width = 609
        Height = 127
        Hint = ''
        Caption = 'Data Sampel'
        TabOrder = 2
        object UniLabel2: TUniLabel
          Left = 16
          Top = 24
          Width = 111
          Height = 15
          Hint = ''
          Caption = 'Tgl. Sedian diterima'
          TabOrder = 1
        end
        object edTglTerima: TUniEdit
          Left = 144
          Top = 22
          Width = 145
          Hint = ''
          Text = ''
          TabOrder = 2
          TabStop = False
          ReadOnly = True
        end
        object edJK: TUniEdit
          Left = 382
          Top = 22
          Width = 91
          Hint = ''
          Text = ''
          TabOrder = 3
          TabStop = False
          ReadOnly = True
        end
        object UniLabel3: TUniLabel
          Left = 296
          Top = 24
          Width = 80
          Height = 15
          Hint = ''
          Caption = 'Jenis Kelamin'
          TabOrder = 4
        end
        object edUmur: TUniEdit
          Left = 515
          Top = 22
          Width = 62
          Hint = ''
          Text = ''
          TabOrder = 5
          TabStop = False
          ReadOnly = True
        end
        object UniLabel4: TUniLabel
          Left = 479
          Top = 24
          Width = 30
          Height = 15
          Hint = ''
          Caption = 'Umur'
          TabOrder = 6
        end
        object UniLabel5: TUniLabel
          Left = 16
          Top = 54
          Width = 86
          Height = 15
          Hint = ''
          Caption = 'Nama Lengkap'
          TabOrder = 7
        end
        object edNama: TUniEdit
          Left = 144
          Top = 50
          Width = 433
          Hint = ''
          Text = ''
          TabOrder = 8
          TabStop = False
          ReadOnly = True
        end
        object edAlamat: TUniEdit
          Left = 144
          Top = 78
          Width = 433
          Hint = ''
          Text = ''
          TabOrder = 9
          TabStop = False
          ReadOnly = True
        end
        object UniLabel6: TUniLabel
          Left = 16
          Top = 81
          Width = 92
          Height = 15
          Hint = ''
          Caption = 'Alamat Lengkap'
          TabOrder = 10
        end
      end
      object UniPanel1: TUniPanel
        Left = 16
        Top = 167
        Width = 145
        Height = 36
        Hint = ''
        TabOrder = 3
        Caption = 'No. Identitas Sediaan'
      end
      object UniPanel2: TUniPanel
        Left = 161
        Top = 167
        Width = 112
        Height = 36
        Hint = ''
        TabOrder = 4
        Caption = 'Tgl. Pemeriksaan'
      end
      object UniPanel3: TUniPanel
        Left = 273
        Top = 167
        Width = 145
        Height = 36
        Hint = ''
        TabOrder = 5
        Caption = 'Nama UPK'
      end
      object UniPanel4: TUniPanel
        Left = 418
        Top = 167
        Width = 214
        Height = 18
        Hint = ''
        TabOrder = 6
        Caption = 'Alasan'
      end
      object UniPanel5: TUniPanel
        Left = 418
        Top = 185
        Width = 107
        Height = 18
        Hint = ''
        TabOrder = 7
        Caption = 'Untuk Diagnosis'
      end
      object UniPanel6: TUniPanel
        Left = 525
        Top = 185
        Width = 107
        Height = 18
        Hint = ''
        TabOrder = 8
        Caption = 'Utk tindak Lanjut'
      end
      object UniPanel7: TUniPanel
        Left = 632
        Top = 167
        Width = 210
        Height = 18
        Hint = ''
        TabOrder = 9
        Caption = 'Hasil Pemeriksaan'
      end
      object UniPanel8: TUniPanel
        Left = 632
        Top = 185
        Width = 70
        Height = 18
        Hint = ''
        TabOrder = 10
        Caption = 'S'
      end
      object UniPanel9: TUniPanel
        Left = 702
        Top = 185
        Width = 70
        Height = 18
        Hint = ''
        TabOrder = 11
        Caption = 'P'
      end
      object UniPanel10: TUniPanel
        Left = 772
        Top = 185
        Width = 70
        Height = 18
        Hint = ''
        TabOrder = 12
        Caption = 'S'
      end
      object edID: TUniEdit
        Left = 16
        Top = 203
        Width = 145
        Hint = ''
        Enabled = False
        Text = ''
        TabOrder = 13
      end
      object edNamaUPK: TUniEdit
        Left = 273
        Top = 203
        Width = 145
        Hint = ''
        Enabled = False
        Text = ''
        TabOrder = 15
        TabStop = False
        ReadOnly = True
      end
      object dtTglPeriksa: TUniDateTimePicker
        Left = 160
        Top = 203
        Width = 113
        Hint = ''
        Enabled = False
        DateTime = 44275.000000000000000000
        DateFormat = 'dd/MM/yyyy'
        TimeFormat = 'HH:mm:ss'
        TabOrder = 14
      end
      object edAlasanDiag: TUniEdit
        Left = 418
        Top = 203
        Width = 107
        Hint = ''
        Enabled = False
        Text = ''
        TabOrder = 16
      end
      object edAlasanLanjut: TUniEdit
        Left = 525
        Top = 203
        Width = 107
        Hint = ''
        Enabled = False
        Text = ''
        TabOrder = 17
      end
      object edHasilS1: TUniEdit
        Left = 632
        Top = 203
        Width = 70
        Hint = ''
        Enabled = False
        Text = ''
        TabOrder = 18
      end
      object edHasilP: TUniEdit
        Left = 702
        Top = 203
        Width = 70
        Hint = ''
        Enabled = False
        Text = ''
        TabOrder = 19
      end
      object edHasilS2: TUniEdit
        Left = 772
        Top = 203
        Width = 70
        Hint = ''
        Enabled = False
        Text = ''
        TabOrder = 20
      end
      object UniLabel7: TUniLabel
        Left = 17
        Top = 234
        Width = 65
        Height = 15
        Hint = ''
        Caption = 'Keterangan'
        TabOrder = 21
      end
      object edKet: TUniEdit
        Left = 88
        Top = 231
        Width = 330
        Hint = ''
        Enabled = False
        Text = ''
        TabOrder = 22
      end
      object btnSimpan: TUniSpeedButton
        Left = 753
        Top = 264
        Width = 89
        Height = 26
        Hint = ''
        Enabled = False
        Caption = 'Simpan'
        ParentColor = False
        Color = clWindow
        TabOrder = 23
        OnClick = btnSimpanClick
        Images = UniMainModule.NativeIcons
        ImageIndex = 0
      end
      object UniGroupBox2: TUniGroupBox
        Left = 17
        Top = 296
        Width = 825
        Height = 177
        Hint = ''
        Caption = 'Data TB'
        TabOrder = 24
        object UniDBGrid1: TUniDBGrid
          Left = 2
          Top = 17
          Width = 821
          Height = 158
          Hint = ''
          TitleFont.Name = 'Roboto'
          DataSource = dsDtl
          Options = [dgTitles, dgIndicator, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
          WebOptions.Paged = False
          LoadMask.Message = 'Loading data...'
          Align = alClient
          TabOrder = 1
          Columns = <
            item
              FieldName = 'no_identitas'
              Title.Caption = 'No. Identitas Sediaan'
              Title.Font.Name = 'Roboto'
              Width = 114
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'tanggal'
              Title.Caption = 'Tgl. Pemeriksaan'
              Title.Font.Name = 'Roboto'
              Width = 94
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'nama_upk'
              Title.Caption = 'Nama UPK'
              Title.Font.Name = 'Roboto'
              Width = 124
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'alasan_diag'
              Title.Caption = 'Alasan Diagnosis'
              Title.Font.Name = 'Roboto'
              Width = 96
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'alasan_tindak'
              Title.Caption = 'Alasan Tindak Lanjut'
              Title.Font.Name = 'Roboto'
              Width = 110
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'hasil_s1'
              Title.Caption = 'Hasil S'
              Title.Font.Name = 'Roboto'
              Width = 67
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'hasil_p'
              Title.Caption = 'Hasil P'
              Title.Font.Name = 'Roboto'
              Width = 64
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'hasil_s2'
              Title.Caption = 'Hasil S'
              Title.Font.Name = 'Roboto'
              Width = 58
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'keterangan'
              Title.Caption = 'Keterangan'
              Title.Font.Name = 'Roboto'
              Width = 66
              Font.Name = 'Roboto'
            end>
        end
      end
      object btnEdit: TUniSpeedButton
        Left = 751
        Top = 479
        Width = 89
        Height = 26
        Hint = ''
        Enabled = False
        Caption = 'Edit'
        ParentColor = False
        Color = clWindow
        TabOrder = 25
        OnClick = btnEditClick
        Images = UniMainModule.NativeIcons
        ImageIndex = 2
      end
      object btnHapus: TUniSpeedButton
        Left = 656
        Top = 479
        Width = 89
        Height = 26
        Hint = ''
        Enabled = False
        Caption = 'Hapus'
        ParentColor = False
        Color = clWindow
        TabOrder = 26
        OnClick = btnHapusClick
        Images = UniMainModule.NativeIcons
        ImageIndex = 3
      end
    end
    object tsLihatData: TUniTabSheet
      Hint = ''
      Caption = 'Lihat Data'
      object UniContainerPanel1: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 879
        Height = 52
        Hint = ''
        ParentColor = False
        Align = alTop
        TabOrder = 0
        object UniLabel8: TUniLabel
          Left = 6
          Top = 8
          Width = 26
          Height = 13
          Hint = ''
          Caption = 'Bulan'
          TabOrder = 1
        end
        object cbBln: TUniComboBox
          Left = 41
          Top = 5
          Width = 145
          Height = 23
          Hint = ''
          Text = 'cbBln'
          Items.Strings = (
            'Januari'
            'Februari'
            'Maret'
            'April'
            'Mei'
            'Juni'
            'Juli'
            'Agustus'
            'September'
            'Oktober'
            'November'
            'Desember')
          TabOrder = 2
          IconItems = <>
        end
        object UniLabel9: TUniLabel
          Left = 192
          Top = 8
          Width = 30
          Height = 13
          Hint = ''
          Caption = 'Tahun'
          TabOrder = 3
        end
        object btnShow: TUniSpeedButton
          Left = 307
          Top = 4
          Width = 89
          Height = 26
          Hint = ''
          Caption = 'Tampilkan'
          ParentColor = False
          Color = clWindow
          TabOrder = 4
          OnClick = btnShowClick
          Images = UniMainModule.NativeIcons
          ImageIndex = 15
        end
        object edThn: TUniNumberEdit
          Left = 233
          Top = 6
          Width = 68
          Hint = ''
          Alignment = taCenter
          TabOrder = 5
          DecimalSeparator = '.'
        end
        object UniSpeedButton1: TUniSpeedButton
          Left = 402
          Top = 3
          Width = 89
          Height = 26
          Hint = ''
          Caption = 'Download'
          ParentColor = False
          Color = clWindow
          TabOrder = 6
          OnClick = UniSpeedButton1Click
          Images = UniMainModule.NativeIcons
          ImageIndex = 8
        end
      end
      object UniURLFrame1: TUniURLFrame
        Left = 0
        Top = 52
        Width = 879
        Height = 456
        Hint = ''
        Align = alClient
        TabOrder = 1
        ParentColor = False
        Color = clBtnFace
      end
    end
  end
  object QHasilTBHdr: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'select (case when tanggal_terima like ''%/%'' then to_date(tanggal_terima, ''DD/MM/YYYY'') when tanggal_terima ~ ''^[0-9]{4}-[0-9]{2}-[0-9]{2}'' then tanggal_terima::date end) tanggal_terima,kd' +
        '_jenis_kelamin,date_part('#39'year'#39', age(CURRENT_TIMESTAMP, worklist_header.tanggal_lahir)) umur,'
      
        'worklist_header.nama,worklist_header.alamat,worklist_header.ruan' +
        'gan'
      'from'
      'worklist_header'
      'left join order_header on nomor = no_pendaftaran'
      'left join pasien on order_header.pasien_id = pasien.id'
      'where'
      'no_pendaftaran = :nomor')
    Left = 772
    Top = 34
    ParamData = <
      item
        Name = 'NOMOR'
        ParamType = ptInput
        Value = Null
      end>
  end
  object QHasilTBDtl: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select * from program_tb'
      'where nomor = :nomor')
    Left = 684
    Top = 474
    ParamData = <
      item
        Name = 'NOMOR'
        DataType = ftLargeint
        ParamType = ptInput
        Value = Null
      end>
  end
  object dsDtl: TDataSource
    DataSet = QHasilTBDtl
    Left = 717
    Top = 474
  end
  object cmdExec: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 756
    Top = 482
  end
end
