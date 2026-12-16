// Exercise the real parent gate and selector with a synthetic roster and menu.
// No game, save file, window, key event or real native action is involved.
#define ROSTER_TEST_ONLY
#define ROSTER_FIXTURE
#include "roster.cpp"
#include <cassert>

namespace {
#include "final_confirmation.hpp"
#include "controller_select.hpp"

using Byte=unsigned char;
template<class T> void put(Byte* p,size_t offset,T value) { std::memcpy(p+offset,&value,sizeof(value)); }
Ptr ptr(const void* p) { return reinterpret_cast<Ptr>(p); }
void vectorAt(Byte* p,size_t off,const void* data,size_t used,size_t capacity) {
    put(p,off,ptr(data)); put(p,off+8,ptr(data)+used); put(p,off+16,ptr(data)+capacity);
}

Byte save[0x60]{},head[0x30]{},nodes[2][0x30]{},members[2][0x120]{};
Byte tables[0x200]{},room[0x100]{},control[0x80]{},ui[0x100]{},upper[0x90]{};
Byte model[0x180]{},list[0x60]{},childList[0x20]{},rows[2*0x4c]{},child[0x120]{};
const Ptr base=ptr(tables)-0x9911300;
int32_t selected[2]{};
Ptr candidates[]={ptr(members[0]),0,ptr(members[1]),0},offspring[]={ptr(child),0};
int cursor=0,index=0,added=0,normal=0,approved=0,refreshed=0,sounds=0;
bool selectable=true,favorite=true,ready=true,ordinaryPrompt=false;
void append(int32_t id) {
    assert(added<2);
    selected[added++]=id;
    vectorAt(model,0x68,selected,4*added,sizeof(selected));
}
const char* species(const int*) {return "test";}
NormalMenuMethods methods{
    [](Ptr){return cursor;},
    [](Ptr,int i){cursor=i;},
    [](Ptr,bool){++normal; if (!ordinaryPrompt) append(11+cursor); return true;},
    [](Ptr p,int count){assert(p==ptr(childList) && count==added);},
    [](Ptr p,bool){assert(p==ptr(model)); ++refreshed;},
    [](){return ready;},
    [](Ptr,Ptr){return true;},
    [](int n){assert(n==8); ++sounds;},
    [](Ptr*,Ptr){assert(false);},
    [](Ptr){return index;},
    [](Ptr){return selectable;},
    [](Ptr){return favorite;},
    [](const ParentSelection* p) {
        assert(p->model==ptr(model) && p->uid==11+cursor && members[cursor][0xc8]==1);
        ++approved;
        append(p->uid);
    }
};

void init() {
    put(save,0,ptr(head)); put(save,8,size_t{2}); head[0x19]=1; put(head,8,ptr(nodes[0]));
    for (int i=0;i<2;++i) {
        put(nodes[i],0,ptr(head)); put(nodes[i],0x10,ptr(i?head:nodes[1]));
        put(nodes[i],0x20,U64(11+i)); put(nodes[i],0x28,ptr(members[i]));
        put(members[i],0,base+0x98b9de8); put(members[i],0x70,U64(11+i));
        members[i][0xa0]=1;
    }
    put(room,0xd8,ptr(control)); put(room,0xe8,ptr(ui));
    put(control,0,base+0x99116a8); put(control,0x58,ptr(ui));
    put(ui,0xf0,ptr(upper)); put(upper,0,base+0x990f908);
    put(upper,0x38,1); put(upper,0x18,ptr(model));
    put(model,0,base+0x9911348); put(model,0x98,ptr(list)); put(model,0xa0,ptr(childList));
    put(list,0,base+0x99113c0); put(childList,0,base+0x9911300);
    vectorAt(list,0x18,rows,sizeof(rows),sizeof(rows));
    vectorAt(model,0x50,candidates,sizeof(candidates),sizeof(candidates));
    vectorAt(model,0x68,selected,0,sizeof(selected));
    vectorAt(model,0xe8,candidates,0,sizeof(candidates));
    put(tables,0x48+0x58,base+0x5b84f10); put(tables,0x48+0x60,base+0x5b8f4f0);
    put(tables,0x40,base+0x5b8f9a0);
}
}

int main() {
    init();
    FinalChoice plan{};
    plan.first=11;plan.second=12;
    auto step=[&](bool submit=true) {
        return std::string_view(normalSelectionWithMenu(base,ptr(room),ptr(save),plan,
                                 "test",species,submit,true,methods).status);
    };
    for (auto flags:{"","1","0011","00000","11101","10120","101100"})
        assert(!plan.readPolicy(flags));
    members[0][0xc8]=1;
    for (auto flags:{"10","100","110","10001","10011"})
        assert(plan.readPolicy(flags) && step()=="blocked");
    assert(plan.readPolicy("10010") && step(false)=="parent_ready");
    members[1][0xc8]=1; assert(step()=="blocked"); members[1][0xc8]=0;
    members[1][0xc0]=5; assert(step()=="blocked"); members[1][0xc0]=0;
    put(save,0x10,U64{11}); assert(step()=="blocked"); put(save,0x10,U64{});
    put(model,0x170,Ptr{1}); assert(step()=="blocked"); put(model,0x170,Ptr{});
    put(members[0],0x70,U64{12}); assert(step()=="blocked"); put(members[0],0x70,U64{11});
    auto accept=methods.acceptParent;
    methods.acceptParent=nullptr; assert(step()=="blocked"); methods.acceptParent=accept;
    ready=false; assert(step()=="blocked"); ready=true;
    selectable=false; assert(step()=="blocked"); selectable=true;
    favorite=false; assert(step()=="blocked"); favorite=true;
    index=1; assert(step()=="blocked"); index=0;
    assert(!added && !normal && !approved && !sounds && !refreshed);
    assert(step()=="parent_selected" && approved==1 && members[0][0xc8]==1);
    assert(step()=="wait");
    vectorAt(model,0xe8,candidates,16,sizeof(candidates));
    assert(step()=="moved" && cursor==1);
    ordinaryPrompt=true;
    assert(step()=="parent_prompt" && normal==1 && approved==1);
    ordinaryPrompt=false;
    assert(step()=="parent_selected" && normal==2 && approved==1);

    // Second parent only, then both favorites. No implicit approval if a
    // favorite changes after the selection or before the final submission.
    for (auto flags:{"10001","10011"}) {
        assert(plan.readPolicy(flags));
        members[0][0xc8]=plan.favoriteMask&1; members[1][0xc8]=1;
        added=1; index=1;
        vectorAt(model,0x68,selected,4,sizeof(selected));
        assert(step()=="parent_selected" && members[1][0xc8]==1);
    }
    assert(approved==3 && sounds==3 && refreshed==4);
    vectorAt(model,0xe8,candidates,32,sizeof(candidates));
    assert(!checkFinalParents(base,ptr(save),ptr(model)+0xe8,plan));
    members[1][0xc8]=0;
    assert(checkFinalParents(base,ptr(save),ptr(model)+0xe8,plan) && step()=="blocked");
    members[1][0xc8]=1;
    cursor=0;
    put(child,0,base+0x98b9de8);
    vectorAt(model,0xa8,offspring,16,16);
    put(model,0xc0,ptr(child)); put(model,0x100,ptr(child));
    put(upper,0x78,ptr(child)); upper[0x80]=1;
    assert(step()=="child_prompt" && approved==3 && normal==2 && sounds==3);
}
