-- Native UIDs are variable-length hexadecimal strings. Keep their numeric
-- order without converting a full 64-bit ID to a Lua number.
return function(a,b)
    return #a.id==#b.id and a.id<b.id or #a.id<#b.id
end
