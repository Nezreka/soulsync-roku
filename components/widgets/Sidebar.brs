' Sidebar — TV navigation, mirroring the Android TV app's sidebar
' destinations in the same order.

sub init()
    m.destinations = [
        "Home", "Movies", "TV Shows", "Music", "YouTube",
        "Podcasts", "Audiobooks", "Guide", "Watchlist", "Search", "Settings"
    ]
    content = CreateObject("roSGNode", "ContentNode")
    for each name in m.destinations
        item = content.CreateChild("ContentNode")
        item.title = name
    end for
    m.navList = m.top.findNode("navList")
    m.navList.content = content
    m.navList.observeField("itemSelected", "onItemSelected")
end sub

sub onItemSelected()
    m.top.selectedDestination = m.destinations[m.navList.itemSelected]
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    return false
end function
