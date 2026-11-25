object UniMainModule: TUniMainModule
  OldCreateOrder = False
  OnCreate = UniGUIMainModuleCreate
  DocumentKeyOptions = [dkDisableBackSpace]
  BrowserOptions = [boDisableMouseRightClick, boDisableChromeRefresh]
  MonitoredKeys.Keys = <>
  EnableSynchronousOperations = True
  Height = 356
  Width = 495
  object FDConnection1: TFDConnection
    LoginPrompt = False
    Left = 72
    Top = 48
  end
  object FDGUIxWaitCursor1: TFDGUIxWaitCursor
    Provider = 'Console'
    ScreenCursor = gcrNone
    Left = 144
    Top = 72
  end
  object FDPhysPGDriverLink1: TFDPhysPGDriverLink
    Left = 56
    Top = 136
  end
  object NativeIcons: TUniNativeImageList
    Left = 232
    Top = 48
  end
end
