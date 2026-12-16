// Shipping 0x6aec8094. The caller supplies an active save verified by roster.cpp.
// 0x58831e0 returns save+0x378. The field-position setter at 0x5895310 writes
// the current map there and inserts that same ID into the set at field+0x60.
// 0x5c54780 saves these as _field_map_id and _field_map_id_ary respectively.
bool trainingPostgame(Ptr save) noexcept {
    // Only these maps carry the クリア後 suffix in field_map_names.lua.
    constexpr int mapCount=99;
    const auto cleared=[](int id) { return id>=62 && id<=79; };
    const auto valid=[](Ptr p) {
        return p>=0x10000 && p<=(Ptr{1}<<47)-0x400 && (p&7)==0;
    };
    int current;
    if (!valid(save) || !read(save+0x378,current) || current<0 || current>=mapCount) return false;
    if (cleared(current)) return true;

    // A shared field can be visited both before and after the ending.
    // Validate the complete ordered set before trusting a historical match.
    struct Header { Ptr head, count; };
    struct Node {
        Ptr left, parent, right;
        unsigned char color, nil;
        unsigned short padding;
        int id;
    };
    static_assert(sizeof(Header)==0x10 && sizeof(Node)==0x20);
    Header set, after;
    Node head;
    if (!read(save+0x3d8,set) || !valid(set.head) || !set.count || set.count>mapCount ||
        !read(set.head,head) || head.nil!=1 || head.parent==set.head) return false;

    bool found=false;
    Ptr first=0, last=0, count=0;
    const auto visit=[&](auto& self,Ptr p,Ptr parent,int lo,int hi,int depth)->bool {
        if (p==set.head) return true;
        Node node;
        if (depth>16 || ++count>set.count || !valid(p) || !read(p,node) ||
            node.nil || node.color>1 || node.parent!=parent || node.id<lo || node.id>=hi) return false;
        if (!self(self,node.left,p,lo,node.id,depth+1)) return false;
        if (!first) first=p;
        last=p;
        if (cleared(node.id)) found=true;
        return self(self,node.right,p,node.id+1,hi,depth+1);
    };
    return visit(visit,head.parent,set.head,0,mapCount,1) && count==set.count &&
        first==head.left && last==head.right && found &&
        read(save+0x3d8,after) && after.head==set.head && after.count==set.count;
}
