object MainForm: TMainForm
  Left = 0
  Top = 0
  ClientHeight = 680
  ClientWidth = 1120
  Caption = 'OpenLABs'
  Color = 16511986
  Menu = mmMain
  OldCreateOrder = False
  OnKeyUp = UniFormKeyUp
  AutoScroll = False
  MonitoredKeys.Keys = <
    item
      KeyStart = 112
      KeyEnd = 123
      HandleBrowser = False
    end>
  Font.Height = -11
  Font.Name = 'Tahoma'
  OnBeforeShow = UniFormBeforeShow
  OnAfterShow = UniFormAfterShow
  OnCreate = UniFormCreate
  PixelsPerInch = 96
  TextHeight = 13
  object mmMain: TUniMainMenu
    Left = 416
    Top = 136
    object menuApplication: TUniMenuItem
      Caption = 'Application'
      object miChangePassword: TUniMenuItem
        Caption = 'Ganti password...'
        OnClick = Gantipassword2Click
      end
      object miSepApp: TUniMenuItem
        Caption = '-'
      end
      object miCloseApp: TUniMenuItem
        Caption = 'Keluar'
        OnClick = Logout1Click
      end
    end
    object menuModules: TUniMenuItem
      Caption = 'Modules'
    end
    object menuLocations: TUniMenuItem
      Caption = 'Locations'
    end
    object menuWindow: TUniMenuItem
      Caption = 'Window'
    end
    object menuView: TUniMenuItem
      Caption = 'View'
      object miShowTree: TUniMenuItem
        AutoCheck = False
        Caption = 'Navigation structure'
        Checked = True
        CheckItem = True
        OnClick = miShowTreeClick
      end
      object miShowInfoWindow: TUniMenuItem
        AutoCheck = False
        Caption = 'Information window'
        Checked = True
        CheckItem = True
        OnClick = miShowInfoWindowClick
      end
      object miShowTopBar: TUniMenuItem
        AutoCheck = False
        Caption = 'Upper status bar'
        Checked = True
        CheckItem = True
        OnClick = miShowTopBarClick
      end
    end
    object menuHelp: TUniMenuItem
      Caption = 'Help'
      object miReleaseNotes: TUniMenuItem
        Caption = 'Release notes'
        OnClick = Rilisnote1Click
      end
      object miSepHelp: TUniMenuItem
        Caption = '-'
      end
      object miAbout: TUniMenuItem
        Caption = 'About...'
        OnClick = miAboutClick
      end
    end
  end
  object pnlTopBar: TUniPanel
    Left = 0
    Top = 0
    Width = 1120
    Height = 46
    Hint = ''
    Align = alTop
    BorderStyle = ubsNone
    Caption = ''
    Color = clWhite
    TabOrder = 0
    object lblTitle: TUniLabel
      Left = 10
      Top = 5
      Width = 620
      Height = 20
      Hint = ''
      AutoSize = False
      Caption = 'OpenLABs - Home'
      ParentFont = False
      Font.Color = 2890502
      Font.Height = -13
      Font.Name = 'Tahoma'
      Font.Style = [fsBold]
    end
    object lblUser: TUniLabel
      Left = 10
      Top = 23
      Width = 520
      Height = 18
      Hint = ''
      AutoSize = False
      Caption = ''
      ParentFont = False
      Font.Color = 13068827
      Font.Height = -12
      Font.Name = 'Tahoma'
      Font.Style = [fsBold]
    end
  end
  object pnlSidebar: TUniPanel
    Left = 0
    Top = 46
    Width = 224
    Height = 612
    Hint = ''
    Constraints.MaxWidth = 420
    Constraints.MinWidth = 140
    Align = alLeft
    BorderStyle = ubsNone
    Caption = ''
    Color = clWhite
    TabOrder = 1
    object pnlTreeHead: TUniPanel
      Left = 0
      Top = 0
      Width = 224
      Height = 20
      Hint = ''
      Align = alTop
      BorderStyle = ubsNone
      Caption = ''
      Color = 13068827
      TabOrder = 0
      object lblTreeHead: TUniLabel
        Left = 8
        Top = 3
        Width = 180
        Height = 13
        Hint = ''
        Caption = 'Navigation'
        ParentFont = False
        Font.Color = clWhite
        Font.Height = -11
        Font.Name = 'Tahoma'
        Font.Style = [fsBold]
        TabOrder = 0
      end
    end
    object pnlSearchWrap: TUniContainerPanel
      Left = 0
      Top = 20
      Width = 224
      Height = 26
      Hint = ''
      ParentColor = False
      Color = clWhite
      Align = alTop
      TabOrder = 1
      object SearchEdit: TUniComboBox
        Left = 0
        Top = 0
        Width = 224
        Height = 26
        Hint = ''
        EmptyText = 'Cari menu...'
        Text = ''
        Align = alClient
        TabOrder = 0
        MinQueryLength = 3
        CheckChangeDelay = 250
        ClearButton = True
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
    object NavTree: TUniTreeView
      Left = 0
      Top = 46
      Width = 224
      Height = 365
      Hint = ''
      Items.FontData = {0100000000}
      AutoExpand = True
      Align = alClient
      TabOrder = 2
      ScreenMask.ShowMessage = False
      ScreenMask.Target = Owner
      ScreenMask.Color = clWhite
      ScreenMask.Opacity = 0.200000002980232200
      Color = clWindow
      BorderStyle = ubsNone
      OnClick = NavTreeClick
    end
    object splInfo: TUniSplitter
      Left = 0
      Top = 411
      Width = 224
      Height = 6
      Hint = ''
      Align = alBottom
      ParentColor = False
      Color = 15787740
      Cursor = crVSplit
      MinSize = 60
      OnMoved = splInfoMoved
    end
    object pnlInfo: TUniPanel
      Left = 0
      Top = 417
      Width = 224
      Height = 195
      Hint = ''
      Align = alBottom
      BorderStyle = ubsNone
      Caption = ''
      Color = clWindow
      TabOrder = 3
      OnAjaxEvent = pnlInfoAjaxEvent
      object pnlInfoHead: TUniPanel
        Left = 0
        Top = 0
        Width = 224
        Height = 20
        Hint = ''
        Align = alTop
        BorderStyle = ubsNone
        Caption = ''
        Color = 13068827
        TabOrder = 0
        object lblInfoHead: TUniLabel
          Left = 8
          Top = 3
          Width = 180
          Height = 13
          Hint = ''
          Caption = 'Information window'
          ParentFont = False
          Font.Color = clWhite
          Font.Height = -11
          Font.Name = 'Tahoma'
          Font.Style = [fsBold]
          TabOrder = 0
        end
      end
      object lblInfoHtml: TUniLabel
        Left = 0
        Top = 20
        Width = 224
        Height = 175
        Hint = ''
        Align = alClient
        AutoSize = False
        Caption = ''
        TextConversion = txtHTML
        ParentFont = False
        Font.Height = -11
        Font.Name = 'Tahoma'
        TabOrder = 1
      end
    end
  end
  object UniSplitter1: TUniSplitter
    Left = 224
    Top = 46
    Width = 6
    Height = 612
    Hint = ''
    Align = alLeft
    ParentColor = False
    Color = 15787740
    MinSize = 140
    OnMoved = splSidebarMoved
  end
  object UniContainerPanel2: TUniContainerPanel
    Left = 230
    Top = 46
    Width = 890
    Height = 612
    Hint = ''
    ParentColor = False
    Color = 16511986
    Align = alClient
    TabOrder = 2
    object UniPageControl1: TUniPageControl
      Left = 0
      Top = 0
      Width = 890
      Height = 612
      Hint = ''
      ActivePage = UniTabSheet1
      Align = alClient
      TabOrder = 1
      OnChange = UniPageControl1Change
      object UniTabSheet1: TUniTabSheet
        Hint = ''
        Caption = 'Home'
        OnClose = UniTabSheet1Close
        object pnlHomeBody: TUniContainerPanel
          Left = 0
          Top = 0
          Width = 882
          Height = 584
          Hint = ''
          ParentColor = False
          Color = clWhite
          Align = alClient
          TabOrder = 0
          OnAjaxEvent = pnlHomeBodyAjaxEvent
          object lblHomeHtml: TUniLabel
            Left = 0
            Top = 0
            Width = 882
            Height = 584
            Hint = ''
            Align = alClient
            AutoSize = False
            Caption = ''
            TextConversion = txtHTML
            ParentFont = False
            Font.Height = -11
            Font.Name = 'Tahoma'
            TabOrder = 0
          end
        end
      end
    end
  end
  object UniStatusBar1: TUniStatusBar
    Left = 0
    Top = 658
    Width = 1120
    Height = 22
    Hint = ''
    ShowHint = True
    ParentShowHint = False
    Panels = <
      item
        Alignment = taCenter
        Width = 150
      end
      item
        Width = 180
      end
      item
        Width = 520
      end>
    SizeGrip = False
    Align = alBottom
    ParentColor = False
    Color = 16577515
  end
  object tmClock: TUniTimer
    Enabled = True
    Interval = 30000
    OnTimer = UniTimer1Timer
    Left = 928
    Top = 24
  end
  object tmCek: TUniTimer
    Enabled = False
    Interval = 5000
    OnTimer = tmCekTimer
    Left = 888
    Top = 24
  end
  object QMenu: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT mc.menu_id,mc.id,mc.description,m.description menu'
      'FROM menu_child mc'
      'LEFT JOIN menu m ON mc.menu_id = m.id'
      'WHERE mc.flg_active = 1 AND mc.id IN ('
      'SELECT menu_child_id'
      'FROM user_profile_menus'
      'WHERE user_profile_id = :user_profile_id  )'
      'ORDER BY m.id,mc.sort_seq')
    Left = 24
    Top = 72
    ParamData = <
      item
        Name = 'USER_PROFILE_ID'
        DataType = ftInteger
        ParamType = ptInput
        Value = 0
      end>
  end
  object QMenuClass: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'select id,name,description from menu_child where id = :id')
    Left = 26
    Top = 128
    ParamData = <
      item
        Name = 'ID'
        ParamType = ptInput
        Value = Null
      end>
  end
  object QLokasi: TFDQuery
    Connection = UniMainModule.FDConnection1
    Left = 26
    Top = 184
  end
  object QNotif: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT DISTINCT id,validate_on'
      'FROM'
      'result_detail'
      'WHERE'
      'id IN'
      '('
      'SELECT nomor'
      'FROM order_header'
      'WHERE pasien_id IN ('
      'SELECT id'
      'FROM pasien'
      'WHERE noreg = :noreg)) AND validate_on > ('
      'SELECT last_result_detail_id'
      'FROM notifikasi'
      'WHERE noreg = :noreg AND user_id = :user_id)')
    Left = 698
    Top = 79
    ParamData = <
      item
        Name = 'NOREG'
        ParamType = ptInput
        Value = Null
      end
      item
        Name = 'USER_ID'
        ParamType = ptInput
      end>
  end
  object QNotifList: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      'SELECT noreg,notifikasi_ke,notifikasi_receiver'
      'FROM notifikasi'
      'WHERE user_id = :user_id')
    Left = 746
    Top = 79
    ParamData = <
      item
        Name = 'USER_ID'
        ParamType = ptInput
        Value = Null
      end>
  end
  object QNotifAct: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'SELECT oh.nomor,oh.tanggal,p.noreg,p.nama,d.TEST_NM,d.RESULT_VAL' +
        'UE,d.REF_RANGE,d.Flag,d.UNIT,'
      'd.VALIDATE_ON,d.VALIDATE_BY'
      'FROM'
      'result_detail d'
      'LEFT JOIN order_header oh ON d.id = oh.nomor'
      'LEFT JOIN pasien p ON oh.pasien_id = p.id'
      'WHERE'
      'd.id = :id'
      'AND d.validate_on = :validate_on')
    Left = 794
    Top = 79
    ParamData = <
      item
        Name = 'ID'
        ParamType = ptInput
        Value = Null
      end
      item
        Name = 'VALIDATE_ON'
        ParamType = ptInput
      end>
  end
  object DataSource1: TDataSource
    DataSet = QNotif
    Left = 282
    Top = 199
  end
  object cmdUpd: TFDCommand
    Connection = UniMainModule.FDConnection1
    Left = 698
    Top = 127
  end
  object QTimeout: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'SELECT value FROM user_parameters WHERE name = '#39'NOTIFIKASI_TIMOU' +
        'T'#39' and user_id = :user_id;')
    Left = 744
    Top = 128
    ParamData = <
      item
        Name = 'USER_ID'
        ParamType = ptInput
        Value = Null
      end>
  end
  object DataSource2: TDataSource
    DataSet = QNotifList
    Left = 370
    Top = 207
  end
  object DataSource3: TDataSource
    DataSet = QNotifAct
    Left = 466
    Top = 215
  end
  object QParameter: TFDQuery
    Connection = UniMainModule.FDConnection1
    SQL.Strings = (
      
        'select value_text,value_char,value_num from parameters where nam' +
        'e = :name')
    Left = 362
    Top = 111
    ParamData = <
      item
        Name = 'NAME'
        DataType = ftString
        ParamType = ptInput
        Value = 'x'
      end>
  end
end
