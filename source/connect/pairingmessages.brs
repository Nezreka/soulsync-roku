' pairingmessages.brs — what pairing says when it stops.
'
' Port of Android PairingMessages.kt (core/connect). One message
' per thing that actually went wrong (#2328: every failure used to
' read "Couldn't reach that server with this code", which sent
' people chasing the wrong fix).
'
' The relay answers an unknown code, an expired code and a server
' that isn't connected the same way (404 unknown_or_expired_code:
' by design it can't tell them apart, and must not), so
' pmUnknownCode() names both.
'
' BrightScript has no consts, so each message is a zero-arg
' function; the strings are byte-for-byte the Kotlin ones.

' LookupOutcome.DEFAULT_UNREACHABLE_MESSAGE — also PairingMessages'
' FALLBACK, for anything not named.
function pmFallback() as string
    return "Couldn't reach that server with this code."
end function

function pmUnknownCode() as string
    return "That code isn't known. Check it was typed right, or make a new one in SoulSync, Settings, Devices. If a new code fails too, your server isn't connected for pairing: Settings, Devices says why."
end function

function pmRelayError() as string
    return "The pairing service had a problem. Try again in a minute."
end function

function pmNoInternet() as string
    return "Couldn't reach the pairing service. Check this phone's internet connection and try again."
end function

' The server answered, but doesn't know an address a phone can use.
' DIVERGENCE: the Kotlin text says "this phone" (the port targets
' the TV app, where the device is a Roku) — the wording is kept
' byte-for-byte anyway, because the instruction it carries (open
' SoulSync at the server's own address, make the code there) is
' identical, and pairing copy is shared across SoulSync clients.
function pmNoHomeAddress() as string
    return "Your server answered, but it doesn't know an address this phone can reach. Open SoulSync once at the server's own address (like http://192.168.1.20:8008), not through a proxy or a name, go to Settings, Devices, make a new code there and try again. Settings, Devices says which addresses it knows."
end function

function pmBadAnswer() as string
    return "Your server's answer didn't check out, so pairing stopped. Make a new code in SoulSync and try again."
end function

' PairingMessages.forBadAnswer: a sealed answer that verified but
' carries no candidate addresses (Android's NoAddressesException,
' verifier.brs reason "no_addresses") gets the no-home-address
' message; every other verification failure gets the bad-answer
' one. Takes the verifier.brs failure reason ("" when there was
' no verifier failure at all, e.g. undecodable sealed bytes).
function pmForBadAnswer(reason as string) as string
    if reason = "no_addresses" then return pmNoHomeAddress()
    return pmBadAnswer()
end function

' The relay found the server, but none of its addresses answered.
function pmCantConnect() as string
    return "Found your server, but couldn't connect to it. Put this phone on the same wifi as the server. SoulSync's port 8443 has to be open (in Docker, publish 8443:8443, or if you publish another port, set SOULSYNC_CONNECT_PUBLISHED_PORT to it). Away from home, turn on automatic remote access in SoulSync, Settings, Devices, or forward port 8443."
end function

function pmCodeUsed() as string
    return "That code was already used or ran out. Make a new one in SoulSync, Settings, Devices."
end function

function pmTooManyTries() as string
    return "Too many wrong codes. Wait a minute and try again."
end function

function pmLostServer() as string
    return "Lost the connection to your server while pairing. Try again."
end function

' PairingMessages.forRedeemStatus: what a failed redeem says,
' from its HTTP status (0: no answer at all). The ViewModel passes
' -1 for the non-Failed AdmitResults (UnprofiledTokenExpired,
' InvalidCredentials), which lands on the fallback, like any
' unlisted status.
function pmForRedeemStatus(status as integer) as string
    if status = 404 then return pmCodeUsed()
    if status = 429 then return pmTooManyTries()
    if status = 0 then return pmLostServer()
    return pmFallback()
end function
