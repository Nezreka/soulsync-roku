' where a profile on the pick list has its picture (avatar_url in
' GET /api/devices/me/profiles): on the server being paired, or a
' web address (a Plex or Steam picture). "" = none: it keeps its
' letter. Nothing that isn't one of those is ever opened
function pairPictureUrl(baseUrl as string, profile as object) as string
    if profile = invalid then return ""
    url = profile.avatar_url
    if url = invalid then return ""
    url = url.trim()
    if left(url, 2) = "//" then return ""
    if left(url, 1) = "/"
        if baseUrl = "" then return ""
        return baseUrl + url
    end if
    low = lcase(url)
    if left(low, 8) = "https://" or left(low, 7) = "http://" then return url
    return ""
end function
