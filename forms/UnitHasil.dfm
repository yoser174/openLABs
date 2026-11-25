object frmHasil: TfrmHasil
  Left = 0
  Top = 0
  ClientHeight = 638
  ClientWidth = 893
  Caption = 'Hasil'
  BorderStyle = bsDialog
  OldCreateOrder = False
  MonitoredKeys.Keys = <>
  Font.Height = -13
  Font.Name = 'Roboto'
  OnBeforeShow = UniFormBeforeShow
  OnAfterShow = UniFormAfterShow
  PixelsPerInch = 96
  TextHeight = 15
  object UniContainerPanel1: TUniContainerPanel
    Left = 0
    Top = 0
    Width = 893
    Height = 153
    Hint = ''
    ParentColor = False
    Align = alTop
    TabOrder = 0
    object UniContainerPanel3: TUniContainerPanel
      Left = 0
      Top = 0
      Width = 441
      Height = 153
      Hint = ''
      ParentColor = False
      Align = alLeft
      TabOrder = 1
      object UniLabel1: TUniLabel
        Left = 11
        Top = 19
        Width = 74
        Height = 15
        Hint = ''
        Caption = 'Order details'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        Font.Style = [fsBold, fsUnderline]
        TabOrder = 1
      end
    end
    object UniContainerPanel4: TUniContainerPanel
      Left = 441
      Top = 0
      Width = 452
      Height = 153
      Hint = ''
      ParentColor = False
      Align = alClient
      TabOrder = 2
      object UniLabel2: TUniLabel
        Left = 11
        Top = 19
        Width = 80
        Height = 15
        Hint = ''
        Caption = 'Pasien details'
        ParentFont = False
        Font.Height = -13
        Font.Name = 'Roboto'
        Font.Style = [fsBold, fsUnderline]
        TabOrder = 1
      end
      object UniDBEdit4: TUniDBEdit
        Left = 16
        Top = 40
        Width = 201
        Height = 22
        Hint = ''
        DataField = 'noreg'
        DataSource = DSHdr
        TabOrder = 2
        TabStop = False
        ReadOnly = True
        FieldLabel = 'No. MR'
      end
      object UniDBEdit5: TUniDBEdit
        Left = 16
        Top = 68
        Width = 401
        Height = 22
        Hint = ''
        DataField = 'nama'
        DataSource = DSHdr
        TabOrder = 3
        TabStop = False
        ReadOnly = True
        FieldLabel = 'Nama'
      end
      object UniDBEdit6: TUniDBEdit
        Left = 16
        Top = 96
        Width = 201
        Height = 22
        Hint = ''
        DataField = 'jenis_kelamin'
        DataSource = DSHdr
        TabOrder = 4
        TabStop = False
        ReadOnly = True
        FieldLabel = 'Jns. Kelamin'
      end
      object UniDBEdit7: TUniDBEdit
        Left = 240
        Top = 96
        Width = 177
        Height = 22
        Hint = ''
        DataField = 'usia'
        DataSource = DSHdr
        TabOrder = 5
        TabStop = False
        ReadOnly = True
        FieldLabel = 'Usia'
      end
      object UniDBEdit8: TUniDBEdit
        Left = 16
        Top = 124
        Width = 401
        Height = 22
        Hint = ''
        DataField = 'alamat'
        DataSource = DSHdr
        TabOrder = 6
        TabStop = False
        ReadOnly = True
        FieldLabel = 'Alamat'
      end
    end
    object UniDBEdit1: TUniDBEdit
      Left = 11
      Top = 69
      Width = 374
      Height = 22
      Hint = ''
      DataField = 'nomor'
      DataSource = DSHdr
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      Font.Style = [fsBold]
      TabOrder = 3
      TabStop = False
      ReadOnly = True
      FieldLabel = 'Nomor Lab'
    end
    object UniDBEdit2: TUniDBEdit
      Left = 11
      Top = 97
      Width = 374
      Height = 22
      Hint = ''
      DataField = 'asal_pasien'
      DataSource = DSHdr
      TabOrder = 4
      TabStop = False
      ReadOnly = True
      FieldLabel = 'Asal'
    end
    object UniDBEdit3: TUniDBEdit
      Left = 11
      Top = 125
      Width = 374
      Height = 22
      Hint = ''
      DataField = 'dokter'
      DataSource = DSHdr
      TabOrder = 5
      TabStop = False
      ReadOnly = True
      FieldLabel = 'Dokter'
    end
    object UniDBEdit9: TUniDBEdit
      Left = 11
      Top = 40
      Width = 374
      Height = 22
      Hint = ''
      DataField = 'tanggal'
      DataSource = DSHdr
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      Font.Style = [fsBold]
      TabOrder = 6
      TabStop = False
      Color = 16512238
      ReadOnly = True
      FieldLabel = 'Tanggal'
    end
  end
  object UniContainerPanel2: TUniContainerPanel
    Left = 0
    Top = 153
    Width = 893
    Height = 438
    Hint = ''
    ParentColor = False
    Align = alClient
    TabOrder = 1
    ExplicitHeight = 378
    object UniPageControl1: TUniPageControl
      Left = 0
      Top = 0
      Width = 893
      Height = 438
      Hint = ''
      ActivePage = tsHasil
      Align = alClient
      TabOrder = 1
      object tsHasil: TUniTabSheet
        Hint = ''
        Caption = 'Hasil'
        object UniDBGrid1: TUniDBGrid
          Left = 0
          Top = 0
          Width = 885
          Height = 410
          Hint = ''
          DataSource = DSDtl
          Options = [dgTitles, dgColumnResize, dgRowLines, dgRowSelect, dgCheckSelect, dgCheckSelectCheckOnly, dgAlwaysShowSelection, dgConfirmDelete, dgMultiSelect, dgAutoRefreshRow]
          ReadOnly = True
          WebOptions.Paged = False
          LoadMask.Message = 'Loading data...'
          Align = alClient
          TabOrder = 0
          Exporter.Enabled = True
          OnSelectionChange = UniDBGrid1SelectionChange
          OnDrawColumnCell = UniDBGrid1DrawColumnCell
          Columns = <
            item
              FieldName = 'TEST_CD'
              Title.Caption = 'Kode Tes'
              Width = 86
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'TEST_NM'
              Title.Caption = 'Nama Tes'
              Width = 190
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'RESULT_VALUE'
              Title.Alignment = taCenter
              Title.Caption = 'Hasil'
              Width = 165
              Font.Name = 'Roboto'
              Alignment = taCenter
            end
            item
              FieldName = 'UNIT'
              Title.Caption = 'Satuan'
              Width = 100
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'FLAG'
              Title.Caption = 'Flag'
              Width = 47
              Font.Name = 'Roboto'
            end
            item
              FieldName = 'REF_RANGE'
              Title.Alignment = taCenter
              Title.Caption = 'Nilai Normal'
              Width = 200
              Font.Name = 'Roboto'
              Alignment = taCenter
            end
            item
              FieldName = 'VALIDATE_BY'
              Title.Alignment = taCenter
              Title.Caption = 'Validasi Oleh'
              Width = 100
              Font.Name = 'Roboto'
              Alignment = taCenter
            end
            item
              FieldName = 'validasi_pada'
              Title.Alignment = taCenter
              Title.Caption = 'Validasi Pada'
              Width = 128
              Font.Name = 'Roboto'
              Alignment = taCenter
            end>
        end
      end
      object tsReportView: TUniTabSheet
        Hint = ''
        Caption = 'Report view'
        ExplicitLeft = 0
        ExplicitTop = 0
        ExplicitWidth = 289
        ExplicitHeight = 193
        object UniContainerPanel6: TUniContainerPanel
          Left = 0
          Top = 0
          Width = 885
          Height = 33
          Hint = ''
          ParentColor = False
          Align = alTop
          TabOrder = 0
          object UniLabel4: TUniLabel
            Left = 5
            Top = 7
            Width = 33
            Height = 13
            Hint = ''
            Caption = 'Report'
            TabOrder = 1
          end
          object cbTest: TUniDBLookupComboBox
            Left = 54
            Top = 3
            Width = 235
            Height = 23
            Hint = ''
            ListSource = DSReport
            KeyField = 'nama'
            ListFieldIndex = 0
            DataField = 'id'
            ParentFont = False
            Font.Height = -13
            Font.Name = 'Roboto'
            AnyMatch = True
            TabOrder = 2
            Color = clWindow
            Style = csDropDown
          end
          object UniSpeedButton1: TUniSpeedButton
            Left = 295
            Top = 3
            Width = 86
            Height = 22
            Hint = ''
            Caption = 'View'
            ParentColor = False
            Color = clWindow
            TabOrder = 3
            OnClick = UniSpeedButton1Click
            Images = UniMainModule.NativeIcons
            ImageIndex = 15
          end
        end
        object UniURLFrame1: TUniURLFrame
          Left = 0
          Top = 33
          Width = 885
          Height = 339
          Hint = ''
          Align = alClient
          TabOrder = 1
          ParentColor = False
          Color = clBtnFace
        end
        object UniContainerPanel7: TUniContainerPanel
          Left = 0
          Top = 372
          Width = 885
          Height = 38
          Hint = ''
          ParentColor = False
          Align = alBottom
          TabOrder = 2
          object btnDownRep: TUniMenuButton
            Left = 729
            Top = 3
            Width = 153
            Height = 29
            Hint = ''
            DropdownMenu = UniPopupMenu1
            Caption = 'Download Report'
            TabOrder = 1
            Images = UniMainModule.NativeIcons
            ImageIndex = 8
          end
        end
      end
    end
  end
  object UniContainerPanel5: TUniContainerPanel
    Left = 0
    Top = 591
    Width = 893
    Height = 47
    Hint = ''
    ParentColor = False
    Align = alBottom
    TabOrder = 2
    object btnPDF: TUniSpeedButton
      Left = 753
      Top = 6
      Width = 121
      Height = 33
      Hint = ''
      Visible = False
      Caption = 'Download Hasil'
      ParentColor = False
      Color = clWindow
      TabOrder = 1
      OnClick = btnPDFClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 8
    end
    object UniLabel3: TUniLabel
      Left = 11
      Top = 14
      Width = 470
      Height = 15
      Hint = ''
      Caption = 
        'Hasil yang valid adalah hasil yang sudah di tanda tangani oleh p' +
        'etugas laboratorium'
      ParentFont = False
      Font.Height = -13
      Font.Name = 'Roboto'
      Font.Style = [fsItalic]
      TabOrder = 2
    end
    object btnEmail: TUniSpeedButton
      Left = 626
      Top = 6
      Width = 121
      Height = 33
      Hint = ''
      Visible = False
      Caption = 'Kirim Email'
      ParentColor = False
      Color = clWindow
      TabOrder = 3
      OnClick = btnEmailClick
      Images = UniMainModule.NativeIcons
      ImageIndex = 10
    end
  end
  object QHdr: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'select distinct order_header.tanggal, order_header.nomor,order_h' +
        'eader.pasien_id,order_header.id,order_header.nomor,asal_pasien.n' +
        'ama asal_pasien,'
      'dokter.nama dokter,'
      'pasien.noreg,pasien.nama,'
      'jenis_kelamin.nama jenis_kelamin,'
      'pasien.tanggal_lahir, '
      
        'date_part('#39'year'#39', age(CURRENT_TIMESTAMP, pasien.tanggal_lahir)) as usia,'
      'pasien.alamat, pasien.hp, pasien.email '
      'from'
      'order_header'
      'left join pasien on order_header.pasien_id = pasien.id'
      
        'left join asal_pasien on order_header.asal_pasien_id = asal_pasi' +
        'en.id '
      'left join dokter on order_header.dokter_id = dokter.id'
      
        'left join jenis_kelamin on pasien.jenis_kelamin_id = jenis_kelam' +
        'in.id'
      'where'
      'order_header.id = :header_id')
    Left = 280
    Top = 144
    ParamData = <
      item
        Name = 'HEADER_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 0
      end>
  end
  object DSHdr: TDataSource
    DataSet = QHdr
    Left = 312
    Top = 144
  end
  object QDtl: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select distinct result_detail.TEST_CD,result_detail.TEST_NM,'
      'case when '
      '(select count(*) from user_profile_rights'
      'where'
      'value = ''ROLE_VIEW_CONFIDENTIAL_RESULT'''
      'and user_profile_id = :user_profile_id '
      ') = 0 and test.flg_confidential > 0 then ''*****'''
      'else result_detail.RESULT_VALUE '
      'end as RESULT_VALUE,'
      'result_detail.UNIT,result_detail.FLAG,result_detail.REF_RANGE,'
      'result_detail.VALIDATE_BY,'
      'cast(to_char(case when result_detail.VALIDATE_ON ~ ''^[0-9]{14}$'' then to_timestamp(result_detail.VALIDATE_ON, ''YYYYMMDDHH24MISS'') end,''YYYY-MM-DD HH24:MI:SS'') as varchar) validasi_pada,'
      'COALESCE(test_urut.show_order::text,result_detail.TEST_CD) show_order'
      'from'
      'order_header'
      'left join result_detail on order_header.nomor = result_detail.ID'
      'left join test_grup on result_detail.test_cd = test_grup.kode'
      'left join grup on test_grup.grup_id = grup.id'
      'left join test_urut on coalesce(nullif(regexp_replace(test_grup.kode, ''[^0-9].*$'', ''''), ''''), ''0'')::numeric = test_urut.kode'
      'left join test on result_detail.TEST_CD = test.id '
      'where'
      'order_header.id = :header_id'
      'and result_detail.VALIDATE_ON is not null'
      'order by show_order'
    )
    Left = 192
    Top = 264
    ParamData = <
      item
        Name = 'USER_PROFILE_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 0
      end
      item
        Name = 'HEADER_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 1954
      end>
    object QDtlTEST_CD: TStringField
      FieldName = 'TEST_CD'
      Origin = 'TEST_CD'
      FixedChar = True
    end
    object QDtlTEST_NM: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'TEST_NM'
      Origin = 'TEST_NM'
      Size = 500
    end
    object QDtlRESULT_VALUE: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'RESULT_VALUE'
      Origin = 'RESULT_VALUE'
      Size = 41
    end
    object QDtlUNIT: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'UNIT'
      Origin = 'UNIT'
      Size = 100
    end
    object QDtlFLAG: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'FLAG'
      Origin = 'FLAG'
      Size = 100
    end
    object QDtlREF_RANGE: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'REF_RANGE'
      Origin = 'REF_RANGE'
      Size = 30
    end
    object QDtlVALIDATE_BY: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'VALIDATE_BY'
      Origin = 'VALIDATE_BY'
      Size = 60
    end
    object QDtlvalidasi_pada: TStringField
      AutoGenerateValue = arDefault
      FieldName = 'validasi_pada'
      Origin = 'validasi_pada'
      Size = 21
    end
  end
  object DSDtl: TDataSource
    DataSet = QDtl
    Left = 232
    Top = 264
  end
  object QPDF: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select * from result_pdf where nomor = :nomor')
    Left = 560
    Top = 376
    ParamData = <
      item
        Name = 'NOMOR'
        ParamType = ptInput
        Value = Null
      end>
  end
  object cmdExec: TFDCommand
    Connection = UniMainModule.FDConnection1
    CommandText.Strings = (
      
        'INSERT INTO order_pengiriman_hasil (header_id,metode,data) VALUE' +
        'S (:header_id,'#39'email'#39','#39#39');')
    ParamData = <
      item
        Name = 'HEADER_ID'
        ParamType = ptInput
        Value = Null
      end>
    Left = 688
    Top = 368
  end
  object QRole: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select * from'
      'user_profile_rights'
      'where'
      'value = :role'
      'and user_profile_id = :user_profile_id')
    Left = 800
    Top = 432
    ParamData = <
      item
        Name = 'ROLE'
        DataType = ftString
        ParamType = ptInput
        Value = '-'
      end
      item
        Name = 'USER_PROFILE_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 2
      end>
  end
  object UniPopupMenu1: TUniPopupMenu
    Left = 440
    Top = 424
    object a1: TUniMenuItem
      Caption = 'a'
    end
  end
  object QData: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 464
    Top = 336
  end
  object QReport: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select * '
      'from report_hasil '
      'where '
      'flg_confidential = 0'
      'or'
      'flg_confidential = ('
      'select 1 from'
      'user_profile_rights'
      'where'
      'value = '#39'ROLE_VIEW_CONFIDENTIAL_RESULT'#39
      'and user_profile_id = 10'
      ')')
    Left = 424
    Top = 184
  end
  object DSReport: TDataSource
    DataSet = QReport
    Left = 456
    Top = 184
  end
  object QParameter: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select value_text,value_num from parameters where name = :name ')
    Left = 672
    Top = 456
    ParamData = <
      item
        Name = 'NAME'
        ParamType = ptInput
        Value = Null
      end>
  end
  object DataSource1: TDataSource
    DataSet = QPDF
    Left = 505
    Top = 64
  end
end
