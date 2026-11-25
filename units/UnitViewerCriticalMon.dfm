object UniViewerCriticalMon: TUniViewerCriticalMon
  Left = 0
  Top = 0
  Width = 1099
  Height = 624
  OnCreate = UniFrameCreate
  OnReady = UniFrameReady
  OnDestroy = UniFrameDestroy
  Font.Height = -13
  Font.Name = 'Roboto'
  TabOrder = 0
  ParentFont = False
  object UniPageControl1: TUniPageControl
    Left = 0
    Top = 0
    Width = 1099
    Height = 624
    Hint = ''
    ActivePage = tsAlarm
    Align = alClient
    TabOrder = 0
    OnChange = UniPageControl1Change
    object tsAlarm: TUniTabSheet
      Hint = ''
      Caption = 'Hasil Kritis Dari Alat'
      object UniContainerPanel1: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 1091
        Height = 40
        Hint = ''
        ParentColor = False
        Align = alTop
        TabOrder = 0
        object lblInfo: TUniLabel
          Left = 256
          Top = 0
          Width = 579
          Height = 40
          Hint = ''
          Alignment = taCenter
          AutoSize = False
          Caption = 'Monitoring...'
          Align = alClient
          ParentFont = False
          Font.Color = 2890502
          Font.Height = -18
          Font.Name = 'Roboto'
          Font.Style = [fsBold]
          TabOrder = 1
        end
        object UniContainerPanel3: TUniContainerPanel
          Left = 835
          Top = 0
          Width = 256
          Height = 40
          Hint = ''
          ParentColor = False
          Align = alRight
          TabOrder = 2
          object UniButton1: TUniButton
            Left = 112
            Top = 0
            Width = 144
            Height = 40
            Hint = ''
            Caption = 'Hapus alarm'
            Align = alRight
            TabOrder = 1
            OnClick = UniButton1Click
            IconCls = 'x-fas fa-trash-alt'
          end
        end
        object UniContainerPanel4: TUniContainerPanel
          Left = 0
          Top = 0
          Width = 256
          Height = 40
          Hint = ''
          ParentColor = False
          Align = alLeft
          TabOrder = 3
          object UniHTMLFrame1: TUniHTMLFrame
            Left = 3
            Top = 0
            Width = 256
            Height = 44
            Hint = ''
            HTML.Strings = (
              '<audio id="myAudio">'
              '  <source src="files/sound/alarm.ogg" type="audio/ogg">'
              '  <source src="files/sound/alarm.mp3" type="audio/mpeg">'
              '  Your browser does not support the audio element.'
              '</audio>'
              ''
              ''
              '<audio id="myAudio_cito">'
              '  <source src="files/sound/alarm_cito.ogg" type="audio/ogg">'
              '  <source src="files/sound/alarm_cito.mp3" type="audio/mpeg">'
              '  Your browser does not support the audio element.'
              '</audio>'
              '')
          end
        end
      end
      object UniContainerPanel2: TUniContainerPanel
        Left = 0
        Top = 40
        Width = 1091
        Height = 554
        Hint = ''
        ParentColor = False
        Align = alClient
        TabOrder = 1
        object UniDBGrid1: TUniDBGrid
          Left = 0
          Top = 0
          Width = 1091
          Height = 554
          Hint = ''
          TitleFont.Name = 'Roboto'
          DataSource = DSHasil
          Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
          WebOptions.Paged = True
          WebOptions.PageSize = 50
          WebOptions.FetchAll = False
          Grouping.FieldName = 'nomor'
          Grouping.Enabled = True
          LoadMask.Message = 'Loading data...'
          Align = alClient
          TabOrder = 1
          OnColumnSort = UniDBGrid1ColumnSort
          OnDrawColumnCell = UniDBGrid1DrawColumnCell
          Columns = <
            item
              FieldName = 'nomor'
              Title.Caption = 'Nomor Lab'
              Title.Font.Name = 'Roboto'
              Width = 110
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'nama_pasien'
              Title.Caption = 'Nama'
              Title.Font.Name = 'Roboto'
              Width = 169
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'asal'
              Title.Caption = 'Asal'
              Title.Font.Name = 'Roboto'
              Width = 192
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'dokter'
              Title.Caption = 'Dokter'
              Title.Font.Name = 'Roboto'
              Width = 235
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'test'
              Title.Caption = 'Pemeriksaan'
              Width = 120
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'hasil'
              Title.Alignment = taCenter
              Title.Caption = 'Hasil'
              Title.Font.Name = 'Roboto'
              Width = 135
              Font.Color = clBlack
              Font.Name = 'Roboto'
              Alignment = taCenter
            end
            item
              FieldName = 'lab'
              Title.Alignment = taCenter
              Title.Caption = 'Lab'
              Width = 80
              Font.Name = 'Roboto'
              Alignment = taCenter
            end>
        end
      end
    end
    object tsValidated: TUniTabSheet
      Hint = ''
      Caption = 'Hasil Kritis yang Sudah ter-validasi'
      object UniContainerPanel5: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 1091
        Height = 44
        Hint = ''
        ParentColor = False
        Align = alTop
        TabOrder = 0
        object btnRefreshValid: TUniButton
          Left = 11
          Top = 9
          Width = 88
          Height = 25
          Hint = ''
          Caption = 'Refresh'
          TabOrder = 1
          OnClick = btnRefreshValidClick
          IconCls = 'x-fas fa-sync-alt'
        end
        object btnLaporkan: TUniBitBtn
          Left = 111
          Top = 8
          Width = 105
          Height = 26
          Hint = ''
          Caption = 'Laporkan'
          ParentFont = False
          Font.Height = -13
          Font.Name = 'Roboto'
          TabOrder = 2
          OnClick = btnLaporkanClick
          Images = UniMainModule.NativeIcons
          ImageIndex = 16
        end
      end
      object UniDBGrid2: TUniDBGrid
        Left = 0
        Top = 44
        Width = 1091
        Height = 550
        Hint = ''
        TitleFont.Name = 'Roboto'
        DataSource = DSValid
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgRowSelect, dgAlwaysShowSelection, dgConfirmDelete, dgAutoRefreshRow]
        WebOptions.Paged = True
        WebOptions.PageSize = 50
        WebOptions.FetchAll = False
        Grouping.FieldName = 'nomor'
        Grouping.Enabled = True
        LoadMask.Message = 'Loading data...'
        Align = alClient
        TabOrder = 1
        OnColumnSort = UniDBGrid2ColumnSort
        OnDrawColumnCell = UniDBGrid2DrawColumnCell
        Columns = <
          item
            FieldName = 'nomor'
            Title.Caption = 'Nomor Lab'
            Title.Font.Name = 'Roboto'
            Width = 110
            Font.Name = 'Roboto'
          end
          item
            FieldName = 'nama_pasien'
            Title.Caption = 'Nama'
            Title.Font.Name = 'Roboto'
            Width = 169
            Font.Name = 'Roboto'
          end
          item
            FieldName = 'asal'
            Title.Caption = 'Asal'
            Title.Font.Name = 'Roboto'
            Width = 192
            Font.Name = 'Roboto'
          end
          item
            FieldName = 'dokter'
            Title.Caption = 'Dokter'
            Title.Font.Name = 'Roboto'
            Width = 242
            Font.Name = 'Roboto'
          end
          item
            FieldName = 'test'
            Title.Caption = 'Pemeriksaan'
            Width = 120
            Font.Name = 'Roboto'
          end
          item
            FieldName = 'hasil'
            Title.Alignment = taCenter
            Title.Caption = 'Hasil'
            Title.Font.Name = 'Roboto'
            Width = 135
            Font.Color = clBlack
            Font.Name = 'Roboto'
            Alignment = taCenter
          end
          item
            FieldName = 'lab'
            Title.Alignment = taCenter
            Title.Caption = 'Lab'
            Width = 100
            Font.Name = 'Roboto'
            Alignment = taCenter
          end>
      end
    end
    object tsReported: TUniTabSheet
      Hint = ''
      Caption = 'Hasil Kritis yang Sudah Dilaporkan'
      object UniContainerPanel6: TUniContainerPanel
        Left = 0
        Top = 0
        Width = 1091
        Height = 44
        Hint = ''
        ParentColor = False
        Align = alTop
        TabOrder = 0
        object UniLabel1: TUniLabel
          Left = 11
          Top = 15
          Width = 58
          Height = 13
          Hint = ''
          Caption = 'Dari tanggal'
          TabOrder = 1
        end
        object dtStart: TUniDateTimePicker
          Left = 90
          Top = 12
          Width = 103
          Hint = ''
          DateTime = 44447.000000000000000000
          DateFormat = 'dd/MM/yyyy'
          TimeFormat = 'HH:mm:ss'
          TabOrder = 2
        end
        object UniLabel2: TUniLabel
          Left = 200
          Top = 15
          Width = 15
          Height = 13
          Hint = ''
          Caption = 's/d'
          TabOrder = 3
        end
        object dtEnd: TUniDateTimePicker
          Left = 225
          Top = 12
          Width = 103
          Hint = ''
          DateTime = 44447.000000000000000000
          DateFormat = 'dd/MM/yyyy'
          TimeFormat = 'HH:mm:ss'
          TabOrder = 4
        end
        object UniSpeedButton1: TUniSpeedButton
          Left = 334
          Top = 10
          Width = 91
          Height = 25
          Hint = ''
          Caption = 'View'
          ParentColor = False
          Color = clWindow
          TabOrder = 5
          OnClick = UniSpeedButton1Click
          Images = UniMainModule.NativeIcons
          ImageIndex = 15
        end
        object btnDownload: TUniSpeedButton
          Left = 431
          Top = 10
          Width = 138
          Height = 25
          Hint = ''
          Enabled = False
          Caption = 'Download'
          ParentColor = False
          Color = clWindow
          TabOrder = 6
          OnClick = btnDownloadClick
          Images = UniMainModule.NativeIcons
          ImageIndex = 8
        end
      end
      object UniContainerPanel7: TUniContainerPanel
        Left = 0
        Top = 560
        Width = 1091
        Height = 34
        Hint = ''
        ParentColor = False
        Align = alBottom
        TabOrder = 1
      end
      object UniURLFrame1: TUniURLFrame
        Left = 0
        Top = 44
        Width = 1091
        Height = 516
        Hint = ''
        Align = alClient
        TabOrder = 2
        ParentColor = False
        Color = clBtnFace
      end
    end
  end
  object DSHasil: TDataSource
    DataSet = QHasil
    Left = 56
    Top = 136
  end
  object tmHasilAlarm: TUniTimer
    Interval = 10000
    Enabled = False
    ChainMode = True
    ClientEvent.Strings = (
      'function(sender)'
      '{'
      ' '
      '}')
    OnTimer = tmHasilAlarmTimer
    Left = 48
    Top = 272
  end
  object tmLabel: TUniTimer
    Interval = 3000
    Enabled = False
    ClientEvent.Strings = (
      'function(sender)'
      '{'
      ' '
      '}')
    OnTimer = tmLabelTimer
    Left = 48
    Top = 224
  end
  object UniNativeImageList1: TUniNativeImageList
    Left = 800
    Top = 32
  end
  object QParameters: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select value_char,value_num from parameters where name = :name')
    Left = 768
    Top = 32
    ParamData = <
      item
        Name = 'NAME'
        DataType = ftString
        ParamType = ptInput
        Value = '-'
      end>
  end
  object DSValid: TDataSource
    DataSet = QValid
    Left = 52
    Top = 402
  end
  object QValid: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT CAST(rtrim(rd.id) AS varchar(30)) AS nomor,'
      '       p.nama AS nama_pasien,'
      '       ap.nama AS asal,'
      '       d.nama AS dokter,'
      '       rd.test_nm AS test,'
      '       rd.result_value AS hasil,'
      '       CAST(rtrim(rd.test_cd) AS varchar(50)) AS test_code,'
      
        '       CAST(CONCAT(rtrim(rd.id), rtrim(rd.test_cd)) AS varchar(1' +
        '00)) AS ID,'
      
        '       CAST(CASE WHEN wh.no_urutlab LIKE '#39'%D'#39' OR wh.no_urutlab L' +
        'IKE '#39'%H'#39' THEN '#39'CITO'#39' ELSE '#39'INDUK'#39' END AS varchar(10)) AS lab'
      'FROM result_detail rd'
      'LEFT JOIN order_header oh ON rtrim(rd.id) = oh.nomor'
      'LEFT JOIN pasien p ON oh.pasien_id = p.id'
      'LEFT JOIN asal_pasien ap ON oh.asal_pasien_id = ap.id'
      'LEFT JOIN dokter d ON oh.dokter_id = d.id'
      'LEFT JOIN worklist_header wh ON rtrim(rd.id) = wh.no_pendaftaran'
      'WHERE rd.lapor_waktu IS NULL'
      '  AND rd.lapor_user IS NULL'
      '  AND rd.flag IN ('#39'KRITIS HIGH'#39', '#39'KRITIS LOW'#39', '#39'KRITIS'#39')'
      '  AND rd.status IS NOT NULL'
      'ORDER BY rd.tgl_validasi DESC NULLS LAST, rtrim(rd.id) DESC'
      'LIMIT 500')
    Left = 52
    Top = 362
  end
  object QHasil: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT *'
      'FROM ('
      '  SELECT CAST(rtrim(rd.id) AS varchar(30)) AS nomor,'
      '         p.nama AS nama_pasien,'
      '         ap.nama AS asal,'
      '         d.nama AS dokter,'
      '         rd.test_nm AS test,'
      '         rd.result_value AS hasil,'
      '         CAST(rtrim(rd.test_cd) AS varchar(50)) AS test_code,'
      
        '         CAST(CONCAT(rtrim(rd.id), rtrim(rd.test_cd)) AS varchar' +
        '(100)) AS ID,'
      
        '         CAST(CASE WHEN left(wh.no_urutlab, 4) LIKE '#39'%D'#39' OR left' +
        '(wh.no_urutlab, 4) LIKE '#39'%H'#39' THEN '#39'CITO'#39' ELSE '#39'INDUK'#39' END AS var' +
        'char(10)) AS lab,'
      '         CASE'
      
        '           WHEN (left(wh.no_urutlab, 4) LIKE '#39'%D'#39' OR left(wh.no_' +
        'urutlab, 4) LIKE '#39'%H'#39')'
      '                AND EXISTS ('
      '                  SELECT 1 FROM user_profile_rights'
      '                  WHERE value = '#39'ROLE_CITO'#39
      
        '                    AND user_profile_id = (SELECT user_profile_i' +
        'd FROM aguser WHERE user_name = :user)'
      '                ) THEN 1'
      
        '           WHEN left(wh.no_urutlab, 4) NOT LIKE '#39'%D'#39' AND left(w' +
        'h.no_urutlab, 4) NOT LIKE '#39'%H'#39
      '                AND EXISTS ('
      '                  SELECT 1 FROM user_profile_rights'
      '                  WHERE value = '#39'ROLE_RUTINE'#39
      
        '                    AND user_profile_id = (SELECT user_profile_i' +
        'd FROM aguser WHERE user_name = :user)'
      '                ) THEN 1'
      '           ELSE 0'
      '         END AS v,'
      '         rd.tgl_validasi'
      '  FROM result_detail rd'
      '  LEFT JOIN order_header oh ON rtrim(rd.id) = oh.nomor'
      '  LEFT JOIN pasien p ON oh.pasien_id = p.id'
      '  LEFT JOIN asal_pasien ap ON oh.asal_pasien_id = ap.id'
      '  LEFT JOIN dokter d ON oh.dokter_id = d.id'
      '  LEFT JOIN worklist_header wh ON rtrim(rd.id) = wh.no_pendaftaran'
      '  WHERE rd.lapor_waktu IS NULL'
      '    AND rd.lapor_user IS NULL'
      '    AND rd.flag IN ('#39'KRITIS HIGH'#39', '#39'KRITIS LOW'#39', '#39'KRITIS'#39')'
      '    AND rd.status IS NULL'
      ') d'
      'WHERE v = 1'
      'ORDER BY d.tgl_validasi DESC NULLS LAST, d.nomor DESC'
      'LIMIT 500')
    Left = 52
    Top = 178
    ParamData = <
      item
        Name = 'USER'
        DataType = ftString
        ParamType = ptInput
        Value = 'yose'
      end>
  end
  object cmdHapus: TFDCommand
    Connection = UniMainModule.FDConnection1
    CommandText.Strings = (
      'update result_detail set status = '#39'P'#39' where id = :nomor')
    ParamData = <
      item
        Name = 'NOMOR'
        ParamType = ptInput
        Value = Null
      end>
    Left = 668
    Top = 50
  end
  object QTipeAlaram: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT SUM(cito) cito, SUM(rutin) rutin'
      'FROM'
      '('
      
        'SELECT order_header.id, CASE WHEN (worklist_header.no_urutlab ' +
        'LIKE '#39'%D'#39' OR worklist_header.no_urutlab LIKE '#39'%H'#39') AND EXISTS ' +
        '('
      'SELECT *'
      'FROM user_profile_rights'
      'WHERE VALUE = '#39'ROLE_CITO'#39' AND user_profile_id = ('
      'SELECT user_profile_id'
      'FROM aguser'
      
        'WHERE user_name = :user)) THEN 1 ELSE 0 END AS cito, CASE WHEN (' +
        'worklist_header.no_urutlab NOT LIKE '#39'%D'#39' AND worklist_header' +
        '.no_urutlab NOT LIKE '#39'%H'#39') AND EXISTS ('
      'SELECT *'
      'FROM user_profile_rights'
      'WHERE VALUE = '#39'ROLE_RUTINE'#39' AND user_profile_id = ('
      'SELECT user_profile_id'
      'FROM aguser'
      'WHERE user_name = :user)) THEN 1 ELSE 0 END AS rutin'
      'FROM result_detail'
      
        'LEFT JOIN order_header ON result_detail.ID = order_header' +
        '.nomor'
      'LEFT JOIN pasien ON order_header.pasien_id = pasien.id'
      
        'LEFT JOIN asal_pasien ON order_header.asal_pasien_id = as' +
        'al_pasien.id'
      'LEFT JOIN dokter ON order_header.dokter_id = dokter.id'
      
        'LEFT JOIN worklist_header ON result_detail.ID = worklist_he' +
        'ader.no_pendaftaran'
      
        'WHERE result_detail.lapor_waktu IS NULL AND result_d' +
        'etail.lapor_user IS NULL AND result_detail.FLAG in ('#39'KRITIS HIGH' +
        #39','#39'KRITIS LOW'#39','#39'KRITIS'#39') AND result_detail.status IS NULL'
      ') d')
    Left = 116
    Top = 186
    ParamData = <
      item
        Name = 'USER'
        DataType = ftString
        ParamType = ptInput
        Value = 'yose'
      end>
  end
end
