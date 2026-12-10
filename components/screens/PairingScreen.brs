' PairingScreen — SoulSync Connect pairing, same flow as the Android app:
' enter the 16-character code, look it up at the rendezvous, verify the
' 12-character fingerprint, pick a profile. The crypto + rendezvous client
' live in source/connect/ and must pass spec/conformance-vectors.json.
'
' TODO(milestone: pairing): wire the keyboard's entered code to
' ConnectClient.lookup(), then the fingerprint verify and profile steps.

sub init()
    m.keyboard = m.top.findNode("codeKeyboard")
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "OK"
        code = m.keyboard.textEditBox.text
        if code <> invalid and code <> ""
            print "SoulSync: pairing lookup not yet implemented"
            return true
        end if
    end if
    return false
end function
