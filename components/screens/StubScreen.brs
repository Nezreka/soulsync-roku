' StubScreen — see StubScreen.xml. Holds the destination's
' label and nothing else; every key bubbles to the scene,
' whose shuttle treats it like any other content page
' (Left opens the sidebar, Back returns Home).

sub init()
    m.titleLabel = m.top.findNode("titleLabel")
end sub

sub onLabelText()
    m.titleLabel.text = m.top.labelText
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    return false
end function
