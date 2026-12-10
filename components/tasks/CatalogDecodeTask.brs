' CatalogDecodeTask.brs — see CatalogDecodeTask.xml for
' the contract. The whole task is the one decode, moved
' verbatim off the calling screen's render thread.

sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    m.top.catalogOut = hmDecodeCatalog(m.top.catalogData)
    m.top.done = true
end sub
