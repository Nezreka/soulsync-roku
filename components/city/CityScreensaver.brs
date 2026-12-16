' CityScreensaver.brs: see CityScreensaver.xml.

sub init()
    city = m.top.findNode("city")
    city.art = cyArtFor(CreateObject("roDeviceInfo"))
    ' the saver sound pref the app's Settings write (deviceprefs.brs
    ' saver_audio), read straight from its registry section: the rest of
    ' the device prefs (and the crypto they pull in) aren't needed here
    sound = false
    sec = CreateObject("roRegistrySection", "soulsync_device_prefs")
    if sec <> invalid then sound = sec.Read("saver_audio") = "1"
    city.running = true
    city.ambient = cyAmbient(sound, invalid)
end sub
