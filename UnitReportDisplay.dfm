object frmReportDisplay: TfrmReportDisplay
  Left = 0
  Top = 0
  ClientHeight = 620
  ClientWidth = 860
  Caption = 'Pratinjau Laporan'
  BorderStyle = bsSizeable
  Color = 16511986
  OldCreateOrder = False
  Position = poScreenCenter
  MonitoredKeys.Keys = <>
  Font.Height = -11
  Font.Name = 'Tahoma'
  OnAfterShow = UniFormAfterShow
  PixelsPerInch = 96
  TextHeight = 13
  object UniURLFrame1: TUniURLFrame
    Left = 0
    Top = 0
    Width = 860
    Height = 580
    Hint = ''
    Align = alClient
    TabOrder = 0
    ParentColor = False
    Color = clWhite
  end
  object pnlBottom: TUniPanel
    Left = 0
    Top = 580
    Width = 860
    Height = 40
    Hint = ''
    Align = alBottom
    BorderStyle = ubsNone
    Caption = ''
    Color = 16577515
    TabOrder = 1
    object UniButton1: TUniButton
      Left = 758
      Top = 7
      Width = 90
      Height = 27
      Hint = ''
      Caption = 'Tutup'
      IconCls = 'x-fas fa-times'
      Anchors = [akTop, akRight]
      Color = 13068827
      ParentFont = False
      Font.Color = clWhite
      Font.Height = -11
      Font.Name = 'Tahoma'
      Font.Style = [fsBold]
      TabOrder = 0
      OnClick = UniButton1Click
    end
  end
end
