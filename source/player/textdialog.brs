' The OS owns keyboard layout, remote navigation, voice and Back.
' Keep a draft separate from screen state, including during cancellation.
' most: how many letters it takes. the os stops at 75 by itself
sub uiOpenTextDialog(heading as string, initial as string, buttons as object, most = 0 as integer)
    if m.textDialog <> invalid then return
    scene = m.top.getScene()
    if scene = invalid then return
    dlg = CreateObject("roSGNode", "StandardKeyboardDialog")
    dlg.title = heading
    dlg.buttons = buttons
    if most > 0 and dlg.textEditBox <> invalid then dlg.textEditBox.maxTextLength = most
    dlg.text = initial
    m.textDialog = dlg
    m.textAction = -1
    dlg.observeField("buttonSelected", "onTextDialogButton")
    dlg.observeField("wasClosed", "onTextDialogClosed")
    scene.dialog = dlg
end sub

sub onTextDialogButton(event as object)
    if m.textDialog = invalid then return
    m.textAction = event.getData()
    m.textDialog.close = true
end sub

function uiFinishTextDialog() as integer
    m.textDialog.unobserveField("buttonSelected")
    m.textDialog.unobserveField("wasClosed")
    m.textDialog = invalid
    if m.top.visible then m.top.setFocus(true)
    return m.textAction
end function
