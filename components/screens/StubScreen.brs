' StubScreen — see StubScreen.xml. Holds the destination's
' label and nothing else; every key bubbles to the scene,
' whose shuttle treats it like any other content page
' (Left opens the sidebar, Back returns Home).

sub init()
    m.bgRect = m.top.findNode("bgRect")
    m.titleLabel = m.top.findNode("titleLabel")
    m.subLabel = m.top.findNode("subLabel")
end sub

sub onLabelText()
    m.titleLabel.text = m.top.labelText
end sub

sub onThemeData()
    theme = m.top.themeData
    if theme = invalid or rkType(theme) <> "roAssociativeArray" then return
    if theme.DoesExist("bg") then m.bgRect.color = theme.bg
    if theme.DoesExist("text_primary") then m.titleLabel.color = theme.text_primary
    if theme.DoesExist("text_secondary") then m.subLabel.color = theme.text_secondary
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    return false
end function
