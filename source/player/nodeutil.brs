' nodeutil.brs: roSGNode identity. "=" and "<>" between two nodes is a
' runtime type mismatch on a roku (it stops the channel in the debugger);
' isSameNode is the comparison, and either side may be invalid here.

function rkSameNode(a as dynamic, b as dynamic) as boolean
    if type(a) <> "roSGNode" or type(b) <> "roSGNode" then return false
    return a.isSameNode(b)
end function
